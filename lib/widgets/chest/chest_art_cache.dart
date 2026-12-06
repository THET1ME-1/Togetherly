import 'package:file/file.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../../services/offline/media_view_cache.dart';

/// Откуда брать файлы анимаций сундуков (06.12.2026, обращение 714).
///
/// До этого они лежали в общем кэше картинок вместе с фото воспоминаний,
/// каталогом и подарками — 5 000 файлов на всё. У того, кто много листает,
/// анимации по 3–5 МБ вытеснялись первыми, и зимний телевизор качался заново
/// при каждом заходе: на двух палках 4G «Открываем…» висело по полминуты.
///
/// Теперь у них свой кэш ([ChestArtCacheManager]). Файл, скачанный ещё в
/// общий, переносится к себе без сети; качается только то, чего нет нигде.
class ChestArtCaches {
  ChestArtCaches({required this.own, required this.shared});

  /// Кэш, через который сундук берёт файлы в приложении.
  static final ChestArtCaches instance =
      ChestArtCaches(own: ChestArtCacheManager.instance, shared: OfflineImageCacheManager.instance);

  final BaseCacheManager own;
  final BaseCacheManager shared;

  Future<File> file(String url) async {
    final mine = await own.getFileFromCache(url);
    if (mine != null) return mine.file;
    final old = await shared.getFileFromCache(url);
    if (old != null) {
      final bytes = await old.file.readAsBytes();
      final ext = url.split('?').first.split('.').last;
      return own.putFile(url, bytes, key: url, maxAge: const Duration(days: 3650), fileExtension: ext);
    }
    return own.getSingleFile(url);
  }
}
