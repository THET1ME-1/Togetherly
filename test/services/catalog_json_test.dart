import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/catalog_json.dart';

/// JSON каталога разбирается и пишется вне основного изолята (29.11.2026):
/// на телефоне владельца разбор, слияние и запись каталога занимали главный
/// поток Android по ~200 мс в первые секунды после запуска.
void main() {
  // Порядок полей как у PocketBase: число страниц в начале, записи после
  // (ответ сервера 29.11.2026: `{"page":1,"perPage":500,"totalItems":7356,
  // "totalPages":15,"items":[…`). Первая версия искала число в хвосте, не
  // находила и брала одну страницу — 500 записей из 7356.
  Uint8List page(List<Map<String, dynamic>> items, {int page = 1, int total = 1}) => utf8.encode(
      jsonEncode({'page': page, 'perPage': 500, 'totalItems': items.length, 'totalPages': total, 'items': items}));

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
    expect(Directory('${dir.path}/c').listSync().where((f) => f.path.endsWith('.tmp')), isEmpty);
    final back = await decodeCatalog(File(path).readAsStringSync());
    expect(back, [{'id': 'a'}]);
  });

  test('догрузка ложится в кэш поверх строк с тем же id', () async {
    final dir = await Directory.systemTemp.createTemp('catalog_json');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/cache.json';
    await mergeCatalogCache(path, [{'id': 'a', 'v': 1}]);
    expect(await decodeCatalog(File(path).readAsStringSync()), [{'id': 'a', 'v': 1}]);
    await parseCatalogPages([page([{'id': 'a', 'v': 1}, {'id': 'b'}])], writeTo: path);
    await mergeCatalogCache(path, [{'id': 'a', 'v': 2}, {'id': 'c'}]);
    expect(await decodeCatalog(File(path).readAsStringSync()), [{'id': 'b'}, {'id': 'a', 'v': 2}, {'id': 'c'}]);
    // Битый файл не роняет запись: остаются новые строки.
    File(path).writeAsStringSync('{оборвано');
    await mergeCatalogCache(path, [{'id': 'd'}]);
    expect(await decodeCatalog(File(path).readAsStringSync()), [{'id': 'd'}]);
  });

  test('число страниц — по началу ответа', () {
    expect(catalogTotalPages(page([], total: 12)), 12);
    expect(catalogTotalPages(utf8.encode('{"items":[]}')), isNull);
    // Кириллица в записях не мешает: начало читается побайтно.
    expect(catalogTotalPages(page([{'id': 'а', 'name_ru': 'Гирлянда'}], total: 3)), 3);
    // Длинный ответ: число страниц только в начале, хвост — записи.
    final long = page([for (var i = 0; i < 500; i++) {'id': 'r$i', 'data': {'totalPages': 1}}], total: 15);
    expect(catalogTotalPages(long), 15);
  });

  // Настоящий PocketBase пишет записи первыми, а числа — последними:
  // `{"items":[…],"page":1,"perPage":500,"totalItems":7423,"totalPages":15}`.
  // 1.45.0 (278) искала число только в первых 256 байтах, не находила, и
  // `refresh` каталога падал всегда (01.12.2026, починено сервером
  // перестановкой `meta_first` в hotpath). Сборка обязана находить число и в
  // хвосте — иначе снять перестановку с сервера нельзя никогда.
  Uint8List pbOrder(List<Map<String, dynamic>> items, {int total = 1}) => utf8.encode(
      '{"items":${jsonEncode(items)},"page":1,"perPage":500,"totalItems":${items.length},"totalPages":$total}');

  test('число страниц — и в хвосте ответа, как пишет PocketBase', () {
    final long = pbOrder([for (var i = 0; i < 500; i++) {'id': 'r$i', 'data': {'totalPages': 1}}], total: 15);
    expect(catalogTotalPages(long), 15);
    expect(catalogTotalPages(pbOrder([], total: 4)), 4);
    // Слово в последней записи не путается с числом ответа.
    expect(catalogTotalPages(pbOrder([{'id': 'x', 'totalPages': 99}], total: 2)), 2);
    // Без числа совсем — null, а не число из записей.
    expect(catalogTotalPages(utf8.encode('{"items":[{"totalPages":7}]}')), isNull);
  });
}
