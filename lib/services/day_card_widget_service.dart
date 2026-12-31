import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/day_card_widget.dart';
import 'fortune_service.dart';
import 'home_widget_service.dart';
import 'locale_service.dart';
import 'network/server_route.dart';
import 'offline/media_view_cache.dart';
import 'widget_updates.dart';

/// Виджет «Карта дня»: стол и рубашка пары и карта, которую сегодня открыли.
///
/// Своих запросов за картой нет. Всё, что идёт между страницей гадания и
/// сервером, проходит через `FortuneService.api` — оттуда и берём. В полночь
/// карту закрывает сам виджет: он сверяет записанный день со своими часами.
class DayCardWidgetService {
  DayCardWidgetService._();
  static final DayCardWidgetService instance = DayCardWidgetService._();

  static const androidProviders = {'4x2': 'DayCardWidget4x2Provider', '2x2': 'DayCardWidget2x2Provider'};
  static const iosKind = 'DayCardWidget';
  @visibleForTesting
  static List<Duration> retryAfter = const [Duration(seconds: 4), Duration(seconds: 20), Duration(minutes: 2), Duration.zero];
  static const _switch = MethodChannel('love_app/widget_switch');

  DayCardAssets _assets = DayCardAssets.builtin;
  bool _assetsRead = false;
  String _lookSent = '', _shown = '';

  /// Перемена для превью в приложении.
  final ValueNotifier<int> changed = ValueNotifier(0);

  /// Гадание открыто этому человеку вместе с картой дня.
  static bool available(Map<String, dynamic>? state) => FortuneService.isOpen(state) && state?['duo'] == true;

  /// Запрос страницы и ответ сервера. Ошибки сюда не выпускаем: гадание не
  /// должно споткнуться о виджет.
  Future<void> onApi(String groupId, Map<String, dynamic> op, Map<String, dynamic> answer) async {
    try {
      switch (op['op']) {
        case 'state':
          await _offer(available(answer));
          if (!available(answer)) return;
          await follow(groupId);
          await look(groupId, answer['pair'] is Map ? answer['pair'] as Map : const {});
        case 'set':
          if (answer['ok'] == true) await look(groupId, answer);
        case 'day_open':
          // Без сети карта всё равно открыта: страница показала её человеку.
          final card = DayCard.fromPage(op);
          if (card == null) return;
          await follow(groupId);
          await opened(groupId, card);
      }
    } catch (e) {
      debugPrint('DayCardWidgetService: $e');
    }
  }

