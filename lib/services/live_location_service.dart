import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/fgs_start_allowed.dart';
import '../models/live_location_tuning.dart';
import '../models/live_point_age.dart';
import '../models/stillness.dart';
import '../models/map_distance.dart';
import 'locale_service.dart';
import 'centrifugo_service.dart';
import 'chat/live_share_timer.dart';
import 'location/pair_location_bridge.dart';
import 'live_clear_queue.dart';
import 'pb_data_service.dart';
import 'pb_realtime_service.dart';
import 'pocketbase_service.dart';

const String _kSharingEnabledKey = 'live_location_sharing_enabled';

/// Где делились в последний раз: по нему убираем точку после перезапуска.
const String _kLastChannelKey = 'live_location_last_channel';

/// Снимок позиции участника пары. Живёт в PocketBase (коллекция `live_location`,
/// json `data` в канале пары) и НЕ удаляется на disconnect — поэтому последняя
/// точка партнёра видна на карте даже когда он офлайн.
@immutable
class LivePoint {
  final double lat;
  final double lng;
  final double accuracy; // метры
  final double? heading; // градусы (может отсутствовать)
  final int updatedAt; // epoch ms (клиентское время записи точки)

  /// Режим покоя (12.12.2026): телефон автора выключил геопозицию — человек
  /// давно на месте. [stillSince] — с какого момента (мс), 0 — точка обычная.
  final int stillSince;

  const LivePoint({
    required this.lat,
    required this.lng,
    required this.accuracy,
    required this.updatedAt,
    this.heading,
    this.stillSince = 0,
  });

  LatLng get latLng => LatLng(lat, lng);

  /// Давность точки с учётом покоя.
  LivePointAge ageAt(int nowMs) => LivePointAge.of(updatedAt, nowMs: nowMs, stillSinceMs: stillSince);

  factory LivePoint.fromMap(Map<dynamic, dynamic> m) {
    return LivePoint(
      lat: (m['lat'] as num?)?.toDouble() ?? 0,
      lng: (m['lng'] as num?)?.toDouble() ?? 0,
      accuracy: (m['accuracy'] as num?)?.toDouble() ?? 0,
      heading: (m['heading'] as num?)?.toDouble(),
      updatedAt: (m['updatedAt'] as num?)?.toInt() ?? 0,
      stillSince: m['still'] == true ? ((m['since'] as num?)?.toInt() ?? 0) : 0,
    );
  }
}

/// Сервис live-локации пары. Транспорт — PocketBase (миграция §3, коллекция
/// `live_location`): свою позицию пишем стримом геолокатора (фоновый
/// foreground-service на Android, background updates на iOS), позицию партнёра —
/// слушаем live-подпиской PB.
class LiveLocationService with WidgetsBindingObserver {
  LiveLocationService._();
  static final LiveLocationService instance = LiveLocationService._();

  final PbDataService _data = PbDataService();
  final PbRealtimeService _rt = PbRealtimeService();

  /// Просьбы убрать точку, которые сервер ещё не выполнил.
  late final LiveClearQueue _clears = LiveClearQueue(_data.clearLivePoint);
  Timer? _clearTimer;

  /// Повтор, пока не уберём: сеть вернётся, а приложение может остаться открытым.
  void _retryClears() {
    _clearTimer?.cancel();
    _clearTimer = Timer(const Duration(seconds: 30), () async {
      if (!await _clears.flush(_uid) && _uid.isNotEmpty) _retryClears();
    });
  }

  Future<void> _flushClears() async {
    if (_uid.isNotEmpty && !await _clears.flush(_uid)) _retryClears();
  }

  String get _uid => PocketBaseService().userId ?? '';

  /// Общий для ОБОИХ партнёров узел live-локации: детерминированный ключ из
  /// пары uid, отсортированных лексикографически. В отличие от pairId он НЕ
  /// зависит от того, какой из (возможно дублирующихся) групповых документов
  /// сейчас активен на конкретном телефоне — оба партнёра всегда вычисляют
  /// один и тот же узел и потому видят друг друга. Фолбэк на pairId, если
  /// партнёр неизвестен (например, группа из 3+ участников).
  String _channel(String pairId, String partnerUid) {
    if (_uid.isEmpty || partnerUid.isEmpty) return pairId;
    final ids = [_uid, partnerUid]..sort();
    return 'pair_${ids[0]}_${ids[1]}';
  }

