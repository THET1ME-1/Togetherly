import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../models/chat_sticker.dart';
import '../../../services/chat/sticker_haptics.dart';
import '../../../debug/perf_ablate.dart';
import '../../../services/network/server_route.dart';
import 'sticker_anchor.dart';

/// Эффект стикера Ту на весь экран чата (16.12.2026).
///
/// Рисует его та же страница, что и макет (`player/player.html` набора на
/// сервере, `sticker_fx.js` + `tu_*.js`), в двух прозрачных WebView:
///   • нижний слой — между фоном чата и лентой (вода «Скучаю», сцена
///     «Привет!», сердце «Люблю тебя» — под пузырями);
///   • верхний — поверх всего экрана (Ту, сердечки, туман).
/// Пузыри рисует приложение: страница один раз считает дорожку их качания
/// (кадр → пузырь → [dx, dy, градусы, масштаб]), а играют её [StickerFxSway]
/// от тех же часов — момент начала `startAt` (мс эпохи) общий у обеих
/// страниц, качания, дрожи экрана и вибрации.
///
/// Страницы заводятся при первой надобности (первое касание, автопоказ) и
/// живут, пока открыт чат: второе касание играет сразу.
class StickerFxMeta {
  const StickerFxMeta({
    required this.len,
    required this.fps,
    required this.sticker,
    required this.screen,
    required this.haptics,
  });

  final double len;
  final double fps;

  /// Вырез стикера [x, y, сторона] в единицах Ту.
  final List<double> sticker;

  /// Дрожь экрана: на кадр [dx, dy] в единицах Ту.
  final List<Offset> screen;
  final List<dynamic> haptics;

  static StickerFxMeta? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final st = raw['sticker'];
    if (st is! List || st.length != 3) return null;
    final scr = raw['screen'];
    return StickerFxMeta(
      len: (raw['len'] as num?)?.toDouble() ?? 3,
      fps: (raw['fps'] as num?)?.toDouble() ?? 60,
      sticker: [for (final v in st) (v as num).toDouble()],
      screen: [
        if (scr is List)
          for (final p in scr)
            if (p is List && p.length >= 2) Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ],
      haptics: raw['haptics'] is List ? raw['haptics'] as List : const [],
    );
  }
}

/// Эффекты, которым нужен снимок фона чата: «Привет!» рвёт сам чат вместе
/// с фоном, «Еду!» гонит фон вбок.
const Set<String> kFxUsesWall = {'hello', 'omw'};

enum StickerFxRole { under, over }

class StickerFxController extends ChangeNotifier {
  StickerFxController({required this.lang, http.Client? client}) : _client = client;

  final String lang;
  final http.Client? _client;

  /// Страницы заведены (виджеты [StickerFxLayer] их строят).
  bool get wanted => _wanted;
  bool _wanted = false;

  /// Какое сообщение сейчас играет: его стикер в ленте прячется, на его
  /// месте рисует Ту страница.
  final ValueNotifier<String?> playing = ValueNotifier(null);

  /// Слои на экране. В покое прячутся (Offstage): прозрачный WebView во весь
  /// экран на Android стоит кадров, даже пустой. Пока страница грузится —
  /// на экране: невидимой странице браузер не даёт кадров.
  final ValueNotifier<bool> showing = ValueNotifier(true);

  /// Нижний слой — отдельно: он есть только у части эффектов («Люблю тебя»,
  /// «Привет!», «Еду!», «Скучаю»), а пустая страница поверх фона чата всё
  /// равно стоит видеокарте наложения во весь экран на каждом кадре.
  final ValueNotifier<bool> showingUnder = ValueNotifier(true);

  void _pageReady() {
    if (playing.value == null && _pages.values.every((p) => p.ready.isCompleted)) {
      showing.value = false;
      showingUnder.value = false;
    }
  }

  /// Кадр эффекта (60 в секунду), −1 — тишина. По нему качаются пузыри.
  final ValueNotifier<int> frame = ValueNotifier(-1);

  /// Сдвиг экрана от дрожи стикера, в точках.
  final ValueNotifier<Offset> shake = ValueNotifier(Offset.zero);