  /// В списке виджетов телефона «Карта дня» есть только у тех, кому открыто
  /// гадание: иначе нажатие вело бы в никуда. iPhone прятать не умеет.
  Future<void> _offer(bool on) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _switch.invokeMethod<bool>('enable', {'names': androidProviders.values.toList(), 'on': on});
    } catch (_) {}
  }

  /// Виджет показывает пару, выбранную в приложении. Синхронизация идёт и для
  /// других пар (тихий пуш), поэтому выбирает не она, а смена пары и стол,
  /// за который сел человек.
  Future<void> follow(String groupId) async {
    if (groupId.isEmpty || groupId == 'solo' || groupId == _shown) return;
    _shown = groupId;
    await _save({kDayCardGroupKey: groupId});
    await wake();
  }

  /// Стол и рубашка пары.
  Future<void> look(String groupId, Map<dynamic, dynamic> pair) async {
    if (groupId.isEmpty || groupId == 'solo') return;
    final assets = await _readAssets(), back = assets.backOf(pair['back']), table = assets.tableOf(pair['table']);
    final sign = '$groupId|$back|${table.keys}';
    if (sign == _lookSent) return;
    final path = await _file('back/$back.webp');
    await _file('tu_wow.webp', key: 'daycard_tu_wow');
    await _file('tu_look.webp', key: 'daycard_tu_look');
    await _save(dayCardLookKeys(groupId, table: table, backPath: path));
    if (path.isNotEmpty) _lookSent = sign;
    await wake();
  }

  Future<void> opened(String groupId, DayCard card) async {
    if (groupId.isEmpty || groupId == 'solo') return;
    final lang = LocaleService.instance.language.code;
    // Без картинки виджет остался бы закрытым до завтра: пробуем ещё, пока
    // карта сегодняшняя.
    for (final wait in retryAfter) {
      final path = await _file('card/$lang/${card.card}.webp');
      if (path.isNotEmpty || wait == retryAfter.first) {
        await _save(dayCardOpenKeys(groupId, card, cardPath: path));
        await wake();
      }
      if (path.isNotEmpty || !card.isToday(DateTime.now())) return;
      await Future<void>.delayed(wait);
    }
  }

  /// После закрепления и при общей синхронизации: из последнего ответа сервера.
  Future<void> sync(String groupId, {bool force = false}) async {
    if (force) _lookSent = '';
    final state = await FortuneService.instance.cached(groupId);
    if (!available(state)) return;
    if (force || (await HomeWidget.getWidgetData<String>(kDayCardGroupKey) ?? '').isEmpty) await follow(groupId);
    await look(groupId, state?['pair'] is Map ? state!['pair'] as Map : const {});
    if (force) await wake();
  }

  /// Для превью: что сейчас показал бы виджет.
  Future<({DayCardTable table, String backPath, DayCard? card, String cardPath})> now(String groupId) async {
    Future<String> read(String k) async => await HomeWidget.getWidgetData<String>('daycard_${groupId}_$k') ?? '';
    final assets = await _readAssets(), parts = (await read('table')).split(',');
    final card = DayCard(day: await read('day'), card: 'x', line: await read('line'), deed: await read('deed'));
    return (
      table: DayCardTable.parse(parts) ?? assets.tableOf(null),
      backPath: await read('back'),
      card: card.isToday(DateTime.now()) && card.line.isNotEmpty ? card : null,
      cardPath: await read('card'),
    );
  }

  Future<void> wake() async {
    changed.value++;
    for (final name in androidProviders.values) {
      await WidgetUpdates.update(name: name, androidName: name, iOSName: iosKind);
    }
  }

  Future<void> _save(Map<String, String> keys) async {
    for (final e in keys.entries) {
      await HomeWidget.saveWidgetData<String>(e.key, e.value);
    }
  }

  Future<DayCardAssets> _readAssets() async {
    if (_assetsRead) return _assets;
    final prefs = await SharedPreferences.getInstance();
    const key = 'daycard_assets_v1';
    DayCardAssets? parse(String? raw) {
      try {
        return raw == null ? null : DayCardAssets.parse(jsonDecode(raw));
      } catch (_) {
        return null;
      }
    }

    _assets = parse(prefs.getString(key)) ?? DayCardAssets.builtin;
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final r = await (await client.getUrl(Uri.parse(ServerRoute.instance.forNative('$kDayCardAssets/index.json'))))
          .close()
          .timeout(const Duration(seconds: 8));
      final raw = await r.transform(utf8.decoder).join();
      client.close();
      final fresh = r.statusCode == 200 ? parse(raw) : null;
      if (fresh != null) {
        _assets = fresh;
        _assetsRead = true;
        await prefs.setString(key, raw);
      }
    } catch (_) {}
    return _assets;
  }

  /// Картинка в файле, который видит виджет. Не скачалась — пусто: виджет
  /// покажет то, что умеет сам.
  Future<String> _file(String name, {String? key}) async {
    final flat = name.replaceAll('/', '_');
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/day_card')..createSync(recursive: true);
      final local = File('${dir.path}/$flat');
      if (!local.existsSync() || local.lengthSync() == 0) {
        final url = '$kDayCardAssets/$name', cache = OfflineImageCacheManager.instance;
        final hit = await cache.getFileFromCache(url) ?? await cache.downloadFile(ServerRoute.instance.forNative(url), key: url);
        await hit.file.copy(local.path);
      }
      final shared = await HomeWidgetService.instance.appGroupReadablePath(local.path, 'daycard_$flat');
      if (key != null && shared.isNotEmpty) await HomeWidget.saveWidgetData<String>(key, shared);
      return shared;
    } catch (e) {
      debugPrint('DayCardWidgetService: $name не скачалась — $e');
      return '';
    }
  }
}
