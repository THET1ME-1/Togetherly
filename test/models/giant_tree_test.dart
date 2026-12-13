import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:love_app/models/giant_tree.dart';
import 'package:love_app/models/mood_entry.dart';
import 'package:love_app/models/mood_pack.dart';
import 'package:love_app/services/giant_tree_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

MoodPack _pack(String id, List<String> moods) => MoodPack(
      id: id,
      isFree: true,
      nameRu: id,
      nameEn: id,
      moods: [for (final m in moods) MoodOption(id: m, imagePath: 'https://x/$m.webp', label: m, color: const Color(0xFF000000))],
    );

GiantTreeMe _me({int? place, Map<String, String> picks = const {}, int untilDays = 7}) => GiantTreeMe.fromJson({
      'signed_in': true,
      'uid': 'me',
      'paired': true,
      'place': ?place,
      if (place != null) 'tier': place <= 3 ? 'forever' : place <= 10 ? 'month' : 'week',
      if (place != null && place <= 30) 'picks': picks,
      if (place != null && place <= 30) 'pick_until': kGiantDrawAt.add(Duration(days: untilDays)).millisecondsSinceEpoch,
    });

void main() {
  group('пак «С главной ёлки»', () {
    final packs = [_pack('cloud', ['happy']), _pack(kGiantMoodPackId, kGiantEmotions)];

    test('без выигранных эмоций пака нет', () {
      final shown = packsWithOwnedGiant(packs, const {});
      expect(shown.map((p) => p.id), ['cloud']);
    });

    test('видны только свои эмоции, порядок пака', () {
      final shown = packsWithOwnedGiant(packs, {'emo:squirrel', 'emo:wish', 'frame:x'});
      final giant = shown.firstWhere((p) => p.id == kGiantMoodPackId);
      expect(giant.moods.map((m) => m.id), ['wish', 'squirrel']);
    });

    test('остальные паки не трогаются', () {
      final shown = packsWithOwnedGiant(packs, {'emo:wish'});
      expect(identical(shown.first, packs.first), isTrue);
    });
  });

  group('ответ сервиса игр', () {
    test('место и выбор разбираются', () {
      final me = _me(place: 4, picks: {'me': 'cute', 'her': 'grr'});
      expect(me.won, isTrue);
      expect(me.tier, 'month');
      expect(me.myPick, 'cute');
      expect(me.partnerPick, 'grr');
    });

    test('31 место и без места — не победители', () {
      expect(_me(place: 31).won, isFalse);
      expect(_me().won, isFalse);
    });

    test('мусор вместо полей не роняет разбор', () {
      final me = GiantTreeMe.fromJson({'uid': 5, 'place': 'x', 'picks': 'нет', 'pick_until': null});
      expect(me.won, isFalse);
      expect(me.picks, isEmpty);
    });
  });

  group('что показать при входе', () {
    final now = kGiantDrawAt.add(const Duration(hours: 1));

    test('победитель, письмо не видел — конверт', () {
      expect(giantPromptFor(_me(place: 2), letterSeen: false, now: now), GiantPrompt.letter);
    });

    test('письмо видел, эмоцию не выбрал — выбор, но раз в сутки', () {
      final me = _me(place: 12);
      expect(giantPromptFor(me, letterSeen: true, now: now), GiantPrompt.emotions);
      expect(giantPromptFor(me, letterSeen: true, now: now, emotionsShownAt: now.subtract(const Duration(hours: 3))), GiantPrompt.none);
      expect(giantPromptFor(me, letterSeen: true, now: now, emotionsShownAt: now.subtract(const Duration(hours: 25))), GiantPrompt.emotions);
    });

    test('эмоция выбрана — ничего', () {
      expect(giantPromptFor(_me(place: 12, picks: {'me': 'wish'}), letterSeen: true, now: now), GiantPrompt.none);
    });

    test('неделя выбора вышла — письмо ещё покажем, выбор нет', () {
      final late = kGiantDrawAt.add(const Duration(days: 8));
      expect(giantPromptFor(_me(place: 12), letterSeen: false, now: late), GiantPrompt.letter);
      expect(giantPromptFor(_me(place: 12), letterSeen: true, now: late), GiantPrompt.none);
    });

    test('не победитель — ничего', () {
      expect(giantPromptFor(_me(place: 40), letterSeen: false, now: now), GiantPrompt.none);
    });

    test('до розыгрыша сервис не спрашиваем', () {
      expect(giantChecksActive(kGiantDrawAt.subtract(const Duration(minutes: 1))), isFalse);
      expect(giantChecksActive(kGiantDrawAt), isTrue);
      expect(giantChecksActive(DateTime.utc(2027, 2, 1)), isFalse);
    });

    test('окончательный ответ: не победитель или всё показано и выбрано', () {
      expect(giantAnswerFinal(_me(place: 40), letterSeen: false, now: now), isTrue);
      expect(giantAnswerFinal(_me(), letterSeen: false, now: now), isTrue);
      expect(giantAnswerFinal(_me(place: 3), letterSeen: false, now: now), isFalse, reason: 'письмо ещё не видел');
      expect(giantAnswerFinal(_me(place: 3), letterSeen: true, now: now), isFalse, reason: 'эмоция не выбрана');
      expect(giantAnswerFinal(_me(place: 3, picks: {'me': 'wish'}), letterSeen: true, now: now), isFalse, reason: 'партнёр ещё выберет');
      expect(giantAnswerFinal(_me(place: 3, picks: {'me': 'wish', 'her': 'grr'}), letterSeen: true, now: now), isTrue);
      expect(giantAnswerFinal(_me(place: 3, untilDays: 0), letterSeen: true, now: now), isTrue, reason: 'неделя вышла');
    });

    test('выбранная эмоция, которой нет в покупках, — перечитать профиль', () {
      final me = _me(place: 3, picks: {'me': 'wish', 'her': 'grr'});
      expect(giantPicksMissing(me, {'emo:wish'}), isTrue);
      expect(giantPicksMissing(me, {'emo:wish', 'emo:grr'}), isFalse);
    });
  });

  group('проверка сервиса игр', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(() => GiantTreeService.instance.client = null);

    final after = kGiantDrawAt.add(const Duration(hours: 2));

    test('до розыгрыша по снимку — сервис не спрашиваем', () async {
      final asked = <String>[];
      GiantTreeService.instance.client = MockClient((r) async {
        asked.add(r.url.path);
        return http.Response(jsonEncode({'state': 'closed'}), 200);
      });
      final r = await GiantTreeService.instance.check('p1', after);
      expect(r.prompt, GiantPrompt.none);
      expect(asked, ['/tree/data/state.json']);
    });

    test('не победитель — запоминается, дальше никуда не ходим', () async {
      final asked = <String>[];
      GiantTreeService.instance.client = MockClient((r) async {
        asked.add(r.url.path);
        if (r.url.path.endsWith('state.json')) return http.Response(jsonEncode({'state': 'done'}), 200);
        return http.Response(jsonEncode({'signed_in': true, 'uid': 'me', 'paired': true, 'state': 'done'}), 200);
      });
      expect((await GiantTreeService.instance.check('p1', after)).prompt, GiantPrompt.none);
      asked.clear();
      expect((await GiantTreeService.instance.check('p1', after.add(const Duration(days: 1)))).prompt, GiantPrompt.none);
      expect(asked, isEmpty);
    });

    test('победитель получает конверт, повтор не ждёт паузы', () async {
      GiantTreeService.instance.client = MockClient((r) async {
        if (r.url.path.endsWith('state.json')) return http.Response(jsonEncode({'state': 'done'}), 200);
        return http.Response(
            jsonEncode({'signed_in': true, 'uid': 'me', 'place': 7, 'tier': 'month', 'picks': {}, 'pick_until': after.add(const Duration(days: 6)).millisecondsSinceEpoch}),
            200);
      });
      expect((await GiantTreeService.instance.check('p1', after)).prompt, GiantPrompt.letter);
      // конверт отложили (поверх главной было окно) — на следующем возврате снова
      expect((await GiantTreeService.instance.check('p1', after.add(const Duration(minutes: 5)))).prompt, GiantPrompt.letter);
    });
  });

  group('плитки выбора эмоции', () {
    test('свободная, своя, партнёра и закрытая', () {
      final none = _me(place: 5, picks: {'her': 'grr'});
      expect(giantTileFor('wish', none), GiantTile.free);
      expect(giantTileFor('grr', none), GiantTile.partner);
      final picked = _me(place: 5, picks: {'me': 'cute', 'her': 'grr'});
      expect(giantTileFor('cute', picked), GiantTile.mine);
      expect(giantTileFor('wish', picked), GiantTile.closed);
    });
  });

  test('ряды плиток поровну и без хвоста', () {
    expect(giantTileRows(7, maxPerRow: 4), [4, 3]);
    expect(giantTileRows(7, maxPerRow: 3), [3, 2, 2]);
    expect(giantTileRows(6, maxPerRow: 3), [3, 3]);
  });
}