  /// Пузыри ленты: номер сообщения → ключ обёртки [StickerFxSway].
  final Map<String, GlobalKey> _bubbles = {};
  List<String> _swayIds = const [];
  List<dynamic>? _sway;

  final Map<StickerFxRole, _FxPage> _pages = {StickerFxRole.under: _FxPage(), StickerFxRole.over: _FxPage()};
  final Map<String, Future<StickerFxMeta?>> _metas = {};

  Ticker? _ticker;
  int _startAt = 0;
  StickerFxMeta? _meta;
  double _u = 1;
  final List<Timer> _timers = [];
  int _seq = 0;
  bool _disposed = false;

  // ── Заведение страниц ─────────────────────────────────────────────────
  bool _waitingIndex = false;
  void ensurePages() {
    if (_wanted || _disposed) return;
    if (StickerCatalog.instance.playerVersion.isEmpty) {
      // Список стикеров ещё не пришёл: версия страницы — в нём.
      if (_waitingIndex) return;
      _waitingIndex = true;
      unawaited(StickerCatalog.instance.refresh(force: true).then((_) {
        _waitingIndex = false;
        if (StickerCatalog.instance.playerVersion.isNotEmpty) ensurePages();
      }));
      return;
    }
    _wanted = true;
    notifyListeners();
  }

  /// Скачать заранее видео Ту и описание эффекта [fx] — когда стикер с
  /// эффектом появился в ленте. Страница ещё грузится — просьба ждёт её.
  ///
  /// Заодно страница готовит картинки эффекта под размер этого стикера на
  /// этом экране (`TG.warm`): туману «Злюсь» это стоит до двух секунд на
  /// медленном телефоне, и платить их на касании нельзя.
  final Set<String> _prefetched = {};
  void prefetch(String fx, {GlobalKey? sticker}) {
    if (fx.isEmpty || !_prefetched.add(fx)) return;
    ensurePages();
    unawaited(meta(fx));
    final over = _page(StickerFxRole.over);
    unawaited(over.ready.future.then((ok) async {
      if (!ok || _disposed) return;
      await over.eval('TG.prefetch(${jsonEncode(fx)})');
      final sr = sticker == null ? null : _rectOf(sticker);
      final origin = over.origin();
      if (sr == null || origin == null || playing.value != null) return;
      await over.call('return await TG.warm(id, o);', {
        'id': fx,
        'o': {
          'lang': lang,
          'rect': {'x': sr.left - origin.dx, 'y': sr.top - origin.dy, 'w': sr.width},
        },
      });
    }));
  }

  String get pageUrl =>
      ServerRoute.instance.forNative('${kStickerBase}player/player.html?v=${StickerCatalog.instance.playerVersion}');

  _FxPage _page(StickerFxRole r) => _pages[r]!;

  GlobalKey keyFor(String msgId) => _bubbles.putIfAbsent(msgId, () => GlobalKey(debugLabel: 'fx-$msgId'));

  void forget(String msgId) {
    if (!_swayIds.contains(msgId)) _bubbles.remove(msgId);
  }

  /// Сдвиг пузыря [msgId] в этом кадре: (сдвиг, градусы, масштаб).
  /// Дорожка идёт отметками [_swayFps] раз в секунду, экран — 60–120 кадров:
  /// между соседними отметками — по прямой.
  (Offset, double, double)? swayOf(String msgId) {
    final s = _sway;
    if (frame.value < 0 || s == null || s.isEmpty) return null;
    final i = _swayIds.indexOf(msgId);
    if (i < 0) return null;
    final pos = (_t * _swayFps).clamp(0.0, (s.length - 1).toDouble());
    final a = _swayAt(s[pos.floor()], i) ?? _swayAt(s[pos.ceil()], i);
    final b = _swayAt(s[pos.ceil()], i) ?? a;
    if (a == null || b == null) return null;
    final k = pos - pos.floor();
    double mix(int j) => a[j] + (b[j] - a[j]) * k;
    return (Offset(mix(0), mix(1)), mix(2), mix(3));
  }

  static List<double>? _swayAt(Object? row, int i) {
    if (row is! List || i >= row.length) return null;
    final v = row[i];
    if (v is! List || v.length < 4) return null;
    return [for (var j = 0; j < 4; j++) (v[j] as num).toDouble()];
  }

