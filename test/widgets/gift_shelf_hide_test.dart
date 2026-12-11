// Убрать подарок со своей полки и вернуть его (11.12.2026, письмо Nesso:
// «в профиле подарок от бывшего партнёра, не желаю его видеть»). Дубли можно
// убирать числом: «Убрать несколько таких» (владелец, тот же вечер).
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

/// Шесть одинаковых «Обнимашек»: одна с запиской, пять без слов.
List<GiftMemo> _dupes() => [
      GiftMemo(id: 'd0', giftKey: 'hug', sentAt: DateTime(2025, 1, 6), senderUid: 'ex', note: 'С запиской'),
      for (var i = 1; i <= 5; i++)
        GiftMemo(id: 'd$i', giftKey: 'hug', sentAt: DateTime(2025, 1, i), senderUid: 'ex'),
    ];

void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  Future<void> pumpSheet(
    WidgetTester tester, {
    required GiftHideRequest? onHide,
    List<String> Function(String uid)? idsFromSender,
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
            idsFromSender: idsFromSender,
            onEmpty: onEmpty,
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  Future<void> openMenu(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(ValueKey('gift-memo-more-$id')));
    await tester.pumpAndSettle();
  }

  testWidgets('на чужой полке убрать нечего', (tester) async {
    await pumpSheet(tester, onHide: null);
    expect(find.byKey(const ValueKey('gift-memo-more-a')), findsNothing);
  });

  testWidgets('свой подарок убирается после подтверждения', (tester) async {
    final asked = <Set<String>>[];
    await pumpSheet(tester, onHide: (ids) async {
      asked.add(ids);
      return ids;
    });
    await openMenu(tester, 'a');
    await tester.tap(find.text('Убрать с полки'));
    await tester.pumpAndSettle();
    expect(find.text('Убрать подарок с полки?'), findsOneWidget);
    await tester.tap(find.text('Убрать'));
    await tester.pumpAndSettle();
    expect(asked, [
      {'a'}
    ]);
    expect(find.text('Держи обнимашку'), findsNothing);
    expect(find.byKey(const ValueKey('gift-memo-more-b')), findsOneWidget);
  });

  testWidgets('отказ в подтверждении ничего не убирает', (tester) async {
    var calls = 0;
    await pumpSheet(tester, onHide: (ids) async {
      calls++;
      return ids;
    });
    await openMenu(tester, 'a');
    await tester.tap(find.text('Убрать с полки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Держи обнимашку'), findsOneWidget);
  });

  testWidgets('все подарки человека — одним пунктом, с числом', (tester) async {
    final asked = <Set<String>>[];
    await pumpSheet(
      tester,
      idsFromSender: (uid) =>
          uid == 'ex' ? ['a', 'x1', 'x2', 'x3', 'x4', 'x5', 'x6'] : const [],
      onHide: (ids) async {
        asked.add(ids);
        return ids;
      },
    );
    await openMenu(tester, 'a');
    expect(find.text('Убрать все подарки этого человека'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    await tester.tap(find.text('Убрать все подарки этого человека'));
    await tester.pumpAndSettle();
    expect(find.textContaining('С полки уйдёт подарков: 7'), findsOneWidget);
    await tester.tap(find.text('Убрать'));
    await tester.pumpAndSettle();
    expect(asked.single.length, 7);
  });

  testWidgets('у подарка из сундука пункта «все этого человека» нет',
      (tester) async {
    await pumpSheet(
      tester,
      idsFromSender: (_) => List.generate(9, (i) => 'z$i'),
      onHide: (ids) async => ids,
    );
    await openMenu(tester, 'b');
    expect(find.text('Убрать с полки'), findsOneWidget);
    expect(find.text('Убрать все подарки этого человека'), findsNothing);
  });

  testWidgets('сервер не принял — карточка остаётся', (tester) async {
    await pumpSheet(tester, onHide: (ids) async => null);
    await openMenu(tester, 'a');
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
      onHide: (ids) async => ids,
    );
    await openMenu(tester, 'a');
    await tester.tap(find.text('Убрать с полки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Убрать'));
    await tester.pumpAndSettle();
    expect(empty, 1);
  });

  group('Несколько дублей числом', () {
    testWidgets('у одиночного подарка пункта нет', (tester) async {
      await pumpSheet(tester, memos: [_memos().first], onHide: (ids) async => ids);
      await openMenu(tester, 'a');
      expect(find.text('Убрать несколько таких'), findsNothing);
    });

    testWidgets('выбрали три — уходят три без слов, самые старые',
        (tester) async {
      final asked = <Set<String>>[];
      await pumpSheet(tester, memos: _dupes(), onHide: (ids) async {
        asked.add(ids);
        return ids;
      });
      await openMenu(tester, 'd0');
      expect(find.text('Убрать несколько таких'), findsOneWidget);
      await tester.tap(find.text('Убрать несколько таких'));
      await tester.pumpAndSettle();
      expect(find.text('Сколько убрать?'), findsOneWidget);
      // Начинаем с одного, два нажатия «+» — три.
      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('gift-count-plus')));
      await tester.tap(find.byKey(const ValueKey('gift-count-plus')));
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
      await tester.tap(find.text('Убрать 3'));
      await tester.pumpAndSettle();
      expect(asked, [
        {'d1', 'd2', 'd3'}
      ]);
      expect(find.byKey(const ValueKey('gift-memo-more-d1')), findsNothing);
      expect(find.byKey(const ValueKey('gift-memo-more-d0')), findsOneWidget);
    });

    testWidgets('число не уходит ниже одного и выше всех', (tester) async {
      await pumpSheet(tester, memos: _dupes(), onHide: (ids) async => ids);
      await openMenu(tester, 'd0');
      await tester.tap(find.text('Убрать несколько таких'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('gift-count-minus')));
      await tester.pump();
      expect(find.text('Убрать 1'), findsOneWidget);
      for (var i = 0; i < 10; i++) {
        await tester.tap(find.byKey(const ValueKey('gift-count-plus')));
      }
      await tester.pump();
      expect(find.text('Убрать 6'), findsOneWidget);
    });

    testWidgets('передумал — ничего не уходит', (tester) async {
      var calls = 0;
      await pumpSheet(tester, memos: _dupes(), onHide: (ids) async {
        calls++;
        return ids;
      });
      await openMenu(tester, 'd0');
      await tester.tap(find.text('Убрать несколько таких'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(find.byKey(const ValueKey('gift-memo-more-d5')), findsOneWidget);
    });

    testWidgets('выбор числа: 320 dp и шрифт 1.3 без переполнений',
        (tester) async {
      await pumpSheet(tester,
          memos: _dupes(),
          onHide: (ids) async => ids,
          size: const Size(320, 640),
          scale: 1.3);
      await openMenu(tester, 'd0');
      await tester.tap(find.text('Убрать несколько таких'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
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
        onHide: (ids) async => ids,
        idsFromSender: (_) => List.generate(120, (i) => 'z$i'),
        memos: _dupes(),
        size: const Size(320, 640),
        scale: 1.3);
    expect(tester.takeException(), isNull);
    await openMenu(tester, 'd1');
    expect(tester.takeException(), isNull);
  });
}
