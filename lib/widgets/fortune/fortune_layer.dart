import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../debug/frame_log.dart';
import '../../debug/perf_ablate.dart';
import '../../dict_strings.dart' show trKey;
import '../../services/locale_service.dart';
import '../../services/centrifugo_service.dart';
import '../../services/day_card_widget_service.dart';
import '../../services/launch_calm.dart';
import '../../services/fortune_service.dart';
import '../../services/offline/media_view_cache.dart';
import '../../services/pb_media_service.dart';
import '../../services/pocketbase_service.dart';
import '../../utils/safe_pick.dart';

/// Итог просьбы страницы показать ролик.
class FortuneAd {
  const FortuneAd({this.ok = false, this.plus = false, this.text});
  final bool ok;
  final bool plus;

  /// Что сказать человеку, если ролика нет.
  final String? text;
}

/// Чего странице гадания нужно от приложения. Договор — версия 1, вторая его
/// сторона — `game/host.js` и `game/app.js` мастерской.
class FortuneHost {
  const FortuneHost({
    required this.groupId,
    required this.partnerName,
    required this.plus,
    required this.noAd,
    required this.showAd,
    required this.openPlus,
  });

  final String groupId;
  final String partnerName;
  final bool Function() plus;

  /// Страна без рекламы: ролик не просим.
  final bool Function() noAd;
  final Future<FortuneAd> Function() showAd;

  /// Экран Togetherly+. Вернёт, есть ли Плюс после него.
  final Future<bool> Function() openPlus;
}

/// Ход страницы: грузится под экраном сундука, показывается поверх него,
/// когда сама скажет, что готова.
class FortuneController extends ChangeNotifier {
  FortuneController({required this.host});

  /// Язык страницы: сменили в настройках — заводим новую.
  final String lang = LocaleService.instance.language.code;

  /// Экран, который сейчас открыт. У страницы наготове — главная.
  FortuneHost host;

  // ── Стол наготове ──────────────────────────────────────────────────────
  // Первая загрузка страницы занимает пару секунд, и ждать их каждый раз
  // незачем: ушли с экрана — страница остаётся под приложением и спит, вошли
  // снова — она уже на столе. Держится шесть минут или до нехватки памяти.
  static FortuneController? _parked;
  Timer? _parkTimer;

  /// Страница для экрана: та, что наготове, или новая.
  static FortuneController take(FortuneHost host) {
    final p = _parked;
    _parked = null;
    p?._parkTimer?.cancel();
    if (p != null && !p._disposed && p.host.groupId == host.groupId && p.lang == LocaleService.instance.language.code) return p..host = host;
    p?.dispose();
    return FortuneController(host: host);
  }

  /// Экран закрылся: страницу оставить наготове.
  void release() {
    onClose = onLeaving = null;
    _shownWait?.complete(false);
    _shownWait = null;
    if (!native || !_made || !_ready || _disposed) return dispose();
    _parked?.dispose();
    _parked = this;
    _shown = atTable = _entering = _waiting = false;
    unawaited(_eval('TG.home()'));
    _parkTimer = Timer(const Duration(minutes: 6), drop);
  }

  /// Памяти мало или блок гадания с главной ушёл.
  static void drop() {
    final p = _parked;
    _parked = null;
    p?._parkTimer?.cancel();
    p?.dispose();
  }

  /// Приготовить стол заранее: на главной стоит блок «Гадание». На Android он
  /// грузится в своём процессе (`fortune/FortuneDoor.kt`), поэтому сразу, без
  /// ожидания тихой минуты: главная его не замечает.
  static Future<void> warm(FortuneHost host) async {
    if (!native || _parked != null || _live > 0) return;
    if (PerfAblate.off('fortune')) return;
    FrameLog.mark('гадание: стол наготове');
    final c = FortuneController(host: host);
    _parked = c;
    c._parkTimer = Timer(const Duration(minutes: 6), drop);
    // Страница известна по прошлому ответу: сеть ей не нужна.
    unawaited(c.start().then((_) {
      if (identical(_parked, c) && !c._disposed) unawaited(c.prepare());
    }));
    final old = await FortuneService.instance.cached(host.groupId);
    if (!identical(_parked, c) || c._disposed || !FortuneService.isOpen(old)) return;
    c._open(old!);
    await c.prepare();
  }

