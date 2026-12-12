import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_compress/video_compress.dart';

import '../../utils/photo_orientation.dart';

/// Подготовка фото и видео к отправке в чат (скрепка, 12.12.2026). Числа —
/// из листа «Как хранить и считать» принятого макета
/// (https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K).
///
/// У каждого кадра выходит три файла: сам снимок (WebP), миниатюра для ленты
/// (WebP ≤480) и размытое превью ≤24 точек JPEG прямо в сообщении — альбом
/// встаёт у партнёра нужной формы раньше, чем доехали картинки.
enum ChatQuality {
  /// Чётко: фото до 2560 точек, видео 1080p. По умолчанию на Wi-Fi.
  sharp(2560, 85, 4000 * 1000),

  /// Экономно: фото до 1280, видео 720p. По умолчанию на мобильной сети.
  economy(1280, 80, 1500 * 1000);

  const ChatQuality(this.maxSide, this.webpQuality, this.videoBitsPerSecond);

  final int maxSide;
  final int webpQuality;
  final int videoBitsPerSecond;
}

const int kChatThumbSide = 480;
const int kChatThumbQuality = 70;
const int kChatBlurSide = 24;

/// Кодек на части телефонов виснет навсегда и future не возвращает — без
/// предела по времени отправка встала бы (разбор 04.09.2026, realme).
const Duration _kImageTimeout = Duration(seconds: 25);
const Duration _kVideoTimeout = Duration(minutes: 4);

ChatQuality defaultChatQuality({required bool onMobile}) =>
    onMobile ? ChatQuality.economy : ChatQuality.sharp;

enum ChatPickedKind { photo, video, other }

const _videoExt = {'mp4', 'mov', 'm4v', '3gp', 'webm', 'mkv', 'avi'};
const _photoExt = {
  'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'dng', 'cr2', 'nef',
  'arw', 'tif', 'tiff', 'bmp',
};
const _transcodeExt = {'heic', 'heif', 'dng', 'cr2', 'nef', 'arw', 'tif', 'tiff', 'bmp'};

String _ext(String path) {
  final dot = path.lastIndexOf('.');
  return dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
}

ChatPickedKind pickedKindOf(String path, String? mime) {
  final m = (mime ?? '').toLowerCase();
  if (m.startsWith('video/') || _videoExt.contains(_ext(path))) return ChatPickedKind.video;
  if (m.startsWith('image/') || _photoExt.contains(_ext(path))) return ChatPickedKind.photo;
  return ChatPickedKind.other;
}

/// Форматы, которые партнёр может не открыть или которые весят десятки
/// мегабайт: их переводим в WebP всегда, даже «чётко». RAW без перевода уже
/// вешали ленту воспоминаний (обращение 527: три снимка по 25 МБ).
bool needsTranscode(String path, String? mime) {
  final m = (mime ?? '').toLowerCase();
  if (m.contains('heic') || m.contains('heif')) return true;
  return _transcodeExt.contains(_ext(path));
}

/// Вписать [src] в квадрат [maxSide]: длинная сторона не больше, маленькое не
/// растягиваем.
ui.Size fitWithin(ui.Size src, int maxSide) {
  if (src.width <= 0 || src.height <= 0) return ui.Size.zero;
  final long = src.width > src.height ? src.width : src.height;
  if (long <= maxSide) return src;
  final k = maxSide / long;
  return ui.Size((src.width * k).roundToDouble(), (src.height * k).roundToDouble());
}

/// Размер кадра видео с учётом поворота, записанного камерой.
ui.Size orientedSize(int w, int h, int orientation) {
  final turned = orientation % 180 == 90;
  return turned ? ui.Size(h.toDouble(), w.toDouble()) : ui.Size(w.toDouble(), h.toDouble());
}

bool videoTooLong(Duration d, {required int videoMinutes}) =>
    d > Duration(minutes: videoMinutes);

/// Оценка веса для подписи «≈ 9,1 МБ» в окне отправки.
int estimatePhotoBytes(ChatQuality q) =>
    q == ChatQuality.sharp ? 512 * 1024 : 200 * 1024;

