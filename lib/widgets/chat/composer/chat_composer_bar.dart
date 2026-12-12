import 'package:flutter/material.dart';

import '../../../theme/profile_theme.dart';
import '../chat_haptics.dart';

/// Геометрия поля ввода чата — вариант «А. Одна капсула» (выбор владельца
/// 12.12.2026, холст https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K).
/// Всё живёт внутри одной капсулы высотой 52: скрепка, текст, мордочка и
/// кнопка записи — круги по 44, отступ 4 со всех сторон, значки 24 по
/// центру. Прежнее поле было около 50, кнопка рядом 48, полоса записи 52, и
/// владелец видел это: «кривой… кнопки разные, фу».
const double kComposerHeight = 52;
const double kComposerInner = 44;
const double kComposerInset = 4;
const double kComposerRadius = kComposerHeight / 2;

/// Мордочка и микрофон — один блок на две кнопки (сплит-кнопка M3
/// Expressive): щель между половинами и малые внутренние углы.
const double kComposerSplitGap = 2;
const double kComposerSplitInner = 6;

/// Отступ текста в поле небольшой: высоту строки 44 держит минимум, а текст
/// встаёт по центру. Так капсула в одну строку выходит ровно 52 и со шрифтом
/// 16, и с крупным шрифтом системы до строки в 24 точки.
InputDecoration composerFieldDecoration({
  required String hint,
  TextStyle? hintStyle,
}) =>
    InputDecoration(
      hintText: hint,
      hintMaxLines: 1,
      hintStyle: hintStyle,
      isDense: true,
      filled: false,
      contentPadding: const EdgeInsets.symmetric(vertical: 10),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
    );

/// Поле ввода чата целиком: подсказка над капсулой (во время записи) и сама
/// капсула — карточки ответа и правки сверху, строка ввода снизу.
///
/// Экран отдаёт сюда готовые части — свой `TextField`, кнопку записи, кнопку
/// оформления, — а раскладка и движение живут здесь, поэтому их можно
/// проверить тестом без всего экрана чата.
class ChatComposerBar extends StatelessWidget {
  const ChatComposerBar({
    super.key,
    required this.attachButton,
    required this.field,
    this.sendButton,
    this.fieldTrailing,
    this.banners = const [],
    this.filled = false,
    this.replaceField,
    this.above,
    this.capsuleColor,
    this.scheme,
  });

  final Widget attachButton;
  final Widget field;

  /// Кнопка записи и отправки (44). null — запись закреплена, у строки
  /// записи своя кнопка «отправить».
  ///
  /// Под ключом `composer-send`: пока идёт запись, скрепка и текст сменяются
  /// строкой записи, а кнопка остаётся тем же элементом — палец держит её,
  /// и жест не рвётся.
  final Widget? sendButton;

  /// Кнопка оформления справа от текста (44).
  final Widget? fieldTrailing;

  /// Ответ, правка, прикреплённое воспоминание — карточки внутри капсулы.
  final List<Widget> banners;

  /// В поле есть текст: капсула чуть наливается цветом темы — черновик
  /// становится похож на сообщение, которое вот-вот уйдёт.
  final bool filled;

  /// Идёт запись: вместо скрепки, текста и мордочки — строка записи (44).
  final Widget? replaceField;

  /// Над капсулой: подсказка жестов во время записи.
  final Widget? above;

  /// Цвет капсулы поверх обычного: краснеет, когда запись ведут к отмене.
  final Color? capsuleColor;

  final ColorScheme? scheme;