  /// Сколько экранов сундука открыто: у них страница своя.
  static int _live = 0;
  static void screenOpened() => _live++;
  static void screenClosed() => _live--;

  /// Отдать родное окно истории пары (31.12.2026): оно одно на приложение.
  /// Стол после неё заведётся заново, когда понадобится.
  static void lend() {
    drop();
    _owner?._lost();
  }

  /// iPhone: окно страницы внутри Flutter ([FortuneLayer]). На Android его
  /// нет — страница живёт в родном окне поверх Flutter (`fortune/`):
  /// внутри Flutter она шла в 30 кадров и не получала движений пальца.
  InAppWebViewController? _web;
  static final bool native = defaultTargetPlatform == TargetPlatform.android;
  static const _channel = MethodChannel('love_app/fortune');
  bool _made = false;

  /// Родное окно на всё приложение одно, и хозяин у него один. Новый экран
  /// заводит своё окно, пока прежний ещё уезжает: прежний, закрываясь, не
  /// должен ни унести чужое окно, ни считать его своим.
  static FortuneController? _owner;

  void _own() {
    final o = _owner;
    if (o != null && !identical(o, this)) {
      final shown = o._shown;
      o._lost();
      if (shown) {
        o._shown = atTable = false;
        o.notifyListeners();
      }
    }
    _owner = this;
    _made = true;
  }

  /// Окна больше нет: занял другой экран или оно не ответило.
  void _lost() {
    if (identical(_owner, this)) _owner = null;
    _made = _ready = _entering = false;
  }

  EdgeInsets padding = EdgeInsets.zero;
  bool still = false;
  bool _disposed = false;

  String? page;
  Map<String, dynamic>? _state;

  /// Последний ответ сервера.
  Map<String, dynamic>? get state => _state;

  /// Страница загружена и ждёт показа.
  bool get ready => _ready;
  bool _ready = false;

  /// Страница на экране, сундук спрятан.
  bool get shown => _shown;
  bool _shown = false;

  /// Стол гадания сейчас на экране: звать к нему уведомлением незачем.
  static bool atTable = false;

  /// Партнёр ждёт мою карту.
  bool get dot => _dot;
  bool _dot = false;

  /// Гадание открыто этому человеку.
  bool get open => page != null;

  /// Человек нажал «Гадание», а страница ещё не готова.
  bool get waiting => _waiting;
  bool _waiting = false;
  bool _entering = false;

  /// Сломалась загрузка: пересоздать окно при следующем нажатии.
  bool _broken = false;
  int generation = 0;

  RtUnsub? _unsub;
  VoidCallback? onClose;
  VoidCallback? onLeaving;

  /// Узнать, открыто ли гадание, и подписаться на канал пары.
  Future<void> start() async {
    final id = host.groupId;
    final old = await FortuneService.instance.cached(id);
    if (_disposed) return;
    if (FortuneService.isOpen(old)) _open(old!);
    final fresh = await FortuneService.instance.api(id, const {'op': 'state'});
    if (_disposed) return;
    if (fresh['net'] == true) return;
    if (!FortuneService.isOpen(fresh)) {
      // Закрыли человеку — прячем, если он не за столом.
      if (!_shown && page != null) {
        page = null;
        _ready = false;
        notifyListeners();
      }
      return;
    }
    _open(fresh);
    if (_ready) _send({'t': 'state', 'state': fresh});
    _unsub ??= await CentrifugoService.instance.subscribeDelta('pair:$id', 'fortunes', (e) {
      final r = e.record;
      if (r != null) onRecord(r.toJson());
    });
    if (_disposed) unawaited(_unsub?.call());
  }