  double _t = 0;
  double _swayFps = 60;
  final Map<String, bool> _needsUnder = {};

  Future<StickerFxMeta?> meta(String id) => _metas
      .putIfAbsent(id, () async {
        try {
          final c = _client ?? http.Client();
          final info = StickerCatalog.instance.byId(id);
          final r = await c
              .get(Uri.parse(info?.metaUrl ?? '$kStickerBase$id/sticker.json'))
              .timeout(const Duration(seconds: 12));
          if (r.statusCode != 200) return null;
          return StickerFxMeta.fromJson(jsonDecode(utf8.decode(r.bodyBytes)));
        } catch (_) {
          return null;
        }
      })
      .then((m) {
        if (m == null) _metas.remove(id);
        return m;
      });

  // ── Игра ──────────────────────────────────────────────────────────────

  /// Сыграть эффект [fx] стикера сообщения [msgId]. [sticker] — ключ
  /// картинки стикера в ленте, [feed] — лента (низ ленты — «пол» чата),
  /// [wall] — фон чата (снимок для «Привет!» и «Еду!»), [pixels] — прокрутка
  /// ленты сейчас. [waitStill] — эффект играет сам: сперва дождаться, пока
  /// лента встанет, а стикер окажется в ней целиком.
  Future<bool> play({
    required String msgId,
    required String fx,
    required GlobalKey sticker,
    required GlobalKey feed,
    GlobalKey? wall,
    double Function()? pixels,
    bool waitStill = false,
  }) async {
    if (_disposed || fx.isEmpty) return false;
    ensurePages();
    // Первое касание до прихода списка стикеров: ждём его (не дольше 8 с).
    for (var i = 0; i < 40 && !_wanted && !_disposed; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!_wanted) return false;
    stop();
    final seq = ++_seq;
    final m = await meta(fx);
    if (m == null || _disposed || seq != _seq) return false;
    final over = _page(StickerFxRole.over);
    final under = _page(StickerFxRole.under);
    if (!await over.ready.future.timeout(const Duration(seconds: 15), onTimeout: () => false)) return false;
    if (_disposed || seq != _seq) return false;
    if (waitStill) {
      final ok = await stickerSettled(sticker: () => _rectOf(sticker), feed: () => _rectOf(feed));
      if (!ok || _disposed || seq != _seq) return false;
    }

    final sr = _rectOf(sticker);
    if (sr == null) return false;
    final anchor = StickerAnchor(sr, pixels?.call() ?? 0);
    final feedRect = _rectOf(feed);
    final ids = <String>[];
    final boats = <Rect>[];
    // Качаются только пузыри на экране: верхний слой и есть экран.
    final overBox = over.key.currentContext?.findRenderObject();
    final screen = overBox is RenderBox && overBox.hasSize
        ? overBox.localToGlobal(Offset.zero) & overBox.size
        : sr.inflate(2000);
    _bubbles.forEach((id, k) {
      if (id == msgId) return;
      final r = _rectOf(k);
      if (r == null || !r.overlaps(screen)) return;
      ids.add(id);
      boats.add(r);
    });

    Map<String, Object?> opts(StickerFxRole role, Offset origin, int startAt, {Map<String, Object?>? wallData}) => {
      'id': fx,
      'role': role.name,
      'startAt': startAt,
      'lang': lang,
      'rect': {'x': sr.left - origin.dx, 'y': sr.top - origin.dy, 'w': sr.width},
      'floor': (feedRect?.bottom ?? sr.bottom) - origin.dy,
      'bubbles': [
        for (final b in boats)
          {'x': b.center.dx - origin.dx, 'y': b.center.dy - origin.dy, 'w': b.width, 'h': b.height},
      ],
      if (wallData != null) 'wall': wallData,
    };

    // Снимок фона — только тем, кому он нужен, и до начала: у снимка своя
    // цена (кодирование PNG).
    Map<String, Object?>? wallData;
    final underOrigin = under.origin();
    if (kFxUsesWall.contains(fx) && wall != null && underOrigin != null) {
      wallData = await _snapshot(wall, underOrigin);
    }
    if (_disposed || seq != _seq) return false;

    // Слои — на экран, и кадр, чтобы браузер их увидел.
    showing.value = true;
    await WidgetsBinding.instance.endOfFrame;
    if (_disposed || seq != _seq) return false;
    // Два шага. Сначала обе страницы параллельно готовятся (качание пузырей,
    // прогрев холстов) — на медленном телефоне это сотни миллисекунд. Потом
    // общий миг начала обеим сразу: эффект идёт с первого кадра, и нижний
    // слой не отстаёт от верхнего (на эмуляторе 17.12.2026 он опаздывал на
    // секунду, пока верхняя страница считала).
    final overOrigin = over.origin() ?? Offset.zero;
    // Нижняя страница — только эффектам с нижним слоем. Пока не знаем
    // (первый показ этого эффекта), готовим и её, а покажем по ответу.
    final underOk = underOrigin != null && under.ready.isCompleted && _needsUnder[fx] != false;
    final results = await Future.wait([
      over.call('return await TG.play(o);', {'o': opts(StickerFxRole.over, overOrigin, 0)}),
      if (underOk)
        under.call('return await TG.play(o);', {
          'o': opts(StickerFxRole.under, underOrigin, 0, wallData: wallData),
        }),
    ]);
    if (_disposed || seq != _seq) return false;
    final res = results.first;
    if (res is! Map) {
      _pageReady();
      return false;
    }
    // Старая страница поля `under` не знает — тогда нижний слой показываем.
    final needsUnder = res['under'] != false;
    _needsUnder[fx] = needsUnder;
    final withUnder = underOk && needsUnder;
    if (withUnder) {
      showingUnder.value = true;
      await WidgetsBinding.instance.endOfFrame;
      if (_disposed || seq != _seq) return false;
    } else if (underOk) {
      unawaited(under.eval('TG.stop()'));
    }
    // Пока страницы готовились, лента могла доехать до нового сообщения.
    final moved = anchor.settle(_rectOf(sticker), pixels?.call() ?? 0);
    _anchor = anchor;
    if (moved.abs() > 0.5) {
      unawaited(over.eval('TG.shift(0, ${moved.toStringAsFixed(1)})'));
      if (withUnder) unawaited(under.eval('TG.shift(0, ${moved.toStringAsFixed(1)})'));
    }
    final startAt = DateTime.now().millisecondsSinceEpoch + 40;
    unawaited(over.eval('TG.start($startAt)'));
    if (withUnder) unawaited(under.eval('TG.start($startAt)'));

    _swayIds = ids;
    _sway = res['sway'] is List ? res['sway'] as List : null;
    _swayFps = (res['swayFps'] as num?)?.toDouble() ?? 60;
    _meta = m;
    _u = sr.width / m.sticker[2];
    _startAt = startAt;
    playing.value = msgId;
    // Вибрация — от тех же часов.
    final wait = startAt - DateTime.now().millisecondsSinceEpoch;
    _timers.add(Timer(Duration(milliseconds: wait.clamp(0, 1000)), () => StickerHaptics.play(m.haptics, m.len)));
    _ticker ??= Ticker(_onTick, debugLabel: 'sticker-fx');
    if (!_ticker!.isActive) _ticker!.start();
    return true;
  }

