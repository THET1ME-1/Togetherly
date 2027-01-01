import 'package:pocketbase/pocketbase.dart';

import 'pocketbase_service.dart';

/// Кусок ссылки на файл своего ролика пары: так строка «Недавних» узнаёт,
/// что показывала именно его.
String watchVideoFilePath(String videoId) => '/watch_videos/$videoId/';

/// Одна строчка истории просмотров пары.
class WatchEntry {
  final String id;
  final String url;
  final String kind;
  final String title;
  final String thumb;

  /// На какой секунде остановились; 0 — смотреть с начала.
  final int seconds;

  /// Длина ролика, если плеер её сказал.
  final int length;

  /// Лежит в списке «Что посмотрим» (TOG-126), ещё не смотрели.
  final bool planned;

  /// Место в очереди: меньше — раньше. По умолчанию время добавления в
  /// секундах, поэтому новые встают в конец.
  final double ord;

  /// Когда последний раз трогали запись.
  final DateTime? updated;

  const WatchEntry({
    required this.id,
    required this.url,
    required this.kind,
    required this.title,
    required this.thumb,
    required this.seconds,
    this.length = 0,
    this.planned = false,
    this.ord = 0,
    this.updated,
  });

  factory WatchEntry.fromRecord(RecordModel r) => WatchEntry(
        id: r.id,
        url: (r.data['url'] ?? '').toString(),
        kind: (r.data['kind'] ?? '').toString(),
        title: (r.data['title'] ?? '').toString(),
        thumb: (r.data['thumb'] ?? '').toString(),
        seconds: ((r.data['seconds'] ?? 0) as num).round(),
        length: ((r.data['length'] ?? 0) as num).round(),
        planned: r.data['planned'] == true,
        ord: ((r.data['ord'] ?? 0) as num).toDouble(),
        updated: DateTime.tryParse('${r.data['updated'] ?? ''}'),
      );

  /// Та же запись на другом месте очереди.
  WatchEntry at(double ord) => WatchEntry(
        id: id,
        url: url,
        kind: kind,
        title: title,
        thumb: thumb,
        seconds: seconds,
        length: length,
        planned: planned,
        ord: ord,
        updated: updated,
      );

  /// С какой секунды продолжить. Первая минута и титры не в счёт: оттуда
  /// удобнее начать сначала.
  int get resumeAt =>
      seconds >= 60 && (length <= 0 || seconds < length - 90) ? seconds : 0;

  /// «1:12:03» или «12:03».
  String get resumeLabel {
    final at = resumeAt;
    String two(int n) => n.toString().padLeft(2, '0');
    final tail = '${two(at ~/ 60 % 60)}:${two(at % 60)}';
    return at >= 3600 ? '${at ~/ 3600}:$tail' : '${at ~/ 60}:${two(at % 60)}';
  }

  /// Что показать в ленте, когда площадка не отдала название.
  String get label {
    if (title.isNotEmpty) return title;
    if (url.startsWith('file://')) return url.substring(7);
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ? url : host.replaceFirst('www.', '');
  }
}

/// Очередь по порядку. При равном месте решает адрес, как на странице
/// комнаты (`queue.js`): у обоих порядок обязан совпасть.
List<WatchEntry> queueOf(Iterable<WatchEntry> all) => all.where((e) => e.planned).toList()
  ..sort((a, b) => a.ord != b.ord ? a.ord.compareTo(b.ord) : a.url.compareTo(b.url));

/// Место строки, которую ставят на [to] в очереди [rest] (уже без неё):
/// меняется одно число, остальные строки не переписываются.
double ordAt(List<WatchEntry> rest, int to) {
  if (rest.isEmpty) return DateTime.now().millisecondsSinceEpoch / 1000;
  if (to <= 0) return rest.first.ord - 1;
  if (to >= rest.length) return rest.last.ord + 1;
  return (rest[to - 1].ord + rest[to].ord) / 2;
}

/// Недосмотренное, что стоит предложить: последнее за две недели.
WatchEntry? resumable(List<WatchEntry> all, DateTime now) => all
    .where((e) =>
        !e.planned && e.kind != 'memory' && !e.url.startsWith('file://') && e.resumeAt > 0 && e.updated != null && now.difference(e.updated!) < const Duration(days: 14))
    .firstOrNull;

/// История просмотров: что пара уже включала и на какой секунде остановилась.
///
/// Одна запись на ролик — повторный просмотр обновляет её, а не плодит новую
/// (в базе на это стоит уникальный индекс по паре и ссылке).
class WatchHistoryService {
  WatchHistoryService._();

  static const String _col = 'watch_history';

  static PocketBase get _pb => PocketBaseService.instance.pb;

  /// История пары, свежие сверху, вместе со списком «Что посмотрим»: он живёт
  /// в той же коллекции. null — сервер не ответил, показанное не трогаем.
  static Future<List<WatchEntry>?> all(String groupId, {int limit = 60}) async {
    if (groupId.isEmpty) return const [];
    try {
      final res = await _pb.collection(_col).getList(
            page: 1,
            perPage: limit,
            filter: 'group_id = "$groupId"',
            sort: '-updated',
          );
      return res.items.map(WatchEntry.fromRecord).toList();
    } catch (_) {
      return null;
    }
  }

