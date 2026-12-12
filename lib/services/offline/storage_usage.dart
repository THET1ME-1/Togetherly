import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'media_file_cache.dart';
import 'media_view_cache.dart';

/// Что приложение держит на телефоне и что из этого можно стереть.
///
/// Пункт «Память телефона» в настройках (02.12.2026). Обращение 689: «как
/// почистить память, кэш в приложении?» — кнопки не было, на iPhone помогала
/// только переустановка. Кэш картинок держит до 5000 файлов на десять лет
/// (`media_view_cache.dart`), у активной пары это гигабайт и больше, и человек
/// видит его в «Хранилище iPhone», а сделать ничего не может.
///
/// Стирается только то, что скачается заново: картинки и медиа из сети.
/// Переписка, воспоминания и очередь отправки живут в зашифрованной базе
/// (`local_store.dart`) — их здесь нет, иначе без сети человек потерял бы
/// неотправленное.
enum StorageBucket {
  /// Фото воспоминаний, аватарки, баннеры, картинки каталога.
  pictures,

  /// Ролики воспоминаний и голосовые.
  media,

  /// Медиа чата: свой кэш вложений (фото, видео, песни), скачанные для
  /// открытия файлы (`cache/chat_files`) и снимки карт мест (`map_snaps`).
  chat,
}

/// Чат по видам — карточка «Память телефона» (экран 10 макета).
class ChatStorageBreakdown {
  const ChatStorageBreakdown({this.photos = 0, this.videos = 0, this.files = 0, this.songs = 0});
  final int photos;
  final int videos;
  final int files;
  final int songs;
  int get total => photos + videos + files + songs;
}

const _videoExts = {'mp4', 'mov', 'm4v', 'webm', '3gp', 'mkv'};
const _audioExts = {'mp3', 'm4a', 'aac', 'ogg', 'oga', 'opus', 'wav', 'flac'};