  StreamSubscription<Position>? _posSub;
  String? _activePairId;

  // ── Режим покоя (12.12.2026) ──────────────────────────────────────────────
  // Долго на месте и приложение не на экране — геопозиция спит: на Android
  // своя служба снимает спутник и замок процессора (будит датчик движения),
  // на iPhone поток снят, будит система по выходу из круга. Правила —
  // `models/stillness.dart`.
  final StillnessTracker _still = StillnessTracker();
  Timer? _stillTimer;
  bool _sleeping = false;

  /// Своя служба Android ведёт точку (вместо потока geolocator).
  bool _native = false;
  StreamSubscription<PairLocationEvent>? _nativeSub;
  StreamSubscription<String>? _wakeSub;

  /// Геопозиция спит: человек давно на месте.
  bool get sleeping => _sleeping;

  /// Радиус круга пробуждения iPhone, м.
  static const double _wakeRadius = 150;

  /// С каким профилем сейчас крутится поток. По нему видно, что пора
  /// перезапуститься: экономный профиль в фоне и точный на экране.
  bool? _streamForeground;
  bool _observing = false;

  /// Включён ли шеринг (персистентно, между запусками). UI слушает этот флаг.
  final ValueNotifier<bool> sharingEnabled = ValueNotifier<bool>(false);

  /// true, пока показ места работает (в том числе спит в покое).
  bool get isSharing => _posSub != null || _native || _sleeping;

  /// Последняя своя точка из потока показа. Её берёт экран большой карты:
  /// своя подписка на общий нативный поток держала бы его после «Выключить»
  /// (см. `MyPositionFeed`, обращение 383).
  final ValueNotifier<Position?> myFix = ValueNotifier<Position?>(null);

  /// «Делиться, где я» из чата на срок: выключает доступ, когда срок вышел,
  /// если сам его и включал (`live_share_timer.dart`).
  late final LiveShareTimer chatTimer = LiveShareTimer(
    isOn: () => sharingEnabled.value,
    turnOff: () async {
      await _persist(false);
      await stopSharing(removePoint: true);
    },
  );

