import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:video_compress/video_compress.dart';

import 'media_prep.dart';

/// Выбранное к отправке фото или видео — то, что знает окно перед отправкой
/// (скрепка, 12.12.2026): размеры для пузыря нужной формы, длительность,
/// вес для оценки объёма и кадр видео для миниатюры.
class PickedMedia {
  const PickedMedia({
    required this.path,
    required this.kind,
    this.w = 0,
    this.h = 0,
    this.ms = 0,
    this.bytes = 0,
    this.name = '',
    this.mime = '',
    this.thumb = '',
  });

  final String path;
  final ChatPickedKind kind;
  final int w;
  final int h;
  final int ms;
  final int bytes;
  final String name;
  final String mime;

  /// Кадр видео для миниатюр; у фото пусто — показывается сам снимок.
  final String thumb;

  bool get isVideo => kind == ChatPickedKind.video;

  double get aspect => (w > 0 && h > 0) ? w / h : 1;

  PickedMedia withPath(String p, {int? w, int? h, int? bytes}) => PickedMedia(
        path: p,
        kind: kind,
        w: w ?? this.w,
        h: h ?? this.h,
        ms: ms,
        bytes: bytes ?? this.bytes,
        name: name,
        mime: mime,
        thumb: thumb,
      );
}

/// Описать выбранный файл. null — это не фото и не видео или файл пропал.
Future<PickedMedia?> describePicked(String path, {String? name, String? mime}) async {
  final file = File(path);
  if (!await file.exists()) return null;
  final kind = pickedKindOf(name ?? path, mime);
  final bytes = await file.length();
  final shown = name ?? file.uri.pathSegments.last;
  if (kind == ChatPickedKind.photo) {
    var w = 0, h = 0;
    try {
      final s = await imageSizeOf(path);
      w = s.width.round();
      h = s.height.round();
    } catch (e) {
      // HEIC на части телефонов заголовком не читается — размеры придут после
      // перевода в WebP, а пока плитка квадратная.
      debugPrint('describePicked: размеры не прочитались: $e');
    }
    return PickedMedia(path: path, kind: kind, w: w, h: h, bytes: bytes, name: shown, mime: mime ?? '');
  }
  if (kind == ChatPickedKind.video) {
    var w = 0, h = 0, ms = 0;
    var thumb = '';
    try {
      final info = await VideoCompress.getMediaInfo(path);
      final s = orientedSize(info.width ?? 0, info.height ?? 0, info.orientation ?? 0);
      w = s.width.round();
      h = s.height.round();
      ms = (info.duration ?? 0).round();
      thumb = (await VideoCompress.getFileThumbnail(path, quality: 70, position: -1)
              .timeout(const Duration(seconds: 15)))
          .path;
    } catch (e) {
      debugPrint('describePicked: видео не описалось: $e');
    }
    return PickedMedia(
        path: path, kind: kind, w: w, h: h, ms: ms, bytes: bytes, name: shown,
        mime: mime ?? 'video/mp4', thumb: thumb);
  }
  return null;
}

/// Оценка веса всего выбранного после сжатия — подпись «около 9,1 МБ».
int estimateSelectionBytes(List<PickedMedia> items, ChatQuality q) {
  var sum = 0;
  for (final m in items) {
    if (m.isVideo) {
      sum += estimateVideoBytes(Duration(milliseconds: m.ms), q, original: m.bytes);
    } else {
      final est = estimatePhotoBytes(q);
      sum += (m.bytes > 0 && m.bytes < est) ? m.bytes : est;
    }
  }
  return sum;
}