  void _open(Map<String, dynamic> state) {
    _state = state;
    final v = state['page'].toString();
    // Страницу на экране не меняем под рукой: новая версия — в следующий раз.
    if (page == null || (page != v && !_shown && !_ready && !_made)) page = v;
    // Страница наготове или ещё грузится, а на сервере новая — заводим новую.
    // Раньше та, что грузилась, так и открывалась прошлой (27.12.2026).
    if (native && page != v && !_shown && !_entering) {
      page = v;
      _ready = _made = false;
      unawaited(prepare());
    }
    // За столом не дёргаем, но следующий запуск готовит уже новую.
    if (native && page != v) unawaited(FortuneService.instance.warmNext(FortuneService.pageUrl(v, still: still, lang: lang)));
    _dot = dotOf(state, PocketBaseService().userId ?? '', DateTime.now());
    notifyListeners();
  }

  /// Точка: последнее гадание партнёра без моей карты, не старше трёх дней.
  static bool dotOf(Map<String, dynamic> state, String uid, DateTime now) {
    final items = state['items'];
    if (items is! List || uid.isEmpty) return false;
    for (final it in items.take(3)) {
      if (it is! Map || it['uid'] == uid) continue;
      final cards = it['c'];
      final mine = cards is List && cards.any((c) => c is Map && c['w'] == uid);
      final at = (it['at'] as num?)?.toInt() ?? 0;
      if (!mine && now.millisecondsSinceEpoch - at < const Duration(days: 3).inMilliseconds) return true;
    }
    return false;
  }

  /// Человек гадал на этой неделе: стол ему готовим ещё с главной, и вкладка
  /// «Гадание» в сундуке открывается сразу.
  static bool plays(Map<String, dynamic>? state, String uid, DateTime now) {
    final items = state?['items'];
    if (items is! List || uid.isEmpty) return false;
    final from = now.subtract(const Duration(days: 7)).millisecondsSinceEpoch;
    return items.any((it) =>
        it is Map &&
        ((it['at'] as num?)?.toInt() ?? 0) > from &&
        (it['uid'] == uid || (it['c'] is List && (it['c'] as List).any((c) => c is Map && c['w'] == uid))));
  }

  /// Событие канала пары: гадание, общий стол или зов.
  @visibleForTesting
  void onRecord(Map<String, dynamic> r) {
    switch (r['id']) {
      case 'pair':
        if (r['by'] != PocketBaseService().userId) _send({'t': 'pair', 'back': r['back'], 'table': r['table']});
        unawaited(DayCardWidgetService.instance.look(host.groupId, r).catchError((Object _) {}));
      case 'call':
        break;
      default:
        _send({'t': 'item', 'item': r});
        final uid = PocketBaseService().userId ?? '';
        final cards = r['c'];
        if (!_ready && r['uid'] != uid && cards is List && !cards.any((c) => c is Map && c['w'] == uid)) {
          _dot = true;
          notifyListeners();
        }
    }
  }

  void _send(Map<String, dynamic> e) {
    if (!_ready) return;
    unawaited(_eval('TG.on(${jsonEncode(e)})'));
  }

  Future<dynamic> _eval(String js) async {
    try {
      if (native) {
        if (!_made) return null;
        final r = await _channel.invokeMethod<String>('eval', js);
        return r == null ? null : jsonDecode(r);
      }
      return await _web?.evaluateJavascript(source: js);
    } catch (_) {
      return null;
    }
  }

  /// Спросить страницу со стенда (`tool/fortune_ios_stand`).
  @visibleForTesting
  Future<dynamic> debugEval(String js) => _eval(js);

  Completer<bool>? _readyWait;

  /// Сколько ждать страницу, если она замолчала. Пока она качается, срок
  /// начинается заново: стол весит 6 МБ, и на слабой сети это долго.
  static const _silence = Duration(seconds: 25);
  Timer? _silent;

