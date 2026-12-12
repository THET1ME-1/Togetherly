import 'package:flutter/material.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../services/chat/chat_attach_flow.dart';
import '../../../services/locale_service.dart';
import '../../../services/offline/storage_usage.dart' show storageSizeLabel;
import '../../../theme/profile_theme.dart';
import '../../app_sheet.dart';
import '../chat_haptics.dart';
import 'file_bubble.dart' show fileIconOf;

/// Что уходит из листа «Файл»: файлы по порядку и подпись последнего.
class FileSheetResult {
  const FileSheetResult(this.files, this.caption);
  final List<ChatPickedFile> files;
  final String caption;
}

typedef FilePickFn = Future<List<ChatPickedFile>> Function();

const _photoExt = {'jpg', 'jpeg', 'png', 'heic', 'heif', 'webp', 'gif', 'dng', 'raw', 'tif', 'tiff'};

bool _isPhoto(String name) {
  final dot = name.lastIndexOf('.');
  return dot >= 0 && _photoExt.contains(name.substring(dot + 1).toLowerCase());
}

/// Лист «Файл» — экран 4 макета: «Фото без сжатия» (оригинал, как снято) и
/// «Из файлов», список выбранного с весом, предел сервера, подпись.
/// Каждый файл уходит отдельным сообщением, подпись — у последнего.
Future<FileSheetResult?> showFileSheet(
  BuildContext context, {
  required int fileMb,
  required FilePickFn pickFiles,
  required FilePickFn pickPhotos,
  ColorScheme? scheme,
}) {
  final cs = scheme ?? Theme.of(context).colorScheme;
  ChatHaptics.open();
  return showAppSheet<FileSheetResult>(
    context,
    expand: true,
    background: cs.surface,
    builder: (ctx) => Theme(
      data: Theme.of(context).copyWith(colorScheme: cs),
      child: SheetScaffold(
        title: trKey('ca.file'),
        child: FileSheetBody(fileMb: fileMb, pickFiles: pickFiles, pickPhotos: pickPhotos),
      ),
    ),
  );
}

class FileSheetBody extends StatefulWidget {
  const FileSheetBody({super.key, required this.fileMb, required this.pickFiles, required this.pickPhotos});
  final int fileMb;
  final FilePickFn pickFiles;
  final FilePickFn pickPhotos;

  @override
  State<FileSheetBody> createState() => _FileSheetBodyState();
}

class _FileSheetBodyState extends State<FileSheetBody> {
  final List<ChatPickedFile> _files = [];
  final _caption = TextEditingController();

  int get _max => widget.fileMb * 1024 * 1024;
  List<ChatPickedFile> get _sendable => [for (final f in _files) if (f.size > 0 && f.size <= _max) f];

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _add(FilePickFn pick) async {
    ChatHaptics.tap();
    final got = await pick();
    if (!mounted || got.isEmpty) return;
    setState(() {
      for (final f in got) {
        if (_files.length >= 10) break;
        if (_files.every((x) => x.path != f.path)) _files.add(f);
      }
    });
    if (got.any((f) => f.size > _max)) ChatHaptics.error();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lang = LocaleService.instance.language.code;
    final text = TextStyle(fontFamily: ProfileTheme.bodyFont, color: cs.onSurface);
    final dark = cs.brightness == Brightness.dark;
    final blue = HSLColor.fromAHSL(1, 220, dark ? 0.3 : 0.9, dark ? 0.24 : 0.94).toColor();
    final blueInk = HSLColor.fromAHSL(1, 220, 0.5, dark ? 0.8 : 0.42).toColor();
    final amber = HSLColor.fromAHSL(1, 40, dark ? 0.32 : 0.95, dark ? 0.22 : 0.92).toColor();
    final amberInk = HSLColor.fromAHSL(1, 35, 0.75, dark ? 0.78 : 0.3).toColor();
    final total = _sendable.fold<int>(0, (s, f) => s + f.size);
    final canSend = _sendable.isNotEmpty;

    Widget tile(IconData icon, String title, String sub, Color bg, Color ink, FilePickFn pick) => Expanded(
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => _add(pick),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: ink),
                    const SizedBox(height: 18),
                    Text(title, style: text.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                    Text(sub, style: text.copyWith(fontSize: 12.5, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          ),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tile(Icons.hide_image_rounded, trKey('ca.filePhotos'), trKey('ca.filePhotosSub'),
                    cs.surfaceContainerHigh, cs.primary, widget.pickPhotos),
                const SizedBox(width: 10),
                tile(Icons.folder_open_rounded, trKey('ca.fileFiles'), trKey('ca.fileFilesSub'), blue, blueInk,
                    widget.pickFiles),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              children: [
                if (_files.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      trKey('ca.fileChosen')
                          .replaceAll('{n}', '${_sendable.length}')
                          .replaceAll('{size}', storageSizeLabel(total, lang))
                          .toUpperCase(),
                      style: text.copyWith(
                          fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: 0.5, color: cs.onSurfaceVariant),
                    ),
                  ),
                  for (final f in _files)
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      child: _Row(
                        file: f,
                        tooBig: f.size > _max,
                        lang: lang,
                        scheme: cs,
                        onRemove: () {
                          ChatHaptics.tap();
                          setState(() => _files.remove(f));
                        },
                      ),
                    ),
                ],
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(color: amber, borderRadius: BorderRadius.circular(18)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_rounded, size: 20, color: amberInk),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(trKey('ca.fileLimit').replaceAll('{mb}', '${widget.fileMb}'),
                            style: text.copyWith(fontSize: 13, height: 1.35)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(24)),
                  alignment: Alignment.centerLeft,
                  child: TextField(
                    controller: _caption,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    style: text.copyWith(fontSize: 15),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 13),
                      hintText: trKey('ca.caption'),
                      hintStyle: text.copyWith(fontSize: 15, color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: trKey('ca.send'),
                child: GestureDetector(
                  key: const ValueKey('file-send'),
                  onTap: canSend
                      ? () {
                          ChatHaptics.send();
                          Navigator.of(context).pop(FileSheetResult(_sendable, _caption.text.trim()));
                        }
                      : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: canSend ? cs.primary : cs.surfaceContainerHighest,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.arrow_upward_rounded,
                        color: canSend ? cs.onPrimary : cs.onSurfaceVariant),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.file, required this.tooBig, required this.lang, required this.scheme, required this.onRemove});
  final ChatPickedFile file;
  final bool tooBig;
  final String lang;
  final ColorScheme scheme;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = scheme;
    final (icon, color) = fileIconOf(file.name, '');
    final size = storageSizeLabel(file.size, lang);
    final sub = tooBig
        ? trKey('ca.fileTooBigRow').replaceAll('{size}', size)
        : (_isPhoto(file.name) ? trKey('ca.fileOriginal').replaceAll('{size}', size) : size);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: ProfileTheme.bodyFont, fontSize: 14.5, fontWeight: FontWeight.w600, color: cs.onSurface)),
                Text(sub,
                    maxLines: 2,
                    style: TextStyle(
                        fontFamily: ProfileTheme.bodyFont, fontSize: 12.5, color: tooBig ? cs.error : cs.onSurfaceVariant)),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('file-remove-${file.path}'),
            tooltip: trKey('ca.remove'),
            onPressed: onRemove,
            icon: Icon(Icons.close_rounded, size: 20, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
