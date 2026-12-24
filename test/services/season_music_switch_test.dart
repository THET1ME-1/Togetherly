import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:love_app/services/chest_sound.dart';
import 'package:love_app/services/season_music.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Плеер телефона, который помнит, что сейчас звучит.
class _Phone extends JustAudioPlatform {
  final players = <String, _Player>{};
  Duration slow = Duration.zero;

  /// Сколько телефон исполняет одну команду плееру.
  Duration command = Duration.zero;

  int get sounding => players.values.where((p) => p.playing).length;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    await Future<void>.delayed(slow);
    return players[request.id] = _Player(request.id, this);
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest request) async {
    await Future<void>.delayed(slow);
    players.remove(request.id);
    return DisposePlayerResponse();
  }
}

class _Player extends AudioPlayerPlatform {
  _Player(super.id, this.phone);

  final _Phone phone;
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  bool playing = false;

  void _say(ProcessingStateMessage state) => _events.add(PlaybackEventMessage(
        processingState: state,
        updateTime: DateTime.now(),
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
        duration: const Duration(minutes: 2),
        icyMetadata: null,
        currentIndex: 0,
        androidAudioSessionId: null,
      ));

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;
  @override
  Future<LoadResponse> load(LoadRequest request) async {
    _say(ProcessingStateMessage.loading);
    await Future<void>.delayed(phone.slow);
    _say(ProcessingStateMessage.ready);
    return LoadResponse(duration: const Duration(minutes: 2));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    await Future<void>.delayed(phone.command);
    playing = true;
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    await Future<void>.delayed(phone.command);
    playing = false;
    return PauseResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async {
    await Future<void>.delayed(phone.command);
    return SetVolumeResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async => SetSpeedResponse();
  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async => SetPitchResponse();
  @override
  Future<SetSkipSilenceResponse> setSkipSilence(SetSkipSilenceRequest request) async => SetSkipSilenceResponse();
  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async => SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(SetShuffleModeRequest request) async => SetShuffleModeResponse();
  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(SetShuffleOrderRequest request) async => SetShuffleOrderResponse();
  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(SetAndroidAudioAttributesRequest request) async =>
      SetAndroidAudioAttributesResponse();
  @override
  Future<SeekResponse> seek(SeekRequest request) async => SeekResponse();
  @override
  Future<DisposeResponse> dispose(DisposeRequest request) async {
    playing = false;
    return DisposeResponse();
  }
}

/// Владелец 24.12.2026: выключил песню на экране сундука, вышел, зашёл —
/// играет, хотя значок показывает «выключено».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone = _Phone();
  final music = SeasonMusic.instance, sound = ChestSound.instance;
  const songs = ['a.m4a', 'b.m4a', 'c.m4a', 'd.m4a'];
  Duration download = Duration.zero;

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.ryanheise.audio_session'), (_) async => null);
    JustAudioPlatform.instance = phone;
    music.fileOf = (url) async {
      await Future<void>.delayed(download);
      return File('/tmp/$url');
    };
  });

  Future<void> ms(int n) => Future<void>.delayed(Duration(milliseconds: n));

  test('выключил, вышел, зашёл — тихо', () async {
    unawaited(music.play(songs));
    await ms(1600);
    expect(phone.sounding, 1);
    await sound.setEnabled(false);
    await ms(300);
    expect(phone.sounding, 0);
    await music.release();
    await ms(300);
    unawaited(music.play(songs));
    await ms(1600);
    expect(phone.sounding, 0);
    await music.release();
    await sound.setEnabled(true);
  });

  test('когда бы ни выключил после входа — тихо и сразу, и при новом входе', () async {
    download = const Duration(milliseconds: 40);
    phone
      ..slow = const Duration(milliseconds: 25)
      ..command = const Duration(milliseconds: 25);
    final loud = <String>[];
    for (var at = 0; at <= 300; at += 5) {
      unawaited(music.play(songs));
      await ms(at);
      unawaited(sound.setEnabled(false));
      await ms(260);
      if (phone.sounding > 0) loud.add('$at мс: играет после выключения');
      unawaited(music.release());
      await ms(120);
      if (phone.sounding > 0) loud.add('$at мс: играет после ухода');
      unawaited(music.play(songs));
      await ms(120);
      if (phone.sounding > 0) loud.add('$at мс: играет после нового входа');
      await music.release();
      await sound.setEnabled(true);
      phone.players.clear();
    }
    expect(loud, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('когда бы ни ушёл с экрана — песня не остаётся играть без хозяина', () async {
    download = const Duration(milliseconds: 40);
    phone
      ..slow = const Duration(milliseconds: 25)
      ..command = const Duration(milliseconds: 25);
    final loud = <String>[];
    for (var at = 0; at <= 300; at += 5) {
      unawaited(music.play(songs));
      await ms(at);
      unawaited(music.release());
      await ms(260);
      if (phone.sounding > 0) loud.add('$at мс: играет после ухода');
      await sound.setEnabled(false);
      unawaited(music.play(songs));
      await ms(150);
      if (phone.sounding > 0) loud.add('$at мс: играет при выключенном звуке после входа');
      await music.release();
      await sound.setEnabled(true);
      phone.players.clear();
    }
    expect(loud, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('как ни переключай, при выключенном звуке ничего не звучит', () async {
    for (var seed = 1; seed <= 24; seed++) {
      final r = Random(seed);
      final log = <String>[];
      download = Duration(milliseconds: r.nextInt(120));
      phone.slow = Duration(milliseconds: r.nextInt(60));
      phone.command = Duration(milliseconds: r.nextInt(40));
      for (var i = 0; i < 14; i++) {
        switch (r.nextInt(5)) {
          case 0 || 1:
            log.add('вошёл');
            unawaited(music.play(songs));
          case 2:
            log.add('переключил');
            unawaited(sound.setEnabled(!sound.enabled));
          case 3:
            log.add('вышел');
            unawaited(music.release());
          default:
            log.add('стоп');
            unawaited(music.stop());
        }
        await ms(r.nextInt(90));
      }
      unawaited(sound.setEnabled(false));
      log.add('выключил');
      await ms(900);
      expect(phone.sounding, 0, reason: 'семя $seed: ${log.join(' → ')}');
      await music.release();
      await ms(150);
      expect(phone.players, isEmpty, reason: 'забытый плеер, семя $seed: ${log.join(' → ')}');
      await sound.setEnabled(true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
