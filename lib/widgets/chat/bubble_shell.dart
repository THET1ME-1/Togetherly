import 'package:flutter/material.dart';

import '../../models/chat_look.dart';
import 'bubble_looks.dart';

/// Псевдослучайное 0..1 по номеру сообщения: углы и наклон пузыря стабильны
/// между кадрами, а двух одинаковых пузырей нет.
double seededUnit(int seed, int salt) {
  var x = (seed ^ (salt * 0x9E3779B1)) & 0x7fffffff;
  x = (x * 1103515245 + 12345) & 0x7fffffff;
  return (x % 100000) / 100000.0;
}

/// Рамка вокруг вложения внутри пузыря.
const double kBubbleMediaInset = 4;

/// Оболочка пузыря чата: форма (кривые углы и хвостик в нашем виде, ровные
/// углы в обычном, наклейка, пиксели), поля и наклон — то, что рисует лента.
/// Вынесено из экрана чата, чтобы пузырь со вложениями можно было снять
/// снимком во всех видах.
class ChatBubbleShell extends StatelessWidget {
  const ChatBubbleShell({
    super.key,
    required this.look,
    required this.color,
    required this.seed,
    required this.isMine,
    required this.maxWidth,
    required this.child,
    this.tight = false,
    this.faceRoom = false,
  });

  final ChatLook look;
  final Color color;

  /// Номер сообщения: от него углы и наклон.
  final int seed;
  final bool isMine;
  final double maxWidth;
  final Widget child;

  /// Альбом и карта: рамка 4 точки со всех сторон, как у фото в мессенджерах.
  final bool tight;

  /// Место под мордочку: больше воздуха вокруг текста.
  final bool faceRoom;

  /// Наклон «криво расположены»; в обычном и пиксельном виде — ровно.
  static double tiltOf(ChatLook look, int seed) => switch (look) {
        ChatLook.material || ChatLook.pixel => 0.0,
        _ => (seededUnit(seed, 5) - 0.5) * 0.045,
      };

  static double tailDropOf(ChatLook look) => switch (look) {
        ChatLook.cozy => 9.0,
        ChatLook.pixel => PixelBubblePainter.tailDrop,
        _ => 0.0,
      };

  @override
  Widget build(BuildContext context) {
    final material = look == ChatLook.material;
    // Обычный вид: ровные 20 и подрезанный угол со стороны отправителя — так
    // выглядят пузыри в M3. Наш вид оставляет кривые углы.
    final corners = material
        ? BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(isMine ? 20 : 6),
            bottomRight: Radius.circular(isMine ? 6 : 20),
          )
        : BorderRadius.only(
            topLeft: Radius.circular(15 + seededUnit(seed, 1) * 17),
            topRight: Radius.circular(15 + seededUnit(seed, 2) * 17),
            bottomLeft: Radius.circular(15 + seededUnit(seed, 3) * 17),
            bottomRight: Radius.circular(15 + seededUnit(seed, 4) * 17),
          );
    final tailDrop = tailDropOf(look);
    final CustomPainter painter = switch (look) {
      ChatLook.sticker => StickerBubblePainter(color: color, seed: seed, frame: StickerBoilScope.of(context)),
      ChatLook.pixel => PixelBubblePainter(color: color, tailLeft: !isMine),
      _ => ChatBubblePainter(color: color, corners: corners, tailLeft: !isMine, tailDrop: tailDrop),
    };
    // Наклейке нужны поля под кайму и контур, пикселю — под хвостик-лесенку.
    final extra = look == ChatLook.sticker ? kStickerInset : 0.0;
    // У текста низ прежний: +9 под хвостик (у обычного — воздух). У вложения
    // рамка ровная — снизу только сам хвостик.
    final low = switch (look) {
      ChatLook.cozy || ChatLook.material => 9.0,
      _ => tailDrop,
    };
    final padding = tight
        ? EdgeInsets.fromLTRB(kBubbleMediaInset + extra, kBubbleMediaInset + extra, kBubbleMediaInset + extra,
            kBubbleMediaInset + tailDrop + extra)
        : faceRoom
            ? EdgeInsets.fromLTRB(18 + extra, 22 + extra, 18 + extra, 22 + low + extra)
            : EdgeInsets.fromLTRB(14 + extra, 10 + extra, 14 + extra, 10 + low + extra);
    return CustomPaint(
      painter: painter,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: padding,
        child: child,
      ),
    );
  }
}

/// Пузырь нашего и обычного вида: тело с углами и хвостик-клювик со стороны
/// отправителя.
class ChatBubblePainter extends CustomPainter {
  final Color color;
  final BorderRadius corners;
  final bool tailLeft;
  final double tailDrop;
  const ChatBubblePainter({
    required this.color,
    required this.corners,
    required this.tailLeft,
    required this.tailDrop,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bodyH = size.height - tailDrop;
    final body = Path()
      ..addRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(0, 0, size.width, bodyH),
          topLeft: corners.topLeft,
          topRight: corners.topRight,
          bottomLeft: corners.bottomLeft,
          bottomRight: corners.bottomRight,
        ),
      );
    final tail = Path();
    final by = bodyH;
    if (tailLeft) {
      final cx = corners.bottomLeft.x.clamp(8.0, 26.0);
      tail.moveTo(cx, by - 5);
      tail.quadraticBezierTo(2, by + tailDrop, cx + 11, by);
      tail.close();
    } else {
      final cx = size.width - corners.bottomRight.x.clamp(8.0, 26.0);
      tail.moveTo(cx, by - 5);
      tail.quadraticBezierTo(size.width - 2, by + tailDrop, cx - 11, by);
      tail.close();
    }
    final full = Path.combine(PathOperation.union, body, tail);
    canvas.drawPath(
      full,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(ChatBubblePainter old) =>
      old.color != color || old.corners != corners || old.tailLeft != tailLeft || old.tailDrop != tailDrop;
}
