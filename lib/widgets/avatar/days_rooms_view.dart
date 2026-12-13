import 'package:flutter/material.dart';

import '../../models/avatar_look.dart';
import '../../models/days_rooms.dart';
import '../../models/doing.dart';
import '../doing/doing_rooms.dart';
import 'avatar_view.dart';

const Color _paperLight = Color(0xFFFFFDFC);
const Color _paperDark = Color(0xFFFFF1F3);
const Color _pen = Color(0xFF4B2A31);
const Color _heart = Color(0xFFE8556F);

/// Виджет «Дни вместе» внутри приложения (13.12.2026): две комнатки, как
/// «Чем заняты», в каждой свой аватар на полу, на стыке кружок с числом.
///
/// Рисунок повторяет нативный (`DaysRoomsPainter.kt`, iPhone —
/// `DaysStreakStatsWidgets.swift`), размеры — `DaysRoomsSpec`. В режиме «Наши
/// фото» вместо аватаров — [myPhoto] и [partnerPhoto].
class DaysRoomsView extends StatelessWidget {
  const DaysRoomsView({
    super.key,
    required this.me,
    required this.partner,
    required this.myWall,
    required this.partnerWall,
    required this.days,
    required this.unit,
    this.caption = '',
    this.since = '',
    this.myPhoto,
    this.partnerPhoto,
    this.aspectRatio = 338 / 158,
  });

  final AvatarLook me;
  final AvatarLook partner;
  final Color myWall;
  final Color partnerWall;
  final String days;
  final String unit;
  final String caption;
  final String since;
  final Widget? myPhoto;
  final Widget? partnerPhoto;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    final paper = Theme.of(context).brightness == Brightness.dark ? _paperDark : _paperLight;
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          final u = w / 100;
          final half = (w - DaysRoomsSpec.gap * u) / 2;
          final side = daysAvatarSide(w, h);
          final photos = myPhoto != null && partnerPhoto != null;
          return ClipRRect(
            borderRadius: BorderRadius.circular(DaysRoomsSpec.outer * u),
            child: ColoredBox(
              color: paper,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: half,
                    child: _room(myWall, true, u, h, side, photos ? myPhoto : null, paper, photos ? null : me),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: half,
                    child: _room(partnerWall, false, u, h, side, photos ? partnerPhoto : null, paper, photos ? null : partner),
                  ),
                  if (caption.isNotEmpty)
                    Positioned(
                      top: DaysRoomsSpec.chipEdge * u,
                      left: 0,
                      right: 0,
                      child: Center(child: _chip(caption, u, paper)),
                    ),
                  if (since.isNotEmpty)
                    Positioned(
                      bottom: DaysRoomsSpec.chipEdge * u,
                      left: 0,
                      right: 0,
                      child: Center(child: _chip(since, u, paper)),
                    ),
                  Center(child: _disc(u, paper)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _room(Color wall, bool mine, double u, double h, double side, Widget? photo, Color paper, AvatarLook? look) {
    final inner = Radius.circular(DaysRoomsSpec.inner * u);
    final d = (h - 22 * u).clamp(12 * u, DaysRoomsSpec.photoMax * u);
    return ClipRRect(
      borderRadius: mine ? BorderRadius.horizontal(right: inner) : BorderRadius.horizontal(left: inner),
      child: CustomPaint(
        painter: RoomWallPainter(wall: wall, floor: roomFloor(wall), u: u),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // Холст аватара стоит на полу, лицом к стыку.
            if (look != null)
              Positioned(
                left: mine ? DaysRoomsSpec.inset * u : null,
                right: mine ? null : DaysRoomsSpec.inset * u,
                bottom: 0,
                width: side,
                height: side,
                child: AvatarView(look: look, flip: mine),
              ),
            if (photo != null)
              Align(
                alignment: const Alignment(0, 0.12),
                child: Container(
                  width: d + 1.8 * u,
                  height: d + 1.8 * u,
                  padding: EdgeInsets.all(0.9 * u),
                  decoration: ShapeDecoration(
                    color: paper,
                    shape: CircleBorder(
                      side: BorderSide(color: _pen.withValues(alpha: 0.12), width: 0.35 * u),
                    ),
                  ),
                  child: ClipOval(child: photo),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String text, double u, Color paper) => Container(
    height: DaysRoomsSpec.chipHeight * u,
    constraints: BoxConstraints(maxWidth: 60 * u),
    padding: EdgeInsets.symmetric(horizontal: DaysRoomsSpec.chipPad * u),
    decoration: ShapeDecoration(
      color: paper,
      shape: StadiumBorder(
        side: BorderSide(color: _pen.withValues(alpha: 0.12), width: 0.35 * u),
      ),
    ),
    // по ширине подписи, а не на всю доступную ширину
    child: Center(
      widthFactor: 1,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: 'Onest', fontSize: DaysRoomsSpec.chipText * u, fontWeight: FontWeight.w700, color: _pen, height: 1),
      ),
    ),
  );

  Widget _disc(double u, Color paper) {
    final r = DaysRoomsSpec.discRadius * u;
    return Container(
      width: 2 * r,
      height: 2 * r,
      decoration: ShapeDecoration(
        color: paper,
        shape: CircleBorder(
          side: BorderSide(color: _pen.withValues(alpha: 0.12), width: 0.35 * u),
        ),
      ),
      child: days.isEmpty
          // без числа (редактор аватара) — одно сердце, как в «Чем заняты»
          ? Icon(Icons.favorite_rounded, size: DaysRoomsSpec.heart * u * 2.2, color: _heart)
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.favorite_rounded, size: DaysRoomsSpec.heart * u * 1.15, color: _heart),
                SizedBox(
                  width: 2 * r - 3.2 * u,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      days,
                      style: TextStyle(
                        fontFamily: 'Unbounded',
                        fontSize: DaysRoomsSpec.numberText * u,
                        fontWeight: FontWeight.w800,
                        color: _pen,
                        height: 1,
                        letterSpacing: -0.02 * DaysRoomsSpec.numberText * u,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 0.2 * u),
                Text(
                  unit,
                  style: TextStyle(
                    fontFamily: 'Onest',
                    fontSize: DaysRoomsSpec.unitText * u,
                    fontWeight: FontWeight.w700,
                    color: _pen,
                    height: 1,
                  ),
                ),
              ],
            ),
    );
  }
}