int estimateVideoBytes(Duration d, ChatQuality q, {int? original}) {
  // Звук ~128 кбит/с поверх видео.
  final bits = (q.videoBitsPerSecond + 128 * 1000) * d.inMilliseconds / 1000;
  final est = (bits / 8).round();
  if (original != null && original > 0 && original < est) return original;
  return est;
}

/// Готовый к загрузке кадр.
class PreparedMedia {
  const PreparedMedia({
    required this.kind,
    required this.path,
    required this.thumbPath,
    required this.blur,
    required this.w,
    required this.h,
    required this.size,
    required this.mime,
    this.ms = 0,
  });

  final ChatPickedKind kind;
  final String path;

  /// Миниатюра для ленты, пустая строка — сделать не вышло.
  final String thumbPath;

  /// JPEG ≤24 точек в base64, пустая строка — не вышло.
  final String blur;
  final int w;
  final int h;
  final int size;
  final String mime;
  final int ms;

  /// Подготовленное лежит в prefs, пока не загрузилось: после обрыва видео
  /// не жмётся второй раз, а загрузка частями продолжает тот же файл.
  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'path': path,
        'thumbPath': thumbPath,
        'blur': blur,
        'w': w,
        'h': h,
        'size': size,
        'mime': mime,
        'ms': ms,
      };

  static PreparedMedia? fromJson(Map<String, dynamic> m) {
    final kind = ChatPickedKind.values.where((k) => k.name == m['kind']).firstOrNull;
    if (kind == null || (m['path'] ?? '') == '') return null;
    int i(String k) => (m[k] as num?)?.toInt() ?? 0;
    return PreparedMedia(
      kind: kind,
      path: m['path'] as String,
      thumbPath: (m['thumbPath'] ?? '') as String,
      blur: (m['blur'] ?? '') as String,
      w: i('w'),
      h: i('h'),
      size: i('size'),
      mime: (m['mime'] ?? '') as String,
      ms: i('ms'),
    );
  }
}

Future<String> _workDir() async {
  final base = await getTemporaryDirectory();
  final dir = Directory('${base.path}/chat_prep');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir.path;
}

String _stamp() => DateTime.now().microsecondsSinceEpoch.toString();

/// Размер картинки по заголовку, без полного декодирования.
Future<ui.Size> imageSizeOf(String path) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final size = ui.Size(descriptor.width.toDouble(), descriptor.height.toDouble());
  descriptor.dispose();
  buffer.dispose();
  return size;
}

Future<String> _webp(String src, int side, int quality, String dir) async {
  final target = '$dir/${_stamp()}_$side.webp';
  final out = await FlutterImageCompress.compressAndGetFile(
    src,
    target,
    minWidth: side,
    minHeight: side,
    quality: quality,
    format: CompressFormat.webp,
    autoCorrectionAngle: true,
    keepExif: false,
  ).timeout(_kImageTimeout);
  if (out == null) throw StateError('кодек не отдал файл');
  return out.path;
}

/// Размытое превью: JPEG ≤24 точек в base64. Пустая строка — не вышло (это не
/// повод не отправлять: альбом встанет плиткой цвета темы).
Future<String> blurOf(String src) async {
  try {
    final bytes = await FlutterImageCompress.compressWithFile(
      src,
      minWidth: kChatBlurSide,
      minHeight: kChatBlurSide,
      quality: 40,
      format: CompressFormat.jpeg,
      autoCorrectionAngle: true,
      keepExif: false,
    ).timeout(_kImageTimeout);
    if (bytes == null || bytes.isEmpty || bytes.length > 2800) return '';
    return base64Encode(bytes);
  } catch (e) {
    debugPrint('chat prep: размытое превью не вышло: $e');
    return '';
  }
}

