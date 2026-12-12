import 'package:flutter/services.dart';

/// Вибро-отклики чата: у каждого события свой рисунок, чтобы человек
/// различал их пальцем, не глядя на экран (владелец 12.12.2026: «вибро-отклики
/// разнообразные»).
///
/// Рисунок — из стандартных откликов системы: они мягкие, одинаково звучат
/// на Android и iPhone и сами молчат, если человек выключил вибрацию касаний.
/// Двойные отклики разнесены на [_gap] — короче пальцы сливают их в один.
abstract final class ChatHaptics {
  static const Duration _gap = Duration(milliseconds: 70);

  /// Обычное касание кнопки: скрепка, мордочка, пункт листа.
  static Future<void> tap() => HapticFeedback.selectionClick();

  /// Кнопка записи перетекла в круг отправки (первая буква) и обратно.
  static Future<void> morph() => HapticFeedback.selectionClick();

  /// Сообщение ушло: уверенный толчок и следом лёгкое «эхо».
  static Future<void> send() async {
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(_gap);
    await HapticFeedback.lightImpact();
  }

  /// Открылся лист (скрепка, оформление).
  static Future<void> open() => HapticFeedback.lightImpact();

  /// Лист закрылся.
  static Future<void> close() => HapticFeedback.selectionClick();

  /// Палец пролежал достаточно — пошла запись.
  static Future<void> recordStart() => HapticFeedback.mediumImpact();

  /// Запись отменена жестом влево.
  static Future<void> cancel() => HapticFeedback.heavyImpact();

  /// Запись закреплена жестом вверх: два лёгких, как защёлка.
  static Future<void> lock() async {
    await HapticFeedback.lightImpact();
    await Future<void>.delayed(_gap);
    await HapticFeedback.lightImpact();
  }

  /// Палец перешёл порог жеста (к отмене, к замку, обратно).
  static Future<void> step() => HapticFeedback.selectionClick();

  /// Миниатюру подняли для перестановки.
  static Future<void> lift() => HapticFeedback.mediumImpact();

  /// Миниатюру поставили на новое место.
  static Future<void> drop() => HapticFeedback.lightImpact();

  /// Что-то не вышло (предел, нет сети).
  static Future<void> error() => HapticFeedback.heavyImpact();
}