  void _stillLoading() {
    _silent?.cancel();
    _silent = Timer(_silence, () => _readyIs(false));
  }

  void _readyIs(bool ok) {
    _silent?.cancel();
    final w = _readyWait;
    _readyWait = null;
    if (w != null && !w.isCompleted) w.complete(ok);
  }

  Completer<bool>? _shownWait;

  /// Завести страницу заранее, под экраном сундука. Зовётся, когда экран уже
  /// вырос: первое окно браузера стоит главному потоку до полусекунды.
  Future<void> prepare() async {
    if (!native || _made || _disposed || page == null) return;
    _own();
    _channel.setMethodCallHandler((c) async {
      if (c.method == 'crashed') {
        _crashed(c.arguments as String);
        return null;
      }
      if (_disposed) return null;
      if (c.method == 'failed') {
        _lost();
        _failed();
        return null;
      }
      final a = c.arguments as Map;
      final data = jsonDecode((a['data'] as String?) ?? 'null');
      return jsonEncode(await handle(a['name'] as String, data, padding));
    });
    try {
      final url = FortuneService.pageUrl(page!, still: still, lang: lang);
      unawaited(FortuneService.instance.warmNext(url));
      final ok = await _channel.invokeMethod<bool>('create', {
        'url': url,
        'debug': kProfileMode || kDebugMode,
      });
      if (ok != true && _made) {
        _lost();
        _failed();
      }
    } catch (_) {
      _lost();
      _failed();
    }
  }

  /// Стол живёт в своём процессе, и его падение трекер ошибок сам не видит.
  void _crashed(String stack) => unawaited(
        Sentry.captureMessage(
          'Стол гадания упал: ${stack.split('\n').first}',
          level: SentryLevel.fatal,
          withScope: (s) => s.setContexts('fortune', {'stack': stack}),
        ),
      );

  /// Экран Плюса и другие экраны приложения поверх стола: окно страницы
  /// уступает место и возвращается.
  Future<void> step({required bool aside}) async {
    if (!native || !_made) return;
    try {
      await _channel.invokeMethod<bool>(aside ? 'hide' : 'show', false);
    } catch (_) {}
  }

  /// Уход с экрана одним нажатием: стол тает, под ним уже едет главная.
  void leave() {
    _shown = atTable = false;
    if (native && _made) unawaited(_channel.invokeMethod<bool>('hide', true).then((_) {}, onError: (_) {}));
    notifyListeners();
  }

  /// Нажали «Гадание». [snapshot] — экран сундука картинкой: страница
  /// закручивает его в шар. true — страница на экране.
  /// [now] — прямо к столу, сундука на экране нет.
  Future<bool> enter(Future<Uint8List?> Function() snapshot, {bool now = false}) async {
    if (!open || _shown || _entering) return _shown;
    if (_broken) {
      _broken = false;
      generation++;
      if (native && _made) _lost(); // не загрузилась — окно с нуля
    }
    // Окно могло пропасть, пока страница ждала наготове: тогда заводим новое.
    for (var again = false;; again = true) {
      if (!await _whenReady()) return false;
      if (!native) break;
      _entering = true;
      final shown = _shownWait = Completer<bool>();
      bool? ok;
      try {
        ok = await _channel.invokeMethod<bool>(now ? 'now' : 'enter', 'globalThis.__hold=0;TG.on({t:"plus",plus:${host.plus()}})');
      } catch (_) {}
      // Страница отвечает «shown», когда сундук уже нарисован на ней.
      if (ok == true) return _whenShown(shown);
      if (identical(_shownWait, shown)) _shownWait = null;
      if (_disposed) return false;
      _lost();
      if (!again) continue;
      _waiting = false;
      _failed();
      return false;
    }
    _entering = true;
    if (now) {
      await _eval('TG.on({t:"plus",plus:${host.plus()}});TG.enter({now:1})');
      return true;
    }
    final png = await snapshot();
    if (_disposed) return false;
    final img = png == null ? '' : 'data:image/png;base64,${base64Encode(png)}';
    await _eval('TG.on({t:"plus",plus:${host.plus()}});TG.enter({img:${jsonEncode(img)}})');
    // Страница ответит «shown», когда сундук уже нарисован на ней.
    return true;
  }

