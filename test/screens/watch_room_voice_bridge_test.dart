import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Голос в комнате: кнопка на странице, связь в приложении.
///
/// Полоса `WatchVoiceBar` стояла в `bottomNavigationBar` экрана комнаты и
/// приносила две беды сразу. Первая видна на любом снимке: светлая панель
/// Material под тёмной страницей комнаты, чужой радиус и чужой шрифт. Вторая
/// молчит: полоса выезжала через секунду после открытия и отрезала у WebView
/// 84 точки, а страница к тому времени уже прибила себе высоту — поле
/// сообщения и «Отправить» оставались за нижним краем («опять ничего не
/// нажимается» с двух айфонов 20.08.2026).
///
/// Теперь кнопка живёт в шапке самой комнаты, а приложение получает нажатия
/// мостом и возвращает состояние. Разъезд имён действий между Dart и
/// страницей ничем себя не выдаёт — кнопка просто перестаёт работать, — так
/// что сверяем их здесь.
void main() {
  final screen = File('lib/screens/together/watch_room_screen.dart').readAsStringSync();
  final page = File('pocketbase/pb_public/watch/room/room.js').readAsStringSync();
  // Совместная лента — своя страница со своими кнопками звонка; мост к
  // приложению у неё общий с комнатой (pair.js).
  final reels = File('pocketbase/pb_public/watch/reels/reels.js').readAsStringSync();
  final pair = File('pocketbase/pb_public/watch/pair.js').readAsStringSync();

  test('мост звонка зовёт приложение тем же именем', () {
    expect(pair.contains("callHandler('watchVoice'"), isTrue);
    expect(pair.contains('window.watchVoiceState'), isTrue,
        reason: 'приложение отвечает именно этим вызовом');
  });

  test('лента зовёт те же действия звонка', () {
    for (final action in ['call', 'hangup', 'mic']) {
      expect(reels.contains("say('$action')"), isTrue, reason: 'лента обязана слать действие $action');
    }
    for (final state in ['connecting', 'live', 'failed']) {
      expect(reels.contains("'$state'"), isTrue, reason: 'лента знает $state');
    }
  });

  test('экран комнаты не отрезает высоту у WebView', () {
    expect(screen.contains('bottomNavigationBar'), isFalse,
        reason: 'панель под WebView меняет его размер уже после загрузки');
  });

  test('приложение слушает мост страницы', () {
    expect(screen.contains("handlerName: 'watchVoice'"), isTrue);
    expect(screen.contains('watchVoiceState'), isTrue,
        reason: 'без ответа страница не узнает, что связь поднялась');
  });

  test('страница и приложение зовут действия одинаково', () {
    for (final action in ['call', 'hangup', 'mic']) {
      expect(page.contains("say('$action')"), isTrue,
          reason: 'страница обязана слать действие $action');
      expect(screen.contains("'$action'"), isTrue,
          reason: 'приложение обязано разбирать действие $action');
    }
  });

  test('громкость голоса: действие и поле названы одинаково', () {
    // Ползунок «Голос» (отзыв 06.12.2026): страница шлёт `volume` со
    // значением, приложение отвечает уровнем в `voiceVolume`. Без поля
    // страница строку голоса не показывает — так старые сборки не получают
    // ползунок, который ничего не двигает.
    expect(page.contains("say('volume'"), isTrue, reason: 'страница шлёт volume');
    expect(screen.contains("'volume'"), isTrue, reason: 'приложение разбирает volume');
    expect(page.contains('voiceVolume'), isTrue, reason: 'страница ждёт voiceVolume');
    expect(screen.contains("'voiceVolume'"), isTrue, reason: 'приложение шлёт voiceVolume');
  });

  test('состояния звонка названы одинаково с обеих сторон', () {
    for (final state in ['connecting', 'live', 'failed']) {
      expect(page.contains("'$state'"), isTrue, reason: 'страница знает $state');
      expect(screen.contains("'$state'"), isTrue, reason: 'приложение шлёт $state');
    }
  });
}
