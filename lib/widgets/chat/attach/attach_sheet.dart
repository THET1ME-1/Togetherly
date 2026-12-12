import 'package:flutter/material.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../theme/profile_theme.dart';
import '../../app_sheet.dart';
import '../chat_haptics.dart';

/// Что выбрали в листе скрепки.
enum AttachChoice { photos, camera, file, place, song, memory }

/// Лист скрепки — экран 1 макета (https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K).
///
/// Фото и видео выбираются системным окном (без доступа ко всей галерее,
/// владелец: «по-умному, фото же всё равно щас добавляют в воспоминания»),
/// поэтому вместо сетки снимков сверху две крупные плитки, а ниже — четыре
/// круглых пункта. Плитки входят лесенкой, нажатие — мягкое проседание и
/// щелчок.
Future<AttachChoice?> showAttachSheet(
  BuildContext context, {
  String partnerName = '',
  ColorScheme? scheme,
}) {
  final cs = scheme ?? Theme.of(context).colorScheme;
  ChatHaptics.open();
  return showAppSheet<AttachChoice>(
    context,
    background: cs.surface,
    builder: (ctx) => Theme(
      data: Theme.of(context).copyWith(colorScheme: cs),
      child: SheetScaffold(
        title: trKey('ca.attach'),
        action: partnerName.isEmpty
            ? null
            : Text(
                trKey('ca.seesNow').replaceAll('{name}', partnerName),
                style: TextStyle(
                  fontFamily: ProfileTheme.bodyFont,
                  fontSize: 13,
                  color: cs.onSurfaceVariant,
                ),
              ),
        child: AttachSheetBody(
          scheme: cs,
          onPick: (c) {
            ChatHaptics.tap();
            Navigator.of(ctx).pop(c);
          },
        ),
      ),
    ),
  );
}