  /// Нажали виджет «Карта дня»: стол открыт — сразу к карте.
  Future<void> openCard() => _eval('globalThis.TG&&TG.card&&TG.card()');

  /// Дождаться показа. Не показалась — окно бросаем, а не держим человека
  /// перед шаром; свёрнутому приложению кадров не дают, там ждём дальше.
  Future<bool> _whenShown(Completer<bool> shown) async {
    for (;;) {
      final ok = await shown.future.then<bool?>((v) => v).timeout(const Duration(seconds: 12), onTimeout: () => null);
      if (ok != null) return ok;
      final life = WidgetsBinding.instance.lifecycleState;
      if (life == null || life == AppLifecycleState.resumed) break;
    }
    if (identical(_shownWait, shown)) _shownWait = null;
    if (_disposed || !_entering) return false;
    if (_made) unawaited(_channel.invokeMethod<bool>('destroy', false).then((_) {}, onError: (_) {}));
    _lost();
    _waiting = false;
    _failed();
    return false;
  }

  /// Страница загружена: сейчас или когда докачается.
  Future<bool> _whenReady() async {
    unawaited(prepare());
    if (!_ready) {
      _waiting = true;
      notifyListeners();
      final wait = _readyWait ??= Completer<bool>();
      _stillLoading();
      final ok = await wait.future;
      if (_disposed) return false;
      if (!ok) {
        _waiting = false;
        _broken = !_ready;
        notifyListeners();
        return false;
      }
    }
    return true;
  }

  /// «Назад» телефона: закрыть то, что открыто поверх стола, а со стола —
  /// сразу уйти с экрана.
  Future<void> back() async {
    final r = await _eval('TG.back()');
    if (r != true) onClose?.call();
  }

  /// Спит страница сама (`TG.pause` останавливает все её циклы): окно не
  /// трогаем, иначе первый кадр после сна запаздывал.
  Future<void> _sleep() => _eval('TG.pause()');

  void insets(EdgeInsets p) {
    padding = p;
    if (_ready) unawaited(_eval('TG.insets({top:${p.top},bottom:${p.bottom}})'));
  }

  /// Приложение вернулось из фона: день мог смениться, партнёр — ответить.
  Future<void> refresh() async {
    if (!open || _disposed) return;
    final s = await FortuneService.instance.api(host.groupId, const {'op': 'state'});
    if (!_disposed && FortuneService.isOpen(s)) {
      _open(s);
      _send({'t': 'state', 'state': s});
    }
  }

  void _failed() {
    _ready = false;
    _broken = true;
    if (_shown) {
      atTable = _shown = false;
      onLeaving?.call();
    }
    _readyIs(false);
    _shownWait?.complete(false);
    _shownWait = null;
    if (!_disposed) notifyListeners();
  }

  /// Стол загрузился под главной: рисует себя впрок, когда палец не на экране,
  /// а картинки открытий готовит, когда главную оставили в покое.
  Future<void> _behindHome() async {
    if (!LaunchCalm.instance.waiting) {
      unawaited(_channel.invokeMethod<bool>('rehearse').then((_) {}, onError: (_) {}));
      return;
    }
    unawaited(_eval('globalThis.__hold=1'));
    await LaunchCalm.instance.pause();
    if (_disposed || !_made || _shown || _entering) return;
    unawaited(_channel.invokeMethod<bool>('rehearse').then((_) {}, onError: (_) {}));
    await LaunchCalm.instance.turn();
    if (!_disposed && _made) unawaited(_eval('globalThis.__hold=0'));
  }

