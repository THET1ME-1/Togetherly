import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import '../../debug/perf_ablate.dart';
import '../../models/xmas_tree_geometry.dart';
import '../../services/launch_calm.dart';
import 'tree_art_disk.dart';
import 'tree_bounds.dart';
import 'tree_draw.dart';
import 'tree_stage.dart' show kXtSpan;

/// Ёлка в кадре — готовыми картинками (28.11.2026).
///
/// Векторная запись (`tree_draw.dart`) хороша один раз, но Impeller на
/// Android растр записи не держит: пока на экране что-то движется (Ту,
/// сундук, снег за окном, отсвет камина), вся ёлка с хвоёй и штриховкой
/// растрировалась заново в каждом кадре, и поток растра вставал для всего
/// приложения — владелец: «главный экран и ёлка в 1 FPS». Замер на ноутбуке:
/// кадр плитки главной 27 мс вектором против 0,6 мс картинкой.
///
/// Каждый слой растрируется один раз на позу и размер, обрезанным по своим
/// краям. Поз качания [poses]: между соседними — плавный переход (верхняя
/// поза поверх нижней с долей прозрачности), и движение остаётся плавным.
///
/// **Картинки делаются в фоне, а не в кадре** (29.11.2026). Сборка 276 делала
/// их `toImageSync` прямо при рисовании, и ёлка во весь экран телефона (1446
/// точек, шесть слоёв на позу) в первые секунды после открытия давала 6
/// кадров в секунду и +140 МБ графики. Теперь кадр заказывает недостающие
/// позы в очередь [_pump] и рисует ближайшую позу, у которой готовы все
/// слои. Сторона картинки не больше [maxSidePx]: все позы большой ёлки и
/// плитка главной помещаются в [budgetBytes], и позы не вытесняют друг друга.
class XtTreeRaster {
  XtTreeRaster._();

  /// Поз на весь размах качания: середина — обычный поворот.
  static const int poses = 9;

  /// Размах качания по обе стороны, как у `xtSwayYaw`.
  static const double range = 0.07;

  /// Сколько держать готовых кадров всех ёлок: плитка главной, ёлка во весь
  /// экран и архив вместе — около 45 МБ.
  static const int budgetBytes = 80 * 1024 * 1024;

  /// Сторона ёлки в точках картинки, не больше. С 29.11.2026 ёлка экрана
  /// наряжения крупнее (607 точек, на плотности 3,25 — 1973 точки): при
  /// потолке 1100 она растягивалась в 1,8 раза и мылилась. На 1400 — в 1,4,
  /// как была прежняя ёлка; девять вечерних поз с ореолом и отсветом — около
  /// 70 МБ, и с плиткой главной всё помещается в [budgetBytes].
  static const int maxSidePx = 1400;

  /// Высота полосы растра в точках: полоса ёлки в 1400 точек — несколько
  /// миллисекунд видеочипа, кадр экрана 120 Гц не ждёт.
  static const int stripPx = 160;

  /// Все позы качания этого размера готовы: ёлка может качаться без рывков.
  /// Пока нет — стоит на средней позе.
  static bool allReady(String kind, {required bool garland, required double side, required double dpr, bool lit = false}) =>
      (_ready['${_kind(kind, lit)}|$garland|${_px(side, dpr)}']?.length ?? 0) >= poses;

  /// Заранее растрировать одну среднюю позу (экран ёлки открывается с
  /// главной — с ней ёлка видна сразу, остальные позы готовятся следом).
  static Future<void> prewarm(String kind,
      {required bool garland, required double side, required double dpr, bool lit = false}) async {
    final k = _kind(kind, lit);
    await _measure(k, garland);
    _want(k, garland, _px(side, dpr), (poses - 1) / 2, all: false);
  }

  /// Готова новая картинка или края слоёв: слоям пора перерисоваться.
  static final ValueNotifier<int> ready = ValueNotifier(0);

  static double poseYaw(int i) => kXtYaw + range * (2 * i / (poses - 1) - 1);