  void _onTick(Duration _) {
    final m = _meta;
    if (m == null) return;
    final t = (DateTime.now().millisecondsSinceEpoch - _startAt) / 1000;
    if (t >= m.len) {
      stop();
      return;
    }
    // Кадр — по обновлению экрана (до 120 в секунду), качание досчитывается
    // между отметками дорожки.
    _t = t < 0 ? 0 : t;
    final f = (_t * 240).floor();
    if (frame.value != f) frame.value = f;
    if (m.screen.isNotEmpty) {
      final i = (t.clamp(0, m.len) * m.fps).round().clamp(0, m.screen.length - 1);
      shake.value = m.screen[i] * _u;
    }
  }

  /// Место стикера играющего эффекта.
  StickerAnchor? _anchor;

  /// Ленту листают ([pixels] — её прокрутка): эффект едет следом за стикером.
  void scrolled(double pixels) {
    final anchor = _anchor;
    if (playing.value == null || anchor == null) return;
    final dy = anchor.shift(pixels);
    for (final p in _pages.values) {
      unawaited(p.eval('TG.shift(0, ${dy.toStringAsFixed(1)})'));
    }
  }

  /// Оборвать и то, что ещё готовится: [stop] гасит только играющее.
  void cancel() {
    _seq++;
    stop();
  }

