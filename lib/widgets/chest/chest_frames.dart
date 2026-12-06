import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../services/offline/chest_art_cache.dart';
import '../../services/offline/media_view_cache.dart';
import '../common/ambient_clock.dart';

/// Анимированный WebP, который крутит кадры сам, а не через [Image].
///
/// Сундуку нужен номер кадра: по нему приз идёт по дорожке и в нужный момент
/// появляется название выигрыша. [Image] номера не сообщает и не умеет
/// «проиграть один раз и сказать, что кончилось».
///
/// Кадры двигает [Ticker], то есть сама отрисовка экрана, а не таймер. Пока
/// экран не рисуется — приложение за рекламой, окно ещё не вернулось, — кадр
/// стоит на месте. С таймером открытие сундука успевало пройти невидимым,
/// пока закрывался рекламный экран, и человек возвращался к уже закрытому
/// сундуку (жалоба 27.09.2026). За один кадр отрисовки анимация шагает не
/// больше чем на кадр, поэтому после подвисания она не перепрыгивает вперёд.
///
/// [loop] = false — проиграть один раз и остаться на последнем кадре.
///
/// Файл берётся из серверного каталога через общий кэш картинок; пока он
/// едет или сети нет, стоит [still] из сборки. Не загрузилось вовсе — [onDone]
/// всё равно приходит, чтобы открытие не зависло.
/// Метка сундука для перелёта с главной на его экран (`UnfoldShared`).
///
/// У каждого сундука своя: обратно в карточку летит только тот сундук, что
/// на ней стоит. Пролистали на экране к другому — окно сложится без полёта.
String chestUnfoldTag(String? seasonKey) => 'chest-${seasonKey ?? 'main'}';

/// Ширина, под которую распаковываются кадры. Не крупнее самого файла:
/// растягивание при распаковке идёт процессором на каждом кадре, а
/// растянуть готовый кадр видеокарта может даром. Карточка сезонного
/// сундука (600 точек) распаковывалась под экран в 1000 и тормозила весь
/// экран на средних телефонах (обращение 551).
int chestDecodeWidth({required int fileWidth, required int wanted}) =>
    fileWidth > 0 && fileWidth < wanted ? fileWidth : wanted;

/// Декодер кадров файла сундука под ширину [wanted], не крупнее самого файла.
///
/// Описатель не закрывать: неподвижная картинка разжимается из него при
/// первом кадре, а не при создании декодера. Закрытый сразу описатель
/// оставлял её пустой, и у осеннего сундука пропал фон карточки (сборка 264);
/// анимации это не задевало. Буфер описателю уже не нужен, как во Flutter.
Future<ui.Codec> chestCodec(Uint8List bytes, {required int wanted}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  buffer.dispose();
  return descriptor.instantiateCodec(
    targetWidth: chestDecodeWidth(fileWidth: descriptor.width, wanted: wanted),
  );
}

class ChestFrames extends StatefulWidget {
  const ChestFrames({
    super.key,
    required this.url,
    required this.still,
    required this.side,
    this.height,
    this.fit = BoxFit.contain,
    this.stillUrl,
    this.loop = true,
    this.holdLast = false,
    this.showLast = false,
    this.onFrame,
    this.onPosition,
    this.onDone,
    this.afterUrl,
    this.onAfter,
  });

  final String? url;

  /// Неподвижный кадр из сборки, пока файл едет; null — пусто (сезонные
  /// сундуки в сборке не лежат, у них [stillUrl] с сервера).
  final String? still;

  /// Ширина; высота — [height] или та же, что ширина.
  final double side;
  final double? height;
  final BoxFit fit;

  /// Неподвижный кадр с сервера — для сундука, которого нет в сборке.
  final String? stillUrl;
  final bool loop;

  /// При [loop] = false дождаться конца длительности последнего кадра и только
  /// тогда сказать [onDone]. Сундук говорит сразу: последний кадр открытия
  /// стоит на экране, пока не нажмут снова.
  final bool holdLast;

  /// Сразу последний кадр, без проигрывания: открытый сундук для карточки
  /// «Поделиться».
  final bool showLast;
  final ValueChanged<int>? onFrame;

  /// Время от начала файла, с которого стоит показанный кадр. Номер кадра
  /// для этого не годится: одинаковые кадры при запекании склеиваются в один
  /// длинный, и номер перестаёт быть мерой времени (занавес).
  final ValueChanged<Duration>? onPosition;
  final VoidCallback? onDone;

