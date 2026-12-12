import '../../models/chat_attachment.dart';

/// Вложение, выбранное к отправке, но ещё не отправленное (скрепка,
/// 12.12.2026). Размеры и длительность окно отправки уже знает — по ним
/// пузырь встаёт нужной формы сразу, до сжатия и загрузки.
class PendingAttachment {
  const PendingAttachment({
    required this.kind,
    this.path = '',
    this.name = '',
    this.mime = '',
    this.size = 0,
    this.w = 0,
    this.h = 0,
    this.ms = 0,
    this.thumb = '',
    this.att,
  });

  /// Кадр видео на телефоне: свой ролик в ленте показывает его, пока
  /// сжимается и грузится.
  final String thumb;

  final ChatAttachKind kind;

  /// Файл на телефоне; пусто у песни из поиска и места.
  final String path;
  final String name;
  final String mime;
  final int size;
  final int w;
  final int h;
  final int ms;

  /// Готовое вложение без файла (песня, место, живое место) или подписи к
  /// аудиофайлу (название, исполнитель).
  final ChatAttachment? att;

  PendingAttachment withPath(String p) => PendingAttachment(
        kind: kind,
        path: p,
        name: name,
        mime: mime,
        size: size,
        w: w,
        h: h,
        ms: ms,
        thumb: thumb,
        att: att,
      );

  /// Запись операции очереди `chatMedia`.
  Map<String, dynamic> toItem() => {
        'kind': kind.name,
        if (path.isNotEmpty) 'path': path,
        if (name.isNotEmpty) 'name': name,
        if (mime.isNotEmpty) 'mime': mime,
        if (size > 0) 'size': size,
        if (w > 0) 'w': w,
        if (h > 0) 'h': h,
        if (ms > 0) 'ms': ms,
        if (thumb.isNotEmpty) 'thumb': thumb,
        if (att != null) 'att': att!.toJson(),
      };
}
