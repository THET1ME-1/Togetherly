import 'dart:async';

import 'package:flutter/material.dart';

import 'chat_haptics.dart';
import 'composer/chat_composer_bar.dart' show kComposerInner, kComposerSplitInner;
import 'note_shape_view.dart';
import 'note_shapes.dart';

/// Куда увели палец во время записи.
enum VoiceGesture {
  /// Держим на месте — пишем.
  recording,

  /// Увели влево за порог — отпустишь, и запись пропадёт.
  cancelling,

  /// Увели вверх за порог — запись закрепится, палец можно убрать.
  locking,
}

/// Одна кнопка в правом краю капсулы ввода: пока текста нет — микрофон, с
/// первым символом — стрелка.
///
/// Вариант «А. Одна капсула» (выбор владельца 12.12.2026): круг 44 цвета
/// темы, значок сменяется поворотом и масштабом — кнопка читается как одна и
/// та же, просто в другом настроении. Под пальцем вокруг вырастает мягкое
/// кольцо; в покое не движется ничего.
///
/// Жесты записи: держишь — пишет, ведёшь влево — отмена, вверх —
/// закрепление, отпустил на месте — отправилось. На каждом переломе короткая
/// вибрация, чтобы понять происходящее, не глядя на экран.
class SendMicButton extends StatefulWidget {
  final bool hasText;

  /// Правим сообщение — вместо самолётика галочка, микрофон недоступен.
  final bool editing;

  /// Режим фигурки: вместо микрофона на кнопке стоит выбранная форма.
  final bool noteMode;

  /// Какая форма нарисована на кнопке. null — обычный микрофон.
  final NoteShape? noteShape;

  /// Короткое касание переключает микрофон и фигурку. Запись короче 0,8 с и
  /// так отбрасывается, поэтому место под тап было свободно.
  final VoidCallback? onModeToggle;

  /// Держать палец не обязательно: удержание ЗАПУСКАЕТ съёмку, дальше она
  /// идёт сама, а отправляют её кнопкой. Так снимают фигурку — держать
  /// телефон одной рукой и одновременно давить кнопку неудобно, а кадр от
  /// этого дрожит. У голосовых прежний порядок: отпустил — отправилось.
  final bool handsFree;

  /// Слева вплотную кнопка оформления: одним блоком на две кнопки.
  final bool joined;

  final Color primary;
  final Color onPrimary;
  final Color idleBackground;
  final Color idleForeground;

  final VoidCallback onSend;

  /// Долгое нажатие при набранном тексте: «отправить к утру» и своё время.
  final VoidCallback? onSendLater;

  /// Палец опустился на микрофон: начинаем запись.
  final VoidCallback onRecordStart;

  /// Палец поехал: сообщаем экрану, что будет при отпускании.
  final ValueChanged<VoiceGesture> onRecordGesture;

  /// Палец поднялся: [cancelled] — стереть, [locked] — оставить запись идти.
  final void Function({required bool cancelled, required bool locked})
  onRecordEnd;

  const SendMicButton({
    super.key,
    required this.hasText,
    required this.editing,
    this.noteMode = false,
    this.noteShape,
    this.onModeToggle,
    this.handsFree = false,
    this.joined = false,
    required this.primary,
    required this.onPrimary,
    required this.idleBackground,
    required this.idleForeground,
    required this.onSend,
    this.onSendLater,
    required this.onRecordStart,
    required this.onRecordGesture,
    required this.onRecordEnd,
  });

  @override
  State<SendMicButton> createState() => _SendMicButtonState();
}

class _SendMicButtonState extends State<SendMicButton> {
  static bool _activeOf(SendMicButton w) => w.hasText || w.editing;

  @override
  void didUpdateWidget(covariant SendMicButton old) {
    super.didUpdateWidget(old);
    // Микрофон сменился стрелкой (или обратно) — мягкий щелчок.
    if (_activeOf(old) != _activeOf(widget)) ChatHaptics.morph();
  }

  /// Сдвиг пальца, после которого жест засчитывается. Порог небольшой —
  /// «чуть-чуть влево» должно хватать, — но не настолько, чтобы дрожь руки
  /// отменяла запись.
  static const double _cancelAt = 56;
  static const double _lockAt = 48;