  /// Петля, в которую уходит проигранное один раз открытие ([loop] = false):
  /// открытый сундук с живой обводкой. Прежде последний кадр стоял намертво, и
  /// сундук выглядел зависшим (TOG-70). Файла нет в памяти к концу открытия —
  /// остаётся последний кадр, как раньше. Кадры петли в [onFrame] не идут.
  final String? afterUrl;

  /// Время от начала петли [afterUrl] на каждом её кадре.
  final ValueChanged<Duration>? onAfter;

  /// Скачать файл заранее: открытие должно начаться сразу после ролика.
  ///
  /// Ждём не дольше [prefetchLimit]: файл весит полтора мегабайта, и на
  /// медленной или зависшей сети кнопка стояла на «Открываем…» без конца
  /// (обращение 211, 29.09.2026). Не успел — сундук открывается без
  /// анимации, [onDone] приходит сразу. Экран и виджет ждут одну загрузку.
  static Future<void> prefetch(String? url) {
    if (url == null || _bytes.containsKey(url)) return Future.value();
    // Тело в фигурных скобках обязательно: стрелка вернула бы из колбэка
    // `_loading.remove(url)` — ту же самую загрузку, и whenComplete ждал бы
    // её, то есть сам себя, вечно. Так с 29.09 до 08.10.2026 обычный сундук
    // на главной и на экране стоял картинкой: файл скачивался, а ожидание
    // не кончалось никогда.
    return _loading[url] ??= _fetch(url).whenComplete(() {
      _loading.remove(url);
    });
  }

  static Future<void> _fetch(String url) async {
    try {
      // Свой кэш сундуков: общий вытеснял анимации, и они качались заново.
      final f = await ChestArtCaches.instance.file(url).timeout(prefetchLimit);
      _bytes[url] = await f.readAsBytes();
    } catch (_) {}
  }

  static const Duration prefetchLimit = Duration(seconds: 8);

  /// Терпеливая загрузка для покоя сундука: ждать минуту, при неудаче
  /// пробовать ещё. Покой — бесконечная анимация, его не нужно торопить, а
  /// после восьми секунд он прежде оставался картинкой навсегда (жалоба с
  /// 1.35.0+245: «обычный сундук без анимации — и на главной, и на экране»).
  static Future<void> _fetchPatiently(String url) async {
    for (final pause in const [Duration.zero, Duration(seconds: 3), Duration(seconds: 10), Duration(seconds: 30)]) {
      if (_bytes.containsKey(url)) return;
      await Future<void>.delayed(pause);
      try {
        final f = await ChestArtCaches.instance.file(url).timeout(const Duration(seconds: 60));
        _bytes[url] = await f.readAsBytes();
        return;
      } catch (_) {}
    }
  }

  static final Map<String, Future<void>> _loading = {};

  /// Файл уже в памяти — открытие можно начинать без ожидания сети.
  static bool isReady(String? url) => url != null && _bytes.containsKey(url);

  /// Байты скачанного файла — для неподвижных картинок того же сундука
  /// (лист занавеса), чтобы не качать их второй раз.
  static Uint8List? bytesOf(String? url) => url == null ? null : _bytes[url];

  /// Тесты: положить байты файла без сети.
  @visibleForTesting
  static void debugPut(String url, Uint8List bytes) => _bytes[url] = bytes;

  static final Map<String, Uint8List> _bytes = {};

  @override
  State<ChestFrames> createState() => _ChestFramesState();
}

class _ChestFramesState extends State<ChestFrames> with AmbientTickerMixin {
  // Создаётся в initState, а не лениво: иначе виджет, закрытый до загрузки
  // файла, создавал бы тикер впервые в dispose — на уже отцепленном элементе.
  // Тикер от общих часов фоновых анимаций: кадры файла по 50–60 мс, а свой
  // тикер просил кадр экрана 120 раз в секунду, пока телевизор сундука
  // стоял на главной (замер 29.11.2026).
  late final AmbientTicker _ticker;
  ui.Codec? _codec;
  ui.Image? _image;
  int _index = 0;

  /// Когда по часам тикера показывать следующий кадр.
  Duration _due = Duration.zero;

  /// С какого времени файла стоит текущий кадр.
  Duration _pos = Duration.zero;

  /// Последний кадр показан и досиживает свою длительность ([holdLast]).
  bool _finishing = false;
  bool _stopped = false;
  bool _disposed = false;

  /// Следующий кадр, распакованный заранее, пока стоит текущий. Раньше
  /// распаковка начиналась, когда кадр уже пора было показать, и на слабом
  /// телефоне каждый кадр опаздывал на её время (TOG-70).
  ui.FrameInfo? _ready;
  bool _decoding = false;

