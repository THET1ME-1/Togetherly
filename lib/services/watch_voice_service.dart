import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/speech_gate.dart';
import 'pb_data_service.dart';
import 'ui_prefs.dart';
import 'watch_channel_service.dart';

/// Состояние голосовой связи в комнате просмотра.
enum VoiceCallState {
  /// Микрофон выключен, связи нет.
  off,

  /// Договариваемся о соединении.
  connecting,

  /// Слышим друг друга.
  live,

  /// Соединение оборвалось, пробуем снова.
  failed,
}

/// Что делать в ответ на «voice-hello».
enum HelloAction {
  /// Сделать предложение соединения.
  offer,

  /// Позвать в ответ: собеседник включился позже нас и нашего первого зова
  /// не слышал.
  callBack,

  /// Ничего.
  none,
}

/// Ответ на зов. Предложение делает «невежливый» (uid больше), один раз.
/// «Вежливый» отвечает своим зовом с пометкой `reply`: кто позвонил первым,
/// звал в пустоту, и без ответного зова второй ждал бы предложения вечно —
/// звонок висел на «Ждём ответа» (обращение 648, 15.11.2026).
HelloAction helloAction({
  required String me,
  required String from,
  required bool reply,
  required bool offered,
}) {
  final polite = me.compareTo(from) < 0;
  if (!polite) return offered ? HelloAction.none : HelloAction.offer;
  return reply ? HelloAction.none : HelloAction.callBack;
}

/// Самое громкое усиление собеседника: 200%.
const double kMaxVoiceGain = 2.0;

/// Разбирает уровень голоса, пришедший со страницы комнаты: 0..2, где 1 —
/// как есть. Число за пределами зажимается, мусор даёт null — громкость
/// тогда не трогаем.
double? voiceGain(Object? raw) {
  final value = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}');
  if (value == null || !value.isFinite) return null;
  return value.clamp(0.0, kMaxVoiceGain);
}

/// Уровни своего микрофона и собеседника (0..1) из отчётов WebRTC. Своего
/// или чужого отчёта может не быть — тогда ноль.
({double mine, double peer}) voiceLevels(Iterable<(String, Map<dynamic, dynamic>)> reports) {
  var mine = 0.0, peer = 0.0;
  for (final (type, values) in reports) {
    if ('${values['kind'] ?? values['mediaType'] ?? 'audio'}' != 'audio') continue;
    final raw = values['audioLevel'];
    final level = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}') ?? 0;
    if (type == 'media-source' && level > mine) mine = level;
    if (type == 'inbound-rtp' && level > peer) peer = level;
  }
  return (mine: mine, peer: peer);
}

/// Голос между двумя в комнате совместного просмотра.
///
/// Разговор идёт напрямую между устройствами (WebRTC), сервер только знакомит
/// их: предложения и ответы летят тем же каналом `watch:<код>`, что и команды
/// плеера. Ретранслятор (TURN) подключается, когда прямой дороги нет — у
/// российских операторов сплошной CGNAT, и без него связь просто не встаёт.
///
/// Кто звонит первым, решает код комнаты и uid: чтобы двое не начали
/// договариваться одновременно и не перебили друг друга, предложение делает
/// тот, чей uid «больше». Второй ждёт и отвечает.
class WatchVoiceService extends ChangeNotifier {
  WatchVoiceService({required this.channel, required this.me});

  final WatchChannel channel;

  /// Наш uid в комнате.
  final String me;

  RTCPeerConnection? _pc;
  MediaStream? _local;
  MediaStream? _remote;
  final List<RTCIceCandidate> _pending = [];
  String _peer = '';
  bool _negotiating = false;

  /// Предложение уже ушло: ответный зов второй раз его не повторяет.
  bool _offered = false;

  VoiceCallState _state = VoiceCallState.off;
  VoiceCallState get state => _state;

  bool _micOn = false;
  bool _speakerOn = true;

  /// Микрофон включён (нас слышно).
  bool get micOn => _micOn;

  /// Звук включён (мы слышим).
  bool get speakerOn => _speakerOn;

