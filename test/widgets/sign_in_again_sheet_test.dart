// Пароль сменили по ссылке из письма: новый вводят, не выходя (02.01.2027).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/auth/sign_in_again_sheet.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  Future<(List<(String, String)>, List<SignInAgainOutcome?>)> open(
    WidgetTester tester, {
    String email = 'anna@mail.ru',
  }) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final tried = <(String, String)>[];
    final results = <SignInAgainOutcome?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () async => results.add(await showSignInAgainSheet(
              context,
              scheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF7E8B)),
              email: email,
              signIn: (mail, password) async {
                tried.add((mail, password));
                if (password != 'novyi-parol') {
                  throw ClientException(statusCode: 400);
                }
                return true;
              },
              confirm: (_, __) async => null,
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (tried, results);
  }

  testWidgets('старый пароль — причина, новый — вошли', (tester) async {
    final (tried, results) = await open(tester);
    expect(find.text('anna@mail.ru'), findsOneWidget);
    await tester.enterText(
        find.byKey(const Key('sign-in-again-password')), 'staryi-parol');
    await tester.tap(find.byKey(const Key('sign-in-again')));
    await tester.pumpAndSettle();
    expect(find.text('Неверный пароль'), findsOneWidget);
    expect(results, isEmpty);

    await tester.enterText(
        find.byKey(const Key('sign-in-again-password')), 'novyi-parol');
    await tester.tap(find.byKey(const Key('sign-in-again')));
    await tester.pumpAndSettle();
    expect(tried.last, ('anna@mail.ru', 'novyi-parol'));
    expect(results, [SignInAgainOutcome.done]);
  });

  testWidgets('другой способ входа ведёт на экран входа', (tester) async {
    final (tried, results) = await open(tester);
    await tester.tap(find.text('Войти по-другому'));
    await tester.pumpAndSettle();
    expect(tried, isEmpty);
    expect(results, [SignInAgainOutcome.other]);
  });

  testWidgets('без почты пароль не спрашиваем', (tester) async {
    final (_, results) = await open(tester, email: '');
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byKey(const Key('sign-in-again')));
    await tester.pumpAndSettle();
    expect(results, [SignInAgainOutcome.other]);
  });

  test('главная слушает отвергнутый вход', () {
    final home = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(home, contains('dead.addListener(_askSignInAgain)'));
    expect(home, contains('dead.removeListener(_askSignInAgain)'));
  });
}
