import 'dart:convert';

import '../dict_strings.dart' show trKey;

/// Вложение сообщения чата (скрепка, 12.12.2026).
///
/// Все вложения сообщения лежат в колонке `chat_messages.attachments`
/// объектом `{items: [...], auto: bool}`. Альбом — одно сообщение со списком,
/// поэтому на него работают ответ, реакции, закрепление и «к утру».
enum ChatAttachKind { photo, video, file, audio, song, place, live, sticker }

/// Видов, которые встают в альбом плитками.
const Set<ChatAttachKind> kVisualKinds = {ChatAttachKind.photo, ChatAttachKind.video};

/// Больше плиток в одном альбоме не бывает, как в Telegram.
const int kMaxVisualAttachments = 10;

class ChatAttachment {
  const ChatAttachment({
    required this.kind,
    this.url = '',
    this.thumb = '',
    this.blur = '',
    this.w = 0,
    this.h = 0,
    this.ms = 0,
    this.size = 0,
    this.name = '',
    this.mime = '',
    this.title = '',
    this.artist = '',
    this.cover = '',
    this.link = '',
    this.preview = '',
    this.lat = 0,
    this.lng = 0,
    this.addr = '',
    this.until = 0,
    this.sid = '',
    this.fx = '',
    this.once = false,
  });

  final ChatAttachKind kind;

  /// Файл: `pb://media/<id>/<имя>`, у неотправленного — путь на телефоне.
  final String url;

  /// Миниатюра для ленты (WebP ≤480) или кадр видео.
  final String thumb;

  /// Размытое превью ≤24 точек JPEG в base64: альбом встаёт нужной формы
  /// раньше, чем доехали картинки.
  final String blur;

  /// Размеры кадра в точках (уже с учётом поворота).
  final int w;
  final int h;

  /// Длительность: видео, аудио, отрывок песни.
  final int ms;

  /// Вес файла в байтах.
  final int size;

  /// Имя файла как у человека на телефоне.
  final String name;
  final String mime;

  /// Песня: название и исполнитель. Место: название.
  final String title;
  final String artist;

  /// Обложка песни.
  final String cover;

  /// Песня целиком — ссылка в музыкальный сервис.
  final String link;

  /// Отрывок песни (30 с из поиска).
  final String preview;

  /// Место и живое место.
  final double lat;
  final double lng;
  final String addr;

  /// Живое место: до какого момента (epoch-ms) делится.
  final int until;

  /// Стикер (16.12.2026): наш стикер по имени (`love`, `hello`…); у своего
  /// пусто, картинка — в [url].
  final String sid;

  /// Стикер: эффект на весь экран, с которым ушёл (пусто — без него).
  /// Платный без Togetherly+ сервер снимает сам.
  final String fx;

  /// Стикер: эффект ушёл бесплатно, первый раз у этого стикера. Каждый из
  /// двоих видит его один раз, повтор — с Togetherly+ (25.12.2026). Ставит
  /// сервер.
  final bool once;

  bool get isVisual => kVisualKinds.contains(kind);

  /// Ширина к высоте; без размеров — квадрат.
  double get aspect => (w > 0 && h > 0) ? w / h : 1;

  /// Файл уже на сервере.
  bool get isUploaded => url.startsWith('pb://') || url.startsWith('http');

  ChatAttachment copyWith({String? url, String? thumb, int? until}) => ChatAttachment(
        kind: kind,
        url: url ?? this.url,
        thumb: thumb ?? this.thumb,
        blur: blur,
        w: w,
        h: h,
        ms: ms,
        size: size,
        name: name,
        mime: mime,
        title: title,
        artist: artist,
        cover: cover,
        link: link,
        preview: preview,
        lat: lat,
        lng: lng,
        addr: addr,
        until: until ?? this.until,
        sid: sid,
        fx: fx,
        once: once,
      );

  /// Пустые поля не пишем: сообщение уходит в пуш и в канал пары, лишние
  /// байты там дороже.
  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        if (url.isNotEmpty) 'url': url,
        if (thumb.isNotEmpty) 'thumb': thumb,
        if (blur.isNotEmpty) 'blur': blur,
        if (w > 0) 'w': w,
        if (h > 0) 'h': h,
        if (ms > 0) 'ms': ms,
        if (size > 0) 'size': size,
        if (name.isNotEmpty) 'name': name,
        if (mime.isNotEmpty) 'mime': mime,
        if (title.isNotEmpty) 'title': title,
        if (artist.isNotEmpty) 'artist': artist,
        if (cover.isNotEmpty) 'cover': cover,
        if (link.isNotEmpty) 'link': link,
        if (preview.isNotEmpty) 'preview': preview,
        if (lat != 0) 'lat': lat,
        if (lng != 0) 'lng': lng,
        if (addr.isNotEmpty) 'addr': addr,
        if (until > 0) 'until': until,
        if (sid.isNotEmpty) 'sid': sid,
        if (fx.isNotEmpty) 'fx': fx,
        if (once) 'once': 1,
      };

  /// null — вид незнакомый (запись от будущей сборки) или мусор.
  static ChatAttachment? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kindName = raw['kind']?.toString() ?? '';
    final kind = ChatAttachKind.values.where((k) => k.name == kindName).firstOrNull;
    if (kind == null) return null;
    String s(String k) => (raw[k] ?? '').toString();
    int i(String k) => (raw[k] is num) ? (raw[k] as num).toInt() : int.tryParse(s(k)) ?? 0;
    double d(String k) =>
        (raw[k] is num) ? (raw[k] as num).toDouble() : double.tryParse(s(k)) ?? 0;
    return ChatAttachment(
      kind: kind,
      url: s('url'),
      thumb: s('thumb'),
      blur: s('blur'),
      w: i('w'),
      h: i('h'),
      ms: i('ms'),
      size: i('size'),
      name: s('name'),
      mime: s('mime'),
      title: s('title'),
      artist: s('artist'),
      cover: s('cover'),
      link: s('link'),
      preview: s('preview'),
      lat: d('lat'),
      lng: d('lng'),
      addr: s('addr'),
      until: i('until'),
      sid: s('sid'),
      fx: s('fx'),
      once: i('once') == 1,
    );
  }
}

