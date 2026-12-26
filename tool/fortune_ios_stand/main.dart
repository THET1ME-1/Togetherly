// Стенд гадания на iPhone: настоящий экран сундука и настоящая страница
// `togetherly.day/fortune/<версия>/`, а сервер — в памяти, входа и рекламы нет.
// Собирается под симулятор (`.github/workflows/ios-fortune-touch.yml`), касания
// делает системный тест из `touch/`, шаги и проверки — `check.py`: он говорит со
// стендом по http://127.0.0.1:8799.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:home_widget/home_widget.dart';
import 'package:love_app/screens/chest_screen.dart';
import 'package:love_app/services/day_card_widget_service.dart';
import 'package:love_app/services/fortune_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/pocketbase_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/fortune/fortune_layer.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _page = String.fromEnvironment('FORTUNE_PAGE');
const _me = 'standperson0001';
final _nav = GlobalKey<NavigatorState>();
FortuneController? _table;
int _ads = 0;

/// Меню стола с картой дня — только в разделе «карта дня»: остальные разделы
/// проверяют гадание, которое без меню начинается сразу.
bool _duo = false;

// ── сервер в памяти ─────────────────────────────────────────────────────────
final List<Map<String, dynamic>> _db = [];
String get _today => FortuneController.dayKey(DateTime.now());

Map<String, dynamic> _state() => {
      'ok': true, 'on': true, if (_duo) 'duo': true, 'can': false, 'page': _page, 'day': _today,
      'mine': _db.where((x) => x['day'] == _today).length,
      'items': _db,
      'sky': [for (final x in _db.reversed) [x['id'], x['st'], x['mark'], x['day']]],
      'pair': {'deck': null, 'got': <String>[], 'back': '', 'table': ''},
    };

Future<Map<String, dynamic>> _server(Map<String, dynamic> d) async {
  await Future<void>.delayed(const Duration(milliseconds: 80));
  Map<String, dynamic> card() => {'id': d['card']['id'], 'w': _me, 'k': d['k'], if (d['card']['r'] != null && d['card']['r'] != 0) 'r': 1};
  switch (d['op']) {
    case 'state':
      return jsonDecode(jsonEncode(_state())) as Map<String, dynamic>;
    case 'ask':
      _db.insert(0, {
        'id': d['id'], 'uid': _me, 'ask': d['ask'] ?? '', 's': [d['k']], 'c': [card()],
        'st': [{'f': _db.any((x) => x['day'] == _today) ? 0 : 1, ...?(d['star'] as Map?)}],
        'day': _today, 'mark': 0, 'note': '', 'photo': '', 'at': DateTime.now().millisecondsSinceEpoch,
      });
    case 'stone':
      final x = _db.firstWhere((q) => q['id'] == d['id']);
      (x['s'] as List).add(d['k']);
      (x['c'] as List).add(card());
      (x['st'] as List).add({'f': 0, ...?(d['star'] as Map?)});
    case 'call':
      return {'ok': true, 'online': false, 'can': false};
  }
  return {'ok': true};
}

// ── «реклама»: чужой экран поверх приложения, как у рекламных сетей ─────────
class _Ad extends InAppBrowser {
  final closed = Completer<void>();
  @override
  void onExit() => closed.isCompleted ? null : closed.complete();
}

Future<void> _modal() async {
  final ad = _Ad();
  await ad.openData(
    data: '<body style="background:#246;color:#fff;font:40px sans-serif;padding:120px 30px">Реклама стенда</body>',
    settings: InAppBrowserClassSettings(
      browserSettings: InAppBrowserSettings(hideToolbarTop: true, hideToolbarBottom: true, presentationStyle: ModalPresentationStyle.FULL_SCREEN),
    ),
  );
  await Future<void>.delayed(const Duration(milliseconds: 2500));
  await ad.close();
  await ad.closed.future.timeout(const Duration(seconds: 5), onTimeout: () {});
}

