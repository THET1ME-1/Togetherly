import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

/// JSON каталога — вне основного изолята (29.11.2026).
///
/// Выборочный профиль запуска на телефоне владельца: в первые 7 секунд
/// разбор, слияние и запись каталога (5,6 тысячи записей, 2,5 МБ) занимали
/// основной изолят по ~200 мс. В этой версии Flutter код Dart работает на
/// главном потоке Android, а через него приходит сигнал кадра: пока
/// основной изолят разбирает JSON, кадры не начинаются, и главная дёргается
/// первые секунды после каждого запуска.
///
/// Здесь разбор и запись идут в фоновом изоляте (`Isolate.run`); готовый
/// список возвращается через выход изолята, без копирования.

/// Строки каталога из кэша-файла (JSON-массив).
Future<List<dynamic>> decodeCatalog(String raw) => Isolate.run(() => jsonDecode(raw) as List<dynamic>);

/// Сколько страниц у ответа списка PocketBase — по хвосту тела (PocketBase
/// пишет `"totalPages":N` последним), без разбора и раскодирования всего
/// ответа. null — не нашлось.
int? catalogTotalPages(Uint8List body) {
  final from = body.length > 256 ? body.length - 256 : 0;
  final tail = latin1.decode(Uint8List.sublistView(body, from));
  final m = RegExp(r'"totalPages"\s*:\s*(\d+)').firstMatch(tail);
  return m == null ? null : int.parse(m.group(1)!);
}

/// Записи из страниц ответа PocketBase (тела байтами, как пришли) — строки
/// каталога в том же виде, что `RecordModel.data` (запись целиком, с `id`).
/// Если задан [writeTo], там же пишется кэш (через временный файл: оборванная
/// запись не оставит битый кэш).
Future<List<Map<String, dynamic>>> parseCatalogPages(List<Uint8List> pages, {String? writeTo}) {
  return Isolate.run(() {
    final rows = <Map<String, dynamic>>[
      for (final page in pages)
        for (final item in ((jsonDecode(utf8.decode(page)) as Map<String, dynamic>)['items'] as List? ?? const []))
          (item as Map).cast<String, dynamic>(),
    ];
    if (writeTo != null) _write(writeTo, jsonEncode(rows));
    return rows;
  });
}

/// Записать кэш каталога в фоновом изоляте.
Future<void> writeCatalogCache(String path, List<dynamic> rows) => Isolate.run(() => _write(path, jsonEncode(rows)));

void _write(String path, String json) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  final tmp = File('$path.tmp');
  tmp.writeAsStringSync(json, flush: true);
  tmp.renameSync(path);
}
