import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/room_video.dart';
import '../app_sheet.dart';
import 'watch_plan_blocks.dart' show quietButton;

/// Что сделать с роликом, которым поделились в приложение.
enum SharedVideoAction { watch, later, wish }

/// Ответ листа: действие, название и обложка ролика, если их успели узнать.
typedef SharedVideoChoice = ({SharedVideoAction action, String title, String thumb});

/// Лист «Посмотреть вместе?» (TOG-123). Сразу комнату не открываем: пуш
/// партнёру уходит только по нажатию, а ссылку могли сохранять на потом.
/// [preview] — карточка ссылки с сервера (`title`, `image`), может не прийти.
Future<SharedVideoChoice?> showSharedVideoSheet(
  BuildContext context, {
  required String url,
  required Future<Map<String, dynamic>?> Function(String url) preview,
}) {
  return showAppSheet<SharedVideoChoice>(context, builder: (_) => _SharedVideoSheet(url: url, preview: preview));
}

class _SharedVideoSheet extends StatefulWidget {
  const _SharedVideoSheet({required this.url, required this.preview});

  final String url;
  final Future<Map<String, dynamic>?> Function(String url) preview;

  @override
  State<_SharedVideoSheet> createState() => _SharedVideoSheetState();
}

class _SharedVideoSheetState extends State<_SharedVideoSheet> {
  String _title = '';
  late String _thumb = roomVideoThumb(widget.url);

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    final card = await widget.preview(widget.url);
    if (!mounted || card == null) return;
    setState(() {
      _title = '${card['title'] ?? ''}'.trim();
      final image = '${card['image'] ?? ''}'.trim();
      if (_thumb.isEmpty && image.startsWith('https://')) _thumb = image;
    });
  }

  void _pick(SharedVideoAction action) => Navigator.of(context).pop((action: action, title: _title, thumb: _thumb));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SheetScaffold(
      title: trKey('wi.title'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(width: 120, height: 68, child: _cover(cs)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_title.isNotEmpty)
                        Text(
                          _title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: 'Onest', fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: cs.onSurface),
                        ),
                      Text(
                        roomVideoSite(widget.url),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: 'Onest', fontSize: 13, height: 1.4, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const ValueKey('shared-video-watch'),
              onPressed: () => _pick(SharedVideoAction.watch),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(trKey('wi.call'), textAlign: TextAlign.center),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              key: const ValueKey('shared-video-later'),
              onPressed: () => _pick(SharedVideoAction.later),
              style: quietButton(context),
              icon: const Icon(Icons.bookmark_add_rounded),
              label: Text(trKey('wl.later'), textAlign: TextAlign.center),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('shared-video-wish'),
              onPressed: () => _pick(SharedVideoAction.wish),
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: Text(
                trKey('wi.wish').replaceAll('{list}', trKey('homeBlockWishes')),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cover(ColorScheme cs) {
    final empty = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Icon(Icons.play_arrow_rounded, size: 30, color: cs.onSurfaceVariant),
    );
    if (_thumb.isEmpty) return empty;
    return Image.network(_thumb, fit: BoxFit.cover, cacheWidth: 360, errorBuilder: (_, _, _) => empty);
  }
}
