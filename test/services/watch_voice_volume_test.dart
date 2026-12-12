import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/ui_prefs.dart';
import 'package:love_app/services/watch_voice_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Громкость собеседника отдельно от видео (отзыв 06.12.2026).
///
/// Страница комнаты шлёт по мосту `{action: 'volume', value}`, где value —
/// усиление голоса 0..2. Значение приходит из WebView, то есть снаружи: его
/// надо разобрать и зажать, иначе кривое число ушло бы в WebRTC как есть.
void main() {
  group('voiceGain', () {
    test('число в пределах берётся как есть', () {
      expect(voiceGain(1.5), 1.5);
      expect(voiceGain(0), 0);
      expect(voiceGain(2), 2);
    });

    test('строка с числом тоже годится', () {
      expect(voiceGain('0.4'), 0.4);
    });

    test('за пределами зажимается в 0..2', () {
      expect(voiceGain(-1), 0);
      expect(voiceGain(7), 2);
    });

    test('мусор не меняет громкость', () {
      expect(voiceGain(null), isNull);
      expect(voiceGain('громко'), isNull);
      expect(voiceGain(double.nan), isNull);
      expect(voiceGain(double.infinity), isNull);
    });
  });

  group('UiPrefs.watchVoiceVolume', () {
    test('по умолчанию голос на 100%', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await UiPrefs.watchVoiceVolume(), 1.0);
    });

    test('уровень переживает перезапуск', () async {
      SharedPreferences.setMockInitialValues({});
      await UiPrefs.setWatchVoiceVolume(0.35);
      expect(await UiPrefs.watchVoiceVolume(), 0.35);
    });
  });
}
