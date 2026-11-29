import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/catalog_json.dart';

/// JSON каталога разбирается и пишется вне основного изолята (29.11.2026):
/// на телефоне владельца разбор, слияние и запись каталога занимали главный
/// поток Android по ~200 мс в первые секунды после запуска.
void main() {
  Uint8List page(List<Map<String, dynamic>> items, {int page = 1, int total = 1}) => utf8.encode(
      jsonEncode({'items': items, 'page': page, 'perPage': 500, 'totalItems': items.length, 'totalPages': total}));

  test('страницы ответа → строки каталога, как RecordModel.data', () async {
    final rows = await parseCatalogPages([
      page([
        {'id': 'a', 'kind': 'frame', 'data': {'key': 'x'}},
      ], total: 2),
      page([
        {'id': 'b', 'kind': 'badge', 'enabled': false},
      ], page: 2, total: 2),
    ]);
    expect(rows.map((r) => r['id']), ['a', 'b']);
    expect(rows.first['data'], {'key': 'x'});
    expect(rows.last['enabled'], false);
  });

  test('кэш пишется тут же и читается обратно', () async {
    final dir = await Directory.systemTemp.createTemp('catalog_json');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/c/cache.json';
    await parseCatalogPages([page([{'id': 'a'}])], writeTo: path);
    expect(File('$path.tmp').existsSync(), isFalse);
    final back = await decodeCatalog(File(path).readAsStringSync());
    expect(back, [{'id': 'a'}]);
    await writeCatalogCache(path, [{'id': 'b'}]);
    expect(await decodeCatalog(File(path).readAsStringSync()), [{'id': 'b'}]);
  });

  test('число страниц — по хвосту ответа', () {
    expect(catalogTotalPages(page([], total: 12)), 12);
    expect(catalogTotalPages(utf8.encode('{"items":[]}')), isNull);
    // Кириллица в записях не мешает: хвост читается побайтно.
    expect(catalogTotalPages(page([{'id': 'а', 'name_ru': 'Гирлянда'}], total: 3)), 3);
  });
}
