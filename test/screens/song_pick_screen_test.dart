import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/chat/song_pick_screen.dart';
import 'package:love_app/services/chat/song_search.dart';
import 'package:love_app/services/locale_service.dart';

void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  const songs = [
    FoundSong(title: 'Звёзды', artist: 'Uma2rman', preview: 'https://p/1.m4a'),
    FoundSong(title: 'Звёзды', artist: 'Полка', preview: 'https://p/2.m4a'),
  ];

  Future<Future<FoundSong?> Function()> host(WidgetTester t,
      {List<String>? asked, double width = 390, double scale = 1}) async {
    FoundSong? picked;
    var done = false;
    t.view.physicalSize = Size(width * 3, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
        child: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  picked = await openSongPick(ctx, search: (q) async {
                    asked?.add(q);
                    return songs;
                  });
                  done = true;
                },
                child: const Text('открыть'),
              ),
            ),
          ),
        ),
      ),
    ));
    return () async => done ? picked : null;
  }

  testWidgets('ищет с задержкой, один запрос на набор', (t) async {
    final asked = <String>[];
    await host(t, asked: asked);
    await t.pump();
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
    expect(find.text('Найди песню по названию или исполнителю'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'зв');
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(find.byType(TextField), 'звёзды');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(asked, ['звёзды']);
    expect(find.text('Uma2rman'), findsOneWidget);
  });

  testWidgets('касание строки выбирает песню', (t) async {
    final result = await host(t);
    await t.pump();
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'звёзды');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await t.tap(find.text('Полка'));
    await t.pumpAndSettle();
    expect((await result())?.artist, 'Полка');
  });

  testWidgets('ничего не нашлось — так и пишет', (t) async {
    t.view.physicalSize = const Size(1170, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: SongPickScreen(search: (_) async => const [])));
    await t.enterText(find.byType(TextField), 'ыыыы');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('Ничего не нашлось'), findsOneWidget);
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await host(t, width: 320, scale: 1.3);
    await t.pump();
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'звёзды');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