  /// Положить ролик в «Что посмотрим». Место, где остановились, не теряем.
  static Future<bool> plan({
    required String groupId,
    required String url,
    String title = '',
    String thumb = '',
    double? ord,
  }) =>
      _put(groupId, url, {
        'planned': true,
        'ord': ord ?? DateTime.now().millisecondsSinceEpoch / 1000,
      }, title: title, thumb: thumb);

  /// Очередь пары по порядку; null — сервер не ответил.
  static Future<List<WatchEntry>?> queue(String groupId) async {
    if (groupId.isEmpty) return const [];
    try {
      final res = await _pb.collection(_col).getList(
            page: 1,
            perPage: 100,
            filter: _pb.filter('group_id = {:g} && planned = true', {'g': groupId}),
          );
      return queueOf(res.items.map(WatchEntry.fromRecord));
    } catch (_) {
      return null;
    }
  }

  /// Переставить строку очереди.
  static Future<bool> reorder(String id, double ord) async {
    try {
      await _pb.collection(_col).update(id, body: {'ord': ord});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Убрать из очереди. Начатый ролик остаётся в «Недавних» с местом
  /// остановки, а не начатый стирается: смотреть там нечего. [played] — убрали,
  /// потому что включили: строка нужна «Недавним», какой бы ни была секунда.
  static Future<bool> unplan(String groupId, String url, {bool played = false}) async {
    try {
      final found = await _pb.collection(_col).getList(
            page: 1,
            perPage: 1,
            filter: _pb.filter('group_id = {:g} && url = {:u}', {'g': groupId, 'u': url}),
          );
      final row = found.items.firstOrNull;
      if (row == null) return true;
      if (!played && WatchEntry.fromRecord(row).seconds == 0) return await remove(row.id);
      await _pb.collection(_col).update(row.id, body: {'planned': false});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Докуда досмотрели; [done] — фильм кончился. Начатое из списка уходит.
  static Future<bool> saveProgress({
    required String groupId,
    required String url,
    required int seconds,
    int length = 0,
    bool done = false,
    String title = '',
  }) =>
      _put(groupId, url, {
        'seconds': done ? 0 : seconds,
        if (length > 0) 'length': length,
        'planned': false,
      }, title: title);

  /// Убирает строку из «Недавних». Строки, которой уже нет, тоже нет.
  static Future<bool> remove(String id) async {
    if (id.isEmpty) return false;
    try {
      await _pb.collection(_col).delete(id);
      return true;
    } on ClientException catch (e) {
      return e.statusCode == 404;
    } catch (_) {
      return false;
    }
  }

  /// Убирает из «Недавних» всё, что показывало удалённый свой ролик: ссылка
  /// на его файл ведёт в пустоту.
  static Future<void> forgetVideo(String groupId, String videoId) async {
    if (groupId.isEmpty || videoId.isEmpty) return;
    try {
      final res = await _pb.collection(_col).getList(
            page: 1,
            perPage: 50,
            filter: _pb.filter('group_id = {:g} && url ~ {:u}', {
              'g': groupId,
              'u': watchVideoFilePath(videoId),
            }),
          );
      for (final r in res.items) {
        await remove(r.id);
      }
    } catch (_) {
      // Не вышло сейчас — строка останется в «Недавних», её уберут руками.
    }
  }

  /// Записывает включённый ролик. Если он уже был, обновляет запись —
  /// так лента показывает последние просмотры, а не список дублей.
  static Future<void> remember({
    required String groupId,
    required String url,
    String kind = '',
    String title = '',
    String thumb = '',
  }) async {
    // Секунду не трогаем: ролик включили снова, а место, где встали в прошлый
    // раз, сотрёт только новый просмотр.
    await _put(groupId, url, {if (kind.isNotEmpty) 'kind': kind}, title: title, thumb: thumb);
  }

  /// Одна запись на ссылку: есть — правим, нет — заводим. Пустые название и
  /// обложка старых не затирают: их отдаёт не каждая площадка.
  static Future<bool> _put(
    String groupId,
    String url,
    Map<String, dynamic> fields, {
    String title = '',
    String thumb = '',
  }) async {
    if (groupId.isEmpty || url.isEmpty) return false;
    final body = <String, dynamic>{
      ...fields,
      if (title.isNotEmpty) 'title': title,
      if (thumb.isNotEmpty) 'thumb': thumb,
    };
    Future<bool> edit() async {
      final found = await _pb.collection(_col).getList(
            page: 1,
            perPage: 1,
            filter: _pb.filter('group_id = {:g} && url = {:u}', {'g': groupId, 'u': url}),
          );
      if (found.items.isEmpty) return false;
      await _pb.collection(_col).update(found.items.first.id, body: body);
      return true;
    }

    try {
      if (await edit()) return true;
      try {
        await _pb.collection(_col).create(body: {
          'seconds': 0,
          ...body,
          'group_id': groupId,
          'url': url,
          'added_by': PocketBaseService().userId ?? '',
        });
      } on ClientException catch (e) {
        // Ролик включили оба разом, и партнёр завёл строку между нашим поиском
        // и записью (144 человека за двое суток на 02.01.2027): правим её.
        if (e.statusCode != 400) rethrow;
        return await edit();
      }
      return true;
    } catch (_) {
      // История — вещь необязательная: просмотр важнее, а кто нажимал
      // «добавить», узнаёт об отказе по ответу.
      return false;
    }
  }
}