/// Разложить кэш чата по видам: в кэше вложений — по расширению файла
/// (что не видео и не звук — картинка: миниатюры, фото, снимки карт),
/// всё в папках файлов — «Файлы».
ChatStorageBreakdown chatBreakdownOf(List<String> mediaDirs, List<String> fileDirs) {
  var photos = 0, videos = 0, songs = 0;
  for (final path in {for (final d in mediaDirs) p.normalize(d)}) {
    final dir = Directory(path);
    if (!dir.existsSync()) continue;
    for (final e in dir.listSync(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      int size;
      try {
        size = e.lengthSync();
      } on FileSystemException {
        continue;
      }
      final ext = p.extension(e.path).replaceFirst('.', '').toLowerCase();
      if (_videoExts.contains(ext)) {
        videos += size;
      } else if (_audioExts.contains(ext)) {
        songs += size;
      } else {
        photos += size;
      }
    }
  }
  return ChatStorageBreakdown(photos: photos, videos: videos, songs: songs, files: folderBytes(fileDirs));
}

class StorageUsage {
  StorageUsage({
    required Future<int> Function(StorageBucket bucket) measureBucket,
    required Future<void> Function(StorageBucket bucket) clearBucket,
  })  : _measureBucket = measureBucket,
        _clearBucket = clearBucket;

  final Future<int> Function(StorageBucket bucket) _measureBucket;
  final Future<void> Function(StorageBucket bucket) _clearBucket;

  static StorageUsage _instance = StorageUsage(
    measureBucket: _measureOnDisk,
    clearBucket: _clearOnDisk,
  );

  static StorageUsage get instance => _instance;

  @visibleForTesting
  static set instance(StorageUsage value) => _instance = value;

  /// Последний подсчитанный итог, байты; null — ещё не считали. Строка
  /// раздела «Данные» слушает его и обновляется после очистки на экране
  /// памяти, не пересчитывая папки сама.
  final ValueNotifier<int?> total = ValueNotifier(null);

  final Map<StorageBucket, int> _last = {};

  /// Размер каждой части, байты.
  Future<Map<StorageBucket, int>> measure() async {
    final sizes = {
      for (final bucket in StorageBucket.values)
        bucket: await _safeMeasure(bucket),
    };
    _last
      ..clear()
      ..addAll(sizes);
    total.value = sizes.values.fold<int>(0, (sum, size) => sum + size);
    return sizes;
  }

  /// Стирает части и отдаёт, сколько байт освободилось.
  ///
  /// Сбой одной части не останавливает остальные: занятый файл на Android
  /// не повод оставить нетронутыми голосовые.
  Future<int> clear(Iterable<StorageBucket> buckets) async {
    var freed = 0;
    for (final bucket in buckets) {
      final before = _last[bucket] ?? await _safeMeasure(bucket);
      try {
        await _clearBucket(bucket);
      } catch (e) {
        debugPrint('StorageUsage: $bucket не очистился — $e');
      }
      final after = await _safeMeasure(bucket);
      _last[bucket] = after;
      if (before > after) freed += before - after;
    }
    total.value = _last.values.fold<int>(0, (sum, size) => sum + size);
    return freed;
  }

  Future<int> _safeMeasure(StorageBucket bucket) async {
    try {
      return await _measureBucket(bucket);
    } catch (e) {
      debugPrint('StorageUsage: $bucket не посчитался — $e');
      return 0;
    }
  }

  // Папки кэшей. Картинки на Android лежат в постоянной папке
  // (`imageCacheDirFor`), остальное — во временной, куда кладёт пакет.
  static Future<String Function(String key)> _persistent() async {
    final temp = (await getTemporaryDirectory()).path;
    final android = Platform.isAndroid;
    final support = android ? (await getApplicationSupportDirectory()).path : temp;
    return (key) => imageCacheDirFor(android: android, temp: temp, support: support, key: key);
  }

  /// Папки чата: кэш вложений и папки файлов. По ним же «Хранить на
  /// телефоне» стирает старое (все, кто читает кэш, проверяют, что файл есть).
  static Future<({List<String> media, List<String> files})> chatDirs() => _chatDirs();

  static Future<({List<String> media, List<String> files})> _chatDirs() async {
    final temp = (await getTemporaryDirectory()).path;
    final persistent = await _persistent();
    return (
      media: [persistent(ChatMediaCacheManager.key), p.join(temp, 'map_snaps')],
      files: [p.join(temp, 'chat_files')],
    );
  }

  /// Чат по видам для карточки «Память телефона».
  Future<ChatStorageBreakdown> chatBreakdown() async {
    if (_debugBreakdown != null) return _debugBreakdown!;
    try {
      final dirs = await _chatDirs();
      return await Isolate.run(() => chatBreakdownOf(dirs.media, dirs.files));
    } catch (e) {
      debugPrint('StorageUsage: чат не разложился — $e');
      return const ChatStorageBreakdown();
    }
  }

  /// Подмена разбивки чата в тестах.
  @visibleForTesting
  ChatStorageBreakdown? _debugBreakdown;
  @visibleForTesting
  set debugBreakdown(ChatStorageBreakdown? b) => _debugBreakdown = b;

  static Future<List<String>> _dirsOf(StorageBucket bucket) async {
    final temp = (await getTemporaryDirectory()).path;
    switch (bucket) {
      case StorageBucket.pictures:
        final persistent = await _persistent();
        return [
          persistent(OfflineImageCacheManager.key),
          persistent(BannerCacheManager.key),
          persistent(ChestArtCacheManager.key),
          p.join(temp, DefaultCacheManager.key),
        ];
      case StorageBucket.media:
        return [p.join(temp, OfflineMediaCacheManager.key)];
      case StorageBucket.chat:
        final dirs = await _chatDirs();
        return [...dirs.media, ...dirs.files];
    }
  }

  // Обход тысяч файлов — в фоновом изоляте, чтобы экран не дёргался.
  static Future<int> _measureOnDisk(StorageBucket bucket) async {
    final dirs = await _dirsOf(bucket);
    return Isolate.run(() => folderBytes(dirs));
  }

  // Стирает пакет кэша сам: и файлы, и свою базу записей. Удалить одни
  // файлы нельзя — база осталась бы с записями на пустые места.
  static Future<void> _clearOnDisk(StorageBucket bucket) async {
    switch (bucket) {
      case StorageBucket.pictures:
        await OfflineImageCacheManager.instance.emptyCache();
        await BannerCacheManager.instance.emptyCache();
        await ChestArtCacheManager.instance.emptyCache();
        await DefaultCacheManager().emptyCache();
      case StorageBucket.media:
        await OfflineMediaCacheManager.instance.emptyCache();
      case StorageBucket.chat:
        // Кэш вложений — пакетом (файлы и база записей), папки файлов и
        // снимков карт — целиком. Неотправленные файлы лежат в другой
        // (`chat_outbox`) и не трогаются.
        await ChatMediaCacheManager.instance.emptyCache();
        final temp = (await getTemporaryDirectory()).path;
        for (final name in ['chat_files', 'map_snaps']) {
          final dir = Directory(p.join(temp, name));
          if (await dir.exists()) await dir.delete(recursive: true);
        }
    }
  }
}

/// Сумма размеров файлов в папках со всеми вложенными. Нет папки — ноль,
/// одна папка дважды считается один раз.
int folderBytes(List<String> dirs) {
  var sum = 0;
  for (final path in {for (final dir in dirs) p.normalize(dir)}) {
    final dir = Directory(path);
    if (!dir.existsSync()) continue;
    try {
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            sum += entity.lengthSync();
          } on FileSystemException {
            // Файл удалили между списком и замером — пропускаем.
          }
        }
      }
    } on FileSystemException catch (e) {
      debugPrint('folderBytes: $path не прочитана — $e');
    }
  }
  return sum;
}

// Единицы по языкам: французы считают в октетах.
const Map<String, List<String>> _units = {
  'ru': ['Б', 'КБ', 'МБ', 'ГБ'],
  'uk': ['Б', 'КБ', 'МБ', 'ГБ'],
  'fr': ['o', 'Ko', 'Mo', 'Go'],
};
const List<String> _latinUnits = ['B', 'KB', 'MB', 'GB'];

/// Размер для человека: «312 МБ», «1,4 ГБ». До десяти единиц — одна цифра
/// после запятой, дальше целые; запятая или точка — по языку.
String storageSizeLabel(int bytes, String lang) {
  final units = _units[lang] ?? _latinUnits;
  var value = bytes.toDouble();
  var step = 0;
  while (value >= 1024 && step < units.length - 1) {
    value /= 1024;
    step++;
  }
  String number;
  if (step == 0 || value >= 10) {
    number = value.round().toString();
  } else {
    final rounded = (value * 10).round() / 10;
    number = rounded == rounded.roundToDouble()
        ? rounded.round().toString()
        : rounded.toStringAsFixed(1);
    if (lang != 'en' && lang != 'zh') number = number.replaceAll('.', ',');
  }
  return '$number ${units[step]}';
}
