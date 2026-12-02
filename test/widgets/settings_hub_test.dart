import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/settings_screen.dart';
import 'package:love_app/services/offline/storage_usage.dart';
import 'package:love_app/widgets/settings/storage_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Главный экран настроек — короткий список разделов (29.11.2026).
///
/// Владелец: «большинство пунктов в настройках можно в один пункт, который
/// переходит на экран, где остальные пункты. Слишком долго листать
/// настройки». Тест держит три вещи: внутренние пункты не вылезают обратно
/// на главный экран, календарь телефона продублирован строкой, а тумблер на
/// экране раздела показывает свежее значение — экран раздела живёт своим
/// маршрутом, и без ниточки к профилю он бы застыл.

SettingsScreen _settings({
  bool cycleShared = false,
  ValueChanged<bool>? onCycleSharedChanged,
  VoidCallback? onPhoneCalendar,
  String email = 'sasha@example.com',
}) =>
    SettingsScreen(
      scheme: ColorScheme.fromSeed(seedColor: const Color(0xFFE91E63)),
      accountEmail: email,
      onAppearance: () {},
      onNotifications: () {},
      onLanguage: () {},
      onCoinShop: () {},
      onPrivacyPolicy: () {},
      onExport: () {},
      onResetMissYou: () {},
      onTerms: () {},
      onSupport: () {},
      onOfficial: () {},
      onDrawTools: () {},
      onTelegramChannel: () {},
      onBugBot: () {},
      onHelp: () {},
      onFeedback: () {},
      onChangeEmail: () {},
      onAbout: () {},
      onChangePassword: () {},
      onLogout: () {},
      onDeleteAccount: () {},
      sideActionIsArrow: true,
      onToggleSideAction: () {},
      appVersion: 'Togetherly 1.45.0',
      cycleAvailable: true,
      cycleShared: cycleShared,
      onCycleSharedChanged: onCycleSharedChanged,
      onCycleWipe: () {},
      onCycleConsentWithdraw: () {},
      onExportMyData: () {},
      mascotSleepAvailable: true,
      onMascotSleep: () {},
      appIconId: 'default',
      onAppIcon: () {},
      onPhoneCalendar: onPhoneCalendar,
    );

/// Профиль перестраивает настройки через StatefulBuilder — так же и здесь.
class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool shared = false;

  @override
  Widget build(BuildContext context) => _settings(
        cycleShared: shared,
        onCycleSharedChanged: (v) => setState(() => shared = v),
      );
}

void _phone(WidgetTester tester, {double width = 393, double scale = 1}) {
  tester.view.physicalSize = Size(width * 3, 852 * 3);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

const _sections = [
  'settings-look',
  'settings-home',
  'settings-cycle',
  'settings-data',
  'settings-about',
  'settings-account',
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('на главном экране разделы, а не их пункты', (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(home: _settings()));
    await tester.pumpAndSettle();

    for (final k in _sections) {
      await tester.scrollUntilVisible(find.byKey(ValueKey(k)), 200);
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    // Пункты разделов на главный экран не вылезают.
    for (final inner in [
      RegExp('Сменить пароль|Change password'),
      RegExp('Наш канал|Telegram channel'),
      RegExp('Удалить аккаунт|Delete account'),
      RegExp('Сбросить мои нажатия|Reset my'),
    ]) {
      expect(find.textContaining(inner), findsNothing, reason: '$inner');
    }
    // Обращение остаётся на главном экране: путь записан в декларации Play.
    expect(find.textContaining(RegExp('Сообщить о проблеме|Report a problem')),
        findsOneWidget);
  });

  testWidgets('календарь телефона — строкой, только когда есть пара',
      (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(home: _settings()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-phone-calendar')), findsNothing);

    var taps = 0;
    await tester.pumpWidget(
        MaterialApp(home: _settings(onPhoneCalendar: () => taps++)));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('settings-phone-calendar'));
    expect(row, findsOneWidget);
    await tester.tap(row);
    await tester.pump();
    expect(taps, 1);
    // Тумблер в строке ведёт туда же, а не переключает молча.
    await tester.tap(find.descendant(of: row, matching: find.byType(Switch)));
    await tester.pump();
    expect(taps, 2);
  });

  testWidgets('тумблер на экране раздела показывает свежее значение',
      (tester) async {
    _phone(tester);
    await tester.pumpWidget(const MaterialApp(home: _Host()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-cycle')));
    await tester.pumpAndSettle();

    Switch toggle() => tester.widget<Switch>(find.byType(Switch).first);
    expect(toggle().value, isFalse);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(toggle().value, isTrue);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(toggle().value, isFalse);
  });

  testWidgets('опечатка в почте видна на строке «Аккаунт»', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
        MaterialApp(home: _settings(email: 'sasha@gmail.con')));
    await tester.pumpAndSettle();
    final account = find.byKey(const ValueKey('settings-account'));
    await tester.scrollUntilVisible(account, 200);
    expect(
      find.descendant(
          of: account, matching: find.byIcon(Icons.alternate_email_rounded)),
      findsOneWidget,
    );
  });

  testWidgets('главный экран и все разделы влезают в 320 точек со шрифтом 1,3',
      (tester) async {
    _phone(tester, width: 320, scale: 1.3);
    await tester.pumpWidget(
        MaterialApp(home: _settings(onPhoneCalendar: () {})));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final k in _sections) {
      final row = find.byKey(ValueKey(k));
      await tester.scrollUntilVisible(row, 200);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: k);
      expect(find.byType(SettingsPage, skipOffstage: false), findsNWidgets(2),
          reason: '$k открывает свой экран');
      Navigator.of(tester.element(find.byType(SettingsPage).last)).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('«Данные» → «Память телефона» открывает свой экран',
      (tester) async {
    // Настоящий подсчёт ходит в папки телефона — здесь их нет.
    StorageUsage.instance = StorageUsage(
      measureBucket: (_) async => 1024 * 1024,
      clearBucket: (_) async {},
    );
    _phone(tester);
    await tester.pumpWidget(MaterialApp(home: _settings()));
    await tester.pumpAndSettle();

    final data = find.byKey(const ValueKey('settings-data'));
    await tester.scrollUntilVisible(data, 200);
    await tester.tap(data);
    await tester.pumpAndSettle();

    final storage = find.byKey(const ValueKey('settings-storage'));
    expect(storage, findsOneWidget);
    await tester.tap(storage);
    await tester.pumpAndSettle();
    expect(find.byType(StorageSettingsBody), findsOneWidget);
    expect(find.byType(SettingsPage, skipOffstage: false), findsNWidgets(3));
  });
}
