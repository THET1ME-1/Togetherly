import 'dart:typed_data';

import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/offline/chest_art_cache.dart';

/// Анимации сундуков в своём кэше (06.12.2026, обращение 714).
///
/// Общий кэш картинок держит 5 000 файлов на всё: фото воспоминаний,
/// каталог, подарки. У того, кто много листает, анимации сундука по 3–5 МБ
/// вытеснялись, и зимний телевизор качался заново при каждом заходе — на
/// слабой сети по полминуты «Открываем…».
class _Cache extends Fake implements BaseCacheManager {
  _Cache(this.fs);
  final MemoryFileSystem fs;
  final files = <String, File>{};
  final downloads = <String>[];

  @override
  Future<FileInfo?> getFileFromCache(String key, {bool ignoreMemCache = false}) async {
    final f = files[key];
    return f == null ? null : FileInfo(f, FileSource.Cache, DateTime(2100), key);
  }

  @override
  Future<File> putFile(String url, Uint8List fileBytes,
      {String? key, String? eTag, Duration maxAge = const Duration(days: 30), String fileExtension = 'file'}) async {
    final f = fs.file('/own/${files.length}.$fileExtension')..createSync(recursive: true);
    f.writeAsBytesSync(fileBytes);
    return files[key ?? url] = f;
  }

  @override
  Future<File> getSingleFile(String url, {String? key, Map<String, String>? headers}) async {
    downloads.add(url);
    final f = fs.file('/net/${downloads.length}')..createSync(recursive: true);
    f.writeAsBytesSync([1, 2, 3]);
    return files[url] = f;
  }
}

void main() {
  const url = 'https://togetherly.day/api/files/catalog_items/chest_winter/open_4sj0v7e6t6.webp';
  late MemoryFileSystem fs;
  late _Cache own;
  late _Cache shared;
  late ChestArtCaches caches;

  setUp(() {
    fs = MemoryFileSystem();
    own = _Cache(fs);
    shared = _Cache(fs);
    caches = ChestArtCaches(own: own, shared: shared);
  });

  test('лежит в своём кэше — сеть не трогаем', () async {
    await own.putFile(url, Uint8List.fromList([9]), fileExtension: 'webp');
    final f = await caches.file(url);
    expect(f.readAsBytesSync(), [9]);
    expect(own.downloads, isEmpty);
    expect(shared.downloads, isEmpty);
  });

  test('скачан до переезда в общий кэш — переносится к себе без сети', () async {
    await shared.putFile(url, Uint8List.fromList([7, 7]), fileExtension: 'webp');
    final f = await caches.file(url);
    expect(f.readAsBytesSync(), [7, 7]);
    expect(own.downloads, isEmpty);
    expect(shared.downloads, isEmpty);
    // Следующий заход берёт уже из своего, даже если общий его выбросил.
    shared.files.clear();
    expect((await caches.file(url)).readAsBytesSync(), [7, 7]);
    expect(own.downloads, isEmpty);
  });

  test('нет нигде — качается один раз в свой кэш', () async {
    await caches.file(url);
    await caches.file(url);
    expect(own.downloads, [url]);
    expect(shared.downloads, isEmpty);
  });
}
