// Убрать подарок со своей полки и вернуть его (11.12.2026, письмо Nesso:
// «в профиле подарок от бывшего партнёра, не желаю его видеть»).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/gift.dart';
import 'package:love_app/models/partner_profile.dart';
import 'package:love_app/screens/gifts/gift_memo_sheet.dart';
import 'package:love_app/services/locale_service.dart';

const _gift = Gift(
  key: 'hug',
  price: 15,
  engine: GiftEngine.response,
  titleRu: 'Обнимашка',
  titleEn: 'Hug',
);

final _scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFFF7E8B));

List<GiftMemo> _memos() => [
      GiftMemo(
        id: 'a',
        giftKey: 'hug',
        sentAt: DateTime(DateTime.now().year, 9, 12),
        senderUid: 'ex',
        note: 'Держи обнимашку',
      ),
      GiftMemo(id: 'b', giftKey: 'hug', sentAt: DateTime(2025, 8, 3), senderUid: 'chest'),
    ];

void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  Future<void> pumpSheet(
    WidgetTester tester, {
    required GiftHideRequest? onHide,
    int Function(String uid)? allFromCount,
    List<GiftMemo>? memos,
    VoidCallback? onEmpty,
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: GiftMemoSheetBody(
            gift: _gift,
            memos: memos ?? _memos(),
            myUid: 'me',
            shelfOwnerUid: 'me',
            counterpartName: null,
            scheme: _scheme,
            ru: true,
            strings: LocaleService.current,
            onHide: onHide,
            allFromCount: allFromCount,
            onEmpty: onEmpty,
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('на чужой полке убрать нечего', (tester) async {
    await pumpSheet(tester, onHide: null);
    expect(find.byKey(const ValueKey('gift-memo-more-a')), findsNothing);
  });

  testWidgets('свой подарок убирается после подтверждения', (tester) async {
    final asked = <String>[];
    await pumpSheet(tester, onHide: (memo, {required allFromSender}) async {
      asked.add('${memo.id}:$allFromSender');
      return {memo.id};
    });
    await tester.tap(find.byKey(const ValueKey('gift-memo-more-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Убрать с полки'));
    await tester.pumpAndSettle();
    expect(find.text('Убрать подарок с полки?'), findsOneWidget);
    await tester.tap(find.text('Убрать'));
    await tester.pumpAndSettle();
    expect(asked, ['a:false']);
    expect(find.text('Держи обнимашку'), findsNothing);
    expect(find.byKey(const ValueKey('gift-memo-more-b')), findsOneWidget);
  });

  testWidgets('отказ в подтверждении ничего не убирает', (tester) async {
    var calls = 0;
    await pumpSheet(tester, onHide: (memo, {required allFromSender}) async {
      calls++;
      return {memo.id};
    });
    await tester.tap(find.byKey(const ValueKey('gift-memo-more-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Убрать с полки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Держи обнимашку'), findsOneWidget);
  });

  testWidgets('все подарки человека — одним пунктом, с числом', (tester) async {
    final asked = <String>[];
    await pumpSheet(
      tester,
      allFromCount: (uid) => uid == 'ex' ? 7 : 0,
      onHide: (memo, {required allFromSender}) async {
        asked.add('${memo.id}:$allFromSender');
        return {memo.id};
      },
    );
    await tester.tap(find.byKey(const ValueKey('gift-memo-more-a')));
    await tester.pumpAndSettle();
    expect(find.text('Убрать все подарки этого человека'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    await tester.tap(find.text('Убрать все подарки этого человека'));
    await tester.pumpAndSettle();
    expect(find.textContaining('С полки уйдёт подарков: 7'), findsOneWidget);
    await tester.tap(find.text('Убрать'));
    await tester.pumpAndSettle();
    expect(asked, ['a:true']);
  });

  testWidgets('у подарка из сундука пункта «все этого человека» нет',
      (tester) async {
    await pumpSheet(
      tester,
      allFromCount: (_) => 9,
      onHide: (memo, {required allFromSender}) async => {memo.id},
    );
    await tester.tap(find.byKey(const ValueKey('gift-memo-more-b')));
    await tester.pumpAndSettle();
    expect(find.text('Убрать с полки'), findsOneWidget);
    expect(find.text('Убрать все подарки этого человека'), findsNothing);
  });

  testWidgets('сервер не принял — карточка остаётся', (tester) async {
    await pumpSheet(tester, onHide: (memo, {required allFromSender}) async => null);
    await tester.tap(find.byKey(const ValueKey('gift-memo-more-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Убрать с полки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Убрать'));
    await tester.pumpAndSettle();
    expect(find.text('Держи обнимашку'), findsOneWidget);
  });

  testWidgets('последний убранный закрывает лист', (tester) async {
    var empty = 0;
    await pumpSheet(
      tester,
      memos: [_memos().first],
      onEmpty: () => empty++,
      onHide: (memo, {required allFromSender}) async => {memo.id},
    );
    await tester.tap(find.byKey(const ValueKey('gift-memo-more-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Убрать с полки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Убрать'));
    await tester.pumpAndSettle();
    expect(empty, 1);
  });

  group('Скрытые подарки', () {
    Future<void> pumpHidden(
      WidgetTester tester, {
      required Future<bool> Function(GiftMemo memo) onRestore,
      VoidCallback? onEmpty,
      Size size = const Size(390, 844),
      double scale = 1,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = size * 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: HiddenGiftsList(
              memos: [
                GiftMemo(
                    id: 'h1',
                    giftKey: 'heart',
                    sentAt: DateTime(2025, 2, 14),
                    senderUid: 'ex',
                    hidden: true),
                GiftMemo(
                    id: 'h2',
                    giftKey: 'star',
                    sentAt: DateTime(2025, 3, 1),
                    senderUid: 'ex',
                    hidden: true),
              ],
              myUid: 'me',
              shelfOwnerUid: 'me',
              scheme: _scheme,
              ru: true,
              strings: LocaleService.current,
              onRestore: onRestore,
              onEmpty: onEmpty,
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('видны все скрытые, «Вернуть» возвращает одну', (tester) async {
      final back = <String>[];
      await pumpHidden(tester, onRestore: (m) async {
        back.add(m.id);
        return true;
      });
      expect(find.text('Скрытые подарки'), findsOneWidget);
      expect(find.text('Вернуть'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('hidden-gift-restore-h1')));
      await tester.pumpAndSettle();
      expect(back, ['h1']);
      expect(find.text('Вернуть'), findsOneWidget);
    });

    testWidgets('сервер не принял — подарок остаётся в скрытых', (tester) async {
      await pumpHidden(tester, onRestore: (_) async => false);
      await tester.tap(find.byKey(const ValueKey('hidden-gift-restore-h1')));
      await tester.pumpAndSettle();
      expect(find.text('Вернуть'), findsNWidgets(2));
    });

    testWidgets('вернули последний — лист закрывается', (tester) async {
      var empty = 0;
      await pumpHidden(tester, onRestore: (_) async => true, onEmpty: () => empty++);
      await tester.tap(find.byKey(const ValueKey('hidden-gift-restore-h1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hidden-gift-restore-h2')));
      await tester.pumpAndSettle();
      expect(empty, 1);
    });

    testWidgets('320 dp и шрифт 1.3 без переполнений', (tester) async {
      await pumpHidden(tester,
          onRestore: (_) async => true, size: const Size(320, 640), scale: 1.3);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('лист с кнопкой: 320 dp и шрифт 1.3 без переполнений',
      (tester) async {
    await pumpSheet(tester,
        onHide: (memo, {required allFromSender}) async => {memo.id},
        allFromCount: (_) => 120,
        size: const Size(320, 640),
        scale: 1.3);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('gift-memo-more-a')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