  /// Просьбы страницы.
  Future<dynamic> handle(String name, dynamic d, EdgeInsets padding) async {
    switch (name) {
      case 'boot':
        return {
          'app': 2,
          'uid': PocketBaseService().userId ?? '',
          'pair': host.groupId,
          'partner': host.partnerName,
          'plus': host.plus(),
          'noAd': host.noAd(),
          'today': dayKey(DateTime.now()),
          'insets': {'top': padding.top, 'bottom': padding.bottom},
          'state': _state,
          'back': (_state?['pair'] as Map?)?['back'],
          'table': (_state?['pair'] as Map?)?['table'],
        };
      case 'ready':
        _ready = true;
        _broken = false;
        if (native && !_waiting && !_entering) unawaited(_behindHome());
        _readyIs(true);
        // Страница ещё готовит рисунки впрок — усыпляем, когда закончит.
        if (!_waiting) {
          Timer(const Duration(seconds: 8), () {
            if (!_disposed && _ready && !_shown && !_waiting && !_entering) unawaited(_sleep());
          });
        }
        notifyListeners();
      case 'load':
        if (_readyWait != null) _stillLoading();
      case 'shown':
        atTable = _shown = true;
        _entering = false;
        _waiting = false;
        _shownWait?.complete(true);
        _shownWait = null;
        notifyListeners();
      case 'leaving':
        onLeaving?.call();
      case 'chest':
        atTable = _shown = false;
        notifyListeners();
        unawaited(_sleep());
      case 'close':
        onClose?.call();
      case 'dot':
        _dot = d == true;
        notifyListeners();
      case 'api':
        if (d is Map) return FortuneService.instance.api(host.groupId, Map<String, dynamic>.from(d));
      case 'ad':
        final r = await host.showAd();
        return {'ok': r.ok, 'plus': r.plus, 'text': r.text};
      case 'plus':
        return {'plus': await host.openPlus()};
      case 'haptic':
        unawaited(FortuneHaptics.play(d));
      case 'photo':
        return _photo();
      case 'img':
        return _picture(d?.toString() ?? '');
    }
    return null;
  }

  static String dayKey(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  Future<Map<String, Object?>?> _photo() async {
    final f = await safePick(
        () => ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1400, maxHeight: 1400, imageQuality: 86));
    if (f == null) return null;
    final url = await PbMediaService.instance.uploadFile(f.path,
        uid: PocketBaseService().userId, groupId: host.groupId, kind: 'fortune');
    if (url == null) return {'text': trKey('ft.photoFailed')};
    return {'url': url, 'src': _dataUrl(await f.readAsBytes())};
  }

