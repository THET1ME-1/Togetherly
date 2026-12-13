import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/avatar.dart';
import 'package:love_app/l10n/uk/avatar.dart';
import 'package:love_app/l10n/zh/avatar.dart';
import 'package:love_app/models/avatar_look.dart';

/// Строки аватара есть на всех девяти языках, метка `{n}` не потерялась, и у
/// каждой вещи редактора есть название.
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];
  const withN = ['ava.buyAndSave', 'ava.giftKiss'];

  test('каждая строка есть на семи языках словаря', () {
    final gaps = [
      for (final e in avatarStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(avatarUk.keys.toSet(), avatarStrings.keys.toSet());
    expect(avatarZh.keys.toSet(), avatarStrings.keys.toSet());
  });

  test('метка числа на месте', () {
    final lost = [
      for (final key in withN) ...[
        for (final l in langs)
          if (!avatarStrings[key]![l]!.contains('{n}')) '$key:$l',
        if (!avatarUk[key]!.contains('{n}')) '$key:uk',
        if (!avatarZh[key]!.contains('{n}')) '$key:zh',
      ],
    ];
    expect(lost, isEmpty);
  });

  test('у каждой вещи есть название', () {
    final keys = <String>[
      for (final f in kAvatarFronts) 'ava.$f',
      for (final b in kAvatarBacks) 'ava.$b',
      for (final m in kAvatarMaleHairs) 'ava.m_$m',
      'ava.male',
      'ava.lock_bob', 'ava.strand_wavy',
      for (final t in kAvatarTops) 'ava.top_$t',
      for (final e in kAvatarEyeShapes) 'ava.eye_${e ?? 'old'}',
      for (final b in kAvatarBrows) if (b != null) 'ava.brow_$b',
      for (final a in kAvatarAccs) 'ava.acc_$a',
    ];
    expect(keys.where((k) => !avatarStrings.containsKey(k)), isEmpty);
  });
}