/// Камера: снять фото или видео. true — видео, null — передумали.
Future<bool?> showCameraModeSheet(BuildContext context, {ColorScheme? scheme}) {
  final cs = scheme ?? Theme.of(context).colorScheme;
  return showAppSheet<bool>(
    context,
    background: cs.surface,
    builder: (ctx) => Theme(
      data: Theme.of(context).copyWith(colorScheme: cs),
      child: SheetScaffold(
        title: trKey('ca.camera'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          child: Row(
            children: [
              for (final (video, icon, title, bg, fg) in [
                (
                  false,
                  Icons.photo_camera_rounded,
                  'ca.shootPhoto',
                  cs.primary,
                  cs.onPrimary,
                ),
                (
                  true,
                  Icons.videocam_rounded,
                  'ca.shootVideo',
                  cs.primaryContainer,
                  cs.onPrimaryContainer,
                ),
              ]) ...[
                if (video) const SizedBox(width: 10),
                Expanded(
                  child: _BigTile(
                    key: ValueKey('camera-${video ? 'video' : 'photo'}'),
                    icon: icon,
                    title: trKey(title),
                    subtitle: trKey(
                      video ? 'ca.shootVideoSub' : 'ca.shootPhotoSub',
                    ),
                    background: bg,
                    foreground: fg,
                    onTap: () {
                      ChatHaptics.tap();
                      Navigator.of(ctx).pop(video);
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class AttachSheetBody extends StatefulWidget {
  const AttachSheetBody({
    super.key,
    required this.scheme,
    required this.onPick,
  });

  final ColorScheme scheme;
  final ValueChanged<AttachChoice> onPick;

  @override
  State<AttachSheetBody> createState() => _AttachSheetBodyState();
}

class _AttachSheetBodyState extends State<AttachSheetBody>
    with SingleTickerProviderStateMixin {
  // Один контроллер на всю лесенку: шесть плиток — шесть отрезков одной
  // кривой, а не шесть тикеров.
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _enter.value = 1;
    } else if (_enter.status == AnimationStatus.dismissed) {
      _enter.forward();
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  /// Плитка [index] въезжает снизу и проявляется; соседние — на 45 мс позже.
  Widget _stagger(int index, Widget child) {
    final start = (index * 0.09).clamp(0.0, 0.6);
    final anim = CurvedAnimation(
      parent: _enter,
      curve: Interval(
        start,
        (start + 0.55).clamp(0.0, 1.0),
        curve: Curves.easeOutCubic,
      ),
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (context, child) => Opacity(
        opacity: anim.value,
        child: Transform.translate(
          offset: Offset(0, (1 - anim.value) * 14),
          child: child,
        ),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme;
    final dark = cs.brightness == Brightness.dark;
    Color tint(double hue) => HSLColor.fromAHSL(
      1,
      hue,
      dark ? 0.32 : 0.7,
      dark ? 0.24 : 0.92,
    ).toColor();
    Color ink(double hue) => HSLColor.fromAHSL(
      1,
      hue,
      dark ? 0.55 : 0.5,
      dark ? 0.8 : 0.36,
    ).toColor();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Плитки одной высоты, даже если подпись одной в две строки.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _stagger(
                    0,
                    _BigTile(
                      icon: Icons.photo_library_rounded,
                      title: trKey('ca.photos'),
                      subtitle: trKey('ca.photosSub'),
                      background: cs.primary,
                      foreground: cs.onPrimary,
                      onTap: () => widget.onPick(AttachChoice.photos),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _stagger(
                    1,
                    _BigTile(
                      icon: Icons.photo_camera_rounded,
                      title: trKey('ca.camera'),
                      subtitle: trKey('ca.cameraSub'),
                      background: cs.primaryContainer,
                      foreground: cs.onPrimaryContainer,
                      onTap: () => widget.onPick(AttachChoice.camera),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (final (i, item) in [
                (
                  Icons.description_rounded,
                  'ca.file',
                  220.0,
                  AttachChoice.file,
                ),
                (
                  Icons.location_on_rounded,
                  'ca.place',
                  130.0,
                  AttachChoice.place,
                ),
                (Icons.music_note_rounded, 'ca.song', 35.0, AttachChoice.song),
                (
                  Icons.auto_stories_rounded,
                  'ca.memory',
                  270.0,
                  AttachChoice.memory,
                ),
              ].indexed)
                Expanded(
                  child: _stagger(
                    2 + i,
                    _RoundItem(
                      icon: item.$1,
                      label: trKey(item.$2),
                      background: tint(item.$3),
                      foreground: ink(item.$3),
                      labelColor: cs.onSurface,
                      onTap: () => widget.onPick(item.$4),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _stagger(
            6,
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Icon(Icons.mic_rounded, size: 20, color: cs.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      trKey('ca.micHint'),
                      style: TextStyle(
                        fontFamily: ProfileTheme.bodyFont,
                        fontSize: 13.5,
                        height: 1.35,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Мягкое проседание под пальцем, без подскока на отпускании.
class _Pressable extends StatefulWidget {
  const _Pressable({required this.onTap, required this.child, this.label});

  final VoidCallback onTap;
  final Widget child;
  final String? label;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapCancel: () => _set(false),
      onTapUp: (_) => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.95 : 1,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    ),
  );
}

class _BigTile extends StatelessWidget {
  const _BigTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Pressable(
    onTap: onTap,
    label: title,
    child: Container(
      constraints: const BoxConstraints(minHeight: 132),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, size: 30, color: foreground),
          const SizedBox(height: 24),
          Text(
            title,
            style: TextStyle(
              fontFamily: ProfileTheme.bodyFont,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              fontFamily: ProfileTheme.bodyFont,
              fontSize: 13,
              color: foreground.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    ),
  );
}

class _RoundItem extends StatelessWidget {
  const _RoundItem({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.labelColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final Color labelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Pressable(
    onTap: onTap,
    label: label,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(icon, color: foreground),
          ),
          const SizedBox(height: 6),
          // Длинное слово («Воспоминания») ужимается, а не режется.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: ProfileTheme.bodyFont,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: labelColor,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