  Future<String?> _picture(String ref) async {
    if (!ref.startsWith('pb://')) return null;
    try {
      final url = await PbMediaService.instance.resolveUrlAuthed(ref);
      if (url == null) return null;
      final f = await OfflineImageCacheManager.instance.getSingleFile(url, key: ref);
      return _dataUrl(await f.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  static String _dataUrl(Uint8List b) {
    final mime = b.length > 3 && b[0] == 0x89 ? 'png' : (b.length > 3 && b[0] == 0x52 ? 'webp' : 'jpeg');
    return 'data:image/$mime;base64,${base64Encode(b)}';
  }

  @override
  void dispose() {
    _disposed = true;
    if (_shown) atTable = false;
    _readyIs(false);
    _shownWait?.complete(false);
    _shownWait = null;
    if (native && _made && identical(_owner, this)) {
      _owner = null;
      _channel.setMethodCallHandler(null);
      unawaited(_channel.invokeMethod<bool>('destroy', true).then((_) {}, onError: (_) {}));
    }
    unawaited(_unsub?.call());
    super.dispose();
  }
}

/// Вибрация страницы. В браузере силы нет, мягкость там — длина импульса, а
/// здесь у импульса своя сила: короткий «тик» тихий, долгий — в полную.
abstract final class FortuneHaptics {
  static const _channel = MethodChannel('love_app/fx_haptics');

  static ({List<int> timings, List<int> amps}) wave(dynamic v) {
    final raw = v is num ? [v] : (v is List ? v.whereType<num>().toList() : const <num>[]);
    final timings = <int>[];
    final amps = <int>[];
    for (var i = 0; i < raw.length && i < 24; i++) {
      final ms = raw[i].round().clamp(0, 400);
      if (ms == 0) continue;
      timings.add(ms < 6 && i.isEven ? 6 : ms);
      amps.add(i.isOdd ? 0 : (ms <= 8 ? 70 : ms <= 16 ? 110 : ms <= 30 ? 165 : ms <= 50 ? 210 : 255));
    }
    return (timings: timings, amps: amps);
  }

  static Future<void> play(dynamic v) async {
    final w = wave(v);
    if (w.timings.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('play', {'timings': w.timings, 'amps': w.amps});
    } catch (_) {
      // Нет канала (тест, старое устройство) — без вибрации.
    }
  }
}

/// Окно страницы на iPhone. Стоит под экраном сундука и грузится там: невидимому окну
/// браузер не даёт кадров.
class FortuneLayer extends StatefulWidget {
  const FortuneLayer({super.key, required this.controller});

  final FortuneController controller;

  @override
  State<FortuneLayer> createState() => _FortuneLayerState();
}

class _FortuneLayerState extends State<FortuneLayer> {
  EdgeInsets _pad = EdgeInsets.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = MediaQuery.viewPaddingOf(context);
    if (p != _pad) {
      _pad = p;
      widget.controller.insets(p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final still = MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: const Color(0xFF1B0712),
      child: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final page = c.page;
          if (page == null) return const SizedBox.expand();
          return InAppWebView(
            // Палец сразу страницы: разбор жестов Flutter его не задерживает.
            gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
            key: ValueKey('fortune-$page-${c.generation}'),
            initialUrlRequest: URLRequest(url: WebUri(FortuneService.pageUrl(page, still: still, lang: c.lang))),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              domStorageEnabled: true,
              supportZoom: false,
              // Страница сама знает размер экрана: ни обзорного вида, ни подгонки.
              useWideViewPort: true,
              loadWithOverviewMode: false,
              textZoom: 100,
              disableContextMenu: true,
              disallowOverScroll: true,
              verticalScrollBarEnabled: false,
              horizontalScrollBarEnabled: false,
              overScrollMode: OverScrollMode.NEVER,
              // Папка версии неизменна: всё, что скачано, берётся с телефона,
              // и стол открывается без сети.
              cacheMode: CacheMode.LOAD_CACHE_ELSE_NETWORK,
              useShouldOverrideUrlLoading: true,
              useOnRenderProcessGone: true,
              useOnLoadResource: true,
              isInspectable: kProfileMode || kDebugMode,
            ),
            onWebViewCreated: (w) {
              c._web = w;
              w.addJavaScriptHandler(
                handlerName: 'tg',
                callback: (args) =>
                    c.handle(args.isEmpty ? '' : args.first.toString(), args.length > 1 ? args[1] : null, _pad),
              );
            },
            // Со страницы гадания уходить некуда.
            shouldOverrideUrlLoading: (_, a) async =>
                (a.request.url?.host ?? '').endsWith('togetherly.day') && (a.request.url?.path ?? '').startsWith('/fortune/')
                ? NavigationActionPolicy.ALLOW
                : NavigationActionPolicy.CANCEL,
            onProgressChanged: (_, _) => unawaited(c.handle('load', null, _pad)),
            onLoadResource: (_, _) => unawaited(c.handle('load', null, _pad)),
            onReceivedError: (_, req, _) {
              if (req.isForMainFrame != false) c._failed();
            },
            onReceivedHttpError: (_, req, _) {
              if (req.isForMainFrame != false) c._failed();
            },
            onRenderProcessGone: (_, _) {
              if (!mounted) return;
              c.generation++;
              c._failed();
              c._broken = false;
            },
          );
        },
      ),
    );
  }
}
