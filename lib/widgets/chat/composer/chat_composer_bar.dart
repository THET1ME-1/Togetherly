import 'package:flutter/material.dart';

import '../../../theme/profile_theme.dart';
import '../chat_haptics.dart';

/// Геометрия поля ввода чата (направление «Б. Печенька», макет 12.12.2026,
/// https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K). Всё стоит на одной
/// сетке: скрепка, поле и кнопка записи — 52, кнопки внутри поля — 44,
/// отступ внутри поля — 4, между элементами — 8. Прежнее поле было около 50,
/// кнопка 48, полоса записи 52, и владелец видел это: «кривой… кнопки
/// разные, фу».
const double kComposerHeight = 52;
const double kComposerInner = 44;
const double kComposerInset = 4;
const double kComposerGap = 8;
const double kComposerRadius = kComposerHeight / 2;

/// Отступ текста в поле небольшой: высоту строки 44 держит минимум поля, а
/// текст встаёт по центру. Так поле в одну строку выходит ровно 52 и с
/// шрифтом 16, и с крупным шрифтом системы до строки в 24 точки.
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

/// Поле ввода чата целиком: баннеры сверху (ответ, правка, воспоминание) и
/// строка из трёх элементов.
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
    this.scheme,
  });

  final Widget attachButton;
  final Widget field;

  /// Кнопка записи и отправки. null — запись закреплена, у полосы записи
  /// своя кнопка «отправить».
  ///
  /// Под ключом `composer-send`: пока идёт запись, поле сменяется полосой, а
  /// кнопка остаётся тем же элементом — палец держит её, и жест не рвётся.
  final Widget? sendButton;

  /// Кнопка оформления внутри поля справа (44).
  final Widget? fieldTrailing;

  /// Ответ, правка, прикреплённое воспоминание.
  final List<Widget> banners;

  /// В поле есть текст: поле чуть наливается цветом темы — черновик
  /// становится похож на сообщение, которое вот-вот уйдёт.
  final bool filled;

  /// Идёт запись: вместо скрепки и поля — полоса записи той же высоты.
  final Widget? replaceField;

  final ColorScheme? scheme;

  @override
  Widget build(BuildContext context) {
    final cs = scheme ?? Theme.of(context).colorScheme;
    final fieldColor = filled
        ? Color.alphaBlend(cs.primary.withValues(alpha: 0.07), cs.surfaceContainerHigh)
        : cs.surfaceContainerHigh;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (replaceField != null)
          Expanded(child: replaceField!)
        else ...[
          KeyedSubtree(key: const ValueKey('composer-attach'), child: attachButton),
          const SizedBox(width: kComposerGap),
          Expanded(
            child: AnimatedContainer(
              key: const ValueKey('composer-field'),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              constraints: const BoxConstraints(minHeight: kComposerHeight),
              padding: const EdgeInsets.fromLTRB(18, kComposerInset, kComposerInset, kComposerInset),
              decoration: BoxDecoration(
                color: fieldColor,
                borderRadius: BorderRadius.circular(kComposerRadius),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: kComposerInner),
                      // heightFactor: 1 — высота по тексту, а не по всему
                      // месту, которое даёт родитель.
                      child: Align(
                        alignment: Alignment.centerLeft,
                        heightFactor: 1,
                        child: field,
                      ),
                    ),
                  ),
                  if (fieldTrailing != null) ...[
                    const SizedBox(width: kComposerInset),
                    SizedBox(
                      width: kComposerInner,
                      height: kComposerInner,
                      child: fieldTrailing,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (sendButton != null) ...[
          const SizedBox(width: kComposerGap),
          KeyedSubtree(key: const ValueKey('composer-send'), child: sendButton!),
        ],
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Баннеры появляются и уходят плавно: поле мягко съезжает, а не
        // прыгает. Баннер стоит над полем с отступом на ширину кнопки и
        // промежутка, поэтому он не шире самого поля.
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final b in banners)
                Padding(
                  padding: const EdgeInsets.fromLTRB(kComposerHeight + kComposerGap, 0,
                      kComposerHeight + kComposerGap, kComposerGap),
                  child: b,
                ),
            ],
          ),
        ),
        row,
      ],
    );
  }
}

/// Скрепка: круг 52 с плюсом. Пока лист вложений открыт, плюс плавно
/// поворачивается в крестик — понятно, что тем же местом лист закрывается.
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
        scale: _down ? 0.92 : 1,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          width: kComposerHeight,
          height: kComposerHeight,
          decoration: BoxDecoration(
            color: widget.open ? cs.primaryContainer : cs.surfaceContainerHigh,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: AnimatedRotation(
            turns: widget.open ? 0.125 : 0,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeInOutCubicEmphasized,
            child: Icon(Icons.add_rounded, size: 28, color: cs.primary),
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

/// Карточка над полем: ответ, правка, прикреплённое воспоминание.
///
/// Прежний баннер был с цветной полосой слева; теперь это мягкая тональная
/// карточка той же формы, что поле, с крестиком справа.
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
        child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: child),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: cs.onPrimaryContainer),
            const SizedBox(width: 8),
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
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: ProfileTheme.bodyFont,
                      fontSize: 13,
                      color: cs.onPrimaryContainer.withValues(alpha: 0.8),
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
              icon: Icon(Icons.close_rounded, size: 18, color: cs.onPrimaryContainer),
            ),
          ],
        ),
      ),
    );
  }
}
