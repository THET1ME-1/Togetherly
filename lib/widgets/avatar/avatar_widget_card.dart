import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/avatar_look.dart';
import '../../models/user_data.dart';
import '../../screens/avatar_editor_screen.dart';
import '../../services/avatar_service.dart';
import '../../theme/fonts.dart';
import '../common/app_dialog.dart';
import 'avatar_view.dart';

/// Карточка в настройках виджета «Дни вместе»: аватары вместо рисунка.
/// Пока своего нет — показывает, как будет, и зовёт собрать; после — двое,
/// «Изменить» и «Вернуть рисунок».
class AvatarWidgetCard extends StatelessWidget {
  final UserData userData;
  final String myGender;
  final String partnerGender;
  final String groupId;

  const AvatarWidgetCard({
    super.key,
    required this.userData,
    required this.myGender,
    required this.partnerGender,
    required this.groupId,
  });

  Future<void> _open(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<bool>(
        builder: (_) => AvatarEditorScreen(
          userData: userData,
          myGender: myGender,
          partnerGender: partnerGender,
          groupId: groupId,
        ),
      ));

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
        final me = mine ?? AvatarLook.defaultFor(myGender == 'male' ? 'male' : 'female');
        final partner = svc.partner ??
            AvatarLook.defaultFor(partnerGender.isNotEmpty ? partnerGender : (myGender == 'female' ? 'male' : 'female'));
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.face_rounded, color: cs.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(trKey('ava.cardTitle'), style: AppFonts.onest(size: 14, weight: 700, color: cs.onSurface))),
              ]),
              const SizedBox(height: 6),
              Text(trKey('ava.cardText'), style: AppFonts.onest(size: 12, color: cs.onSurfaceVariant, height: 1.35)),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: ColoredBox(
                  color: cs.surfaceContainerHigh,
                  child: Opacity(opacity: mine == null ? 0.85 : 1, child: AvatarCouple(me: me, partner: partner)),
                ),
              ),
              if (mine == null && svc.partner != null) ...[
                const SizedBox(height: 8),
                Text(trKey('ava.partnerMade'), style: AppFonts.onest(size: 12, weight: 600, color: cs.primary)),
              ],
              if (mine != null && svc.partner == null) ...[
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
              if (mine != null)
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () async {
                      final ok = await AppDialog.confirm(context, message: trKey('ava.resetAsk'), confirmLabel: trKey('ava.reset'));
                      if (ok) await AvatarService.instance.save(null);
                    },
                    child: Text(trKey('ava.reset')),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
