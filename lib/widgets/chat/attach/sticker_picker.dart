import 'package:flutter/material.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../models/chat_sticker.dart';
import '../../../services/locale_service.dart';
import '../../../theme/profile_theme.dart';
import '../../common/ambient_image.dart';
import '../chat_haptics.dart';

/// Вкладка «Стикеры» листа скрепки (16.12.2026, макет
/// https://claude.ai/artifact/FnZMxV61mcPeBoaiwmqu5N): ровные квадраты по
/// три в ряд, Ту в плитке живой (его видео без эффектов на экран), под ним
/// подпись. Новые первыми. Метка «Togetherly+» — когда его нет, эффект платный и
/// первый бесплатный раз потрачен: без эффекта стикер уходит всё равно.
class StickerPickerBody extends StatefulWidget {
  const StickerPickerBody({super.key, required this.scheme, required this.plus, required this.onPick, this.debugArt});

  final ColorScheme scheme;
  final bool plus;
  final ValueChanged<ChatStickerInfo> onPick;

  /// Только для снимков в тестах: картинка плитки с диска вместо сети.
  final Widget Function(ChatStickerInfo s)? debugArt;

  @override
  State<StickerPickerBody> createState() => _StickerPickerBodyState();
}

class _StickerPickerBodyState extends State<StickerPickerBody> {
  @override
  void initState() {
    super.initState();
    StickerCatalog.instance.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme;
    final still = MediaQuery.of(context).disableAnimations;
    final catalog = StickerCatalog.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([catalog.stickers, catalog.failed, catalog.used, catalog.triedFx]),
      builder: (context, _) {
        final list = catalog.stickers.value;
        if (list.isEmpty && catalog.failed.value) {
          // Нет сети и нет сохранённого списка: строка и «Повторить».
          return SizedBox(
            height: 220,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.cloud_off_rounded, size: 32, color: cs.onSurfaceVariant),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    trKey('st.failed'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 14, color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  key: const ValueKey('sticker-retry'),
                  onPressed: () => catalog.refresh(force: true),
                  child: Text(trKey('st.retry')),
                ),
              ],
            ),
          );
        }
        if (list.isEmpty) {
          return SizedBox(
            height: 220,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.4, color: cs.primary)),
          );
        }
        // Новые, которых человек ещё не отправлял, — первыми, с плашкой
        // «Новый». Отправил — плашки нет, стикер на своём месте.
        final ordered = [
          for (final s in list)
            if (catalog.showsNew(s)) s,
          for (final s in list)
            if (!catalog.showsNew(s)) s,
        ];
        Widget section(String title, List<ChatStickerInfo> items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: ProfileTheme.bodyFont,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            GridView.count(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final s in items)
                  _StickerTile(
                    info: s,
                    scheme: cs,
                    locked: !widget.plus && !catalog.playsFree(s.id),
                    still: still,
                    debugArt: widget.debugArt,
                    onTap: () {
                      ChatHaptics.tap();
                      widget.onPick(s);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        );
        return SizedBox(
          height: MediaQuery.of(context).size.height * 0.56,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            children: [section(trKey('st.all'), ordered)],
          ),
        );
      },
    );
  }
}

class _StickerTile extends StatefulWidget {
  const _StickerTile({
    required this.info,
    required this.scheme,
    required this.locked,
    required this.still,
    required this.onTap,
    this.debugArt,
  });

  final ChatStickerInfo info;
  final ColorScheme scheme;
  final bool locked;
  final bool still;
  final VoidCallback onTap;
  final Widget Function(ChatStickerInfo s)? debugArt;

  @override
  State<_StickerTile> createState() => _StickerTileState();
}

class _StickerTileState extends State<_StickerTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme;
    final s = widget.info;
    final name = s.nameFor(LocaleService.instance.language.code);
    final still = Image.network(
      s.stillUrl,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return Semantics(
      button: true,
      label: name,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.95 : 1,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: Container(
            decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(24)),
            clipBehavior: Clip.antiAlias,
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  children: [
                    Expanded(
                      // Живой Ту — видео стикера без эффектов. При «меньше
                      // движения» — картинка.
                      child: widget.debugArt != null
                          ? widget.debugArt!(s)
                          : widget.still
                          ? still
                          : AmbientNetworkImage(
                              s.previewUrl,
                              fit: BoxFit.contain,
                              decodeWidth: 240,
                              placeholder: still,
                              errorWidget: still,
                            ),
                    ),
                    const SizedBox(height: 2),
                    // Плитка квадратная: подпись растёт с шрифтом телефона не
                    // больше чем в 1,15 раза, иначе съедает Ту.
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.15,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          name,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: ProfileTheme.bodyFont,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (StickerCatalog.instance.showsNew(s))
                  Positioned(
                    top: 0,
                    left: 0,
                    child: _Pill(text: trKey('st.badgeNew'), bg: const Color(0xFF3FA45F), fg: Colors.white),
                  ),
                if (widget.locked)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: _Pill(
                      text: trKey('st.badgePlus'),
                      bg: cs.primary,
                      fg: cs.onPrimary,
                      icon: Icons.star_rounded,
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

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.bg, required this.fg, this.icon});

  final String text;
  final Color bg;
  final Color fg;
  final IconData? icon;

  // Метка постоянного размера, как значок M3: крупный шрифт телефона
  // раздувал её на пол-плитки поверх Ту.
  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(child: _pill());

  Widget _pill() => Container(
    padding: EdgeInsets.fromLTRB(icon == null ? 7 : 4, 1, 7, 1),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) Icon(icon, size: 12, color: fg),
        Text(
          text,
          style: TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 10, fontWeight: FontWeight.w700, color: fg),
        ),
      ],
    ),
  );
}
