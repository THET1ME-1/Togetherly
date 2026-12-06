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

/// Сколько страниц у ответа списка PocketBase — по краям тела, без разбора
/// всего ответа.
///
/// Сам PocketBase пишет записи первыми, а числа последними:
/// `{"items":[…],"page":1,"perPage":500,"totalItems":…,"totalPages":N}`.
/// hotpath с 01.12.2026 переставляет числа вперёд (`meta_first`), потому что
/// 1.45.0 искала только в начале и не находила. Ищем в обоих местах: в начале
/// — до `"items"`, в конце — только если после числа идут одни числовые поля
/// ответа и закрывающая скобка. Внутри записей то же слово числом не считается.
/// null — не нашлось.
int? catalogTotalPages(Uint8List body) {
  const edge = 256;
  final head = latin1.decode(Uint8List.sublistView(body, 0, body.length < edge ? body.length : edge));
  final items = head.indexOf('"items"');
  final m = RegExp(r'"totalPages"\s*:\s*(\d+)').firstMatch(items < 0 ? head : head.substring(0, items));
  if (m != null) return int.parse(m.group(1)!);
  final tail = latin1.decode(Uint8List.sublistView(body, body.length < edge ? 0 : body.length - edge));
  final t = RegExp(r'"totalPages"\s*:\s*(\d+)((?:\s*,\s*"\w+"\s*:\s*-?\d+)*)\s*\}\s*$').firstMatch(tail);
  return t == null ? null : int.parse(t.group(1)!);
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

/// Дописать строки [added] в кэш-файл поверх прежних с тем же id — в фоновом
/// изоляте. Основной отдаёт только новые строки: весь каталог (7 тысяч
/// записей) ушёл бы в изолят копией, а копирование идёт в основном.
/// Файла нет или он битый — кэш из одних [added].
Future<void> mergeCatalogCache(String path, List<Map<String, dynamic>> added) {
  return Isolate.run(() {
    final file = File(path);
    var rows = const <dynamic>[];
    try {
      if (file.existsSync()) rows = jsonDecode(file.readAsStringSync()) as List<dynamic>;
    } catch (_) {}
    final got = {for (final a in added) a['id']};
    _write(path, jsonEncode([
      for (final r in rows)
        if (r is! Map || !got.contains(r['id'])) r,
      ...added,
    ]));
  });
}

void _write(String path, String json) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  // Своё имя временного файла на каждую запись: обновление каталога и запись
  // после догрузки идут в разных изолятах и могут совпасть по времени.
  final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}-${Isolate.current.hashCode}.tmp');
  tmp.writeAsStringSync(json, flush: true);
  tmp.renameSync(path);
}