  /// Поза для поворота [yaw] дробью: 3,4 — между третьей и четвёртой.
  static double poseAt(double yaw) =>
      (((yaw - kXtYaw) / range + 1) / 2 * (poses - 1)).clamp(0, poses - 1).toDouble();

  static final Map<String, ui.Rect> _bounds = _baked();

  static Map<String, ui.Rect> _baked() => {
        for (final e in kXtLayerBounds.entries) ...{
          e.key: e.value,
          // вечерняя ёлка той же формы
          e.key.replaceFirst('|', '+lit|'): e.value,
        },
      };
  static final Set<String> _measuring = {};
  static final Map<String, ({ui.Image image, int bytes})> _images = {};
  static int _bytes = 0;

  /// Очередь поз на растр: ключ позы → что рисовать. Поза — все слои сразу,
  /// чтобы кадр не собирал ёлку из слоёв разных поз.
  static final Map<String, _PoseJob> _queue = {};
  static Future<void>? _pumping;

  /// Когда кадр в последний раз просил этот размер: позы размера, который
  /// больше не на экране (ёлка доехала, экран закрыт), из очереди уходят.
  static final Map<String, int> _asked = {};
  static final Stopwatch _clock = Stopwatch()..start();

  /// Ключ рисунка: вид ёлки и вечерний свет (`fir`, `fir+lit`).
  static String _kind(String kind, [bool lit = false]) => '${kind == 'snowy' ? 'snowy' : 'fir'}${lit ? '+lit' : ''}';

  /// Слои рисунка по ключу [_kind].
  static XtTreePictures _pictures(String k, int pose, bool garland) =>
      xtTreePictures(k.split('+').first, poseYaw(pose), garland: garland, lit: k.endsWith('+lit'));

  /// Сторона ёлки в точках картинки при стороне [side] на экране.
  static int _px(double side, double dpr) => math.min((side * dpr).round(), maxSidePx);

  /// Нарисовать слой [part] ёлки при повороте [yaw] на холсте в точках
  /// (сторона ёлки [side]). false — края слоя ещё меряются: этот кадр
  /// рисуй вектором, следующий будет картинкой. Пока ни одна поза этого
  /// размера не готова, слой не рисуется: картинки уже делаются в фоне.
  static bool paint(ui.Canvas canvas,
      {required String kind,
      required bool garland,
      required String part,
      required double yaw,
      required double side,
      required double dpr,
      bool lit = false,
      bool sways = true}) {
    final k = _kind(kind, lit);
    final box = _bounds['$k|$garland|$part'];
    if (box == null) {
      _measure(k, garland);
      return false;
    }
    if (box.isEmpty) return true; // слоя нет (звезду сняли)
    final px = _px(side, dpr);
    final at = poseAt(yaw);
    _want(k, garland, px, at, all: sways);
    final a = _nearestReady(k, garland, px, at);
    if (a == null) return true;
    // Соседняя поза поверх с долей прозрачности — только когда готова и она:
    // под ней нижняя целиком, поэтому ёлка на переходе не просвечивает.
    final lo = at.floor();
    final b = math.min(lo + 1, poses - 1);
    final t = at - lo;
    // Две позы друг на друге — только в середине перехода (четверть хода с
    // каждой стороны — одна поза). Каждая поза — шесть больших картинок, и
    // наложение на всём ходу удваивало работу видеочипа: кадр ёлки не
    // укладывался в 8,3 мс обновления 120 Гц (29.11.2026).
    final bReady = a == lo && b != a && _poseReady(k, garland, px, b);
    final pick = bReady && t > 0.75 ? b : a;
    final blend = bReady && t > 0.25 && t <= 0.75;

    // Картинка лежит по сетке своих точек; на плотном экране большая ёлка
    // растянута до стороны [side] (сторона картинки ограничена [maxSidePx]).
    final scale = px / kXtSpan;
    final pix = _pixelBox(box, scale);
    // Точный размер — один к одному по точкам экрана, без пересэмплирования.
    final exact = px == (side * dpr).round();
    final unit = exact ? 1 / dpr : side / px;
    final dst = ui.Rect.fromLTRB(pix.left * unit, pix.top * unit, pix.right * unit, pix.bottom * unit);
    void draw(int pose, double alpha) {
      final key = '$k|$garland|$part|$pose|$px';
      final hit = _images.remove(key);
      if (hit == null) return;
      _images[key] = hit; // показанная — в конец, вытесняются давние
      final img = hit.image;
      final paint = ui.Paint()
        ..filterQuality = exact ? ui.FilterQuality.low : ui.FilterQuality.medium
        ..color = ui.Color.fromRGBO(0, 0, 0, alpha);
      canvas.drawImageRect(
          img, ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, paint);
    }

    draw(pick, 1);
    if (blend) draw(b, (t - 0.25) / 0.5);
    return true;
  }

