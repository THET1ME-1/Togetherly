import 'package:pocketbase/pocketbase.dart';

import 'chat_attachment.dart';
import 'shape_note.dart';
import 'voice_note.dart';

/// Сообщение постоянного чата пары. Хранится в PocketBase (коллекция
/// `chat_messages`); удаление мягкое (deleted=true + текст затирается).
///
/// Удаление мягкое (deleted=true + текст затирается), чтобы слушатель
/// партнёра мгновенно отрисовал «сообщение удалено», а не пустоту.
class ChatMsg {
  final String id;
  final String uid;
  final String name;
  final String text;
  final int ts;
  final int? editedTs;
  final bool deleted;

  /// Прикреплённый пин (воспоминание): id для перехода + заголовок для отрисовки.
  /// [pinThumb] — URL миниатюры (обложка/кадр/фото), опционально, для предпросмотра.
  final String? pinId;
  final String? pinTitle;
  final String? pinThumb;

  /// Реакции на сообщение: uid → эмодзи (один эмодзи на пользователя).
  /// Лежат в самом узле сообщения (reactions/{uid}), поэтому приходят вместе
  /// с сообщением — без отдельного listener'а.
  final Map<String, String> reactions;

  /// Ответ на сообщение: id оригинала + СНИМОК имени/текста на момент отправки
  /// (цитата остаётся читаемой, даже если оригинал потом отредактирован/удалён).
  final String? replyToId;
  final String? replyToName;
  final String? replyToText;

  /// Выражение мордочки, выбранное ОТПРАВИТЕЛЕМ (имя варианта). null — без лица.
  /// Лицо больше не угадывается по тексту — его осознанно ставит автор.
  final String? face;

  /// Цвет пузыря, выбранный отправителем (ARGB int). null — цвет темы.
  final int? color;

  /// Цвет текста, выбранный отправителем (ARGB int). null — авто-контраст по
  /// фону пузыря (белый или почти чёрный — что читаемее).
  final int? textColor;

  /// Позиция мордочки на пузыре в долях 0..1 (по ширине/высоте).
  /// null — позиция по умолчанию (низ-центр).
  final double? faceX;
  final double? faceY;

  /// Голосовое сообщение: ссылка на файл (`pb://media/...`, у неотправленного —
  /// путь на устройстве), длительность и огибающая громкости строкой из 40 цифр.
  /// null во всех трёх — обычное текстовое сообщение.
  final String? voiceUrl;
  final int? voiceMs;
  final String? voicePeaks;

  /// Фигурка (видеосообщение в форме): ссылка на файл, длительность, имя
  /// формы и обложка. null во всех — не фигурка.
  final String? noteUrl;
  final int? noteMs;
  final String? noteShape;
  final String? noteThumb;

  /// Когда фигурку посмотрели (epoch-ms) и на каких секундах ставили сердечки.
  /// Оба поля пишет СМОТРЯЩИЙ — по той же причине, что и `voiceHeardAt`.
  final int? noteSeenAt;
  final String? noteHearts;

  /// Когда получатель дослушал (epoch-ms). Ставит СЛУШАТЕЛЬ, а не автор —
  /// отправителю важно знать, дошло ли голосовое до ушей, а не только до
  /// экрана. Страж `chat_guard.pb.js` пускает не-автора ровно в это поле.
  final int? voiceHeardAt;

  /// «К утру»: до этого момента (epoch-ms) сообщение видит только автор,
  /// партнёру его выпустит сервер. null — обычное сообщение.
  final int? deliverAt;

  /// Запись о звонке в комнате или лентах: длительность разговора, epoch-мс
  /// не нужен — время звонка это `ts`. В `text` лежит «Звонок · 4:12»,
  /// чтобы сборки без этого поля показали его обычной репликой.
  final int? callMs;

  /// Закреплено в чате пары (06.11.2026): когда (epoch-ms) и кем. Закрепить
  /// может любой из двоих, поэтому оба поля пускают и не автора. Не путать
  /// с [pinId]: тот — прикреплённое воспоминание.
  final int? pinnedAt;
  final String? pinnedBy;

  /// Вложения: фото и видео альбомом, файл, песня, место (скрепка,
  /// 12.12.2026). Пусто — обычное сообщение.
  final List<ChatAttachment> attachments;