  void stop() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _ticker?.stop();
    if (playing.value != null) {
      for (final p in _pages.values) {
        unawaited(p.eval('TG.stop()'));
      }
      unawaited(StickerHaptics.stop());
    }
    _meta = null;
    _anchor = null;
    _sway = null;
    _swayIds = const [];
    frame.value = -1;
    shake.value = Offset.zero;
    playing.value = null;
    if (!_disposed) _pageReady();
  }

  Rect? _rectOf(GlobalKey k) {
    final ro = k.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    return ro.localToGlobal(Offset.zero) & ro.size;
  }

  Future<Map<String, Object?>?> _snapshot(GlobalKey wall, Offset origin) async {
    final ro = wall.currentContext?.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.attached) return null;
    try {
      final img = await ro.toImage(pixelRatio: 1.5);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (data == null) return null;
      final r = ro.localToGlobal(Offset.zero) & ro.size;
      return {
        'src': 'data:image/png;base64,${base64Encode(data.buffer.asUint8List())}',
        'x': r.left - origin.dx,
        'y': r.top - origin.dy,
        'w': r.width,
        'h': r.height,
      };
    } catch (_) {
      return null;
    }
  }

  // ── Автопоказ ─────────────────────────────────────────────────────────
  static const _playedKey = 'sticker_fx_played_v1';
  Set<String>? _played;

  /// То же множество для ленты: разовый эффект после показа — живой Ту.
  final ValueNotifier<Set<String>> seen = ValueNotifier(const {});

  /// Сыгран ли уже эффект этого сообщения на этом телефоне (сам при первом
  /// показе играет один раз, дальше — только касанием).
  Future<bool> wasPlayed(String msgId) async {
    await loadPlayed();
    return _played!.contains(msgId);
  }

  Future<void> loadPlayed() async {
    if (_played != null) return;
    final saved = (await SharedPreferences.getInstance()).getStringList(_playedKey) ?? const <String>[];
    _played ??= saved.toSet();
    if (!_disposed) seen.value = {..._played!};
  }

  Future<void> markPlayed(Iterable<String> ids) async {
    await loadPlayed();
    _played!.addAll(ids);
    if (!_disposed) seen.value = {..._played!};
    // Хранится последние 400: старее автопоказ и так не трогает.
    final list = _played!.toList();
    final keep = list.length > 400 ? list.sublist(list.length - 400) : list;
    _played = keep.toSet();
    await (await SharedPreferences.getInstance()).setStringList(_playedKey, keep);
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    _ticker?.dispose();
    playing.dispose();
    seen.dispose();
    showing.dispose();
    showingUnder.dispose();
    frame.dispose();
    shake.dispose();
    super.dispose();
  }
}

/// Одна страница проигрывателя.
class _FxPage {
  InAppWebViewController? web;
  Completer<bool> ready = Completer<bool>();
  final GlobalKey key = GlobalKey();
  int generation = 0;

  Offset? origin() {
    final ro = key.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    return ro.localToGlobal(Offset.zero);
  }

