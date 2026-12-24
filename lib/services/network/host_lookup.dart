import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Поиск адреса сервера по имени, общий на все соединения движка.
///
/// Обычный поиск (`getaddrinfo`) занимает рабочий поток Dart и без ответа сети
/// висит до минуты. Потоков немногим больше тридцати, и в той же очереди стоят
/// чтение файлов и открытие базы. Каждое соединение искало адрес само, и
/// десяток картинок занимал все потоки: сохранённые фото не показывались, а
/// запуск замирал на заставке, хотя всё лежало на телефоне (24.12.2026).
///
/// Здесь на одно имя идёт один поиск, сколько бы соединений его ни ждало,
/// чужих имён сразу ищется не больше [parallel], а адреса наших имён помнятся
/// между запусками: молчит поиск — идём по прошлому.
class HostLookup {
  HostLookup({
    Future<List<InternetAddress>> Function(String host)? resolve,
    Future<Map<String, String>> Function()? load,
    Future<void> Function(Map<String, String> known)? save,
    this.remember = const {},
    this.parallel = 4,
    this.fresh = const Duration(seconds: 30),
    this.patience = const Duration(seconds: 2),
    this.giveUp = const Duration(seconds: 15),
    DateTime Function()? now,
  })  : _resolve = resolve ?? InternetAddress.lookup,
        _load = load ?? _loadFromPrefs,
        _save = save ?? _saveToPrefs,
        _now = now ?? DateTime.now;

  static const prefsKey = 'known_hosts_v1';

  final Future<List<InternetAddress>> Function(String host) _resolve;
  final Future<Map<String, String>> Function() _load;
  final Future<void> Function(Map<String, String> known) _save;
  final DateTime Function() _now;

  /// Наши имена: их адреса помним между запусками и ищем вне очереди —
  /// зависшие чужие не должны задерживать связь с сервером.
  final Set<String> remember;

  /// Сколько потоков может занять поиск чужих имён.
  final int parallel;

  /// Столько найденный адрес берётся без нового поиска: обход и прокси
  /// переключаются записью DNS, долго держать его нельзя.
  final Duration fresh;

  /// Столько ждём поиска, когда прошлый адрес известен.
  final Duration patience;

  /// Столько ждём, когда не известен.
  final Duration giveUp;

  final Map<String, List<InternetAddress>> _known = {};
  final Map<String, DateTime> _foundAt = {};
  final Map<String, Completer<List<InternetAddress>>> _pending = {};
  final Queue<String> _queue = Queue();
  int _running = 0;

  /// Поднять адреса прошлого запуска.
  Future<void> load() async {
    try {
      (await _load()).forEach((host, list) {
        final found = [for (final a in list.split(',')) ?InternetAddress.tryParse(a)];
        if (found.isNotEmpty) _known.putIfAbsent(host, () => found);
      });
    } catch (_) {
      // Не прочиталось — найдём заново.
    }
  }

  Future<List<InternetAddress>> find(String host) async {
    final ready = InternetAddress.tryParse(host);
    if (ready != null) return [ready];
    final at = _foundAt[host];
    final known = _known[host];
    if (known != null && at != null && _now().difference(at) < fresh) return known;
    final search = _search(host);
    try {
      return await search.timeout(known == null ? giveUp : patience);
    } catch (_) {
      if (known != null) return known;
      throw SocketException('адрес $host не нашёлся');
    }
  }

  /// По этому адресу не открылось: следующее соединение ищет его заново.
  void failed(String host) => _foundAt.remove(host);

  Future<List<InternetAddress>> _search(String host) {
    final running = _pending[host];
    if (running != null) return running.future;
    final c = _pending[host] = Completer();
    // Ждать его могут уже перестать: ошибка никому не нужна.
    c.future.ignore();
    if (remember.contains(host)) {
      unawaited(_ask(host));
    } else {
      _queue.add(host);
      _next();
    }
    return c.future;
  }

  void _next() {
    while (_running < parallel && _queue.isNotEmpty) {
      _running++;
      _ask(_queue.removeFirst()).whenComplete(() {
        _running--;
        _next();
      });
    }
  }

  Future<void> _ask(String host) async {
    final c = _pending[host]!;
    try {
      final found = await _resolve(host);
      if (found.isEmpty) throw SocketException('у $host нет адреса');
      _known[host] = found;
      _foundAt[host] = _now();
      if (remember.contains(host)) _keep();
      _pending.remove(host);
      c.complete(found);
    } catch (e, s) {
      _pending.remove(host);
      c.completeError(e, s);
    }
  }

  void _keep() {
    unawaited(_save({
      for (final MapEntry(:key, :value) in _known.entries)
        if (remember.contains(key)) key: value.map((a) => a.address).join(','),
    }).catchError((_) {}));
  }

  static Future<Map<String, String>> _loadFromPrefs() async {
    final list = (await SharedPreferences.getInstance()).getStringList(prefsKey) ?? const [];
    return {
      for (final row in list)
        if (row.split('=') case [final host, final addresses]) host: addresses,
    };
  }

  static Future<void> _saveToPrefs(Map<String, String> known) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(prefsKey, [for (final e in known.entries) '${e.key}=${e.value}']);
  }
}
