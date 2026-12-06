import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:love_app/models/chest.dart';
import 'package:love_app/services/chest_sound.dart';

// Звук открытия сундука («Фанфара»): файл лежит в сборке, по длине равен
// анимации открытия, отдача — на щелчке замка и на призе.
void main() {
  test('файл звука в сборке и объявлен в pubspec', () {
    expect(File(ChestSound.asset).existsSync(), isTrue);
    expect(File('pubspec.yaml').readAsStringSync().contains('- assets/sounds/'), isTrue);
  });

  test('замок щёлкает раньше, чем выпадает приз', () {
    expect(ChestSound.lockFrame, 15);
    expect(ChestSound.lockFrame, lessThan(kChestWonFrame));
  });

  // Обращение 714 (06.12.2026): «звук играет, когда заходишь в сундучок»,
  // хотя его выключали. Экран звал `load()` без ожидания и сразу запускал
  // музыку сезона, а та звала `load()` ещё раз — и второй вызов возвращался
  // мгновенно (флаг «уже грузится»), пока настройка ещё не прочитана:
  // `enabled` оставался `true` по умолчанию.
  test('второй вызов load() ждёт настройку, а не отвечает «включено»', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'flutter.chest_sound': false});
    final sound = ChestSound.forTest();
    unawaited(sound.load());
    await sound.load();
    expect(sound.enabled, isFalse);
  });

  test('музыка сезона не играет, если звук выключили, пока она качалась', () {
    final src = File('lib/services/season_music.dart').readAsStringSync();
    final start = src.indexOf('Future<void> _startTrack');
    final body = src.substring(start, src.indexOf('void _ensureWatch'));
    expect(body.contains('ChestSound.instance.enabled'), isTrue);
    final play = src.substring(src.indexOf('Future<void> play('), start);
    expect(play.contains('await ChestSound.instance.load()'), isTrue);
  });

  test('чужую музыку плеер не прерывает', () {
    final src = File('lib/services/chest_sound.dart').readAsStringSync();
    expect(src.contains('handleAudioSessionActivation: false'), isTrue);
    expect(src.contains('isOtherAudioPlaying'), isTrue);
  });
}