  /// Позы, у которых готовы все слои, по размеру (`вид|гирлянда|точки`).
  /// Поиск готовой позы перебирал все слои и ключи на каждой перерисовке
  /// каждого слоя — в профиле запуска это стояло третьим (29.11.2026).
  static final Map<String, Set<int>> _ready = {};

  /// Готовы ли все слои позы [pose] этого размера.
  static bool _poseReady(String k, bool garland, int px, int pose) =>
      _ready['$k|$garland|$px']?.contains(pose) ?? false;

  /// Ближайшая к [at] готовая поза: сперва нижняя из двух соседних.
  static int? _nearestReady(String k, bool garland, int px, double at) {
    final lo = at.floor();
    for (var d = 0; d < poses; d++) {
      for (final p in [lo - d, lo + 1 + d]) {
        if (p >= 0 && p < poses && _poseReady(k, garland, px, p)) return p;
      }
    }
    return null;
  }

  /// Заказать позы этого размера: нужные сейчас — первыми, остальные следом.
  /// Стоящей ёлке ([all] = false) — только поза, на которой она стоит.
  static void _want(String k, bool garland, int px, double at, {bool all = true}) {
    if (PerfAblate.off('tree')) return;
    final tag = '$k|$garland|$px';
    _asked[tag] = _clock.elapsedMilliseconds;
    final lo = at.floor();
    final order = all
        ? <int>[
            for (var d = 0; d < poses; d++) ...[lo - d, lo + 1 + d],
          ].where((p) => p >= 0 && p < poses).toSet()
        : <int>{lo.clamp(0, poses - 1), if (at - lo > 0.02) (lo + 1).clamp(0, poses - 1)};
    var added = false;
    for (final p in order) {
      final key = '$tag|$p';
      if (_queue.containsKey(key) || _poseReady(k, garland, px, p)) continue;
      _queue[key] = _PoseJob(k, garland, px, p, _seq++, keep: !all);
      added = true;
    }
    if (added) _pumping ??= _pump();
  }

  static int _seq = 0;

  /// Сколько слоёв нарисовано, а не взято готовыми.
  @visibleForTesting
  static int debugDrawn = 0;

  /// Растр поз по одной, вне кадра: `toImage` отдаёт картинку, когда она
  /// готова, и кадры между позами идут своим чередом.
  static Future<void> _pump() async {
    // Сперва отдать управление: иначе пустая очередь закончила бы цикл раньше,
    // чем вызвавший запишет его в [_pumping], и очередь больше не запустилась бы.
    await Future<void>.value();
    try {
      while (_queue.isNotEmpty) {
        final now = _clock.elapsedMilliseconds;
        // Размер, который давно не просили, больше не нужен.
        _queue.removeWhere((_, j) => now - (_asked['${j.k}|${j.garland}|${j.px}'] ?? 0) > 1500);
        if (_queue.isEmpty) break;
        // Пока идёт запуск, рисуется только первая поза: ёлка уже видна, а
        // остальные нужны качанию и ждут, пока главную не листают.
        final first = LaunchCalm.instance.waiting
            ? _queue.entries.where((e) => _ready['${e.value.k}|${e.value.garland}|${e.value.px}']?.isEmpty ?? true)
            : _queue.entries;
        if (first.isEmpty) {
          await LaunchCalm.instance.turn(cap: const Duration(milliseconds: 500));
          continue;
        }
        final entry = first.reduce((a, b) => a.value.order <= b.value.order ? a : b);
        _queue.remove(entry.key);
        await _rasterPose(entry.value);
        ready.value++;
      }
    } finally {
      _pumping = null;
    }
    if (_queue.isNotEmpty) _pumping ??= _pump();
  }

