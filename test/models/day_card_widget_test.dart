import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/home_widgets.dart';
import 'package:love_app/l10n/uk/home_widgets.dart';
import 'package:love_app/l10n/zh/home_widgets.dart';
import 'package:love_app/models/day_card_widget.dart';
import 'package:love_app/services/day_card_widget_service.dart';
import 'package:love_app/services/widget_labels.dart';

void main() {
  const a = DayCardAssets.builtin;
  const page = {'op': 'day_open', 'day': '2026-12-27', 'card': 'moon', 'name': 'Луна', 'line': 'Вечер будет  лучше утра', 'deed': 'Напишите друг другу'};

  group('рубашка и стол пары', () {
    test('берутся выбранные, страница хранит рубашку именем файла', () {
      expect(a.backOf('b_koi.webp'), 'b_koi');
      expect(a.tableOf('plain').keys, '#2b5a6e,#35697e,#22495a,#efc267,star');
      expect(a.tableOf('ny').snow, isTrue);
    });
    test('пара не выбирала или рубашка незнакомая — общая', () {
      for (final v in [null, '', 'b_nope.webp', '../x']) {
        expect(a.backOf(v), 'b_ny', reason: '$v');
      }
      expect(a.tableOf(null).keys, a.tableOf('ny').keys);
      expect(a.tableOf('берег').keys, a.tableOf('ny').keys);
    });
    test('новый стол и рубашка приезжают списком с сервера', () {
      final raw = jsonDecode('{"v":1,"table":"sea","back":"b_sea","tables":{"sea":["#112233","#223344","#001122","#ffeedd","star"],"bad":["#1"]},"backs":["b_sea","b_koi"]}');
      final f = DayCardAssets.parse(raw)!;
      expect(f.tableOf(null).keys, '#112233,#223344,#001122,#ffeedd,star');
      expect(f.backOf('b_sea.webp'), 'b_sea');
      expect(f.tables.containsKey('bad'), isFalse);
      expect(DayCardAssets.parse({'tables': {}, 'backs': []}), isNull);
    });
    test('стол читается обратно из ключа', () => expect(DayCardTable.parse(a.tableOf('plain').keys.split(','))!.keys, a.tableOf('plain').keys));
  });

  group('открытая карта', () {
    test('берётся из запроса страницы, лишние пробелы убраны', () {
      final c = DayCard.fromPage(page)!;
      expect((c.day, c.card, c.line), ('2026-12-27', 'moon', 'Вечер будет лучше утра'));
    });
    test('битое и чужое не принимается', () {
      for (final bad in [{...page, 'op': 'ask'}, {...page, 'day': 'вчера'}, {...page, 'card': '../../etc'}, {...page, 'card': ''}]) {
        expect(DayCard.fromPage(bad), isNull);
      }
      expect(DayCard.fromPage({...page, 'line': 'а' * 500})!.line.length, 90);
    });
    test('в полночь карта уже не сегодняшняя', () {
      final c = DayCard.fromPage(page)!;
      expect(c.isToday(DateTime(2026, 12, 27, 23, 59, 59)), isTrue);
      expect(c.isToday(DateTime(2026, 12, 28)), isFalse);
      expect(DayCard.dayKey(DateTime(2027, 1, 5)), '2027-01-05');
    });
  });

  test('виджет только тем, кому открыто гадание с картой дня', () {
    const on = {'on': true, 'page': 'v0123456789ab'};
    expect(DayCardWidgetService.available({...on, 'duo': true}), isTrue);
    expect(DayCardWidgetService.available(on), isFalse);
    expect(DayCardWidgetService.available({'on': false, 'duo': true}), isFalse);
    expect(DayCardWidgetService.available(null), isFalse);
  });

  test('раскладка: карта, Ту и текст не вылезают ни на одном размере', () {
    for (final size in const [Size(338, 158), Size(360, 224), Size(250, 110), Size(290, 140), Size(158, 158), Size(110, 110), Size(150, 210), Size(170, 150), Size(400, 180), Size(364, 382)]) {
      final spec = DayCardSpec(size), all = Offset.zero & size;
      for (final open in [false, true]) {
        final c = spec.card(open: open);
        expect(all.contains(c.topLeft) && all.contains(c.bottomRight - const Offset(.01, .01)), isTrue, reason: 'карта $size $open $c');
        if (spec.wide) {
          final t = spec.text(open: open);
          expect(t.left, greaterThan(c.right), reason: '$size');
          expect(t.width, greaterThan(open ? 85 : 60), reason: 'текст $size');
        }
      }
      expect(all.inflate(.5).contains(spec.tu.bottomRight), isTrue, reason: 'Ту $size ${spec.tu}');
    }
  });

  group('натив', () {
    const k = 'android/app/src/main/kotlin/com/togetherly/love';
    final provider = File('$k/DayCardWidgetProvider.kt').readAsStringSync(), painter = File('$k/DayCardPainter.kt').readAsStringSync();
    final swift = File('ios/TogetherlyWidget/DayCardWidget.swift').readAsStringSync(), manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    test('ключи одни на трёх сторонах', () {
      final keys = {
        ...dayCardLookKeys('G', table: a.tableOf('ny'), backPath: '').keys,
        ...dayCardOpenKeys('G', DayCard.fromPage(page)!, cardPath: '').keys,
      };
      for (final key in keys.where((v) => v.startsWith('daycard_G_'))) {
        final f = key.substring('daycard_G_'.length);
        expect(provider, contains('read("$f")'), reason: f);
        expect(swift, contains('daycard_\\(g)_$f'), reason: f);
      }
      // Пара — выбранная в приложении, на обеих платформах: привязка к паре при
      // установке держала виджет закрытым, пока человек открывал карту другой.
      expect(keys, isNot(contains(kDayCardGroupKey)));
      expect(swift, contains('"$kDayCardGroupKey"'));
      expect(provider, contains('getString("$kDayCardGroupKey"'));
      expect(provider, isNot(contains('getOrBind')));
      for (final f in ['daycard_tu_wow', 'daycard_tu_look']) {
        expect(provider + swift, contains(f));
      }
    });
    test('виджет идёт за парой, чью карту открыли, а не за фоновой синхронизацией', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final saved = <String, Object?>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('home_widget'), (c) async {
        final a = (c.arguments as Map?) ?? const {};
        if (c.method == 'saveWidgetData') saved['${a['id']}'] = a['data'];
        return c.method == 'getWidgetData' ? saved['${a['id']}'] : true;
      });
      DayCardWidgetService.retryAfter = const [Duration.zero];
      final s = DayCardWidgetService.instance;
      await s.onApi('ПАРА1', page, const {'ok': true});
      expect(saved[kDayCardGroupKey], 'ПАРА1');
      expect(saved['daycard_ПАРА1_day'], page['day']);
      await s.onApi('ПАРА2', page, const {'ok': true});
      expect(saved[kDayCardGroupKey], 'ПАРА2');
      await s.sync('ПАРА1');
      expect(saved[kDayCardGroupKey], 'ПАРА2', reason: 'синхронизация другой пары увела виджет');
    });
    test('числа раскладки одни на трёх сторонах', () {
      final dart = File('lib/models/day_card_widget.dart').readAsStringSync();
      for (final n in ['1.45', '280', '93', '92', '86', '134', '158']) {
        for (final (name, src) in [('dart', dart), ('kotlin', painter), ('swift', swift)]) {
          expect(RegExp('(?<![0-9.])${RegExp.escape(n)}f?(?![0-9])').hasMatch(src), isTrue, reason: '$n в $name');
        }
      }
    });
    test('на Android выключен, пока сервер не открыл гадание', () {
      for (final p in DayCardWidgetService.androidProviders.values) {
        expect(manifest, matches(RegExp('android:name="\\.$p"\\s+android:enabled="false"')));
        expect(provider, contains('class $p '));
        expect(kAndroidWidgetProviders, contains(p));
      }
      expect(File('$k/MainActivity.kt').readAsStringSync(), contains('love_app/widget_switch'));
    });
    test('нажатие ведёт к карте на обеих платформах', () {
      const link = 'loveapp://open/fortune?card=1';
      expect(provider, contains(link));
      expect(swift, contains(link));
      expect(File('lib/screens/home_screen.dart').readAsStringSync(), stringContainsInOrder(["final card = screen == 'fortune' && query['card'] == '1'", 'openDayCard: card']));
      expect(File('lib/screens/chest_screen.dart').readAsStringSync(), contains('_fortune.openCard()'));
    });
    test('объявлен на iPhone и назван на всех языках', () {
      expect(File('ios/TogetherlyWidget/TogetherlyWidgetBundle.swift').readAsStringSync(), contains('DayCardWidget()'));
      expect(kIosWidgetKinds, contains('DayCardWidget'));
      expect(File('ios/Runner.xcodeproj/project.pbxproj').readAsLinesSync().where((l) => l.contains('DayCardWidget.swift')).length, 4);
      for (final d in Directory('ios/TogetherlyWidget').listSync().where((e) => e.path.endsWith('.lproj'))) {
        expect(File('${d.path}/Localizable.strings').readAsStringSync(), contains('"Карта дня" = '), reason: d.path);
      }
    });
    test('подписи на девяти языках', () {
      for (final key in ['wlDcTitle', 'wlDcOne', 'wlDcOpen', 'wlDcAbout']) {
        expect(homeWidgetsStrings[key]!.length, 7, reason: key);
        expect(homeWidgetsUk[key], isNotEmpty, reason: key);
        expect(homeWidgetsZh[key], isNotEmpty, reason: key);
      }
      expect(provider, contains('"dc_title"'));
    });
  });
}