  /// Столько палец должен пролежать, чтобы касание стало записью.
  ///
  /// Раньше запись стартовала прямо с касания, и это ломало две вещи разом:
  /// тап поднимал микрофон или камеру (камера падала на занятом микрофоне, а
  /// система спрашивала разрешение посреди чата), а переключение режима не
  /// срабатывало вовсе — экран в этот момент считал, что запись ещё идёт.
  /// Двести миллисекунд человек не замечает, зато кнопка сразу отвечает
  /// нажатием: она вырастает от касания, а не от начала записи.
  static const Duration _holdDelay = Duration(milliseconds: 200);

  bool _pressing = false;
  VoiceGesture _gesture = VoiceGesture.recording;
  Offset _shift = Offset.zero;

  /// Палец пролежал дольше окна тапа — значит человек записывает, а не
  /// переключает режим. Считаем таймером, а не часами: системное время
  /// прыгает (перевод часов, синхронизация), и на прыжке запись превратилась
  /// бы в переключение.
  Timer? _holdTimer;

  /// Запись уже началась (порог удержания пройден).
  bool _recording = false;

  /// Где палец лёг на кнопку: сдвиг считаем от этой точки, а не от центра.
  Offset _origin = Offset.zero;

  void _report(VoiceGesture g) {
    if (g == _gesture) return;
    _gesture = g;
    ChatHaptics.step();
    widget.onRecordGesture(g);
  }

  /// Палец лёг на кнопку: отвечаем нажатием сразу, а запись ставим на таймер.
  void _press() {
    if (widget.hasText || widget.editing) return;
    _recording = false;
    _holdTimer?.cancel();
    _holdTimer = Timer(_holdDelay, _beginRecording);
    setState(() {
      _pressing = true;
      _gesture = VoiceGesture.recording;
      _shift = Offset.zero;
    });
    ChatHaptics.tap();
  }

  /// Порог пройден — теперь это запись.
  void _beginRecording() {
    _holdTimer = null;
    if (!_pressing || !mounted) return;
    _recording = true;
    ChatHaptics.recordStart();
    widget.onRecordStart();
  }

  void _move(Offset delta) {
    if (!_pressing) return;
    // Палец поехал до порога — это не запись и не тап, а промах или прокрутка.
    if (!_recording && delta.distance > 18) {
      _holdTimer?.cancel();
      _holdTimer = null;
      setState(() {
        _pressing = false;
        _shift = Offset.zero;
      });
      return;
    }
    if (!_recording) return;
    setState(() => _shift = delta);
    if (delta.dx <= -_cancelAt) {
      _report(VoiceGesture.cancelling);
    } else if (delta.dy <= -_lockAt) {
      _report(VoiceGesture.locking);
    } else {
      _report(VoiceGesture.recording);
    }
  }

  void _end() {
    if (!_pressing) return;
    _holdTimer?.cancel();
    _holdTimer = null;
    final wasRecording = _recording;
    _recording = false;
    setState(() {
      _pressing = false;
      _shift = Offset.zero;
    });

    // Записи не было — значит это тап, и он меняет режим. Ни микрофон, ни
    // камера при этом не поднимаются: экрану нечего останавливать.
    if (!wasRecording) {
      _gesture = VoiceGesture.recording;
      widget.onModeToggle?.call();
      return;
    }

    // Руки свободны: палец подняли, съёмка продолжается. Отмену жестом влево
    // всё равно уважаем — она уже привычна по голосовым.
    if (widget.handsFree && _gesture != VoiceGesture.cancelling) {
      _gesture = VoiceGesture.recording;
      ChatHaptics.lock();
      widget.onRecordEnd(cancelled: false, locked: true);
      return;
    }

    final cancelled = _gesture == VoiceGesture.cancelling;
    final locked = _gesture == VoiceGesture.locking;
    if (cancelled) {
      ChatHaptics.cancel();
    } else if (locked) {
      ChatHaptics.lock();
    } else {
      ChatHaptics.send();
    }
    widget.onRecordEnd(cancelled: cancelled, locked: locked);
    _gesture = VoiceGesture.recording;
  }

