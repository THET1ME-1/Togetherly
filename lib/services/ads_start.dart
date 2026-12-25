import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:yandex_mobileads/mobile_ads.dart' as yandex;

import '../debug/frame_log.dart';
import '../debug/perf_ablate.dart';
import 'launch_calm.dart';
import 'plus_service.dart';
import 'web_start.dart';

// ATT/трекинг убран НАМЕРЕННО: приложение НЕ отслеживает пользователей
// (в App Store Connect: App Privacy → Tracking = None). Без ATT-авторизации
// iOS отдаёт обнулённый IDFA, и AdMob/Yandex показывают неперсональную рекламу.
// Так снят реджект 2.1: ATT-попап всё равно не мог показаться на устройстве
// ревьюера с выключенным системным тумблером «Allow Apps to Request to Track».

/// Рекламный модуль поднимается один раз и только тому, кому реклама нужна.
///
/// Модуль тянет за собой браузер системы и свою статистику. С Togetherly+
/// рекламы нет, и на входе он не запускается вовсе (владелец, 25.12.2026).
/// Купивший, который сам открыл ролик за монеты, поднимет его в этот момент:
/// каждая загрузка рекламы сперва зовёт [ensure].
///
/// Автозапуск Яндекса при старте процесса выключен в манифесте, поэтому без
/// [ensure] модуля нет совсем.
class AdsStart {
  AdsStart._();

  /// Ставит `main`. Без него (тесты, фоновые входы) модуль не поднимается.
  static bool _armed = false;
  static void arm() => _armed = true;

  /// Сам подъём; тест подменяет.
  @visibleForTesting
  static Future<void> Function() boot = _consentAndInit;

  @visibleForTesting
  static void debugReset({bool armed = false, Future<void> Function()? boot}) {
    _armed = armed;
    AdsStart.boot = boot ?? _consentAndInit;
    _started = null;
    _hurry = Completer<void>();
  }

  static Future<void>? _started;
  static Completer<void> _hurry = Completer<void>();

  /// Поднят или поднимается.
  static bool get started => _started != null;

  /// На входе: тому, у кого Плюс, — ничего.
  static Future<void> onLaunch() async {
    await PlusService.instance.ensureLoaded();
    if (PlusService.instance.active) return;
    await ensure();
  }

  /// Дождаться модуля перед загрузкой рекламы. На входе он ждёт, пока главную
  /// не листают, но не дольше шести секунд; [now] — человек уже просит ролик.
  static Future<void> ensure({bool now = false}) {
    if (!_armed) return Future<void>.value();
    if (now && !_hurry.isCompleted) _hurry.complete();
    return _started ??= _start();
  }

  static Future<void> _start() async {
    await Future.any<void>([
      LaunchCalm.instance.turn(cap: const Duration(seconds: 6)),
      _hurry.future,
    ]);
    if (PerfAblate.off('ads_init')) return;
    FrameLog.mark('реклама: начало');
    try {
      await boot();
    } catch (e) {
      debugPrint('AdsStart: реклама не поднялась — $e');
    }
    FrameLog.mark('реклама: конец');
  }

  /// Запрашивает согласие GDPR (UMP), затем инициализирует рекламу: Яндекс —
  /// основная сеть, AdMob — запасная (с 14.11.2026, грузится только после
  /// отказа Яндекса).
  ///
  /// Без окна согласия рекламу в ЕЭЗ показывать нельзя. UMP пишет стандартную
  /// строку согласия IAB TCF, её читают оба SDK. Инициализация — только ПОСЛЕ
  /// согласия, иначе на устройствах из ЕЭЗ SDK стартует без него.
  static Future<void> _consentAndInit() async {
    await WebStart.ready();
    final params = ConsentRequestParameters(
      consentDebugSettings: kDebugMode
          ? ConsentDebugSettings(
              debugGeography: DebugGeography.debugGeographyEea,
              testIdentifiers: <String>[],
            )
          : null,
    );

    final completer = Completer<void>();

    ConsentInformation.instance.requestConsentInfoUpdate(
      params,
      () async {
        try {
          await ConsentForm.loadAndShowConsentFormIfRequired((error) {
            if (error != null) debugPrint('UMP form error: $error');
          });
        } finally {
          completer.complete();
        }
      },
      (FormError error) {
        debugPrint('UMP update error: $error');
        completer.complete();
      },
    );

    // Таймаут 5 с — не блокируем запуск если UMP завис
    await completer.future.timeout(const Duration(seconds: 5), onTimeout: () {});

    try {
      await yandex.YandexAds.initialize();
    } catch (e) {
      debugPrint('Yandex Ads init failed: $e');
    }
    // Запасная сеть: закрывает тех, до кого Яндекс не достаёт (Украина), и его
    // пустые ответы.
    try {
      await MobileAds.instance.initialize();
    } catch (e) {
      debugPrint('AdMob init failed: $e');
    }
  }
}
