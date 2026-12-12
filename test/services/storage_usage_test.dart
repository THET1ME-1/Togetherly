import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/offline/storage_usage.dart';

/// Пункт «Память телефона» (02.12.2026). Обращение 689: «как почистить кэш в
/// приложении?» — кнопки не было, на iPhone помогала только переустановка.
/// Тест держит подсчёт размера папок, подписи размера на разных языках и то,
/// что очистка отдаёт освобождённое и обновляет итог для строки раздела.
void main() {
  group('размер папок', () {
    late Directory root;

    setUp(() => root = Directory.systemTemp.createTempSync('storage_usage'));
    tearDown(() => root.deleteSync(recursive: true));

    test('считает файлы во вложенных папках, нет папки — ноль', () {
      final a = Directory('${root.path}/a')..createSync();
      final b = Directory('${root.path}/a/b')..createSync();
      File('${a.path}/one').writeAsBytesSync(List.filled(1000, 1));
      File('${b.path}/two').writeAsBytesSync(List.filled(234, 1));
      final other = Directory('${root.path}/other')..createSync();
      File('${other.path}/three').writeAsBytesSync(List.filled(66, 1));

      expect(folderBytes([a.path, other.path, '${root.path}/missing']), 1300);
    });

    test('одна папка, названная дважды, не считается дважды', () {
      File('${root.path}/one').writeAsBytesSync(List.filled(500, 1));
      expect(folderBytes([root.path, root.path]), 500);
    });
  });

  group('подпись размера', () {
    test('русский: запятая, одна цифра после неё до десяти единиц', () {
      expect(storageSizeLabel(0, 'ru'), '0 Б');
      expect(storageSizeLabel(900, 'ru'), '900 Б');
      expect(storageSizeLabel(1536, 'ru'), '1,5 КБ');
      expect(storageSizeLabel(8 * 1024 * 1024 + 512 * 1024, 'ru'), '8,5 МБ');
      expect(storageSizeLabel(312 * 1024 * 1024, 'ru'), '312 МБ');
      expect(storageSizeLabel(1503238553, 'ru'), '1,4 ГБ');
    });

    test('английский и китайский с точкой, французский в октетах', () {
      expect(storageSizeLabel(1536, 'en'), '1.5 KB');
      expect(storageSizeLabel(1503238553, 'zh'), '1.4 GB');
      expect(storageSizeLabel(312 * 1024 * 1024, 'fr'), '312 Mo');
      expect(storageSizeLabel(1536, 'de'), '1,5 KB');
    });

    test('ровное число без лишнего нуля после запятой', () {
      expect(storageSizeLabel(2 * 1024 * 1024, 'ru'), '2 МБ');
    });
  });

  group('чат по видам', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('chat_breakdown'));
    tearDown(() => root.deleteSync(recursive: true));

    test('фото, видео, песни — по расширению в кэше; файлы — своя папка', () {
      final cache = Directory('${root.path}/cache')..createSync();
      File('${cache.path}/a.webp').writeAsBytesSync(List.filled(100, 1));
      File('${cache.path}/b.jpg').writeAsBytesSync(List.filled(50, 1));
      File('${cache.path}/c.mp4').writeAsBytesSync(List.filled(300, 1));
      File('${cache.path}/d.m4a').writeAsBytesSync(List.filled(40, 1));
      File('${cache.path}/e.file').writeAsBytesSync(List.filled(5, 1));
      final files = Directory('${root.path}/chat_files/x')..createSync(recursive: true);
      File('${files.path}/doc.pdf').writeAsBytesSync(List.filled(70, 1));
      // Песня, открытая как файл, — всё равно «Файлы»: это скачанное для открытия.
      File('${files.path}/song.mp3').writeAsBytesSync(List.filled(30, 1));

      final b = chatBreakdownOf([cache.path], ['${root.path}/chat_files', '${root.path}/missing']);
      expect((b.photos, b.videos, b.songs, b.files), (155, 300, 40, 100));
      expect(b.total, 595);
    });
  });

  group('очистка', () {
    test('отдаёт освобождённое, итог раздела обновляется', () async {
      final sizes = {StorageBucket.pictures: 300, StorageBucket.media: 200, StorageBucket.chat: 0};
      final cleared = <StorageBucket>[];
      final usage = StorageUsage(
        measureBucket: (bucket) async => sizes[bucket]!,
        clearBucket: (bucket) async {
          cleared.add(bucket);
          sizes[bucket] = 20;
        },
      );

      expect(await usage.measure(), {
        StorageBucket.pictures: 300,
        StorageBucket.media: 200,
        StorageBucket.chat: 0,
      });
      expect(usage.total.value, 500);

      expect(await usage.clear([StorageBucket.pictures]), 280);
      expect(cleared, [StorageBucket.pictures]);
      expect(usage.total.value, 220);

      // Пустая часть после очистки — 20 (заглушка), освобождённого у неё нет.
      expect(await usage.clear(StorageBucket.values), 180);
      expect(usage.total.value, 60);
    });

    test('сбой очистки одной части не мешает другой', () async {
      final sizes = {StorageBucket.pictures: 300, StorageBucket.media: 200, StorageBucket.chat: 0};
      final usage = StorageUsage(
        measureBucket: (bucket) async => sizes[bucket]!,
        clearBucket: (bucket) async {
          if (bucket == StorageBucket.pictures) throw StateError('занято');
          sizes[bucket] = 0;
        },
      );

      expect(await usage.clear(StorageBucket.values), 200);
      expect(usage.total.value, 300);
    });
  });
}