  /// Что нарисовано на кнопке прямо сейчас.
  Widget _glyph(bool cancelling, bool locking, Color fg) {
    final shape = widget.noteShape;
    final plain = cancelling || locking || widget.editing || widget.hasText;
    if (!plain && widget.noteMode && shape != null) {
      return NoteShapeGlyph(
        key: ValueKey('note_${shape.id}'),
        shape: shape,
        size: 24,
        color: fg,
      );
    }
    return Icon(
      cancelling
          ? Icons.delete_outline_rounded
          : locking
          ? Icons.lock_rounded
          : widget.editing
          ? Icons.check_rounded
          : widget.hasText
          ? Icons.arrow_upward_rounded
          : Icons.mic_rounded,
      key: ValueKey(
        '${cancelling}_${locking}_'
        '${widget.editing}_${widget.hasText}',
      ),
      color: fg,
      size: 24,
    );
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.hasText || widget.editing;
    final cancelling = _pressing && _gesture == VoiceGesture.cancelling;
    final locking = _pressing && _gesture == VoiceGesture.locking;
    final cs = Theme.of(context).colorScheme;
    // Круг залит цветом темы и в покое: в капсуле один яркий предмет,
    // скрепка и мордочка — спокойнее. Отмена записи краснеет.
    final bg = cancelling ? cs.errorContainer : widget.primary;
    final fg = cancelling ? cs.onErrorContainer : widget.onPrimary;

    // Кнопка едет за пальцем вдвое медленнее и в пределах жеста: влево до
    // корзины, вверх до замка. Движение читается, а палец не теряет цель.
    final follow = _pressing
        ? Offset(
            (_shift.dx / 2).clamp(-_cancelAt.toDouble(), 0.0),
            (_shift.dy / 2).clamp(-_lockAt.toDouble(), 0.0),
          )
        : Offset.zero;

    return Transform.translate(
      offset: follow,
      child: AnimatedScale(
        // Под пальцем кнопка вырастает мягко, без отскока: движение должно
        // быть нежным (владелец 12.12.2026).
        scale: _pressing ? 1.16 : 1,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        // Запись начинается от касания, а не после долгого нажатия. Раньше
        // стоял onLongPress: полсекунды кнопка молчала, и человек успевал
        // решить, что она не работает. Listener берёт палец сразу и держит
        // его до отпускания, поэтому короткое касание тоже пишет — просто
        // очень недолго.
        child: Listener(
          onPointerDown: active
              ? null
              : (e) {
                  _origin = e.position;
                  _press();
                },
          onPointerMove: active ? null : (e) => _move(e.position - _origin),
          onPointerUp: active ? null : (_) => _end(),
          onPointerCancel: active ? null : (_) => _end(),
          child: GestureDetector(
            onTap: active
                ? () {
                    ChatHaptics.send();
                    widget.onSend();
                  }
                : null,
            onLongPress: widget.hasText && !widget.editing
                ? widget.onSendLater
                : null,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                // Кольцо под пальцем: растёт из-под кнопки, пока идёт
                // запись, и тает, когда палец ушёл. Без пальца его нет вовсе.
                AnimatedScale(
                  key: const ValueKey('send-mic-halo'),
                  scale: _pressing ? 1.45 : 0,
                  duration: Duration(milliseconds: _pressing ? 320 : 200),
                  curve: _pressing ? Curves.easeOutCubic : Curves.easeInCubic,
                  child: Container(
                    width: kComposerInner,
                    height: kComposerInner,
                    decoration: BoxDecoration(
                      color: bg.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                AnimatedContainer(
                  key: const ValueKey('send-mic-circle'),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  width: kComposerInner,
                  height: kComposerInner,
                  // В блоке с мордочкой левые углы малые; под пальцем и на
                  // записи (мордочки рядом нет) — снова круг.
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: widget.joined && !_pressing
                        ? const BorderRadius.horizontal(
                            left: Radius.circular(kComposerSplitInner),
                            right: Radius.circular(kComposerInner / 2),
                          )
                        : BorderRadius.circular(kComposerInner / 2),
                  ),
                  alignment: Alignment.center,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => RotationTransition(
                      turns: Tween<double>(begin: 0.75, end: 1).animate(anim),
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.6, end: 1).animate(anim),
                        child: FadeTransition(opacity: anim, child: child),
                      ),
                    ),
                    child: _glyph(cancelling, locking, fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
