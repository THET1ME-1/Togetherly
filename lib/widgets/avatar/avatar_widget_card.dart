import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/user_data.dart';
import '../../screens/avatar_editor_screen.dart';
import '../../services/avatar_service.dart';
import '../../theme/fonts.dart';
import '../color_picker_sheet.dart';
import '../doing/doing_sheet.dart' show kRoomColors;

/// Карточка в настройках виджета «Дни вместе»: вход в редактор аватара и
/// цвет своей комнатки. Сама картинка — превью виджета прямо над карточкой.
///
/// Цвет комнатки общий с «Чем заняты» (владелец 13.12.2026: «тут тоже каждый
/// себе фон выбирает»): одна комнатка человека во всех виджетах, партнёр видит
/// её у себя.
class AvatarWidgetCard extends StatelessWidget {
  final UserData userData;
  final String myGender;
  final String partnerGender;
  final String groupId;

  /// Свой выбранный цвет комнатки (null — цвет темы) и цвет темы для кружка
  /// «Как в теме».
  final Color? myWall;
  final Color themeWall;
  final Color partnerWall;

  /// Сохранить цвет комнатки; null — вернуть цвет темы.
  final Future<void> Function(Color? wall)? onWall;

  const AvatarWidgetCard({
    super.key,
    required this.userData,
    required this.myGender,
    required this.partnerGender,
    required this.groupId,
    this.myWall,
    required this.themeWall,
    required this.partnerWall,
    this.onWall,
  });

  Future<void> _open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<bool>(
      builder: (_) => AvatarEditorScreen(
        userData: userData,
        myGender: myGender,
        partnerGender: partnerGender,
        groupId: groupId,
        myWall: myWall ?? themeWall,
        partnerWall: partnerWall,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: AvatarService.instance,
      builder: (context, _) {
        final svc = AvatarService.instance;
        // без пары привязки нет — свой образ подгружаем отсюда
        svc.ensureLoaded();
        final mine = svc.mine;
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.face_rounded, color: cs.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(trKey('ava.cardTitle'), style: AppFonts.onest(size: 14, weight: 700, color: cs.onSurface)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(trKey('ava.cardText'), style: AppFonts.onest(size: 12, color: cs.onSurfaceVariant, height: 1.35)),
              if (mine == null && svc.partner != null) ...[
                const SizedBox(height: 8),
                Text(trKey('ava.partnerMade'), style: AppFonts.onest(size: 12, weight: 600, color: cs.primary)),
              ],
              if (svc.partner == null) ...[
                const SizedBox(height: 8),
                Text(trKey('ava.partnerDefault'), style: AppFonts.onest(size: 11, color: cs.onSurfaceVariant)),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _open(context),
                  icon: Icon(mine == null ? Icons.auto_awesome_rounded : Icons.edit_rounded, size: 18),
                  label: Text(trKey(mine == null ? 'ava.make' : 'ava.edit')),
                ),
              ),
              if (onWall != null && groupId.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(trKey('doing.roomTitle'), style: AppFonts.onest(size: 14, weight: 700, color: cs.onSurface)),
                const SizedBox(height: 2),
                Text(trKey('doing.roomHint'), style: AppFonts.onest(size: 12, color: cs.onSurfaceVariant)),
                const SizedBox(height: 10),
                _walls(context, cs),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Кружки цвета комнатки: как в теме, семь готовых и любой — одной строкой
  /// во всю ширину, поровну (без ряда с «хвостом»).
  Widget _walls(BuildContext context, ColorScheme cs) {
    final custom = myWall != null && !kRoomColors.contains(myWall);
    Widget dot(Color color, {required bool selected, required String label, IconData? icon, required VoidCallback onTap}) => Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          // касание — вся клетка высотой 44, даже когда кружок мельче
          child: SizedBox(
            height: 44,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 44),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    padding: EdgeInsets.all(selected ? 3 : 2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 2.5 : 1.2),
                    ),
                    child: Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                      child: icon == null
                          ? null
                          : FittedBox(
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(icon, color: cs.onSurfaceVariant),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        dot(themeWall, selected: myWall == null, label: trKey('doing.roomTheme'), icon: Icons.palette_rounded, onTap: () => onWall!(null)),
        for (final c in kRoomColors) dot(c, selected: myWall == c, label: trKey('doing.roomTitle'), onTap: () => onWall!(c)),
        dot(
          custom ? myWall! : cs.surface,
          selected: custom,
          label: trKey('doing.roomAny'),
          icon: custom ? null : Icons.add_rounded,
          onTap: () async {
            final c = await showColorPickerSheet(context: context, initial: myWall ?? themeWall);
            if (c != null) await onWall!(Color(0xFF000000 | (c.toARGB32() & 0xFFFFFF)));
          },
        ),
      ],
    );
  }
}