  /// [text] — заглушка «Фото», «Альбом · 3» для старых сборок, а не подпись
  /// человека: новые сборки её не показывают.
  final bool attachTextAuto;

  /// «Спрятать»: фото и видео у партнёра размыты, пока он не коснётся.
  final bool attachSpoiler;

  const ChatMsg({
    required this.id,
    required this.uid,
    required this.name,
    required this.text,
    required this.ts,
    this.editedTs,
    this.deleted = false,
    this.pinId,
    this.pinTitle,
    this.pinThumb,
    this.reactions = const {},
    this.replyToId,
    this.replyToName,
    this.replyToText,
    this.face,
    this.color,
    this.textColor,
    this.faceX,
    this.faceY,
    this.voiceUrl,
    this.voiceMs,
    this.voicePeaks,
    this.voiceHeardAt,
    this.noteUrl,
    this.noteMs,
    this.noteShape,
    this.noteThumb,
    this.noteSeenAt,
    this.noteHearts,
    this.deliverAt,
    this.callMs,
    this.pinnedAt,
    this.pinnedBy,
    this.attachments = const [],
    this.attachTextAuto = false,
    this.attachSpoiler = false,
  });

  bool get hasAttachments => attachments.isNotEmpty;

  /// Подпись под вложениями: текст человека, без заглушки для старых сборок.
  String get caption => attachTextAuto ? '' : text;

  bool get isCall => (callMs ?? 0) > 0;

  bool get isPinned => (pinnedAt ?? 0) > 0;

  /// Голосовое сообщение или null, если это обычный текст.
  VoiceNote? get voice =>
      VoiceNote.fromFields(url: voiceUrl, ms: voiceMs, peaks: voicePeaks);

  bool get isVoice => (voiceUrl ?? '').isNotEmpty;

  /// Фигурка или null, если это не видеосообщение.
  ShapeNote? get note => ShapeNote.fromFields(
        url: noteUrl,
        ms: noteMs,
        shape: noteShape,
        thumb: noteThumb,
        hearts: noteHearts,
      );

  bool get isNote => (noteUrl ?? '').isNotEmpty;

  /// Фигурку уже посмотрели.
  bool get noteSeen => (noteSeenAt ?? 0) > 0;

  /// Голосовое уже послушали.
  bool get voiceHeard => (voiceHeardAt ?? 0) > 0;

  bool get isEdited => editedTs != null && !deleted;

