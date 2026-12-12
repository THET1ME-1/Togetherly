import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/chat/song_pick_screen.dart';
import 'package:love_app/services/chat/song_search.dart';
import 'package:love_app/services/locale_service.dart';

/// Выбор песни — экран 6 макета.
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  const songs = [
    FoundSong(title: 'Пока мы горим', artist: 'Сансара', preview: 'https://p/1.m4a', fullMs: 221000),
    FoundSong(title: 'Сделай так', artist: 'Сансара', preview: 'https://p/2.m4a', fullMs: 221000),
  ];

  Future<Future<SongPickResult?> Function()> host(WidgetTester t,
      {List<String>? asked, double width = 390, double scale = 1}) async {
    SongPickResult? picked;
    var done = false;
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  picked = await openSongPick(ctx, preview: false, search: (q) async {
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
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
    return () async => done ? picked : null;
  }

  Future<void> type(WidgetTester t, String q) async {
    await t.enterText(find.byType(TextField), q);
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
  }

  testWidgets('заголовок, подсказка про ссылки, аудиофайл с телефона', (t) async {
    await host(t);
    expect(find.text('Песня'), findsOneWidget);
    expect(find.text('Можно вставить ссылку из Spotify, Яндекс Музыки, Apple Music или Deezer'), findsOneWidget);
    expect(find.text('Выбрать аудиофайл'), findsOneWidget);
  });

  testWidgets('ищет с задержкой, один запрос на набор; длительность целиком', (t) async {
    final asked = <String>[];
    await host(t, asked: asked);
    await t.enterText(find.byType(TextField), 'са');
    await t.pump(const Duration(milliseconds: 100));
    await type(t, 'сансара');
    expect(asked, ['сансара']);
    expect(find.text('Сансара · 3:41'), findsNWidgets(2));
  });

  testWidgets('касание строки — отрывок и «Отправить», кнопка выбирает', (t) async {
    final result = await host(t);
    await type(t, 'сансара');
    expect(find.text('Отправить'), findsNothing);
    await t.tap(find.text('Пока мы горим'));
    await t.pumpAndSettle();
    expect(find.text('Сансара · слушаешь отрывок'), findsOneWidget);
    await t.tap(find.text('Отправить'));
    await t.pumpAndSettle();
    expect((await result())?.song?.title, 'Пока мы горим');
  });

  testWidgets('«Выбрать аудиофайл» отдаёт выбор файла', (t) async {
    final result = await host(t);
    await t.tap(find.text('Выбрать аудиофайл'));
    await t.pumpAndSettle();
    expect((await result())?.audioFile, isTrue);
  });

  testWidgets('ничего не нашлось — так и пишет', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: SongPickScreen(preview: false, search: (_) async => const [])));
    await type(t, 'ыыыы');
    expect(find.text('Ничего не нашлось'), findsOneWidget);
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await host(t, width: 320, scale: 1.3);
    await type(t, 'сансара');
    await t.tap(find.text('Пока мы горим'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