Future<void> _sheet() async {
  final c = _nav.currentContext!;
  unawaited(showModalBottomSheet<void>(context: c, builder: (_) => const SizedBox(height: 300, child: Center(child: Text('Шторка')))));
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  _nav.currentState!.pop();
  await Future<void>.delayed(const Duration(milliseconds: 500));
}

/// Нажали виджет «Карта дня»: та же развилка, что в `home_screen.dart`.
bool _fromWidget() {
  _duo = true;
  if (ChestScreen.again('stand', table: true, card: true)) return true;
  _open(card: true);
  return false;
}

void _open({bool card = false}) {
  final t = _table = FortuneController(
    host: FortuneHost(
      groupId: 'stand', partnerName: 'Маша', plus: () => false, noAd: () => false,
      showAd: () async {
        _ads++;
        await _modal();
        return const FortuneAd(ok: true);
      },
      openPlus: () async => false,
    ),
  );
  final theme = buildAppTheme(kPalettes.first, Brightness.light);
  unawaited(_nav.currentState!
      .push(MaterialPageRoute<void>(
          builder: (_) => ChestScreen(theme: theme, groupId: 'stand', partnerName: 'Маша', debugSeasons: const [], debugFortune: t, openFortune: card, openDayCard: card)))
      .then((_) {
    if (identical(_table, t)) _table = null;
    Timer(const Duration(seconds: 1), t.dispose);
  }));
  unawaited(t.start());
}

Future<void> _serve() async {
  final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 8799);
  await for (final q in s) {
    Object? out;
    try {
      final body = await utf8.decoder.bind(q).join();
      final t = _table;
      switch (q.uri.path) {
        case '/js':
          out = await t?.debugEval(body);
        case '/open':
          _open();
        case '/day':
          out = _fromWidget();
        case '/widget':
          final w = await DayCardWidgetService.instance.now('stand');
          final size = File(w.cardPath).existsSync() ? File(w.cardPath).lengthSync() : 0;
          out = {'line': w.card?.line ?? '', 'deed': w.card?.deed ?? '', 'path': w.cardPath, 'size': size, 'back': File(w.backPath).existsSync(), 'group': await HomeWidget.getWidgetData<String>('daycard_latest_group')};
        case '/modal':
          await _modal();
        case '/sheet':
          await _sheet();
        case '/pop':
          if (_nav.currentState!.canPop()) _nav.currentState!.pop();
        case '/state':
          out = {'open': t?.open, 'ready': t?.ready, 'shown': t?.shown, 'waiting': t?.waiting, 'page': t?.page, 'ads': _ads, 'db': _db.length, 'chest': t != null, 'top': t?.padding.top, 'bottom': t?.padding.bottom};
      }
      q.response.write(jsonEncode({'v': out}));
    } catch (e) {
      q.response.write(jsonEncode({'error': '$e'}));
    }
    unawaited(q.response.close());
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final p = await SharedPreferences.getInstance();
  await p.clear();
  await HomeWidget.setAppGroupId('group.com.togetherly.love');
  // Вход понарошку и адрес, на котором никого нет: до настоящего сервера
  // доходит только загрузка самой страницы.
  final pb = PocketBase('http://127.0.0.1:9');
  final claims = base64Url.encode(utf8.encode(jsonEncode({'id': _me, 'exp': 4102444800}))).replaceAll('=', '');
  pb.authStore.save('e30.$claims.x', RecordModel.fromJson({'id': _me, 'collectionName': 'users'}));
  PocketBaseService().debugUse(pb);
  await LocaleService.instance.init();
  await LocaleService.instance.setLanguage(AppLanguage.ru);
  FortuneService.instance.debugSend = _server;
  final theme = buildAppTheme(kPalettes.first, Brightness.light);
  runApp(MaterialApp(
    navigatorKey: _nav,
    theme: ProfileTheme.data(theme.scheme!),
    home: const Scaffold(body: Center(child: Text('Стенд гадания'))),
  ));
  unawaited(_serve());
}
