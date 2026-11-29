import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/widget_updates.dart';

/// Шлюз обновлений виджетов рабочего стола (29.11.2026).
///
/// Замер на телефоне владельца: первые секунды после запуска кадры не
/// начинались по 40–100 мс («Frame Request Pending» на всю паузу) — сигнал
/// кадра Android доставляет через главный поток, а тот был занят. За минуту
/// приложение разослало 575 команд «обновить виджет» по 26 видам, хотя на
/// рабочем столе стоял один виджет; каждая рассылка обрабатывается главным
/// потоком.
void main() {
  late List<String> sent;
  late Set<String> installed;
  late int lookups;

  setUp(() {
    sent = [];
    installed = {'LoveWidgetProvider'};
    lookups = 0;
    WidgetUpdates.debugReset(
      send: ({name, androidName, iOSName, qualifiedAndroidName}) async =>
          sent.add(qualifiedAndroidName ?? androidName ?? name ?? iOSName ?? '?'),
      installedProviders: () async {
        lookups++;
        return installed;
      },
      android: true,
    );
  });

  test('виджета нет на рабочем столе — команда не уходит', () {
    fakeAsync((async) {
      WidgetUpdates.foreground = true;
      WidgetUpdates.update(name: 'MoodWidgetProvider', androidName: 'MoodWidgetProvider');
      WidgetUpdates.update(name: 'LoveWidgetProvider', androidName: 'LoveWidgetProvider');
      async.elapse(const Duration(seconds: 1));
      expect(sent, ['LoveWidgetProvider']);
    });
  });

  test('десять просьб подряд об одном виджете — одна команда', () {
    fakeAsync((async) {
      WidgetUpdates.foreground = true;
      for (var i = 0; i < 10; i++) {
        WidgetUpdates.update(name: 'LoveWidgetProvider', androidName: 'LoveWidgetProvider');
        async.elapse(const Duration(milliseconds: 20));
      }
      async.elapse(const Duration(seconds: 1));
      expect(sent, ['LoveWidgetProvider']);
    });
  });

  test('полное имя класса сверяется по короткому', () {
    fakeAsync((async) {
      WidgetUpdates.foreground = true;
      WidgetUpdates.update(name: 'LoveWidgetProvider', androidName: 'LoveWidgetProvider', qualifiedAndroidName: 'com.togetherly.love.LoveWidgetProvider');
      async.elapse(const Duration(seconds: 1));
      expect(sent, ['com.togetherly.love.LoveWidgetProvider']);
    });
  });

  test('в фоне (пуш, виджет) обновление уходит сразу, без склейки', () {
    fakeAsync((async) {
      WidgetUpdates.foreground = false;
      WidgetUpdates.update(name: 'LoveWidgetProvider', androidName: 'LoveWidgetProvider');
      async.flushMicrotasks();
      expect(sent, ['LoveWidgetProvider']);
    });
  });

  test('список виджетов не узнался — обновляем как раньше', () {
    fakeAsync((async) {
      WidgetUpdates.debugReset(
        send: ({name, androidName, iOSName, qualifiedAndroidName}) async => sent.add(androidName ?? name ?? '?'),
        installedProviders: () async => throw Exception('нет ответа'),
        android: true,
      );
      WidgetUpdates.foreground = true;
      WidgetUpdates.update(name: 'MoodWidgetProvider', androidName: 'MoodWidgetProvider');
      async.elapse(const Duration(seconds: 1));
      expect(sent, ['MoodWidgetProvider']);
    });
  });

  test('список стоящих виджетов спрашивается не на каждое обновление', () {
    fakeAsync((async) {
      WidgetUpdates.foreground = true;
      for (var i = 0; i < 5; i++) {
        WidgetUpdates.update(name: 'LoveWidgetProvider', androidName: 'LoveWidgetProvider');
        async.elapse(const Duration(seconds: 1));
      }
      expect(lookups, 1);
      // Закрепили новый виджет — список перечитывается.
      installed = {'LoveWidgetProvider', 'MoodWidgetProvider'};
      WidgetUpdates.installedChanged();
      WidgetUpdates.update(name: 'MoodWidgetProvider', androidName: 'MoodWidgetProvider');
      async.elapse(const Duration(seconds: 1));
      expect(sent.last, 'MoodWidgetProvider');
    });
  });

  test('на iPhone списка нет — склейка есть, отсева нет', () {
    fakeAsync((async) {
      WidgetUpdates.debugReset(
        send: ({name, androidName, iOSName, qualifiedAndroidName}) async => sent.add(iOSName ?? name ?? '?'),
        installedProviders: () async => <String>{},
        android: false,
      );
      WidgetUpdates.foreground = true;
      WidgetUpdates.update(name: 'LoveWidget', iOSName: 'LoveWidget');
      WidgetUpdates.update(name: 'LoveWidget', iOSName: 'LoveWidget');
      async.elapse(const Duration(seconds: 1));
      expect(sent, ['LoveWidget']);
    });
  });
}
