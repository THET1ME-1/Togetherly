import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../services/offline/media_view_cache.dart';
import 'ambient_clock.dart';

/// Анимированная картинка каталога (Ту, котики настроения, рамки, значки,
/// подарки), которая меняет кадры от общих часов фоновых анимаций.
///
/// 29.11.2026, запись кадров на телефоне владельца: верх главной шёл около
/// 100 кадров в секунду при неподвижном экране. Стандартная анимация
/// Flutter (`MultiFrameImageStreamCompleter` в `CachedNetworkImage`) держит
/// свой таймер на каждую картинку и меняет кадр в своё время: шесть картинок
/// по 20 кадров со своими фазами — это около ста кадров экрана, и каждый
/// пересобирает весь экран. Здесь все картинки меняют кадр на тиках общих
/// часов, то есть в одном кадре экрана, и в покое кадров не больше 30.
///
/// Файл берётся из того же кэша, что у `CachedNetworkImage`
/// ([OfflineImageCacheManager]), уменьшается при распаковке до
/// [width]×[height] (как `memCacheWidth`), но не увеличивается.
@immutable
class AmbientImageProvider extends ImageProvider<AmbientImageProvider> {
  const AmbientImageProvider(this.url, {this.width, this.height, this.loader});

  final String url;
  final int? width, height;

  /// Откуда брать байты; по умолчанию — кэш файлов приложения. Тесты
  /// подставляют свои.
  final Future<Uint8List> Function(String url)? loader;

  static Future<Uint8List> _fromCache(String url) async {
    final file = await OfflineImageCacheManager.instance.getSingleFile(url);
    return file.readAsBytes();
  }

  @override
  Future<AmbientImageProvider> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(AmbientImageProvider key, ImageDecoderCallback decode) =>
      AmbientFrameCompleter(_codec(decode), debugLabel: url);

  Future<ui.Codec> _codec(ImageDecoderCallback decode) async {
    final bytes = await (loader ?? _fromCache)(url);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer, getTargetSize: (w, h) {
      // Как ResizeImage без увеличения: задана одна сторона — вторая по
      // пропорции.
      final tw = width, th = height;
      if (tw == null && th == null) return ui.TargetImageSize(width: w, height: h);
      if (tw != null && th != null) {
        return ui.TargetImageSize(width: math.min(tw, w), height: math.min(th, h));
      }
      if (tw != null) return ui.TargetImageSize(width: math.min(tw, w));
      return ui.TargetImageSize(height: math.min(th!, h));
    });
  }

  @override
  bool operator ==(Object other) =>
      other is AmbientImageProvider && other.url == url && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(url, width, height);

  @override
  String toString() => 'AmbientImageProvider($url, $width×$height)';
}

/// Поток кадров анимации, который идёт от общих часов: кадр меняется на
/// тике, когда его срок пришёл; следующий распаковывается заранее. Пока
/// картинку никто не показывает (нет слушателей — она за кадром или экран
/// под другим), часы для неё стоят.
class AmbientFrameCompleter extends ImageStreamCompleter {
  AmbientFrameCompleter(Future<ui.Codec> codec, {String? debugLabel}) {
    this.debugLabel = debugLabel;
    codec.then(_ready, onError: _fail);
    addOnLastListenerRemovedCallback(_ticker.stop);
  }

  late final AmbientTicker _ticker = AmbientTicker(_tick);
  ui.Codec? _codec;
  ui.FrameInfo? _next;
  bool _decoding = false;
  bool _gone = false;

  /// Когда по часам тикера показать следующий кадр.
  Duration _due = Duration.zero;

  static Duration _length(Duration d) => d == Duration.zero ? const Duration(milliseconds: 50) : d;

  bool get _animated => (_codec?.frameCount ?? 0) > 1;

  void _fail(Object e, StackTrace s) {
    if (_gone) return;
    reportError(context: ErrorDescription('распаковка анимации $debugLabel'), exception: e, stack: s, silent: true);
  }

  Future<void> _ready(ui.Codec codec) async {
    if (_gone) {
      codec.dispose();
      return;
    }
    _codec = codec;
    try {
      final first = await codec.getNextFrame();
      if (_gone) {
        first.image.dispose();
        return;
      }
      _emit(first);
      if (!_animated) return;
      _due = _length(first.duration);
      _decodeNext();
      if (hasListeners) _ticker.start();
    } catch (e, s) {
      _fail(e, s);
    }
  }

  @override
  void addListener(ImageStreamListener listener) {
    super.addListener(listener);
    if (_animated && !_ticker.isActive && !_gone) {
      // Часы тикера начинаются заново: текущий кадр досиживает свой срок.
      _due = Duration.zero;
      _ticker.start();
    }
  }

  void _emit(ui.FrameInfo frame) {
    setImage(ImageInfo(image: frame.image.clone(), debugLabel: debugLabel));
    frame.image.dispose();
  }

  void _decodeNext() {
    final codec = _codec;
    if (codec == null || _decoding || _next != null || _gone) return;
    _decoding = true;
    codec.getNextFrame().then((frame) {
      _decoding = false;
      if (_gone) {
        frame.image.dispose();
        return;
      }
      _next = frame;
    }, onError: (Object e, StackTrace s) {
      _decoding = false;
      _ticker.stop();
      _fail(e, s);
    });
  }

  void _tick(Duration elapsed) {
    if (elapsed < _due) return;
    final frame = _next;
    if (frame == null) {
      _decodeNext(); // распаковка опоздала — кадр сменится на следующем тике
      return;
    }
    _next = null;
    _emit(frame);
    _due = elapsed + _length(frame.duration);
    _decodeNext();
  }

  @override
  void onDisposed() {
    _gone = true;
    _ticker.dispose();
    _next?.image.dispose();
    _next = null;
    _codec?.dispose();
    _codec = null;
    super.onDisposed();
  }
}

/// Сетевая картинка каталога с анимацией от общих часов: замена
/// `CachedNetworkImage` там, где анимации живут в покое на виду.
class AmbientNetworkImage extends StatelessWidget {
  const AmbientNetworkImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.decodeWidth,
    this.decodeHeight,
    this.placeholder,
    this.errorWidget,
    this.filterQuality = FilterQuality.medium,
    this.fadeInDuration = Duration.zero,
  });

  /// Плавное появление первого кадра, если его пришлось ждать.
  final Duration fadeInDuration;

  final String url;
  final double? width, height;
  final BoxFit? fit;

  /// До какого размера распаковывать (как `memCacheWidth`/`memCacheHeight`).
  final int? decodeWidth, decodeHeight;

  /// Пока нет первого кадра.
  final Widget? placeholder;

  /// Файл не скачался или не распаковался.
  final Widget? errorWidget;
  final FilterQuality filterQuality;

  @override
  Widget build(BuildContext context) {
    final hold = placeholder;
    final fade = fadeInDuration;
    return Image(
      image: AmbientImageProvider(url, width: decodeWidth, height: decodeHeight),
      width: width,
      height: height,
      fit: fit,
      gaplessPlayback: true,
      filterQuality: filterQuality,
      frameBuilder: hold == null && fade == Duration.zero
          ? null
          : (_, child, frame, sync) {
              if (sync) return child;
              if (frame == null && hold != null) return hold;
              if (fade == Duration.zero) return child;
              return AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: fade, child: child);
            },
      errorBuilder: (_, _, _) => errorWidget ?? hold ?? SizedBox(width: width, height: height),
    );
  }
}
