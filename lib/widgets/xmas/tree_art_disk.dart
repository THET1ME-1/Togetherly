import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Нарисованные слои стоящей ёлки, сохранённые на телефоне.
///
/// Растр шести слоёв идёт в том же потоке, что и кадры экрана: первое
/// появление ёлки на главной держало кадр до трети секунды, и так каждый вход.
/// Файл рисуется один раз, дальше его разжимает фоновый поток.
class XtTreeArtDisk {
  XtTreeArtDisk._();

  /// Меняется вместе с рисунком ёлки. Сторож — `xmas_tree_bounds_test.dart`.
  static const int version = 1;

  @visibleForTesting
  static Future<Directory> Function() root = getApplicationSupportDirectory;

  static Future<Directory>? _dir;
  static Future<Directory> _folder() => _dir ??= () async {
        final base = await root();
        final dir = Directory('${base.path}/xmas_tree/v$version');
        if (!await dir.exists()) {
          // Прежние версии рисунка больше никто не возьмёт.
          final parent = dir.parent;
          if (await parent.exists()) await parent.delete(recursive: true);
          await dir.create(recursive: true);
        }
        return dir;
      }();

  @visibleForTesting
  static void debugReset(Future<Directory> Function() at) {
    root = at;
    _dir = null;
  }

  static String _name(String key) => '${key.replaceAll('|', '_').replaceAll('+', '-')}.png';

  static Future<bool> has(String key) async {
    try {
      return await File('${(await _folder()).path}/${_name(key)}').exists();
    } catch (_) {
      return false;
    }
  }

  /// Слой с диска или null: нет, не дочитался, другого размера.
  static Future<ui.Image?> read(String key, int width, int height) async {
    try {
      final file = File('${(await _folder()).path}/${_name(key)}');
      if (!await file.exists()) return null;
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      if (image.width == width && image.height == height) return image;
      image.dispose();
      return null;
    } catch (e) {
      debugPrint('XtTreeArtDisk: слой $key не прочитан — $e');
      return null;
    }
  }

  /// Сохранить слой. Пишется рядом и переименовывается: оборванная запись не
  /// оставит половину картинки.
  static Future<void> write(String key, ui.Image image) async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final path = '${(await _folder()).path}/${_name(key)}';
      final part = await File('$path.part').writeAsBytes(data.buffer.asUint8List(), flush: true);
      await part.rename(path);
    } catch (e) {
      debugPrint('XtTreeArtDisk: слой $key не сохранён — $e');
    }
  }
}