  /// PocketBase-запись (`chat_messages`) → модель. id = id записи.
  ///
  /// PB number/text-колонки не nullable (дефолт 0/''), а модель различает
  /// «не задано» (null) и значение. Поэтому коэрсим: `''`→null (face/pin/reply),
  /// `0`→null для edited_ts (нет правки), color (цвет темы) и face_x/face_y
  /// (позиция по умолчанию). Реальные значения этих полей всегда > 0 (color —
  /// непрозрачный ARGB с выставленной альфой; позиция мордочки на пузыре не в
  /// углу 0,0; edited_ts — epoch-ms), поэтому 0 однозначно = «не задано».
  factory ChatMsg.fromPb(RecordModel rec) {
    final m = rec.data;
    String? nz(dynamic v) {
      final s = v?.toString();
      return (s == null || s.isEmpty) ? null : s;
    }

    int? nzInt(dynamic v) {
      final n = (v as num?)?.toInt() ?? 0;
      return n == 0 ? null : n;
    }

    double? nzDouble(dynamic v) {
      final n = (v as num?)?.toDouble() ?? 0.0;
      return n == 0 ? null : n;
    }

    final rawReactions = m['reactions'];
    final reactions = <String, String>{};
    if (rawReactions is Map) {
      rawReactions.forEach((k, v) {
        if (v is String && v.isNotEmpty) reactions[k.toString()] = v;
      });
    }
    // ts — epoch-ms. У части мигрированных сообщений ts=0 (импортёр не проставил
    // время) → пузырь показывал «1 янв 1970» и пустой разделитель даты. Фолбэк
    // на время создания записи PB (rec.created), чтобы дата была осмысленной.
    final rawTs = (m['ts'] as num?)?.toInt() ?? 0;
    final ts = rawTs > 0
        ? rawTs
        : (DateTime.tryParse(rec.get<String>('created'))?.millisecondsSinceEpoch ??
            0);
    final atts = m['deleted'] == true ? kNoAttachments : parseAttachments(m['attachments']);
    return ChatMsg(
      attachments: atts.items,
      attachTextAuto: atts.auto,
      attachSpoiler: atts.spoiler,
      id: rec.id,
      uid: (m['user_uid'] ?? '').toString(),
      name: (m['user_name'] ?? '').toString(),
      text: (m['text'] ?? '').toString(),
      ts: ts,
      editedTs: nzInt(m['edited_ts']),
      deleted: m['deleted'] == true,
      pinId: nz(m['pin_id']),
      pinTitle: nz(m['pin_title']),
      pinThumb: nz(m['pin_thumb']),
      reactions: reactions,
      replyToId: nz(m['reply_to_id']),
      replyToName: nz(m['reply_to_name']),
      replyToText: nz(m['reply_to_text']),
      face: nz(m['face']),
      color: nzInt(m['color']),
      textColor: nzInt(m['text_color']),
      faceX: nzDouble(m['face_x']),
      faceY: nzDouble(m['face_y']),
      voiceUrl: nz(m['voice_url']),
      voiceMs: nzInt(m['voice_ms']),
      voicePeaks: nz(m['voice_peaks']),
      voiceHeardAt: nzInt(m['voice_heard_at']),
      deliverAt: nzInt(m['deliver_at']),
      callMs: nzInt(m['call_ms']),
      noteUrl: nz(m['note_url']),
      noteMs: nzInt(m['note_ms']),
      noteShape: nz(m['note_shape']),
      noteThumb: nz(m['note_thumb']),
      noteSeenAt: nzInt(m['note_seen_at']),
      noteHearts: nz(m['note_hearts']),
      pinnedAt: nzInt(m['pinned_at']),
      pinnedBy: nz(m['pinned_by']),
    );
  }
}

/// Поля правки подписи к вложениям: пустая подпись возвращает заглушку для
/// старых сборок и флаг `auto`, чтобы пузырь её не показывал.
Map<String, dynamic> captionEditFields(ChatMsg msg, String caption, int now) {
  final c = caption.trim();
  return {
    'text': c.isEmpty ? attachmentsFallbackText(msg.attachments) : c,
    'edited_ts': now,
    'attachments': encodeAttachments(msg.attachments, auto: c.isEmpty, spoiler: msg.attachSpoiler),
  };
}

/// Поля «Остановить» у живого места: срок, который ещё идёт, кончается сейчас.
Map<String, dynamic> liveEndFields(ChatMsg msg, int now) => {
      'attachments': encodeAttachments(
        [
          for (final a in msg.attachments)
            a.kind == ChatAttachKind.live && a.until > now ? a.copyWith(until: now) : a,
        ],
        auto: msg.attachTextAuto,
        spoiler: msg.attachSpoiler,
      ),
    };

/// Что кладёт в буфер пункт «Копировать»: текст, который человек написал сам.
/// Пусто — пункта в меню нет (удалённое, звонок, вложение без подписи:
/// в `text` у него заглушка для старых сборок).
String chatCopyText(ChatMsg m) {
  if (m.deleted || m.isCall) return '';
  return m.caption.trim().isEmpty ? '' : m.caption;
}

/// Текст своего уведомления о сообщении со вложением: подпись, а без неё —
/// «Фото», «Альбом · 3» на языке этого телефона. Заглушка в `text` написана
/// на языке автора и тут не годится.
String chatNotifBody(ChatMsg m) {
  final caption = m.caption.trim();
  if (caption.isNotEmpty) return caption;
  return attachmentsFallbackText(m.attachments);
}

/// Какие стикеры Ту человек [uid] уже отправлял в этой переписке.
Set<String> sentStickerIds(Iterable<ChatMsg> messages, String uid) => {
  if (uid.isNotEmpty)
    for (final m in messages)
      if (m.uid == uid)
        for (final a in m.attachments)
          if (a.kind == ChatAttachKind.sticker && a.sid.isNotEmpty) a.sid,
};
