// 27.12.2026: сессия прежнего аккаунта кончилась, человек вошёл через Google
// другой почтой — и телефон остался с парой прежнего аккаунта. Раз за разом он
// спрашивал чужого партнёра, получал отказы, и сторож закрыл новичка.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:love_app/models/connections_manager.dart';
import 'package:love_app/models/user_data.dart';
import 'package:love_app/services/pocketbase_service.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _token(String uid) {
  final exp = DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch ~/ 1000;
  return 'header.${base64Url.encode(utf8.encode(jsonEncode({'id': uid, 'exp': exp})))}.signature';
}

Map<String, Object> _phoneOf(String uid) => {
      'uid': uid,
      'user_timers': '[]',
      'preferredPartnerUid': 'p1',
      'connections': jsonEncode([
        {'id': 'solo', 'isSolo': true},
        {
          'id': 'c1',
          'isPaired': true,
          'pairId': 'g1',
          'inviteCode': 'AB12CD',
          'partnerName': 'Аня',
          'startDate': '2026-08-05T00:00:00.000',
          'members': [
            {'uid': 'old', 'name': 'Я', 'avatar': ''},
            {'uid': 'p1', 'name': 'Аня', 'avatar': ''},
          ],
        },
      ]),
      'activeConnectionIndex': 1,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.createTempSync('tg-switch');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => dir.path,
  );
  tearDownAll(() => dir.deleteSync(recursive: true));

  void session(String uid) => PocketBaseService().debugUse(PocketBase(
        'https://togetherly.day',
        authStore: AuthStore()..save(_token(uid), RecordModel({'id': uid})),
        httpClientFactory: () => MockClient((_) async => throw const SocketException('нет сети')),
      ));

  Future<void> login() =>
      UserData().register(displayName: 'Я', email: 'a@b.c', gender: Gender.female, isReturningUser: true);

  test('вошли в другой аккаунт — пары прежнего на телефоне нет', () async {
    SharedPreferences.setMockInitialValues(_phoneOf('old'));
    session('new');
    await login();
    final p = await SharedPreferences.getInstance();
    expect(p.getString('uid'), 'new');
    for (final k in ['connections', 'activeConnectionIndex', 'preferredPartnerUid', 'user_timers']) {
      expect(p.get(k), isNull, reason: k);
    }
  });

  test('вошли в тот же аккаунт — пара на месте', () async {
    SharedPreferences.setMockInitialValues(_phoneOf('old'));
    session('old');
    await login();
    final p = await SharedPreferences.getInstance();
    expect(p.getString('connections'), contains('g1'));
  });

  test('уже застрявшая чужая пара уходит при запуске', () async {
    // Номер на телефоне новый, а пара прежнего: так это выглядит после старых сборок.
    SharedPreferences.setMockInitialValues(_phoneOf('new'));
    session('new');
    final m = ConnectionsManager();
    await m.init(myName: 'Я');
    expect(m.connections.where((c) => c.pairId == 'g1'), isEmpty);
    m.dispose();
  });

  test('чья пара', () {
    expect(strangersPair(me: 'a', pairId: 'g', members: ['b', 'c']), isTrue);
    expect(strangersPair(me: 'a', pairId: 'g', members: ['a', 'c']), isFalse);
    expect(strangersPair(me: 'a', pairId: 'g', members: []), isFalse);
    expect(strangersPair(me: '', pairId: 'g', members: ['b']), isFalse);
    expect(strangersPair(me: 'a', pairId: '', members: ['b']), isFalse);
  });
}
