import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/giant_tree.dart';
import 'package:love_app/models/mood_entry.dart';
import 'package:love_app/models/mood_pack.dart';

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