  static Future<void> _rasterPose(_PoseJob j) async {
    Map<String, ui.Picture>? layers;
    final scale = j.px / kXtSpan;
    for (final e in _bounds.entries.toList()) {
      if (!e.key.startsWith('${j.k}|${j.garland}|') || e.value.isEmpty) continue;
      final part = e.key.split('|').last;
      final key = '${j.k}|${j.garland}|$part|${j.pose}|${j.px}';
      if (_images.containsKey(key)) continue;
      final s = scale;
      final pix = _pixelBox(e.value, s);
      final w = math.max(1, pix.width.round());
      final h = math.max(1, pix.height.round());
      if (j.keep) {
        final saved = await XtTreeArtDisk.read(key, w, h);
        if (saved != null) {
          _store(key, saved, w * h * 4);
          continue;
        }
      }
      // Рисунок строится, только когда рисовать правда надо.
      debugDrawn++;
      final pic = (layers ??= _pictures(j.k, j.pose, j.garland).layers)[part];
      // Полосами по [stripPx] точек, кадр экрана между ними: растр картинок и
      // кадров идёт одним потоком видеочипа. Слой целиком (1400 точек)
      // держал его десятки миллисекунд, и при открытии ёлки на экране 120 Гц
      // шло 21–25 кадров в секунду (замер 29.11.2026). Пути вне полосы
      // отсекаются по своим краям, поэтому полоса стоит долю слоя.
      final strips = <(ui.Image, int)>[];
      for (var y0 = 0; y0 < h; y0 += stripPx) {
        final sh = math.min(stripPx, h - y0);
        final r = ui.PictureRecorder();
        final c = ui.Canvas(r)
          ..clipRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), sh.toDouble()))
          ..translate(-pix.left, -pix.top - y0)
          ..scale(s)
          ..translate(8, 8);
        if (pic != null) c.drawPicture(pic);
        final rec = r.endRecording();
        strips.add((await rec.toImage(w, sh), y0));
        rec.dispose();
        await yieldFrame();
      }
      final ui.Image img;
      if (strips.length == 1) {
        img = strips.single.$1;
      } else {
        // склейка — только копирование готовых картинок, дёшево
        final r = ui.PictureRecorder();
        final c = ui.Canvas(r);
        for (final (strip, y0) in strips) {
          c.drawImage(strip, ui.Offset(0, y0.toDouble()), ui.Paint());
        }
        final rec = r.endRecording();
        img = await rec.toImage(w, h);
        rec.dispose();
        for (final (strip, _) in strips) {
          strip.dispose();
        }
        await yieldFrame();
      }
      _store(key, img, w * h * 4);
      if (j.keep) _save(key, img.clone());
    }
    // Поза готова, если ни один её слой не вытеснен, пока делались остальные.
    final all = _bounds.entries.where((e) => e.key.startsWith('${j.k}|${j.garland}|') && !e.value.isEmpty);
    if (all.every((e) => _images.containsKey('${j.k}|${j.garland}|${e.key.split('|').last}|${j.pose}|${j.px}'))) {
      _ready.putIfAbsent('${j.k}|${j.garland}|${j.px}', () => <int>{}).add(j.pose);
    }
  }

  /// На диск — по одной и когда главную не листают: чтение точек с
  /// видеочипа тоже занимает поток кадров.
  static void _save(String key, ui.Image image) {
    _saving = _saving.then((_) async {
      await LaunchCalm.instance.turn();
      await XtTreeArtDisk.write(key, image);
      image.dispose();
      await yieldFrame();
    });
  }

  static Future<void> _saving = Future<void>.value();

  @visibleForTesting
  static Future<void> debugSaved() => _saving;

  /// Дождаться следующего кадра экрана; в тестах без кадров — сразу.
  @visibleForTesting
  static Future<void> Function() yieldFrame = () {
    final WidgetsBinding binding;
    try {
      binding = WidgetsBinding.instance;
    } catch (_) {
      return Future<void>.value(); // приложения нет — кадров ждать нечего
    }
    return binding.framesEnabled ? binding.endOfFrame : Future<void>.value();
  };

  static void _store(String key, ui.Image img, int bytes) {
    final old = _images.remove(key);
    if (old != null) {
      _bytes -= old.bytes;
      old.image.dispose();
    }
    _images[key] = (image: img, bytes: bytes);
    _bytes += bytes;
    // Нарисованное уже держит свою ссылку на картинку: убирать старые можно.
    while (_bytes > budgetBytes && _images.length > 1) {
      final oldKey = _images.keys.first;
      final gone = _images.remove(oldKey)!;
      _bytes -= gone.bytes;
      gone.image.dispose();
      // Ключ: вид|гирлянда|слой|поза|точки — поза этого размера больше не целая.
      final p = oldKey.split('|');
      _ready['${p[0]}|${p[1]}|${p[4]}']?.remove(int.parse(p[3]));
    }
  }

  /// Сколько весят кадры всех слоёв позы [pose] (для проверки обрезки).
  @visibleForTesting
  static int bytesFor(String kind,
      {required bool garland, required double side, required double dpr, required int pose, bool lit = false}) {
    final k = _kind(kind, lit);
    final px = _px(side, dpr);
    var sum = 0;
    for (final e in _images.entries) {
      if (e.key.startsWith('$k|$garland|') && e.key.endsWith('|$pose|$px')) sum += e.value.bytes;
    }
    return sum;
  }

  /// Сколько готовых картинок этого размера лежит в кэше.
  @visibleForTesting
  static int debugCached({required double side, required double dpr}) {
    final px = _px(side, dpr);
    return _images.keys.where((k) => k.endsWith('|$px')).length;
  }

  /// Дождаться, пока очередь поз опустеет.
  @visibleForTesting
  static Future<void> debugIdle() async {
    while (_pumping != null) {
      await _pumping;
    }
  }

  /// Пустой кэш картинок (края слоёв остаются).
  @visibleForTesting
  static void debugClear() {
    _queue.clear();
    for (final e in _images.values) {
      e.image.dispose();
    }
    _images.clear();
    _ready.clear();
    _bytes = 0;
  }

  /// Измерить края и растрировать все позы заранее (тест, прогрев экрана).
  static Future<void> warm(String kind,
      {required bool garland, required double side, required double dpr, bool lit = false}) async {
    final k = _kind(kind, lit);
    await _measure(k, garland);
    final px = _px(side, dpr);
    // Заказ повторяется, пока не готовы все позы: очередь выбрасывает размер,
    // который не просили полторы секунды, а в приложении его просит каждый
    // кадр. Большая вечерняя ёлка растрируется дольше этого срока.
    for (var i = 0; i < poses * 2 && (_ready['$k|$garland|$px']?.length ?? 0) < poses; i++) {
      _want(k, garland, px, (poses - 1) / 2);
      await debugIdle();
    }
  }

  /// Края слоя [box] (единицы холста) в точках картинки при [scale] точек на
  /// единицу, по целым точкам.
  static ui.Rect _pixelBox(ui.Rect box, double scale) {
    return ui.Rect.fromLTRB((box.left * scale).floorToDouble(), (box.top * scale).floorToDouble(),
        (box.right * scale).ceilToDouble(), (box.bottom * scale).ceilToDouble());
  }

  /// Края каждого слоя в единицах холста ёлки (0…116 с отступом 8):
  /// растр в две точки на единицу при крайних позах и середине, края —
  /// по непрозрачным точкам, с запасом в две единицы.
  ///
  /// На телефоне не меряется: края зашиты (`tree_bounds.dart`). Замер остаётся
  /// для сборщика этих чисел и на случай нового вида ёлки.
  static Future<void> _measure(String k, bool garland) async {
    final tag = '$k|$garland';
    if (_bounds.containsKey('$tag|base') || !_measuring.add(tag)) return;
    try {
      // Вечерняя ёлка той же формы, что обычная: края её слоёв — те же, а
      // ореол и отсвет лежат внутри ярусов. Мерить заново значило бы 24
      // растра и 24 чтения пикселей с видеочипа прямо при открытии экрана —
      // замер на телефоне: пауза 1,25 с (29.11.2026). Обычную обычно уже
      // померила плитка главной.
      if (k.endsWith('+lit')) {
        final base = k.split('+').first;
        await _measure(base, garland);
        while (_measuring.contains('$base|$garland')) {
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
        for (final part in const ['base', 't0', 't1', 't2', 't3', 'star']) {
          final b = _bounds['$base|$garland|$part'];
          if (b != null) _bounds['$tag|$part'] = b;
        }
        ready.value++;
        return;
      }
      const scale = 2.0;
      final n = (kXtSpan * scale).round();
      final found = <String, ui.Rect>{};
      for (final pose in const [0, poses ~/ 2, poses - 1]) {
        final layers = _pictures(k, pose, garland).layers;
        for (final part in layers.keys) {
          final r = ui.PictureRecorder();
          ui.Canvas(r)
            ..scale(scale)
            ..translate(8, 8)
            ..drawPicture(layers[part]!);
          final rec = r.endRecording();
          final img = await rec.toImage(n, n);
          rec.dispose();
          final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
          img.dispose();
          final box = data == null ? ui.Rect.zero : _opaque(data, n);
          found[part] = found[part] == null || found[part]!.isEmpty
              ? box
              : (box.isEmpty ? found[part]! : found[part]!.expandToInclude(box));
        }
      }
      for (final e in found.entries) {
        final b = e.value;
        _bounds['$tag|${e.key}'] = b.isEmpty
            ? ui.Rect.zero
            : ui.Rect.fromLTRB(
                math.max(0, b.left / scale - 2),
                math.max(0, b.top / scale - 2),
                math.min(kXtSpan, b.right / scale + 2),
                math.min(kXtSpan, b.bottom / scale + 2),
              );
      }
      // Слоя нет ни в одной позе (звезда при `star = false` в записи есть) — пустой.
      for (final part in const ['base', 'star']) {
        _bounds.putIfAbsent('$tag|$part', () => ui.Rect.zero);
      }
      ready.value++;
    } finally {
      _measuring.remove(tag);
    }
  }

  /// Края слоёв настоящим замером, мимо зашитых чисел.
  @visibleForTesting
  static Future<Map<String, ui.Rect>> debugMeasured(String kind, bool garland) async {
    final tag = '${_kind(kind)}|$garland|';
    _bounds.removeWhere((k, _) => k.startsWith(tag));
    try {
      await _measure(_kind(kind), garland);
      return {for (final e in _bounds.entries) if (e.key.startsWith(tag)) e.key.substring(tag.length): e.value};
    } finally {
      _bounds
        ..removeWhere((k, _) => k.startsWith(tag))
        ..addAll(_baked());
    }
  }

  /// Прямоугольник непрозрачных точек в растре [data] стороны [n].
  static ui.Rect _opaque(ByteData data, int n) {
    var minX = n, minY = n, maxX = -1, maxY = -1;
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    for (var y = 0; y < n; y++) {
      final row = y * n * 4;
      for (var x = 0; x < n; x++) {
        if (bytes[row + x * 4 + 3] > 8) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    if (maxX < 0) return ui.Rect.zero;
    return ui.Rect.fromLTRB(minX.toDouble(), minY.toDouble(), maxX + 1.0, maxY + 1.0);
  }
}

/// Поза одного размера ёлки в очереди растра; [order] — порядок заказа.
class _PoseJob {
  _PoseJob(this.k, this.garland, this.px, this.pose, this.order, {this.keep = false});

  /// Поза стоящей ёлки: берётся с диска, а нарисованная туда ложится.
  final bool keep;
  final String k;
  final bool garland;
  final int px, pose, order;
}