  /// Играет петля [ChestFrames.afterUrl]; пока готовится её декодер, стоит
  /// последний кадр открытия.
  bool _after = false;
  bool _switching = false;
  Duration _afterPos = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createAmbientTicker(_onTick);
  }

  /// Анимации выключены (в телефоне или переключателем «Анимации»): покой
  /// стоит одним кадром, открытие сразу кончается. На слабом телефоне
  /// анимация сундука тянулась до 30 с (обращение 03.12.2026).
  bool _still = false;
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (!_begun) {
      _begun = true;
      _still = still;
      _start();
    } else if (still != _still) {
      _still = still;
      _restart();
    }
  }

  /// Номер запуска: смена файла начинает новый, а опоздавший ответ старого
  /// запуска ничего не трогает.
  int _gen = 0;

  @override
  void didUpdateWidget(ChestFrames old) {
    super.didUpdateWidget(old);
    // Файл из каталога часто приезжает уже после того, как экран открылся.
    // Без перезапуска на месте анимации навсегда оставался неподвижный кадр
    // (жалоба 08.10.2026: «у сундука нет анимации»).
    if (old.url != widget.url) _restart();
  }

  void _restart() {
    if (_ticker.isActive) _ticker.stop();
    _codec?.dispose();
    _codec = null;
    _ready?.image.dispose();
    _ready = null;
    _decoding = false;
    _index = 0;
    _due = Duration.zero;
    _pos = Duration.zero;
    _stopped = false;
    _finishing = false;
    _after = false;
    _switching = false;
    _afterPos = Duration.zero;
    _start();
  }

  Future<void> _start() async {
    final gen = ++_gen;
    final url = widget.url;
    Uint8List? bytes;
    if (url != null) {
      await ChestFrames.prefetch(url);
      bytes = ChestFrames._bytes[url];
      // Покой ждёт файл сколько нужно: пока он едет, стоит неподвижный кадр.
      if (bytes == null && widget.loop) {
        await ChestFrames._fetchPatiently(url);
        bytes = ChestFrames._bytes[url];
      }
    }
    if (_disposed || gen != _gen) return;
    if (bytes == null) {
      widget.onDone?.call();
      return;
    }
    ui.Codec? codec;
    try {
      final dpr = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
      // Предел ставится по ширине: у вытянутого кадра (занавес) пропорции
      // сохраняются, а у квадратного выходит прежний размер.
      codec = await chestCodec(bytes, wanted: (widget.side * dpr).round());
    } catch (_) {
      codec = null;
    }
    if (_disposed || gen != _gen) {
      codec?.dispose();
      return;
    }
    _codec = codec;
    if (_codec == null) {
      widget.onDone?.call();
      return;
    }
    if (widget.showLast) {
      await _skipToLast(_codec!);
      return;
    }
    if (_still) {
      await _showStill(_codec!, gen);
      return;
    }
    final after = widget.afterUrl;
    if (after != null && !widget.loop) unawaited(ChestFrames.prefetch(after));
    _decodeNext();
    _ticker.start();
  }

  /// Без анимаций: покой — первый кадр, открытие — сразу открытый сундук.
  /// Открытый сундук — первый кадр петли [ChestFrames.afterUrl], без
  /// распаковки всего открытия; петли нет — последний кадр открытия.
  Future<void> _showStill(ui.Codec codec, int gen) async {
    final after = widget.afterUrl;
    if (!widget.loop && after == null) {
      await _skipToLast(codec);
      return;
    }
    var source = codec;
    ui.Codec? afterCodec;
    if (!widget.loop) {
      await ChestFrames.prefetch(after);
      final afterBytes = ChestFrames._bytes[after];
      if (afterBytes == null) {
        await _skipToLast(codec);
        return;
      }
      try {
        final dpr = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
        afterCodec = await chestCodec(afterBytes, wanted: (widget.side * dpr).round());
      } catch (_) {
        afterCodec = null;
      }
      if (_disposed || gen != _gen) {
        afterCodec?.dispose();
        return;
      }
      if (afterCodec == null) {
        await _skipToLast(codec);
        return;
      }
      source = afterCodec;
    }
    ui.Image? first;
    try {
      first = (await source.getNextFrame()).image;
    } catch (_) {}
    afterCodec?.dispose();
    if (_disposed || gen != _gen) {
      first?.dispose();
      return;
    }
    final old = _image;
    setState(() => _image = first);
    old?.dispose();
    if (!widget.loop) widget.onDone?.call();
  }

  Future<void> _skipToLast(ui.Codec codec) async {
    ui.Image? last;
    try {
      for (var i = 0; i < codec.frameCount; i++) {
        final frame = await codec.getNextFrame();
        last?.dispose();
        last = frame.image;
        if (_disposed) break;
      }
    } catch (_) {}
    if (_disposed) {
      last?.dispose();
      return;
    }
    final old = _image;
    setState(() => _image = last);
    old?.dispose();
    widget.onDone?.call();
  }

  /// Распаковать следующий кадр, не дожидаясь его срока.
  void _decodeNext() {
    final codec = _codec, gen = _gen;
    if (codec == null || _decoding || _ready != null || _stopped) return;
    _decoding = true;
    codec.getNextFrame().then(
      (frame) {
        if (_disposed || gen != _gen || !identical(codec, _codec)) {
          frame.image.dispose();
          return;
        }
        _decoding = false;
        _ready = frame;
        // Срок кадра уже пришёл (первый кадр, или распаковка опоздала) —
        // показать сразу, не дожидаясь следующего тика часов.
        final now = _ticker.elapsed;
        if (now != null && !_ticker.muted && now >= _due && !_switching && !_finishing) _onTick(now);
      },
      onError: (Object _) {
        // Декодер закрыли сменой файла — новый запуск уже идёт сам.
        if (_disposed || gen != _gen || !identical(codec, _codec)) return;
        _decoding = false;
        _stop();
        if (!_after) widget.onDone?.call();
      },
    );
  }

  void _onTick(Duration elapsed) {
    if (_stopped || _switching || elapsed < _due) return;
    if (_finishing) {
      _stop();
      widget.onDone?.call();
      return;
    }
    final frame = _ready;
    if (frame == null) {
      // Распаковка не успела к сроку: кадр покажется, как только будет готов.
      _decodeNext();
      return;
    }
    _ready = null;
    _show(frame, elapsed);
  }

  void _show(ui.FrameInfo frame, Duration elapsed) {
    final codec = _codec!;
    final old = _image;
    setState(() => _image = frame.image);
    old?.dispose();
    final i = _index;
    final last = i == codec.frameCount - 1;
    final step = frame.duration == Duration.zero ? const Duration(milliseconds: 60) : frame.duration;
    _due = elapsed + step;
    if (_after) {
      widget.onAfter?.call(_afterPos);
      _afterPos += step;
      _index = last ? 0 : i + 1;
      _decodeNext();
      return;
    }
    widget.onFrame?.call(i);
    widget.onPosition?.call(_pos);
    if (last && !widget.loop) {
      final after = widget.afterUrl;
      if (after != null && ChestFrames.isReady(after)) {
        widget.onDone?.call();
        unawaited(_startAfter(after));
        return;
      }
      if (!widget.holdLast) {
        _stop();
        widget.onDone?.call();
        return;
      }
      // Последний кадр стоит свою длительность, и только потом «кончилось»:
      // у занавеса это хвост, уходящий за край экрана.
      _finishing = true;
      return;
    }
    _index = last ? 0 : i + 1;
    _pos = last ? Duration.zero : _pos + step;
    _decodeNext();
  }

  /// Перейти в петлю: последний кадр открытия стоит, пока готовится декодер.
  Future<void> _startAfter(String url) async {
    final gen = _gen;
    _switching = true;
    ui.Codec? codec;
    try {
      final dpr = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
      codec = await chestCodec(ChestFrames._bytes[url]!, wanted: (widget.side * dpr).round());
    } catch (_) {
      codec = null;
    }
    if (_disposed || gen != _gen) {
      codec?.dispose();
      return;
    }
    _switching = false;
    if (codec == null) {
      _stop();
      return;
    }
    _codec?.dispose();
    _codec = codec;
    _after = true;
    _index = 0;
    _afterPos = Duration.zero;
    _decodeNext();
  }

  void _stop() {
    _stopped = true;
    if (_ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    _image?.dispose();
    _ready?.image.dispose();
    _codec?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final w = widget.side, h = widget.height ?? widget.side;
    if (image == null) {
      final still = widget.still;
      if (still != null) return Image.asset(still, width: w, height: h, fit: widget.fit, gaplessPlayback: true);
      final stillUrl = widget.stillUrl;
      if (stillUrl != null) {
        return Image(
          image: CachedNetworkImageProvider(stillUrl, cacheManager: OfflineImageCacheManager.instance),
          width: w,
          height: h,
          fit: widget.fit,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => SizedBox(width: w, height: h),
        );
      }
      return SizedBox(width: w, height: h);
    }
    return RawImage(image: image, width: w, height: h, fit: widget.fit, filterQuality: FilterQuality.medium);
  }
}