/// Фото → WebP под [q], миниатюра и размытое превью.
///
/// `minWidth`/`minHeight` у кодека — нижняя граница при уменьшении, поэтому
/// ставим обе стороны вписанного размера: длинная сторона ложится ровно в
/// потолок, короткая — по пропорции.
Future<PreparedMedia> preparePhoto(String path, ChatQuality q) async {
  final dir = await _workDir();
  final upright = await uprightPhotoFile(path) ?? path;
  final src = await imageSizeOf(upright);
  final fit = fitWithin(src, q.maxSide);
  final main = await _webp(upright, fit.shortestSide.round().clamp(1, q.maxSide),
      q.webpQuality, dir);
  final real = await imageSizeOf(main);
  var thumb = '';
  try {
    final tf = fitWithin(real, kChatThumbSide);
    thumb = await _webp(main, tf.shortestSide.round().clamp(1, kChatThumbSide),
        kChatThumbQuality, dir);
  } catch (e) {
    debugPrint('chat prep: миниатюра не вышла: $e');
  }
  final blur = await blurOf(thumb.isNotEmpty ? thumb : main);
  if (upright != path) {
    unawaited(File(upright).delete().catchError((_) => File(upright)));
  }
  return PreparedMedia(
    kind: ChatPickedKind.photo,
    path: main,
    thumbPath: thumb,
    blur: blur,
    w: real.width.round(),
    h: real.height.round(),
    size: await File(main).length(),
    mime: 'image/webp',
  );
}

/// Видео → 1080p или 720p, кадр-обложка и размытое превью.
///
/// Кодек сжатия на слабых телефонах иногда виснет — по пределу времени
/// отправляем оригинал, если он не тяжелее [maxBytes]; иначе ошибка, и окно
/// отправки скажет о ней человеку.
Future<PreparedMedia> prepareVideo(
  String path,
  ChatQuality q, {
  required int maxBytes,
  void Function(double done)? onProgress,
}) async {
  final dir = await _workDir();
  final info = await VideoCompress.getMediaInfo(path);
  final ms = (info.duration ?? 0).round();
  final dims = orientedSize(info.width ?? 0, info.height ?? 0, info.orientation ?? 0);

  // Кадр-обложка первым: он нужен и при неудаче сжатия.
  var thumb = '';
  try {
    final frame = await VideoCompress.getFileThumbnail(path, quality: 80, position: -1)
        .timeout(_kImageTimeout);
    final tf = fitWithin(dims, kChatThumbSide);
    thumb = await _webp(frame.path, tf.shortestSide.round().clamp(1, kChatThumbSide),
        kChatThumbQuality, dir);
  } catch (e) {
    debugPrint('chat prep: кадр видео не вышел: $e');
  }

  var out = path;
  var outDims = dims;
  final sub = onProgress == null
      ? null
      : VideoCompress.compressProgress$.subscribe((v) => onProgress((v / 100).clamp(0.0, 1.0)));
  try {
    final done = await VideoCompress.compressVideo(
      path,
      quality: q == ChatQuality.sharp
          ? VideoQuality.Res1920x1080Quality
          : VideoQuality.Res1280x720Quality,
      deleteOrigin: false,
      includeAudio: true,
    ).timeout(_kVideoTimeout);
    final f = done?.file;
    if (f != null && await f.exists() && await f.length() < await File(path).length()) {
      out = f.path;
      outDims = orientedSize(done!.width ?? 0, done.height ?? 0, done.orientation ?? 0);
      if (outDims == ui.Size.zero) outDims = dims;
    }
  } catch (e) {
    debugPrint('chat prep: сжатие видео не вышло, берём оригинал: $e');
    try {
      await VideoCompress.cancelCompression();
    } catch (_) {}
  } finally {
    sub?.unsubscribe();
  }

  final size = await File(out).length();
  if (size > maxBytes) {
    throw ChatMediaTooLarge(size, maxBytes);
  }
  final blur = thumb.isEmpty ? '' : await blurOf(thumb);
  return PreparedMedia(
    kind: ChatPickedKind.video,
    path: out,
    thumbPath: thumb,
    blur: blur,
    w: outDims.width.round(),
    h: outDims.height.round(),
    size: size,
    mime: 'video/mp4',
    ms: ms,
  );
}

/// Файл тяжелее предела — отправка не начинается, окно говорит почему.
class ChatMediaTooLarge implements Exception {
  const ChatMediaTooLarge(this.size, this.maxBytes);
  final int size;
  final int maxBytes;
  @override
  String toString() => 'ChatMediaTooLarge($size > $maxBytes)';
}
