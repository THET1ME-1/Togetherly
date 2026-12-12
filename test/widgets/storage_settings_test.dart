import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/dict_strings.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/offline/storage_usage.dart';
import 'package:love_app/widgets/settings/storage_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Экран «Память телефона» (02.12.2026, обращение 689). Держит: размеры
/// видны по частям, очистка идёт только после подтверждения и стирает ровно
/// выбранное, итог в строке раздела «Данные» обновляется, а на узком экране
/// с крупным шрифтом ничего не вылезает.

const _mb = 1024 * 1024;

String _size(int bytes) =>
    storageSizeLabel(bytes, LocaleService.instance.language.code);

class _Fake {
  final sizes = {StorageBucket.pictures: 300 * _mb, StorageBucket.media: 40 * _mb, StorageBucket.chat: 7 * _mb};
  final cleared = <StorageBucket>[];

  StorageUsage usage() => StorageUsage(
        measureBucket: (bucket) async => sizes[bucket]!,
        clearBucket: (bucket) async {
          cleared.add(bucket);
          sizes[bucket] = 0;
        },
      );
}

void _phone(WidgetTester tester, {double width = 393, double scale = 1}) {
  tester.view.physicalSize = Size(width * 3, 852 * 3);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Widget _page(Widget child) => MaterialApp(
      home: Scaffold(body: ListView(children: [child])),
    );

void main() {
  late _Fake fake;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fake = _Fake();
    StorageUsage.instance = fake.usage();
    StorageUsage.instance.debugBreakdown =
        const ChatStorageBreakdown(photos: 3 * _mb, videos: 2 * _mb, files: _mb, songs: _mb);
  });

  testWidgets('показывает размер каждой части и итог', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_page(const StorageSettingsBody()));
    await tester.pumpAndSettle();

    expect(find.text(trKey('mem.pictures')), findsOneWidget);
    expect(find.text(trKey('mem.media')), findsOneWidget);
    expect(find.text(_size(300 * _mb)), findsOneWidget);
    expect(find.text(_size(40 * _mb)), findsOneWidget);
    expect(
      find.text(trKey('mem.used').replaceAll('{size}', _size(347 * _mb))),
      findsOneWidget,
    );
    expect(find.text(trKey('mem.note')), findsOneWidget);
    // Карточка сверху и кнопка чата — как в макете.
    String t(String key, int bytes) => trKey(key).replaceAll('{size}', _size(bytes));
    expect(find.text(t('mem.usedShort', 347 * _mb)), findsOneWidget);
    expect(find.text(t('mem.chatPart', 7 * _mb)), findsOneWidget);
    expect(find.text('${trKey('mem.chatPhotos')} ${_size(3 * _mb)}'), findsOneWidget);
    expect(find.text(t('mem.clearChat', 7 * _mb)), findsOneWidget);
  });

  testWidgets('«Очистить медиа чата» стирает только чат', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_page(const StorageSettingsBody()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('storage-clear-chat')), 300);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('storage-clear-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(trKey('mem.clear')));
    await tester.pumpAndSettle();
    expect(fake.cleared, [StorageBucket.chat]);
  });

  testWidgets('очистка фото — после подтверждения и только фото',
      (tester) async {
    _phone(tester);
    await tester.pumpWidget(_page(const StorageSettingsBody()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(trKey('mem.pictures')));
    await tester.pumpAndSettle();
    expect(
      find.text(trKey('mem.confirm').replaceAll('{size}', _size(300 * _mb))),
      findsOneWidget,
    );
    expect(fake.cleared, isEmpty);

    await tester.tap(find.text(trKey('mem.clear')));
    await tester.pumpAndSettle();

    expect(fake.cleared, [StorageBucket.pictures]);
    expect(find.text(trKey('mem.empty')), findsOneWidget);
    expect(find.text(_size(40 * _mb)), findsOneWidget);
    expect(
      find.text(trKey('mem.freed').replaceAll('{size}', _size(300 * _mb))),
      findsOneWidget,
    );
    expect(StorageUsage.instance.total.value, 47 * _mb);
  });

  testWidgets('отказ в подтверждении ничего не стирает', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_page(const StorageSettingsBody()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(trKey('mem.media')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(LocaleService.current.cancel));
    await tester.pumpAndSettle();

    expect(fake.cleared, isEmpty);
    expect(find.text(_size(40 * _mb)), findsOneWidget);
  });

  testWidgets('«Очистить всё» стирает все части', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_page(const StorageSettingsBody()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(trKey('mem.clearAll')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(trKey('mem.clear')));
    await tester.pumpAndSettle();

    expect(fake.cleared.toSet(), StorageBucket.values.toSet());
    expect(find.text(trKey('mem.empty')), findsNWidgets(2));
  });

  testWidgets('пустое не предлагает очистку', (tester) async {
    fake.sizes[StorageBucket.media] = 0;
    StorageUsage.instance = fake.usage()..debugBreakdown = const ChatStorageBreakdown();
    _phone(tester);
    await tester.pumpWidget(_page(const StorageSettingsBody()));
    await tester.pumpAndSettle();

    await tester.tap(find.text(trKey('mem.media')));
    await tester.pumpAndSettle();
    expect(find.text(trKey('mem.clear')), findsNothing);
  });

  testWidgets('строка раздела показывает итог и обновляется после очистки',
      (tester) async {
    _phone(tester);
    var opened = 0;
    await tester.pumpWidget(_page(StorageSettingsRow(onTap: () => opened++)));
    await tester.pumpAndSettle();

    expect(
      find.text(trKey('mem.used').replaceAll('{size}', _size(347 * _mb))),
      findsOneWidget,
    );
    await tester.tap(find.text(trKey('mem.title')));
    expect(opened, 1);

    await StorageUsage.instance.clear([StorageBucket.pictures]);
    await tester.pump();
    expect(
      find.text(trKey('mem.used').replaceAll('{size}', _size(47 * _mb))),
      findsOneWidget,
    );
  });

  testWidgets('320 точек и шрифт 1,3 — ничего не вылезает', (tester) async {
    _phone(tester, width: 320, scale: 1.3);
    await tester.pumpWidget(_page(Column(children: [
      StorageSettingsRow(onTap: () {}),
      const StorageSettingsBody(),
    ])));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
