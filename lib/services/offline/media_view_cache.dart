import 'dart:io' as io;

import 'package:file/file.dart' hide FileSystem;
import 'package:file/local.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Долгоживущий кэш картинок для ГАРАНТИРОВАННОГО офлайн-просмотра.
///
/// Дефолтный кэш `cached_network_image` вытесняет файлы по LRU (~200 объектов /
/// 30 дней), поэтому давно виденное фото офлайн могло показать заглушку. Этот
/// менеджер с большими лимитами практически не вытесняет (потолок задан, чтобы
/// диск не рос бесконечно). Используется в [StorageImage].
///
/// Файлы лежат в [_PersistentFileSystem], а не во временной папке, как у
/// пакета по умолчанию (09.10.2026): её Android и уборщики вроде MIUI чистят
/// сами, и анимации каталога по 1–1,8 МБ качались заново — 86% трафика точки
/// входа.
class OfflineImageCacheManager extends CacheManager with ImageCacheManager {
  static const key = 'offlineImageCacheV1';

  static final OfflineImageCacheManager instance = OfflineImageCacheManager._();

  OfflineImageCacheManager._()
      : super(Config(
          key,
          stalePeriod: const Duration(days: 3650),
          maxNrOfCacheObjects: 5000,
          fileSystem: _PersistentFileSystem(key),
        ));
}

/// Кэш вложений чата: миниатюры, фото целиком, видео и звук из скрепки.
///
/// Свой, а не общий с воспоминаниями: «Память телефона» показывает, сколько
/// занимает чат («Фото чата», «Видео чата», «Песни»), и чистит его отдельно.
/// Срок хранения задаёт человек («неделя / месяц / всегда»), его применяет
/// уборка по дате файла, поэтому сам кэш файлы не устаревает.
class ChatMediaCacheManager extends CacheManager with ImageCacheManager {
  static const key = 'chatMediaV1';

  static final ChatMediaCacheManager instance = ChatMediaCacheManager._();

  ChatMediaCacheManager._()
      : super(Config(
          key,
          stalePeriod: const Duration(days: 3650),
          maxNrOfCacheObjects: 3000,
          fileSystem: _PersistentFileSystem(key),
        ));
}

/// Кэш баннеров профиля, хозяин — `BannerCache`.
///
/// Отдельный от [OfflineImageCacheManager], чтобы лента воспоминаний не
/// вытесняла шапку своими тысячами файлов. Папка та же постоянная.
class BannerCacheManager extends CacheManager {
  static const key = 'bannerCacheV1';

  static final BannerCacheManager instance = BannerCacheManager._();

  BannerCacheManager._()
      : super(Config(
          key,
          // Файл под ссылкой баннера не меняется, уборка по давности не нужна.
          stalePeriod: const Duration(days: 3650),
          // Своя шапка, пара, друзья и прежние баннеры. Сверх потолка первыми
          // уходят те, что дольше всех не открывали.
          maxNrOfCacheObjects: 60,
          fileSystem: _PersistentFileSystem(key),
        ));
}

/// Кэш анимаций сундуков и сезонных сундуков (`ChestArtCaches`).
///
/// Отдельный от [OfflineImageCacheManager] по той же причине, что баннеры:
/// там 5 000 файлов на всё, и лента с каталогом вытесняли телевизор по 3–5 МБ,
/// после чего он качался заново на каждом заходе (обращение 714, 06.12.2026).
/// Файлы под ссылкой не меняются: новый файл сезона — новая ссылка.
class ChestArtCacheManager extends CacheManager {
  static const key = 'chestArtCacheV1';

  static final ChestArtCacheManager instance = ChestArtCacheManager._();

  ChestArtCacheManager._()
      : super(Config(
          key,
          stalePeriod: const Duration(days: 3650),
          // Обычный сундук и сезонные: покой, открытие, петля, стенд по
          // стадиям, занавесы, лёд — около 20 файлов на сезон. Сверх потолка
          // уходят давно не открытые прошлые сезоны.
          maxNrOfCacheObjects: 200,
          fileSystem: _PersistentFileSystem(key),
        ));
}

/// Папка кэша картинок. На Android — `files/offline/<key>`: её система не
/// чистит, а автобэкап её не берёт (`offline` исключён в backup_rules.xml и
/// data_extraction_rules.xml). На iPhone — прежняя Library/Caches: скачиваемое
/// заново Apple велит держать вне резервной копии, а Caches iOS трогает только
/// при нехватке места. Её же меряет пункт «Память телефона»
/// (`storage_usage.dart`).
String imageCacheDirFor({
  required bool android,
  required String temp,
  required String support,
  required String key,
}) =>
    android ? p.join(support, 'offline', key) : p.join(temp, key);

/// Где кэш лежал до 09.10.2026 — во временной папке пакета.
@visibleForTesting
String legacyImageCacheDir({required String temp, required String key}) =>
    p.join(temp, key);

class _PersistentFileSystem implements FileSystem {
  _PersistentFileSystem(this._key) : _dir = _open(_key);

  final String _key;
  final Future<Directory> _dir;

  static Future<Directory> _open(String key) async {
    const fs = LocalFileSystem();
    final temp = (await getTemporaryDirectory()).path;
    final android = io.Platform.isAndroid;
    final support = android ? (await getApplicationSupportDirectory()).path : temp;
    final path = imageCacheDirFor(android: android, temp: temp, support: support, key: key);
    final dir = fs.directory(path);
    if (android && !await dir.exists()) {
      // Уже скачанное переносим, а не качаем заново: обе папки на одном
      // разделе /data, переименование мгновенное. База кэша хранит путь
      // относительно папки, поэтому записи остаются верными.
      final old = fs.directory(legacyImageCacheDir(temp: temp, key: key));
      try {
        if (await old.exists()) {
          await dir.parent.create(recursive: true);
          await old.rename(path);
        }
      } catch (e) {
        debugPrint('image cache: перенос не удался — $e');
      }
    }
    await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<File> createFile(String name) async {
    final dir = await _dir;
    if (!await dir.exists()) await _open(_key);
    return dir.childFile(name);
  }
}
