import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/launch_splash.dart';
import '../models/season_marks.dart';

/// Заставка с уже разжатыми картинками: её и играет оверлей при запуске.
class LaunchSplashReady {
  const LaunchSplashReady(this.splash, this.images);

  final LaunchSplash splash;
  final Map<String, ui.Image> images;
}

/// Выбранная заставка при запуске и её файлы на диске.
///
/// Играет заставка только с диска: при запуске сети ждать нельзя, а пока
/// выбранная не скачалась, приложение запускается как раньше. Выбор живёт на
/// телефоне (как вид чата), на аккаунт не уезжает.
class LaunchSplashService extends ChangeNotifier {
  LaunchSplashService._();

  static final LaunchSplashService instance = LaunchSplashService._();

  static const String prefsKey = 'launch_splash';

  /// Папка заставок; тест подменяет её временной.
  @visibleForTesting
  static Future<Directory> Function() rootDir =
      () async => Directory('${(await getApplicationSupportDirectory()).path}/launch_splash');

  /// Загрузка файла; null — не вышло. Тест подменяет её.
  @visibleForTesting
  static Future<List<int>?> Function(String url) fetch = _fetch;

  String _selected = '';
  bool _loaded = false;
  final Map<String, Future<bool>> _downloads = {};

  /// Ключ выбранной заставки, '' — без заставки.
  String get selected => _selected;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _selected = prefs.getString(prefsKey) ?? '';
      _loaded = true;
    } catch (e) {
      // Настройки не открылись: считаем, что заставки нет.
      debugPrint('LaunchSplash: не прочитать выбор: $e');
    }
  }

  /// Выбрать заставку (null — без заставки) и скачать её. Чужие папки
  /// удаляются: на телефоне лежит только выбранная.
  Future<bool> select(LaunchSplash? splash) async {
    await load();
    _selected = splash?.key ?? '';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, _selected);
    notifyListeners();
    await _dropAllBut(_selected);
    if (splash == null) return true;
    return ensureDownloaded(splash);
  }

  /// Кладёт файлы заставки на диск. Лежащее уже не качает; новая выкладка
  /// той же заставки приходит с новыми именами файлов и качается заново.
  Future<bool> ensureDownloaded(LaunchSplash splash) {
    final running = _downloads[splash.key];
    if (running != null) return running;
    final job = _download(splash);
    _downloads[splash.key] = job;
    job.whenComplete(() {
      _downloads.remove(splash.key);
    });
    return job;
  }

  Future<bool> _download(LaunchSplash splash) async {
    final dir = Directory('${(await rootDir()).path}/${splash.key}');
    try {
      await dir.create(recursive: true);
      final local = <String, String>{};
      for (final name in splash.fileNames) {
        final url = splash.files[name]!;
        final file = File('${dir.path}/${_fileName(url, name)}');
        if (!file.existsSync() || file.lengthSync() == 0) {
          final bytes = await fetch(url);
          if (bytes == null || bytes.isEmpty) return false;
          // Сперва во временный файл: оборванная запись не выдаст себя за
          // готовую картинку.
          final part = File('${file.path}.part');
          await part.writeAsBytes(bytes, flush: true);
          await part.rename(file.path);
        }
        local[name] = file.path;
      }
      // Описание ложится последним: есть оно — значит, все файлы на месте.
      await File('${dir.path}/splash.json').writeAsString(jsonEncode(splash.withFiles(local).toJson()));
      _dropStale(dir, local.values.toSet());
      return true;
    } catch (e) {
      debugPrint('LaunchSplash: не скачалась ${splash.key}: $e');
      return false;
    }
  }

  /// Заставка для этого запуска: выбрана, идёт по датам и все её файлы на
  /// диске. Только диск и память — зовётся до `runApp`.
  Future<LaunchSplash?> readyForLaunch(DateTime now) async {
    try {
      await load();
      if (_selected.isEmpty) return null;
      final manifest = File('${(await rootDir()).path}/$_selected/splash.json');
      if (!manifest.existsSync()) return null;
      final splash = LaunchSplash.fromJson(jsonDecode(await manifest.readAsString()) as Map<String, dynamic>);
      // Отметки сезонов из профиля кладёт UserData (`season_keep`); профиля
      // ещё ни разу не было — не знаем, и заставку не отнимаем.
      final prefs = await SharedPreferences.getInstance();
      final marks = seasonMarksFrom(prefs.getString(kSeasonKeepPref));
      if (splash == null || !splash.isOn(now, marks: marks)) return null;
      for (final name in splash.fileNames) {
        final file = File(splash.files[name]!);
        if (!file.existsSync() || file.lengthSync() == 0) return null;
      }
      return splash;
    } catch (e) {
      debugPrint('LaunchSplash: не прочитать с диска: $e');
      return null;
    }
  }

  /// Пришёл каталог. Выбранную, которой в нём больше нет (запись выключили),
  /// снимаем с диска — играть она перестаёт, а выбор остаётся: вернётся
  /// запись — докачается из «Оформления». Новую выкладку докачиваем сразу.
  Future<void> syncWithCatalog(List<LaunchSplash> splashes) async {
    await load();
    if (_selected.isEmpty) return;
    LaunchSplash? current;
    for (final s in splashes) {
      if (s.key == _selected) current = s;
    }
    if (current == null) {
      await _dropAllBut('');
      return;
    }
    await ensureDownloaded(current);
  }

  /// Заставка с пометкой `auto` в записи встаёт сама, один раз (владелец
  /// 29.11.2026: новогодняя у всех с 1 декабря, «поменяют — обратно само не
  /// встанет»). Флажок `splash_auto_<ключ>` в prefs ставится до выбора: после
  /// него выбор человека, включая «Без заставки», не трогаем. Играет она со
  /// следующего запуска — сначала ей надо скачаться.
  Future<void> autoSelect(List<LaunchSplash> splashes, DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    for (final s in splashes) {
      if (s.raw['auto'] != true || !s.isOn(now)) continue;
      final flag = 'splash_auto_${s.key}';
      if (prefs.getBool(flag) ?? false) continue;
      await prefs.setBool(flag, true);
      await select(s);
      return;
    }
  }

  /// Картинки заставки, разжатые для проигрывателя. Все разом, а не по
  /// очереди: по очереди на эмуляторе они не успевали за полторы секунды.
  static Future<Map<String, ui.Image>> decode(LaunchSplash splash) async {
    final names = [for (final name in splash.fileNames) if (name != 'still') name];
    final images = await Future.wait(names.map((name) async {
      final codec = await ui.instantiateImageCodec(await File(splash.files[name]!).readAsBytes());
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    }));
    return {for (var i = 0; i < names.length; i++) names[i]: images[i]};
  }

  /// Заставка этого запуска с разжатыми картинками, или null. Зовётся до
  /// `runApp`: пока картинки разжимаются, на экране системная заставка с
  /// иконкой, а не пустая ночь. Не успели за [limit] — запуск без заставки.
  Future<LaunchSplashReady?> prepareLaunch(
    DateTime now, {
    bool calm = false,
    Duration limit = const Duration(milliseconds: 1500),
  }) async {
    if (calm) return null;
    final splash = await readyForLaunch(now);
    if (splash == null) return null;
    final watch = Stopwatch()..start();
    final job = decode(splash);
    try {
      final images = await job.timeout(limit);
      debugPrint('LaunchSplash: ${splash.key} разжата за ${watch.elapsedMilliseconds} мс');
      return LaunchSplashReady(splash, images);
    } catch (e) {
      debugPrint('LaunchSplash: ${splash.key} не успела разжаться за ${limit.inMilliseconds} мс: $e');
      // Опоздавшие картинки никому не нужны.
      unawaited(job.then((images) {
        for (final image in images.values) {
          image.dispose();
        }
      }, onError: (_) {}));
      return null;
    }
  }

  Future<void> _dropAllBut(String keep) async {
    try {
      final root = await rootDir();
      if (!root.existsSync()) return;
      for (final entry in root.listSync()) {
        if (entry is Directory && entry.uri.pathSegments.where((s) => s.isNotEmpty).last != keep) {
          entry.deleteSync(recursive: true);
        }
      }
    } catch (e) {
      debugPrint('LaunchSplash: не убрать старое: $e');
    }
  }

  void _dropStale(Directory dir, Set<String> keep) {
    for (final entry in dir.listSync()) {
      if (entry is File && !entry.path.endsWith('splash.json') && !keep.contains(entry.path)) {
        entry.deleteSync();
      }
    }
  }

  /// Имя файла на диске — имя из адреса: у новой выкладки оно другое.
  static String _fileName(String url, String fallback) {
    final last = Uri.tryParse(url)?.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
    final safe = last.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
    return safe.isEmpty ? '$fallback.webp' : safe;
  }

  static Future<List<int>?> _fetch(String url) async {
    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
      return res.statusCode == 200 ? res.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  void debugReset() {
    _selected = '';
    _loaded = false;
    _downloads.clear();
  }
}