  @override
  Widget build(BuildContext context) {
    final cs = scheme ?? Theme.of(context).colorScheme;
    final color = capsuleColor ??
        (filled
            ? Color.alphaBlend(cs.primary.withValues(alpha: 0.07), cs.surfaceContainerHigh)
            : cs.surfaceContainerHigh);

    Widget round(Widget child) =>
        SizedBox(width: kComposerInner, height: kComposerInner, child: child);

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (replaceField != null)
          Expanded(child: SizedBox(height: kComposerInner, child: replaceField))
        else ...[
          KeyedSubtree(key: const ValueKey('composer-attach'), child: round(attachButton)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: kComposerInner),
                // heightFactor: 1 — высота по тексту, а не по всему месту,
                // которое даёт родитель.
                child: Align(
                  alignment: Alignment.centerLeft,
                  heightFactor: 1,
                  child: field,
                ),
              ),
            ),
          ),
          if (fieldTrailing != null) round(fieldTrailing!),
        ],
        if (sendButton != null) ...[
          SizedBox(
            width: replaceField == null && fieldTrailing != null ? kComposerSplitGap : kComposerInset,
          ),
          KeyedSubtree(key: const ValueKey('composer-send'), child: round(sendButton!)),
        ],
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: above == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Center(child: above),
                ),
        ),
        AnimatedContainer(
          key: const ValueKey('composer-capsule'),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: kComposerHeight),
          padding: const EdgeInsets.all(kComposerInset),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(kComposerRadius),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Карточки ответа и правки появляются и уходят плавно: капсула
              // мягко растёт и сжимается, строка ввода не прыгает.
              AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final b in banners)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 2, 2, kComposerInset),
                        child: b,
                      ),
                  ],
                ),
              ),
              row,
            ],
          ),
        ),
      ],
    );
  }
}

/// Скрепка: круг 44 цвета фона внутри капсулы. Пока лист вложений открыт,
/// скрепка плавно поворачивается — понятно, что тем же местом лист
/// закрывается.
class ComposerAttachButton extends StatefulWidget {
  const ComposerAttachButton({
    super.key,
    required this.open,
    required this.onTap,
    this.tooltip,
    this.scheme,
  });

  final bool open;
  final VoidCallback onTap;
  final String? tooltip;
  final ColorScheme? scheme;

  @override
  State<ComposerAttachButton> createState() => _ComposerAttachButtonState();
}

class _ComposerAttachButtonState extends State<ComposerAttachButton> {
  bool _down = false;

  void _setDown(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme ?? Theme.of(context).colorScheme;
    final button = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setDown(true),
      onTapCancel: () => _setDown(false),
      onTapUp: (_) => _setDown(false),
      onTap: () {
        ChatHaptics.tap();
        widget.onTap();
      },
      child: AnimatedScale(
        // Нажатие — мягкое проседание, без подскока на отпускании.
        scale: _down ? 0.9 : 1,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          width: kComposerInner,
          height: kComposerInner,
          decoration: BoxDecoration(
            color: widget.open ? cs.primaryContainer : cs.surface,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          // Скрепка лежит наискосок, как в макете; открытый лист доворачивает
          // её ещё на восьмую оборота — в крестик она не превращается, но
          // движение говорит «нажми ещё раз — закроется».
          child: AnimatedRotation(
            turns: widget.open ? 0.125 : 0,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeInOutCubicEmphasized,
            child: Transform.rotate(
              angle: 0.785398, // 45°
              child: Icon(
                widget.open ? Icons.close_rounded : Icons.attach_file_rounded,
                size: 24,
                color: cs.primary,
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: widget.tooltip == null
          ? button
          : Tooltip(message: widget.tooltip!, child: button),
    );
  }
}

/// Карточка внутри капсулы над строкой ввода: ответ, правка, прикреплённое
/// воспоминание. Цвета фона — светлый островок в капсуле, как в макете А.
class ComposerBanner extends StatelessWidget {
  const ComposerBanner({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    required this.onClose,
    this.scheme,
  });

  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onClose;
  final ColorScheme? scheme;

  @override
  Widget build(BuildContext context) {
    final cs = scheme ?? Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 8), child: child),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: cs.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: ProfileTheme.bodyFont,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: ProfileTheme.bodyFont,
                      fontSize: 13.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () {
                ChatHaptics.tap();
                onClose();
              },
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, size: 20, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