/// Вложения сообщения, пометка, что текст сообщения — заглушка, и «Спрятать»:
/// фото и видео у партнёра размыты, пока он не коснётся.
typedef ChatAttachments = ({List<ChatAttachment> items, bool auto, bool spoiler});

const ChatAttachments kNoAttachments =
    (items: <ChatAttachment>[], auto: false, spoiler: false);

/// Значение колонки `attachments`. [auto] — в `text` лежит заглушка для
/// старых сборок, а не подпись человека.
Map<String, dynamic> encodeAttachments(List<ChatAttachment> items,
        {bool auto = false, bool spoiler = false}) =>
    {
      'items': [for (final a in items) a.toJson()],
      if (auto) 'auto': true,
      if (spoiler) 'spoiler': true,
    };

/// Разбор колонки: объект, строка JSON или голый список. Незнакомое и
/// мусор пропускаются; визуальных — не больше [kMaxVisualAttachments].
ChatAttachments parseAttachments(Object? raw) {
  Object? v = raw;
  if (v is String) {
    if (v.trim().isEmpty) return kNoAttachments;
    try {
      v = jsonDecode(v);
    } catch (_) {
      return kNoAttachments;
    }
  }
  List? list;
  var auto = false;
  var spoiler = false;
  if (v is Map) {
    final items = v['items'];
    if (items is List) list = items;
    auto = v['auto'] == true;
    spoiler = v['spoiler'] == true;
  } else if (v is List) {
    list = v;
  }
  if (list == null || list.isEmpty) return kNoAttachments;
  final out = <ChatAttachment>[];
  var visual = 0;
  for (final e in list) {
    final a = ChatAttachment.fromJson(e);
    if (a == null) continue;
    if (a.isVisual) {
      if (visual >= kMaxVisualAttachments) continue;
      visual++;
    }
    out.add(a);
  }
  return (
    items: out,
    auto: auto && out.isNotEmpty,
    spoiler: spoiler && out.any((a) => a.isVisual),
  );
}

/// Что показать вместо пустого текста у старых сборок и в пуше:
/// «Фото», «Альбом · 3», «Файл: Билеты.pdf», «Песня: …», «Место: …».
/// Картинка уведомления о сообщении: миниатюра первого фото или видео (у фото
/// без миниатюры — сам снимок). У файла, песни, места — пусто.
String attachmentsCoverPhoto(List<ChatAttachment> items) {
  for (final a in items) {
    if (!a.isVisual) continue;
    if (a.thumb.isNotEmpty) return a.thumb;
    if (a.kind == ChatAttachKind.photo) return a.url;
  }
  return '';
}

String attachmentsFallbackText(List<ChatAttachment> items) {
  if (items.isEmpty) return '';
  final visual = items.where((a) => a.isVisual).toList();
  if (visual.length > 1) {
    return trKey('ca.fbAlbum').replaceAll('{count}', '${visual.length}');
  }
  final a = items.first;
  switch (a.kind) {
    case ChatAttachKind.photo:
      return trKey('ca.fbPhoto');
    case ChatAttachKind.video:
      return trKey('ca.fbVideo');
    case ChatAttachKind.file:
      return trKey('ca.fbFile').replaceAll('{name}', a.name);
    case ChatAttachKind.audio:
      return trKey('ca.fbAudio').replaceAll('{name}', a.title.isNotEmpty ? a.title : a.name);
    case ChatAttachKind.song:
      final who = a.artist.isEmpty ? a.title : '${a.title} — ${a.artist}';
      return trKey('ca.fbSong').replaceAll('{title}', who);
    case ChatAttachKind.place:
      return a.title.isEmpty
          ? trKey('ca.fbPlaceBare')
          : trKey('ca.fbPlace').replaceAll('{title}', a.title);
    case ChatAttachKind.live:
      return trKey('ca.fbLive');
    case ChatAttachKind.sticker:
      return trKey('ca.fbSticker');
  }
}
