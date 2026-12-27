// Вход по паролю из новой страны: код из письма (27.12.2026).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/dict_strings.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/login_code.dart';
import 'package:love_app/services/network/auth_signer.dart';
import 'package:love_app/utils/auth_failure.dart';
import 'package:love_app/widgets/common/login_code_sheet.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  test('ответ сервера разбирается, прочие ошибки не путаются с ним', () {
    final ask = LoginCodeRequired.of(ClientException(statusCode: 426, response: {
      'code': 'login_code', 'challenge': 'abc', 'email': 'k***@mail.ru'}));
    expect((ask?.challenge, ask?.email), ('abc', 'k***@mail.ru'));
    final old = ClientException(statusCode: 426, response: {'message': 'Обновите'});
    expect(LoginCodeRequired.of(old), isNull);
    expect(AuthFailure.of(old), AuthFailure.updateRequired);
    expect(LoginCodeRequired.of(ClientException(statusCode: 400)), isNull);
  });

  test('код уходит с подписью входа, как прочие пути с сессией', () {
    expect(AuthSigner.signs('POST', '/api/auth/login-code'), isTrue);
    expect(File('pocketbase/pb_hooks/auth_sign.js').existsSync(), isTrue);
  }, skip: !File('pocketbase/pb_hooks/auth_sign.js').existsSync());

  test('экран входа ведёт в лист, опечатка в почте вопрос не глотает', () {
    final s = File('lib/screens/login_screen.dart').readAsStringSync();
    expect(s, contains('on LoginCodeRequired catch (ask)'));
    expect(s, contains('} on LoginCodeRequired {\n          rethrow;'));
  });

  Future<(List<(String, String)>, List<LoginCodeOutcome?>)> open(WidgetTester tester,
      {LoginCodeRequired? next}) async {
    final sent = <(String, String)>[];
    final results = <LoginCodeOutcome?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () async => results.add(await showLoginCodeSheet(
              context,
              scheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF7E8B)),
              ask: const LoginCodeRequired(challenge: 'one', email: 'k***@mail.ru'),
              confirm: (ask, code) async {
                sent.add((ask.challenge, code));
                return code == '123456' ? null : 'wrong';
              },
              resend: () async => next,
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    return (sent, results);
  }

  testWidgets('неверный код — причина, верный — вошли', (tester) async {
    final (sent, results) = await open(tester);
    expect(find.textContaining('k***@mail.ru'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('login-code-field')), '000000');
    await tester.pump();
    expect(find.text('Код не подошёл'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('login-code-field')), '123456');
    await tester.pumpAndSettle();
    expect(results, [LoginCodeOutcome.signedIn]);
    expect(sent, [('one', '000000'), ('one', '123456')]);
  });

  testWidgets('новый код через минуту — с новым вопросом', (tester) async {
    final (sent, _) = await open(tester,
        next: const LoginCodeRequired(challenge: 'two', email: 'k***@mail.ru'));
    expect(tester.widget<TextButton>(find.byKey(const Key('login-code-resend'))).onPressed, isNull);
    await tester.pump(const Duration(seconds: 61));
    await tester.tap(find.byKey(const Key('login-code-resend')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('login-code-field')), '000000');
    await tester.pump();
    expect(sent.last, ('two', '000000'));
  });

  testWidgets('письмо не ушло — сказано словами', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 61));
    await tester.tap(find.byKey(const Key('login-code-resend')));
    await tester.pump();
    expect(find.text('Письмо не ушло. Попробуйте позже'), findsOneWidget);
  });

  testWidgets('нет доступа к почте — другой путь', (tester) async {
    final (_, results) = await open(tester);
    await tester.tap(find.byKey(const Key('login-code-no-mail')));
    await tester.pumpAndSettle();
    expect(results, [LoginCodeOutcome.noMail]);
  });

  testWidgets('320 точек, шрифт 1,3, все языки', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final lang in AppLanguage.values) {
      await tester.runAsync(() => LocaleService.instance.setLanguage(lang));
      await open(tester);
      expect(tester.takeException(), isNull, reason: lang.code);
      expect(trKey('loginCodeHint'), isNot('loginCodeHint'));
      await tester.tap(find.byKey(const Key('login-code-no-mail')));
      await tester.pumpAndSettle();
    }
  });
}
