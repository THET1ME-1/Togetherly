import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'day_card_widget_service.dart';
import 'network/server_route.dart';
import 'pocketbase_service.dart';

/// Гадание пары (24.12.2026): связь страницы гадания с сервером.
///
/// Стол, карты, шар и небо рисует страница `togetherly.day/fortune/<версия>/`,
/// правила и память — на сервере (`/api/fortune`, `fortune.py`). Новые карты,
/// столы, рубашки и анимации приходят новой версией страницы, без сборки.
/// Приложение только передаёт запросы: токен входа странице не достаётся.
class FortuneService {
  FortuneService._();
  static final FortuneService instance = FortuneService._();

  static const _path = '/api/fortune';

  /// Подмена запроса в тестах.
  @visibleForTesting
  Future<Map<String, dynamic>> Function(Map<String, dynamic> body)? debugSend;

  static int get _tz => DateTime.now().timeZoneOffset.inMinutes;
  static String _key(String groupId) => 'fortune_state_$groupId';

  /// Запрос страницы. Ответ без связи — `{net: true}`: страница оставит его в
  /// очереди и повторит. Отказ сервера — `{error: …}`: повторять незачем.
  Future<Map<String, dynamic>> api(String groupId, Map<String, dynamic> op) async {
    final body = {...op, 'groupId': groupId, 'tz': _tz};
    try {
      final send = debugSend;
      final Map<String, dynamic> r;
      if (send != null) {
        r = await send(body);
      } else {
        final res = await PocketBaseService()
            .pb
            .send(_path, method: 'POST', body: body)
            .timeout(const Duration(seconds: 25));
        r = res is Map ? Map<String, dynamic>.from(res) : {'error': 'bad answer'};
      }
      if (op['op'] == 'state') unawaited(_keep(groupId, r));
      unawaited(DayCardWidgetService.instance.onApi(groupId, op, r));
      return r;
    } on ClientException catch (e) {
      if (op['op'] == 'day_open') unawaited(DayCardWidgetService.instance.onApi(groupId, op, const {}));
      final wait = e.statusCode == 0 || e.statusCode == 401 || e.statusCode == 429 || e.statusCode >= 500;
      return wait ? {'net': true} : {'error': (e.response['error'] ?? e.statusCode).toString()};
    } catch (_) {
      return {'net': true};
    }
  }

  Future<void> _keep(String groupId, Map<String, dynamic> state) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key(groupId), jsonEncode(state));
    } catch (_) {}
  }

  /// Прошлый ответ сервера: стол открывается с ним сразу, свежий догоняет.
  Future<Map<String, dynamic>?> cached(String groupId) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key(groupId));
      final v = raw == null ? null : jsonDecode(raw);
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }

  /// Открыто ли гадание этому человеку и какой страницей.
  static bool isOpen(Map<String, dynamic>? state) =>
      state?['on'] == true && _version.hasMatch((state?['page'] ?? '').toString());

  /// Откуда человек ушёл в прошлый раз: от стола гадания или от сундука.
  /// Блок на главной показывает то же место, чтобы не забылось.
  static String _lastKey(String groupId) => 'chest_last_$groupId';

  /// Место сменилось — блок на главной перечитывает его, каким бы путём ни
  /// открывали экран (блок, уведомление, магазин подарков, ёлка).
  final ValueNotifier<int> placeChanged = ValueNotifier(0);

  Future<void> leftFrom(String groupId, {required bool table}) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_lastKey(groupId), table);
    } catch (_) {}
    placeChanged.value++;
  }

  Future<bool> lastWasTable(String groupId) async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_lastKey(groupId)) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Какую страницу телефон готовит ещё до Dart, при следующем запуске
  /// (`FortuneDoor.ahead`). null — никакую: человек больше не гадает.
  Future<void> warmNext(String? url) async {
    try {
      final p = await SharedPreferences.getInstance();
      url == null ? await p.remove('fortune_warm') : await p.setString('fortune_warm', url);
    } catch (_) {}
  }

  static final _version = RegExp(r'^v[a-z0-9]{6,40}$');

  /// Живой шар для блока на главной: тот же, что на столе пары.
  static String ballUrl(Map<String, dynamic>? state) {
    final table = (state?['pair'] as Map?)?['table'];
    return 'https://togetherly.day/fortune/card/ball_${table == null || table == '' || table == 'ny' ? 'ny' : 'plain'}.webp';
  }

  /// Адрес страницы: папка версии не меняется, поэтому лежит в кэше навсегда.
  /// Язык называет приложение, словарь лежит у самой страницы; русский — без
  /// метки, он в ней родной.
  static String pageUrl(String version, {bool still = false, String lang = 'ru'}) => ServerRoute.instance.forNative(
      'https://togetherly.day/fortune/$version/index.html?app=1${still ? '&still=1' : ''}${lang == 'ru' ? '' : '&lang=$lang'}');
}