  /// Загружает сохранённое состояние флага. Вызывать на старте приложения.
  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      sharingEnabled.value = prefs.getBool(_kSharingEnabledKey) ?? false;
      // Срок из чата мог выйти, пока приложение было закрыто.
      await chatTimer.load();
      await chatTimer.check();
    } catch (_) {}
  }

  // ── Разрешения ──────────────────────────────────────────────────────────

  /// Запрашивает разрешение на геолокацию. Возвращает true, если выдан хотя бы
  /// whileInUse. На Android при уже выданном whileInUse повторный запрос
  /// предлагает «разрешить всегда» (фон), что нужно для трекинга в фоне.
  Future<bool> ensurePermission() async {
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return false;
      }
      // Фон: на Android просим «Allow all the time» вторым запросом.
      if (Platform.isAndroid && perm == LocationPermission.whileInUse) {
        await Geolocator.requestPermission();
      }
      // На iPhone geolocator «Всегда» не спрашивает вовсе — только свой канал.
      if (Platform.isIOS && perm == LocationPermission.whileInUse) {
        await requestAlwaysIOS();
      }
      return true;
    } catch (e) {
      debugPrint('LiveLocationService.ensurePermission failed: $e');
      return false;
    }
  }

  /// Канал разрешения «Всегда» (`AppDelegate.setupLocationAlwaysChannel`).
  static const MethodChannel _alwaysChannel =
      MethodChannel('love_app/location_always');

  /// Просит на iPhone «Разрешить всегда».
  ///
  /// `Geolocator.requestPermission()` на iOS зовёт только
  /// `requestWhenInUseAuthorization`, поэтому фон жил ровно столько, сколько
  /// жил процесс: человек убил приложение — метка партнёра стоит до следующего
  /// открытия. Диалог показывается поверх уже выданного «При использовании» и
  /// ровно один раз: система на повторный запрос ничего не рисует, поэтому
  /// отказ здесь не ошибка — шеринг работает и без «Всегда», просто без
  /// пробуждения закрытого приложения.
  ///
  /// Возвращает состояние словом: `always`, `whenInUse`, `denied`,
  /// `notDetermined`, `unknown`.
  Future<String> requestAlwaysIOS() async {
    if (!Platform.isIOS) return 'unknown';
    try {
      return await _alwaysChannel.invokeMethod<String>('request') ?? 'unknown';
    } on MissingPluginException {
      // Нативной части нет — так бывает у сборок до 1.29.6.
      return 'unknown';
    } catch (e) {
      debugPrint('LiveLocationService: «Всегда» не запросилось: $e');
      return 'unknown';
    }
  }

  // ── Включение/выключение шеринга ──────────────────────────────────────────

  /// Переключает шеринг и сохраняет выбор. При включении запрашивает
  /// разрешение и стартует стрим; при выключении — гасит стрим и удаляет
  /// свою точку из RTDB. Возвращает фактическое состояние (false при отказе
  /// в разрешении).
  Future<bool> setSharingEnabled(
    bool enabled, {
    required String pairId,
    String partnerUid = '',
  }) async {
    if (enabled) {
      final granted = await ensurePermission();
      if (!granted) {
        await _persist(false);
        return false;
      }
      await _persist(true);
      await startSharing(pairId, partnerUid: partnerUid);
      return true;
    } else {
      await _persist(false);
      await stopSharing(removePoint: true);
      return false;
    }
  }

  Future<void> _persist(bool v) async {
    sharingEnabled.value = v;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kSharingEnabledKey, v);
    } catch (_) {}
  }

  /// Запускает стрим позиции и пишет её в RTDB. Идемпотентно для того же
  /// pairId. Не делает ничего, если шеринг выключен флагом.
  Future<void> startSharing(String pairId, {String partnerUid = ''}) async {
    if (pairId.isEmpty || _uid.isEmpty) return;
    if (!sharingEnabled.value) return;
    // Без партнёра геопозицию не берём вовсе. Читать её всё равно некому:
    // watchPartner на пустом partnerUid отдаёт пустой поток, — а вот писать
    // мы её продолжали, и приложение жгло батарею и держало синюю стрелку у
    // одиночек и у пар с пустым местом («ждём человека»). Ровно на этом стоит
    // претензия App Review 2.5.4: режим `location` объявлен, а функции, ради
    // которой он нужен, у такого человека на экране нет.
    if (partnerUid.isEmpty) {
      await stopSharing(removePoint: true);
      debugPrint('LiveLocationService: партнёра нет, шеринг не запускаем');
      return;
    }
    // Android 12+ запрещает старт foreground-сервиса из фона, а geolocator
    // поднимает location-FGS внутри getPositionStream → из фона это роняет
    // ForegroundServiceStartNotAllowedException (летит мимо try/catch и onError).
    // Поднимаем стрим только на переднем плане; из фона выходим — подхватит
    // resumeIfEnabled при следующем открытии приложения.
    if (!_canStartFgs()) {
      debugPrint('LiveLocationService: старт из фона пропущен (FGS запрещён)');
      return;
    }
    // Без разрешения на местоположение Android 14+ не даёт поднять службу
    // геопозиции: «Starting FGS with type location … requires permissions»
    // (Bugsink, 1.43, ~30 раз за трое суток). Так бывает, когда «Где мы»
    // включали раньше, а разрешение потом отозвали. Здесь только проверяем,
    // а не спрашиваем: автозапуск на старте не должен бросать диалог в лицо.
    if (!await _hasLocationPermission()) {
      debugPrint('LiveLocationService: разрешения на местоположение нет, поток не поднимаем');
      return;
    }
    final channel = _channel(pairId, partnerUid);
    if (_activePairId == channel && isSharing) return;

    // Сменился канал — гасим прежний стрим, точку прежнего канала оставляем.
    await _cancelStream();
    await _clears.forget(channel, _uid);
    await (await SharedPreferences.getInstance()).setString(_kLastChannelKey, channel);
    _activePairId = channel;
    _sleeping = false;
    _still.reset();

    // Немедленный первый фикс, чтобы партнёр сразу увидел точку.
    unawaited(_pushCurrent(channel));

    _watchLifecycle();
    _streamForeground = _appInForeground();
    if (Platform.isAndroid && await _startNative()) {
      _armStillTimer();
      return;
    }
    _listenGeolocator(channel);
    if (Platform.isIOS) {
      _wakeSub ??= LocationWakeIos.instance.events.listen((_) => unawaited(_wake()));
    }
    _armStillTimer();
  }

  /// Поток geolocator: iPhone и запасной путь Android, если своя служба не
  /// поднялась.
  void _listenGeolocator(String channel) {
    try {
      _posSub = Geolocator.getPositionStream(
        locationSettings: _locationSettings(),
      ).listen(
        (pos) => _onFix(channel, pos),
        onError: (e) => debugPrint('live location stream error: $e'),
      );
    } catch (e) {
      debugPrint('LiveLocationService: поток не поднялся: $e');
    }
  }

  /// Своя служба Android (`location/PairLocationService.kt`). false — не
  /// поднялась, берём поток geolocator, как раньше.
  Future<bool> _startNative() async {
    final android = PairLocationAndroid.instance;
    _nativeSub ??= android.events.listen(_onNative);
    final ok = await android.start(
      title: LocaleService.current.liveLocationServiceTitle,
      text: LocaleService.current.liveLocationServiceText,
      tune: _tuning(),
    );
    _native = ok;
    return ok;
  }

  void _onNative(PairLocationEvent e) {
    final channel = _activePairId;
    if (channel == null) return;
    switch (e) {
      case PairLocationMotion():
        unawaited(_wake());
      case PairLocationFix(:final position):
        unawaited(_onFix(channel, position));
    }
  }

  LiveLocationTuning _tuning() => liveLocationTuning(
        foreground: _appInForeground(),
        android: Platform.isAndroid,
      );

  // ── Режим покоя ───────────────────────────────────────────────────────────

  /// Точка из потока: во сне — только проверка «пошёл ли», наяву — партнёру.
  Future<void> _onFix(String channel, Position pos) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final moved = _still.onFix(pos.latitude, pos.longitude, pos.accuracy, now);
    if (_sleeping) {
      // Страховочный редкий запрос сна (Android) показал другое место:
      // датчик движения промолчал, будим сами.
      if (moved) {
        await _wake();
        await _push(channel, pos);
      }
      return;
    }
    await _push(channel, pos);
    _checkStill();
  }

  void _armStillTimer() {
    _stillTimer?.cancel();
    _stillTimer = Timer.periodic(const Duration(minutes: 1), (_) => _checkStill());
  }

  /// Пора ли спать: давно на месте, а приложение не на экране (на экране
  /// человек смотрит карту — там нужна живая точка).
  void _checkStill() {
    if (_sleeping || _activePairId == null || _appInForeground()) return;
    if (!_still.shouldSleep(DateTime.now().millisecondsSinceEpoch)) return;
    unawaited(_goSleep());
  }

  Future<void> _goSleep() async {
    final channel = _activePairId;
    final fix = myFix.value;
    final anchor = _still.anchor;
    final since = _still.sinceMs;
    if (_sleeping || channel == null || fix == null || anchor == null || since == null) return;
    if (Platform.isAndroid && _native) {
      if (!await PairLocationAndroid.instance.sleep()) return;
    } else if (Platform.isIOS) {
      // Будить поток будет система, а это только с «Всегда»: без него спать
      // нельзя — проснуться было бы нечем.
      if (!await LocationWakeIos.instance.canWake()) return;
      if (!await LocationWakeIos.instance.arm(anchor.latitude, anchor.longitude, radius: _wakeRadius)) return;
      await _cancelStream();
    } else {
      return;
    }
    _sleeping = true;
    _stillTimer?.cancel();
    debugPrint('LiveLocationService: на месте с $since — геопозиция спит');
    // Партнёру — «на месте с 18:40», сразу и на диск.
    await _push(channel, fix, stillSince: since, force: true);
  }

  /// Человек пошёл (датчик, круг, крупный сдвиг) или открыл приложение.
  Future<void> _wake() async {
    if (!_sleeping) return;
    final channel = _activePairId;
    _sleeping = false;
    _still.reset();
    if (channel == null) return;
    debugPrint('LiveLocationService: движение — геопозиция проснулась');
    if (Platform.isAndroid && _native) {
      await PairLocationAndroid.instance.track(_tuning());
    } else if (Platform.isIOS) {
      await LocationWakeIos.instance.disarm();
      _streamForeground = _appInForeground();
      _listenGeolocator(channel);
    }
    _armStillTimer();
    // Свежая точка сразу: партнёр видит, что человек пошёл, а не «на месте».
    unawaited(_pushCurrent(channel));
  }

  /// Подхватывает шеринг на старте приложения / при привязке к группе, если
  /// пользователь его раньше включал. Безопасно вызывать многократно.
  Future<void> resumeIfEnabled(String pairId, {String partnerUid = ''}) async {
    unawaited(_flushClears());
    if (!sharingEnabled.value) return;
    // Партнёр мог уйти, пока приложение было закрыто: пара распалась или
    // второе место ещё пустует. Тогда не просто не стартуем, а гасим то, что
    // осталось с прошлого запуска.
    if (partnerUid.isEmpty) {
      await stopSharing(removePoint: true);
      return;
    }
    await startSharing(pairId, partnerUid: partnerUid);
  }

  void _watchLifecycle() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// Ушли с экрана — экономный профиль, вернулись — точный. Вернулись, пока
  /// геопозиция спит, — будим: человек открыл приложение, нужна живая точка.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_flushClears());
    final channel = _activePairId;
    if (channel == null) return;
    final foreground = _appInForeground();
    if (_sleeping) {
      if (foreground) unawaited(_wake());
      return;
    }
    if (_streamForeground == foreground) return;
    _streamForeground = foreground;
    // Своя служба Android меняет запрос на лету, без перезапуска уведомления.
    if (Platform.isAndroid && _native) {
      unawaited(PairLocationAndroid.instance.track(_tuning()));
      return;
    }
    // Поток geolocator на Android — запасной путь: его перезапуск заново
    // показывает уведомление «Геопозиция включена», не трогаем.
    if (Platform.isAndroid || _posSub == null) return;
    unawaited(_restartStream(channel));
  }

  /// iPhone: настройки `getPositionStream` на лету не меняются — перезапуск.
  Future<void> _restartStream(String channel) async {
    await _cancelStream();
    _activePairId = channel;
    _listenGeolocator(channel);
  }

  /// Приложение на переднем плане? Нужен, чтобы не стартовать location-FGS из
  /// фона (Android 12+ это запрещает и роняет ForegroundServiceStartNotAllowed).
  bool _appInForeground() {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null ||
        s == AppLifecycleState.resumed ||
        s == AppLifecycleState.inactive;
  }

  /// Можно ли поднимать поток прямо сейчас.
  ///
  /// Отдельно от [_appInForeground]: там неизвестное состояние считается
  /// передним планом (профиль потока при старте выбирается точным), а для
  /// запуска сервиса это как раз опасный случай — холодный старт из фонового
  /// пробуждения выглядит именно так.
  bool _canStartFgs() => fgsLocationStartAllowed(
        WidgetsBinding.instance.lifecycleState,
        android: Platform.isAndroid,
      );

  /// Есть ли разрешение на местоположение сейчас. Не спрашивает.
  Future<bool> _hasLocationPermission() async {
    try {
      return locationPermissionGranted(await Geolocator.checkPermission());
    } catch (_) {
      return false;
    }
  }

  Future<void> _pushCurrent(String pairId) async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      await _push(pairId, pos);
    } catch (e) {
      debugPrint('LiveLocationService initial fix failed: $e');
    }
  }

  /// Как часто точка ложится на диск.
  ///
  /// Живая точка идёт в канал и хранения не требует. Запись нужна только тому,
  /// кто откроет карту позже, и виджету на рабочем столе — им хватает свежести
  /// в пару минут. Пока каждая точка писалась в базу, геопозиция стояла в общей
  /// очереди единственного писателя вместе с сообщениями и настроениями.
  static const Duration _storeEvery = Duration(minutes: 2);
  int? _storedAtMs;

  /// [stillSince] — точка покоя («на месте с …», мс); [force] — на диск сразу,
  /// не ждать двух минут: после неё точек долго не будет.
  Future<void> _push(String channel, Position pos, {int stillSince = 0, bool force = false}) async {
    // Срок «делиться из чата» вышел, а служба ещё шлёт (приложение было
    // закрыто, таймер не жил) — точку не отдаём и выключаемся.
    if (chatTimer.expired) {
      unawaited(chatTimer.check());
      return;
    }
    myFix.value = pos;
    if (_uid.isEmpty) return;
    // Пишем только конечные числа (heading/accuracy бывают NaN/Infinity, когда
    // значение недоступно).
    final acc = pos.accuracy.isFinite ? pos.accuracy : 0.0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final point = {
      'lat': pos.latitude,
      'lng': pos.longitude,
      'accuracy': acc,
      if (pos.heading.isFinite && pos.heading >= 0) 'heading': pos.heading,
      if (stillSince > 0) ...{'still': true, 'since': stillSince},
      'updatedAt': now,
    };

    // Партнёру — сразу через канал, минуя диск.
    await CentrifugoService()
        .publish('loc:$channel', {'t': 'point', 'uid': _uid, ...point});

    final stored = _storedAtMs;
    if (force || stored == null || now - stored >= _storeEvery.inMilliseconds) {
      _storedAtMs = now;
      await _data.setLivePoint(channel, _uid, point);
    }
  }

  Future<void> _cancelStream() async {
    try {
      await _posSub?.cancel();
    } catch (e) {
      // geolocator бросает «No active stream to cancel», если нативный стрим
      // уже снят системой — это не повод падать.
      debugPrint('LiveLocationService: отмена стрима: $e');
    }
    _posSub = null;
  }

  /// Останавливает стрим. [removePoint] — удалить ли свою последнюю точку из
  /// RTDB (true при явном выключении шеринга; false при простом анбинде, чтобы
  /// партнёр видел последнее местоположение).
  Future<void> stopSharing({bool removePoint = false}) async {
    await _cancelStream();
    _stillTimer?.cancel();
    _stillTimer = null;
    if (_native) {
      _native = false;
      await PairLocationAndroid.instance.stop();
    }
    if (_sleeping && Platform.isIOS) await LocationWakeIos.instance.disarm();
    _sleeping = false;
    _still.reset();
    myFix.value = null;
    final active = _activePairId;
    _activePairId = null;
    if (!removePoint || _uid.isEmpty) return;
    // Показ мог не подняться после запуска (срок из чата вышел при закрытом
    // приложении) — тогда убираем там, где делились в последний раз.
    final prefs = await SharedPreferences.getInstance();
    final channel = active ?? prefs.getString(_kLastChannelKey);
    if (channel == null) return;
    if (await _clears.add(channel, _uid)) {
      await prefs.remove(_kLastChannelKey);
    } else {
      _watchLifecycle();
      _retryClears();
    }
  }

  // ── Чтение позиции партнёра ───────────────────────────────────────────────

  /// Поток последней точки партнёра. null — точки ещё нет. Читает из ОБЩЕГО
  /// узла пары (канонический ключ), а не из pairId активной группы.
  Stream<LivePoint?> watchPartner(String pairId, String partnerUid) {
    if (pairId.isEmpty || partnerUid.isEmpty) {
      return Stream<LivePoint?>.value(null);
    }
    return _watchPoint(_channel(pairId, partnerUid), partnerUid);
  }

  /// Поток своей последней точки в том же общем узле пары (чтобы своя аватарка
  /// рисовалась из RTDB ровно из того узла, куда мы пишем). [partnerUid] нужен
  /// для вычисления канонического ключа канала.
  Stream<LivePoint?> watchSelf(String pairId, String partnerUid) {
    if (_uid.isEmpty) return Stream<LivePoint?>.value(null);
    return _watchPoint(_channel(pairId, partnerUid), _uid);
  }

  /// Точка участника: сначала канал, база — как опора и совместимость.
  ///
  /// Живые точки летят публикацией в `loc:<канал>` и на диск не попадают, но
  /// партнёр может сидеть на сборке постарше — она по-прежнему пишет их в
  /// коллекцию. Читаем оба источника и показываем тот, что свежее; заодно
  /// запись из базы отдаёт последнюю точку тому, кто открыл карту только что.
  Stream<LivePoint?> _watchPoint(String channel, String uid) {
    late StreamController<LivePoint?> ctrl;
    StreamSubscription? dbSub;
    RtUnsub? unsub;
    LivePoint? fromDb;
    LivePoint? fromChannel;

    void emit() {
      final a = fromChannel;
      final b = fromDb;
      LivePoint? best;
      if (a == null) {
        best = b;
      } else if (b == null) {
        best = a;
      } else {
        best = a.updatedAt >= b.updatedAt ? a : b;
      }
      if (!ctrl.isClosed) ctrl.add(best);
    }

    ctrl = StreamController<LivePoint?>(
      onListen: () async {
        dbSub = _rt
            .watchLivePoint(channel, uid)
            .handleError((e) => debugPrint('live location point error: $e'))
            .listen((rec) {
          // Точку убрали — прежняя из канала больше не показывается.
          if (rec == null && fromDb != null) fromChannel = null;
          final v = rec?.data['data'];
          fromDb = v is Map ? LivePoint.fromMap(v) : null;
          emit();
        });

        unsub = await CentrifugoService().subscribeRaw('loc:$channel', (data) {
          if (data['t'] != 'point') return;
          if ((data['uid'] ?? '').toString() != uid) return;
          fromChannel = LivePoint.fromMap(data);
          emit();
        });
      },
      onCancel: () async {
        await dbSub?.cancel();
        await unsub?.call();
      },
    );
    return ctrl.stream;
  }

  // ── Настройки геолокации (фон) ────────────────────────────────────────────

  LocationSettings _locationSettings() {
    // Профиль зависит от того, смотрит ли человек на экран: в фоне метку
    // видят изредка, а GPS будится постоянно — отсюда и стрелка на iPhone, и
    // уведомление на Android, и разряд батареи (три жалобы 21.08.2026).
    final tune = liveLocationTuning(
      foreground: _appInForeground(),
      android: Platform.isAndroid,
    );
    final accuracy =
        tune.highAccuracy ? LocationAccuracy.high : LocationAccuracy.medium;
    final distanceFilter = tune.distanceFilter;
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        // Как часто система вообще спрашивает координату. Редкий опрос — та
        // самая экономия, ради которой раньше снимали wake lock; со снятым
        // замком фон переставал работать вовсе.
        intervalDuration: tune.interval,
        // Foreground-service держит стрим живым в фоне. Геолокатор сам
        // объявляет сервис и его тип в своём манифесте.
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: LocaleService.current.liveLocationServiceTitle,
          notificationText: LocaleService.current.liveLocationServiceText,
          enableWakeLock: tune.wakeLock,
          setOngoing: false,
          // Та же монохромная иконка, что у всех уведомлений приложения
          // (FCM/локальные). Без неё geolocator ставит свой дефолт — отсюда
          // была «не та» иконка на уведомлении.
          notificationIcon: const AndroidResource(
            name: 'ic_notification',
            defType: 'drawable',
          ),
        ),
      );
    }
    if (Platform.isIOS) {
      return AppleSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        pauseLocationUpdatesAutomatically: tune.pauseAutomatically,
        // Индикатор система показывает сама, когда действительно берёт
        // координаты в фоне. Принудительный показ держал стрелку в чужих
        // приложениях круглые сутки.
        showBackgroundLocationIndicator: tune.forceIndicator,
        allowBackgroundLocationUpdates: true,
        activityType: ActivityType.other,
      );
    }
    return LocationSettings(
      accuracy: accuracy,
      distanceFilter: distanceFilter,
    );
  }

  // ── Утилиты ───────────────────────────────────────────────────────────────

  /// Расстояние между двумя точками в метрах.
  static double distanceMeters(LatLng a, LatLng b) =>
      const Distance().as(LengthUnit.Meter, a, b);

  /// Человекочитаемая дистанция: «рядом» ближе 50 м, метры десятками,
  /// километры по правилам языка («2,9 км», «1 609 км»). Правила —
  /// `formatMapDistance`.
  static String formatDistance(double meters) {
    final s = LocaleService.current;
    return formatMapDistance(
      meters,
      lang: LocaleService.instance.language.code,
      nearby: s.liveMapNearby,
      unitM: s.unitM,
      unitKm: s.unitKm,
    );
  }
}