  Future<Object?> call(String body, Map<String, Object?> args) async {
    final w = web;
    if (w == null) return null;
    try {
      final r = await w.callAsyncJavaScript(functionBody: body, arguments: args);
      return r?.error == null ? r?.value : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> eval(String js) async {
    try {
      await web?.evaluateJavascript(source: js);
    } catch (_) {}
  }

  void reset() {
    web = null;
    if (!ready.isCompleted) ready.complete(false);
    ready = Completer<bool>();
    generation++;
  }
}

/// Слой проигрывателя: прозрачный WebView во весь свой прямоугольник, без
/// касаний. Нижний ставится между фоном чата и лентой, верхний — поверх
/// экрана.
class StickerFxLayer extends StatefulWidget {
  const StickerFxLayer({super.key, required this.controller, required this.role});

  final StickerFxController controller;
  final StickerFxRole role;

  @override
  State<StickerFxLayer> createState() => _StickerFxLayerState();
}

class _StickerFxLayerState extends State<StickerFxLayer> {
  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (!c.wanted) return const SizedBox.shrink();
        final page = c._page(widget.role);
        final web = InAppWebView(
          key: ValueKey('fx-${widget.role.name}-${page.generation}'),
          initialUrlRequest: URLRequest(url: WebUri(c.pageUrl)),
          initialSettings: InAppWebViewSettings(
            transparentBackground: true,
            javaScriptEnabled: true,
            supportZoom: false,
            disableContextMenu: true,
            disableVerticalScroll: true,
            disableHorizontalScroll: true,
            verticalScrollBarEnabled: false,
            horizontalScrollBarEnabled: false,
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            // Движок браузеров на Android один на все окна: его гибель
            // не должна уносить приложение (как у ленты роликов).
            useOnRenderProcessGone: true,
            // Android: окно рисуется в текстуру, а не гибридной композицией.
            // Замер 17.12.2026 (эмулятор на видеокарте, «Привет!»): текстура —
            // 47 кадров в секунду и 14 пауз длиннее 34 мс, гибридная — 37 и
            // 27; прозрачность у текстуры сохраняется. `fxhc` в perf_ablate
            // возвращает гибридную для сравнения.
            useHybridComposition: PerfAblate.off('fxhc'),
            // Отладка страницы через DevTools — только в сборке для замеров.
            isInspectable: kProfileMode || kDebugMode,
          ),
          onWebViewCreated: (w) {
            page.web = w;
            w.addJavaScriptHandler(
              handlerName: 'fxReady',
              callback: (_) {
                if (!page.ready.isCompleted) page.ready.complete(true);
                c._pageReady();
                return null;
              },
            );
            w.addJavaScriptHandler(handlerName: 'fxDone', callback: (_) => null);
          },
          onReceivedError: (_, req, _) {
            if (req.isForMainFrame != false && !page.ready.isCompleted) {
              page.ready.complete(false);
              c._pageReady();
            }
          },
          onRenderProcessGone: (_, _) {
            if (!mounted) return;
            c.stop();
            c.showing.value = true;
            c.showingUnder.value = true;
            setState(page.reset);
          },
        );
        return IgnorePointer(
          child: ValueListenableBuilder<bool>(
            valueListenable: widget.role == StickerFxRole.under ? c.showingUnder : c.showing,
            child: KeyedSubtree(key: page.key, child: web),
            builder: (context, show, child) => Offstage(offstage: !show, child: child),
          ),
        );
      },
    );
  }
}

/// Обёртка пузыря в ленте: качается по дорожке эффекта и даёт эффекту свой
/// прямоугольник.
class StickerFxSway extends StatefulWidget {
  const StickerFxSway({super.key, required this.controller, required this.messageId, required this.child});

  final StickerFxController? controller;
  final String messageId;
  final Widget child;

  @override
  State<StickerFxSway> createState() => _StickerFxSwayState();
}

class _StickerFxSwayState extends State<StickerFxSway> {
  @override
  void dispose() {
    widget.controller?.forget(widget.messageId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c == null) return widget.child;
    // Пузырь — своим слоем: при качании сдвигается готовая картинка, а не
    // рисуется заново на каждом кадре (замер 17.12.2026 на эмуляторе: с
    // эффектом лента теряла до трети кадров).
    final inner = KeyedSubtree(key: c.keyFor(widget.messageId), child: RepaintBoundary(child: widget.child));
    return ValueListenableBuilder<int>(
      valueListenable: c.frame,
      child: inner,
      builder: (context, _, child) {
        final s = c.swayOf(widget.messageId);
        if (s == null) return child!;
        final (off, deg, sc) = s;
        final m = Matrix4.identity()
          ..translateByDouble(off.dx, off.dy, 0, 1)
          ..rotateZ(deg * 3.141592653589793 / 180)
          ..scaleByDouble(sc, sc, 1, 1);
        return Transform(alignment: Alignment.center, transform: m, child: child);
      },
    );
  }
}
