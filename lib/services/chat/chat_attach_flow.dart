import '../../models/chat_attachment.dart';
import 'media_prep.dart';
import 'pending_attachment.dart';
import 'picked_media.dart';

/// Правила пути «выбрал → окно отправки → сообщения» (скрепка, 12.12.2026).
/// Сам путь с окнами живёт в экране чата, здесь — то, что решается без них.

/// Ключ prefs последнего выбора «Чётко / Экономно».
const kChatQualityPrefsKey = 'chat_attach_quality';

PendingAttachment pendingFromPicked(PickedMedia m) => PendingAttachment(
      kind: m.isVideo ? ChatAttachKind.video : ChatAttachKind.photo,
      path: m.path,
      name: m.name,
      mime: m.mime,
      size: m.bytes,
      w: m.w,
      h: m.h,
      ms: m.ms,
      thumb: m.thumb,
    );

/// Одно будущее сообщение.
typedef AttachBatch = ({List<PickedMedia> items, String caption});

/// Как разложить выбранное по сообщениям. Альбомом — по 10 в сообщении,
/// иначе каждое отдельно; подпись — у последнего, чтобы она стояла под
/// всеми снимками, как её и писали.
List<AttachBatch> attachBatches(List<PickedMedia> items, {required String caption, required bool album}) {
  final per = album ? kMaxVisualAttachments : 1;
  final out = <AttachBatch>[];
  for (var i = 0; i < items.length; i += per) {
    final end = (i + per).clamp(0, items.length);
    out.add((items: items.sublist(i, end), caption: end == items.length ? caption : ''));
  }
  return out;
}

/// Отсеять видео длиннее предела сервера (`app_config.chat_media.video_min`).
({List<PickedMedia> kept, int dropped}) dropTooLong(List<PickedMedia> items, {required int videoMinutes}) {
  final kept = [
    for (final m in items)
      if (!m.isVideo || !videoTooLong(Duration(milliseconds: m.ms), videoMinutes: videoMinutes)) m,
  ];
  return (kept: kept, dropped: items.length - kept.length);
}

/// Файл, выбранный «Файлом»: путь, имя, вес.
typedef PickedFile = ({String path, String name, int size});

const _audioExt = {'mp3', 'm4a', 'aac', 'ogg', 'oga', 'opus', 'wav', 'flac', 'amr', 'wma'};

/// Звук «Файлом» становится аудио с плеером, остальное — файлом. Фото и видео
/// «Файлом» остаются файлами: так шлют оригинал без сжатия.
ChatAttachKind chatFileKindOf(String name, String? mime) {
  final m = (mime ?? '').toLowerCase();
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return m.startsWith('audio/') || _audioExt.contains(ext) ? ChatAttachKind.audio : ChatAttachKind.file;
}

/// Отсеять файлы больше предела (`app_config.chat_media.file_mb`) и пустые.
({List<PickedFile> kept, int tooBig}) dropTooBig(List<PickedFile> files, {required int maxBytes}) {
  final kept = [for (final f in files) if (f.size > 0 && f.size <= maxBytes) f];
  return (kept: kept, tooBig: files.where((f) => f.size > maxBytes).length);
}

PendingAttachment pendingFromFile(PickedFile f, {String mime = '', int ms = 0, String title = '', String artist = ''}) {
  final kind = chatFileKindOf(f.name, mime);
  return PendingAttachment(
    kind: kind,
    path: f.path,
    name: f.name,
    mime: mime,
    size: f.size,
    ms: ms,
    att: kind == ChatAttachKind.audio && (title.isNotEmpty || artist.isNotEmpty || ms > 0)
        ? ChatAttachment(kind: kind, title: title, artist: artist, ms: ms)
        : null,
  );
}

/// Качество по умолчанию: последний выбор человека, без него — по сети.
ChatQuality resolveChatQuality({required String? saved, required bool onMobile}) {
  for (final q in ChatQuality.values) {
    if (q.name == saved) return q;
  }
  return defaultChatQuality(onMobile: onMobile);
}
