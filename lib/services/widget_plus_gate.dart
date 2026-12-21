import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import 'plus_service.dart';
import 'widget_updates.dart';

/// Замок платных виджетов на самом рабочем столе.
///
/// До 22.12.2026 Togetherly+ спрашивал только каталог приложения, а из меню
/// виджетов телефона платный виджет ставил кто угодно: заметками за месяц
/// пользовались 903 человека без Togetherly+ и 78 с ним. Нативные виджеты живут
/// без Flutter, поэтому приложение кладёт им решение в общие данные, а
/// `PlusWidgetProvider.kt` и `PlusLock.swift` вместо содержимого рисуют
/// заставку, нажатие по ней открывает экран Togetherly+.
///
/// Ошибаться можно только в сторону «открыто»: закрываем лишь после ответа
/// сервера «не куплено» ([PlusService.confirmed]). Нет сети, аккаунт ещё не
/// прочитан, решения в данных нет вовсе — виджет работает.
class WidgetPlusGate {
  const WidgetPlusGate._();

  static const key = 'plus_gate';
  static const untilKey = 'plus_gate_until';

  static bool _listening = false;
  static Map<String, String>? _written;

  /// Что положить виджетам; null — не трогать прежнее решение.
  @visibleForTesting
  static Map<String, String>? verdict({
    required bool purchased,
    required bool confirmed,
    required int trialUntilMs,
    required int nowMs,
  }) {
    if (purchased) return const {key: 'open', untilKey: ''};
    // Срок недели виджет сверяет сам: приложение в этот день могут не открыть.
    if (trialUntilMs > nowMs) return {key: 'trial', untilKey: '$trialUntilMs'};
    if (!confirmed) return null;
    return const {key: 'locked', untilKey: ''};
  }

  /// Записать решение сейчас и переписывать, когда меняется Togetherly+.
  static Future<void> start() async {
    if (!_listening) {
      _listening = true;
      PlusService.instance.addListener(_write);
    }
    await _write();
  }

  static Future<void> _write() async {
    final plus = PlusService.instance;
    final next = verdict(
      purchased: plus.purchased,
      confirmed: plus.confirmed,
      trialUntilMs: plus.trialUntil?.millisecondsSinceEpoch ?? 0,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (next == null || mapEquals(next, _written)) return;
    _written = next;
    try {
      for (final e in next.entries) {
        await HomeWidget.saveWidgetData<String>(e.key, e.value);
      }
      for (final name in kPlusAndroidProviders) {
        unawaited(WidgetUpdates.update(androidName: name).catchError((_) {}));
      }
      for (final kind in kPlusIosKinds) {
        unawaited(WidgetUpdates.update(iOSName: kind).catchError((_) {}));
      }
    } catch (e) {
      _written = null;
      debugPrint('WidgetPlusGate: решение не записалось: $e');
    }
  }
}

/// Платные виджеты Android — те же, что карточки каталога с `plus: true`
/// (сверяет `test/services/widget_plus_gate_test.dart`).
const List<String> kPlusAndroidProviders = [
  'TogetherWidget2x2Provider', 'TogetherWidget4x2Provider', 'TogetherWidget4x4Provider',
  'MissWidget2x2Provider', 'MissWidget4x2Provider', 'MissWidget4x1Provider',
  'CountdownWidget2x2Provider', 'CountdownWidget4x2Provider',
  'YearRingWidget2x2Provider', 'YearRingWidget4x2Provider',
  'YearGridWidget2x2Provider', 'YearGridWidget4x2Provider',
  'MoodTilesWidget2x2Provider', 'MoodTilesWidget4x2Provider',
  'NoteWidget2x2Provider', 'NoteWidget4x2Provider', 'NoteWidget4x4Provider',
];

/// Они же на iPhone (`kind` в расширении).
const List<String> kPlusIosKinds = [
  'TogetherWidget4x2Provider', 'MissWidget4x2Provider', 'CountdownWidget2x2Provider',
  'YearRingWidget4x2Provider', 'YearGridWidget4x2Provider', 'MoodTilesWidget2x2Provider',
  'NoteWidget4x2Provider', 'NoteWidget2x2Provider',
];