  double _volume = 1.0;

  /// Усиление собеседника 0..2 (отзыв 06.12.2026: «громкость видео отдельно
  /// от громкости звонка»). Пока идёт звонок, Android держит телефон в режиме
  /// разговора, и кнопки громкости крутят звонок вместе с видео; этот уровень
  /// меняет только голос. Видео крутит своим ползунком страница комнаты.
  double get volume => _volume;

  /// Ставит усиление голоса и запоминает его на устройстве.
  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, kMaxVoiceGain);
    await _applyVolume();
    notifyListeners();
    await UiPrefs.setWatchVoiceVolume(_volume);
  }

  /// Достаёт сохранённый уровень. Зовёт экран сразу после создания сервиса.
  Future<void> loadVolume() async {
    _volume = await UiPrefs.watchVoiceVolume();
    await _applyVolume();
    notifyListeners();
  }

  /// Усиление дорожки собеседника: flutter_webrtc меняет его нативно
  /// (Android `AudioTrack.setVolume`, iPhone `RTCAudioSource.volume`,
  /// диапазон у обоих 0..10).
  Future<void> _applyVolume() async {
    if (kIsWeb) return;
    for (final t in _remote?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      try {
        await Helper.setVolume(_volume, t);
      } catch (e) {
        debugPrint('WatchVoice: громкость не встала: $e');
      }
    }
  }

  bool get active => _state != VoiceCallState.off;

  // ── кто-то говорит (TOG-124) ─────────────────────────────────────────────

  /// Говорит кто-то из двоих: страница комнаты приглушает фильм. Отдельно от
  /// остального состояния, чтобы не перерисовывать экран на каждом слове.
  final ValueNotifier<bool> talking = ValueNotifier(false);

  static const Duration _listenStep = Duration(milliseconds: 200);
  final SpeechGate _mineGate = SpeechGate();
  final SpeechGate _peerGate = SpeechGate();
  final Stopwatch _listenClock = Stopwatch();
  Timer? _listenTimer;
  bool _listenBusy = false;

  /// Слушаем уровни, только пока разговор идёт.
  void _listen(bool on) {
    if (on == (_listenTimer != null)) return;
    _listenTimer?.cancel();
    _listenTimer = null;
    _mineGate.reset();
    _peerGate.reset();
    _listenClock
      ..stop()
      ..reset();
    if (!on) {
      talking.value = false;
      return;
    }
    _listenClock.start();
    _listenTimer = Timer.periodic(_listenStep, (_) => unawaited(_measure()));
  }

  Future<void> _measure() async {
    final pc = _pc;
    if (pc == null || _listenBusy) return;
    _listenBusy = true;
    try {
      final levels = voiceLevels((await pc.getStats()).map((r) => (r.type, r.values)));
      if (_listenTimer == null) return;
      final at = _listenClock.elapsed;
      // Выключенный микрофон и заглушённый собеседник фильм не приглушают.
      final mine = _mineGate.add(_micOn ? levels.mine : 0, at);
      final peer = _peerGate.add(_speakerOn && _volume > 0 ? levels.peer : 0, at);
      talking.value = mine || peer;
    } catch (_) {
      // Соединение закрывается прямо сейчас: следующий замер решит.
    } finally {
      _listenBusy = false;
    }
  }

  /// Разговор кончился: сколько говорили и с кем. Экран кладёт запись в чат
  /// пары (`call_record.dart`).
  void Function(Duration talked, String peer)? onCallEnded;

  DateTime? _liveSince;
  String _talkPeer = '';

  void _set(VoiceCallState s) {
    if (_state == s) return;
    _state = s;
    // Время разговора считается от первого «на связи» до отбоя или обрыва.
    // Временная потеря связи (connecting) разговор не прерывает.
    if (s == VoiceCallState.live && _liveSince == null) {
      _liveSince = DateTime.now();
      _talkPeer = _peer;
    } else if ((s == VoiceCallState.off || s == VoiceCallState.failed) && _liveSince != null) {
      final talked = DateTime.now().difference(_liveSince!);
      _liveSince = null;
      onCallEnded?.call(talked, _talkPeer);
    }
    _listen(s == VoiceCallState.live);
    notifyListeners();
  }

  /// Включить микрофон и позвать собеседника.
  Future<void> start() async {
    if (_state != VoiceCallState.off) return;
    _set(VoiceCallState.connecting);
    try {
      await _shareSoundWithVideo();
      _local = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      });
      _micOn = true;
      await _ensurePeer();
      // Зовём собеседника: он поднимет свою сторону и ответит.
      await channel.send('voice-hello', extra: {'uid': me});
      notifyListeners();
    } catch (e) {
      debugPrint('WatchVoice.start failed: $e');
      await stop();
      _set(VoiceCallState.failed);
    }
  }

  /// Звонок рядом с видео, а не вместо него (обращение 648, 15.11.2026).
  ///
  /// По умолчанию WebRTC берёт звук телефона целиком. На Android это фокус
  /// звука `AUDIOFOCUS_GAIN`: плеер в комнате теряет фокус и встаёт на паузу.
  /// На iPhone — сессия `playAndRecord` без `mixWithOthers`, и видео тоже
  /// замолкает. Поэтому звонок фокус не забирает, а сессию открывает
  /// смешиваемой, с выводом на динамик, а не в ухо.
  Future<void> _shareSoundWithVideo() async {
    if (kIsWeb) return;
    try {
      if (Platform.isAndroid) {
        await Helper.setAndroidAudioConfiguration(AndroidAudioConfiguration(
          manageAudioFocus: false,
          androidAudioMode: AndroidAudioMode.inCommunication,
          androidAudioStreamType: AndroidAudioStreamType.voiceCall,
          androidAudioAttributesUsageType: AndroidAudioAttributesUsageType.voiceCommunication,
          androidAudioAttributesContentType: AndroidAudioAttributesContentType.speech,
        ));
      } else if (Platform.isIOS) {
        await Helper.setAppleAudioConfiguration(AppleAudioConfiguration(
          appleAudioCategory: AppleAudioCategory.playAndRecord,
          appleAudioCategoryOptions: const {
            AppleAudioCategoryOption.mixWithOthers,
            AppleAudioCategoryOption.defaultToSpeaker,
            AppleAudioCategoryOption.allowBluetooth,
            AppleAudioCategoryOption.allowBluetoothA2DP,
          },
          appleAudioMode: AppleAudioMode.videoChat,
        ));
      }
    } catch (e) {
      // Не настроилось — звоним как раньше, лишь бы звонок был.
      debugPrint('WatchVoice: звук не настроен: $e');
    }
  }

  /// Выключить микрофон и разорвать связь.
  Future<void> stop() async {
    _negotiating = false;
    _offered = false;
    _pending.clear();
    try {
      await channel.send('voice-bye', extra: {'uid': me});
    } catch (_) {/* канал мог уже закрыться */}
    await _local?.dispose();
    _local = null;
    await _remote?.dispose();
    _remote = null;
    await _pc?.close();
    _pc = null;
    _peer = '';
    _micOn = false;
    _set(VoiceCallState.off);
  }

  /// Заглушить или вернуть свой микрофон, не разрывая связь.
  void toggleMic() {
    final track = _local?.getAudioTracks().firstOrNull;
    if (track == null) return;
    _micOn = !_micOn;
    track.enabled = _micOn;
    notifyListeners();
  }

  /// Заглушить или вернуть звук собеседника.
  void toggleSpeaker() {
    _speakerOn = !_speakerOn;
    for (final t in _remote?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = _speakerOn;
    }
    notifyListeners();
  }

  /// Разбор сообщений комнаты. Возвращает true, если сообщение наше и экрану
  /// его показывать не нужно.
  Future<bool> handleMessage(Map<String, dynamic> msg) async {
    final type = (msg['t'] ?? '').toString();
    if (!type.startsWith('voice-')) return false;
    final from = (msg['from'] ?? msg['uid'] ?? '').toString();

    switch (type) {
      case 'voice-hello':
        // Нас зовут. Если микрофон уже включён — отвечаем предложением, если
        // нет, сообщение просто игнорируем: навязывать разговор нельзя.
        if (_state == VoiceCallState.off) return true;
        _peer = from;
        switch (helloAction(
            me: me, from: from, reply: msg['reply'] == true, offered: _offered)) {
          case HelloAction.offer:
            await _offer();
          case HelloAction.callBack:
            await channel.send('voice-hello', extra: {'uid': me, 'reply': true});
          case HelloAction.none:
            break;
        }
        break;
      case 'voice-offer':
        if (_state == VoiceCallState.off) return true;
        _peer = from;
        await _ensurePeer();
        await _pc!.setRemoteDescription(
            RTCSessionDescription(msg['sdp']?.toString(), 'offer'));
        await _drainPending();
        final answer = await _pc!.createAnswer();
        await _pc!.setLocalDescription(answer);
        await channel.send('voice-answer',
            extra: {'uid': me, 'sdp': answer.sdp});
        break;
      case 'voice-answer':
        if (_pc == null) return true;
        await _pc!.setRemoteDescription(
            RTCSessionDescription(msg['sdp']?.toString(), 'answer'));
        await _drainPending();
        break;
      case 'voice-ice':
        final c = RTCIceCandidate(
          msg['candidate']?.toString(),
          msg['sdpMid']?.toString(),
          (msg['sdpMLineIndex'] as num?)?.toInt(),
        );
        // Кандидат мог приехать раньше описания — тогда держим его до тех пор,
        // пока соединению будет куда его положить.
        if (_pc == null || (await _pc!.getRemoteDescription()) == null) {
          _pending.add(c);
        } else {
          await _pc!.addCandidate(c);
        }
        break;
      case 'voice-bye':
        if (from == _peer) await stop();
        break;
    }
    return true;
  }

  Future<void> _ensurePeer() async {
    if (_pc != null) return;
    final ice = await PbDataService().iceServers();
    _pc = await createPeerConnection({
      'iceServers': ice,
      'sdpSemantics': 'unified-plan',
    });

    for (final track in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
      await _pc!.addTrack(track, _local!);
    }

    _pc!.onIceCandidate = (c) {
      if (c.candidate == null) return;
      channel.send('voice-ice', extra: {
        'uid': me,
        'candidate': c.candidate,
        'sdpMid': c.sdpMid,
        'sdpMLineIndex': c.sdpMLineIndex,
      });
    };
    _pc!.onTrack = (event) {
      if (event.streams.isEmpty) return;
      _remote = event.streams.first;
      for (final t in _remote!.getAudioTracks()) {
        t.enabled = _speakerOn;
      }
      // Новая дорожка приходит с усилением 1: возвращаем выбранное.
      unawaited(_applyVolume());
      _set(VoiceCallState.live);
    };
    _pc!.onConnectionState = (s) {
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _set(VoiceCallState.live);
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _set(VoiceCallState.failed);
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          _set(VoiceCallState.connecting);
          break;
        default:
          break;
      }
    };
  }

  Future<void> _offer() async {
    if (_negotiating) return;
    _negotiating = true;
    try {
      await _ensurePeer();
      final offer = await _pc!.createOffer({'offerToReceiveAudio': 1});
      await _pc!.setLocalDescription(offer);
      await channel.send('voice-offer', extra: {'uid': me, 'sdp': offer.sdp});
      _offered = true;
    } catch (e) {
      debugPrint('WatchVoice._offer failed: $e');
      _set(VoiceCallState.failed);
    } finally {
      _negotiating = false;
    }
  }

  Future<void> _drainPending() async {
    if (_pc == null) return;
    for (final c in _pending) {
      try {
        await _pc!.addCandidate(c);
      } catch (e) {
        debugPrint('WatchVoice: кандидат не лёг: $e');
      }
    }
    _pending.clear();
  }

  @override
  void dispose() {
    _listen(false);
    unawaited(stop());
    super.dispose();
  }
}
