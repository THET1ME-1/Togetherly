import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/chat_attachment.dart';
import '../offline/local_store.dart';
import '../pb_data_service.dart';
import 'attach_send_status.dart';
import 'chat_limits.dart';
import 'chat_uploader.dart';
import 'media_prep.dart';

typedef PreparePhotoFn = Future<PreparedMedia> Function(String path, ChatQuality q);
typedef PrepareVideoFn = Future<PreparedMedia> Function(String path, ChatQuality q,
    {required int maxBytes, void Function(double done)? onProgress});
typedef UploadFn = Future<String?> Function(String path,
    {required String groupId,
    required String kind,
    String? mime,
    void Function(int sent, int total)? onProgress,
    ChatUploadCancel? cancel});

/// Отправка сообщения с вложениями из очереди (операция `chatMedia`, скрепка
/// 12.12.2026).
///
/// По каждому вложению: подготовка (сжатие, миниатюра, размытое превью) →
/// миниатюра на сервер первой (она лёгкая, у партнёра альбом оживает
/// раньше) → сам файл → в конце одно сообщение со всем списком.
///
/// Готовое не теряется: ссылки уже загруженного лежат в кэше сообщения, а
/// подготовленные файлы — в prefs. После обрыва и даже перезапуска приложения
/// загруженное второй раз не грузится, видео не жмётся заново, а загрузка
/// частями продолжает тот же файл. Вложение тяжелее предела выпадает из
/// альбома, остальное уходит; выпало всё — сообщение убирается.
class ChatMediaSender {
  ChatMediaSender({
    PreparePhotoFn? preparePhoto,
    PrepareVideoFn? prepareVideo,
    UploadFn? upload,
    Future<bool> Function(String groupId, String id, Map<String, dynamic> msg)? send,
    Future<Object?> Function(String id)? readCached,
    Future<void> Function(String id, Map<String, dynamic> fields)? patchCached,
    Future<void> Function(String id)? deleteCached,
    Future<String?> Function(String key)? loadPrep,
    Future<void> Function(String key, String? value)? savePrep,
    Future<int> Function()? maxBytes,
    Future<bool> Function(String path)? fileExists,
    Future<void> Function(String path)? deleteFile,
  })  : _preparePhoto = preparePhoto ?? _defaultPreparePhoto,
        _prepareVideo = prepareVideo ?? _defaultPrepareVideo,
        _upload = upload ?? ChatUploader().upload,
        _send = send ?? PbDataService().chatSend,
        _readCached = readCached ?? _defaultReadCached,
        _patchCached = patchCached ??
            ((id, f) => LocalStore.instance.patchRecordFields('chat_messages', id, f)),
        _deleteCached = deleteCached ??
            ((id) => LocalStore.instance.deleteRecord('chat_messages', id)),
        _loadPrep = loadPrep ?? _defaultLoadPrep,
        _savePrep = savePrep ?? _defaultSavePrep,
        _maxBytes = maxBytes ?? (() async => (await ChatLimits.instance.get()).fileBytes),
        _fileExists = fileExists ?? ((p) => File(p).exists()),
        _deleteFile = deleteFile ?? _defaultDelete;

  static final ChatMediaSender instance = ChatMediaSender();

  final PreparePhotoFn _preparePhoto;
  final PrepareVideoFn _prepareVideo;
  final UploadFn _upload;
  final Future<bool> Function(String, String, Map<String, dynamic>) _send;
  final Future<Object?> Function(String id) _readCached;
  final Future<void> Function(String id, Map<String, dynamic> fields) _patchCached;
  final Future<void> Function(String id) _deleteCached;
  final Future<String?> Function(String key) _loadPrep;
  final Future<void> Function(String key, String? value) _savePrep;
  final Future<int> Function() _maxBytes;
  final Future<bool> Function(String path) _fileExists;
  final Future<void> Function(String path) _deleteFile;

  static Future<PreparedMedia> _defaultPreparePhoto(String p, ChatQuality q) => preparePhoto(p, q);
  static Future<PreparedMedia> _defaultPrepareVideo(String p, ChatQuality q,
          {required int maxBytes, void Function(double)? onProgress}) =>
      prepareVideo(p, q, maxBytes: maxBytes, onProgress: onProgress);

  static Future<Object?> _defaultReadCached(String id) async =>
      (await LocalStore.instance.getRecord('chat_messages', id))?.data['attachments'];

  static Future<String?> _defaultLoadPrep(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);

  static Future<void> _defaultSavePrep(String key, String? value) async {
    final prefs = await SharedPreferences.getInstance();
    value == null ? await prefs.remove(key) : await prefs.setString(key, value);
  }

  static Future<void> _defaultDelete(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {/* уберёт система */}
  }

  /// Отмена по крестику: очередь снимает операцию, а этот флаг обрывает
  /// загрузку, если она уже идёт.
  final Map<String, ChatUploadCancel> _cancels = {};

  void cancel(String messageId) => _cancels[messageId]?.cancel();

  /// true — операция закрыта (ушло или выпало всё), false — повторить позже.
  Future<bool> apply(Map<String, dynamic> p) async {
    final groupId = p['groupId'] as String? ?? '';
    final id = p['id'] as String? ?? '';
    if (groupId.isEmpty || id.isEmpty) return true;
    final quality = ChatQuality.values.where((q) => q.name == p['quality']).firstOrNull ??
        ChatQuality.sharp;
    final caption = (p['caption'] as String? ?? '').trim();
    final spoiler = p['spoiler'] == true;
    final items = [for (final e in (p['items'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
    final msg = Map<String, dynamic>.from(p['msg'] as Map? ?? const {});
    final cancel = _cancels[id] ??= ChatUploadCancel();
    final status = AttachSendStatus.instance;

    // Что уже готово: вложения кэша с серверными ссылками по тем же местам.
    final cached = parseAttachments(await _readCached(id)).items;
    final done = List<ChatAttachment?>.filled(items.length, null);
    final dropped = List<bool>.filled(items.length, false);
    for (var i = 0; i < items.length && i < cached.length; i++) {
      final c = cached[i];
      if (c.isUploaded || !_needsFile(c.kind)) done[i] = c;
    }

    final maxBytes = await _maxBytes();
    for (var i = 0; i < items.length; i++) {
      if (done[i] != null) continue;
      if (cancel.cancelled) return false;
      final item = items[i];
      final kind = ChatAttachKind.values.where((k) => k.name == item['kind']).firstOrNull;
      if (kind == null) {
        dropped[i] = true;
        continue;
      }
      void progress(double inItem) =>
          status.set(id, AttachSendState(AttachSendPhase.uploading, (i + inItem) / items.length, i, items.length));
      try {
        switch (kind) {
          case ChatAttachKind.photo:
          case ChatAttachKind.video:
            status.set(id, AttachSendState(AttachSendPhase.preparing, i / items.length, i, items.length));
            final prepKey = 'chat_prep:$id:$i';
            PreparedMedia? prep;
            final saved = await _loadPrep(prepKey);
            if (saved != null) {
              prep = PreparedMedia.fromJson(jsonDecode(saved) as Map<String, dynamic>);
              if (prep != null && !await _fileExists(prep.path)) prep = null;
            }
            prep ??= kind == ChatAttachKind.photo
                ? await _preparePhoto(item['path'] as String, quality)
                : await _prepareVideo(item['path'] as String, quality, maxBytes: maxBytes,
                    onProgress: (v) => status.set(id, AttachSendState(
                        AttachSendPhase.preparing, (i + v * 0.3) / items.length, i, items.length)));
            await _savePrep(prepKey, jsonEncode(prep.toJson()));
            var thumbRef = '';
            if (prep.thumbPath.isNotEmpty) {
              thumbRef = await _upload(prep.thumbPath,
                      groupId: groupId, kind: 'chat_thumb', mime: 'image/webp', cancel: cancel) ??
                  '';
              if (thumbRef.isEmpty) return false;
            }
            final ref = await _upload(prep.path,
                groupId: groupId,
                kind: kind == ChatAttachKind.photo ? 'chat_photo' : 'chat_video',
                mime: prep.mime,
                cancel: cancel,
                onProgress: (s, t) => progress(0.3 + 0.7 * (t == 0 ? 0 : s / t)));
            if (ref == null) return false;
            done[i] = ChatAttachment(
              kind: kind,
              url: ref,
              thumb: thumbRef,
              blur: prep.blur,
              w: prep.w,
              h: prep.h,
              ms: prep.ms,
              size: prep.size,
              mime: prep.mime,
            );
            await _savePrep(prepKey, null);
            for (final f in [prep.path, prep.thumbPath]) {
              if (f.isNotEmpty && f != item['path']) await _deleteFile(f);
            }
          case ChatAttachKind.file:
          case ChatAttachKind.audio:
            final size = (item['size'] as num?)?.toInt() ?? 0;
            if (size > maxBytes) {
              dropped[i] = true;
              continue;
            }
            final ref = await _upload(item['path'] as String,
                groupId: groupId,
                kind: kind == ChatAttachKind.file ? 'chat_file' : 'chat_audio',
                mime: item['mime'] as String?,
                cancel: cancel,
                onProgress: (s, t) => progress(t == 0 ? 0 : s / t));
            if (ref == null) return false;
            final base = ChatAttachment.fromJson(item['att']) ?? ChatAttachment(kind: kind);
            done[i] = ChatAttachment(
              kind: kind,
              url: ref,
              name: item['name'] as String? ?? '',
              mime: item['mime'] as String? ?? '',
              size: size,
              ms: base.ms > 0 ? base.ms : (item['ms'] as num?)?.toInt() ?? 0,
              title: base.title,
              artist: base.artist,
            );
          case ChatAttachKind.song:
          case ChatAttachKind.place:
          case ChatAttachKind.live:
          case ChatAttachKind.sticker:
            done[i] = ChatAttachment.fromJson(item['att']);
            if (done[i] == null) dropped[i] = true;
        }
      } on ChatMediaTooLarge {
        dropped[i] = true;
      } on ChatUploadRefused catch (e) {
        debugPrint('chatMedia: вложение $i отклонено: $e');
        dropped[i] = true;
      }
      await _patchCached(
          id, {'attachments': _cacheValue(items, done, dropped, caption, spoiler)});
    }

    final ready = [for (var i = 0; i < items.length; i++) if (!dropped[i] && done[i] != null) done[i]!];
    if (ready.isEmpty) {
      status.set(id, AttachSendState(AttachSendPhase.refused, 1, 0, items.length));
      await _deleteCached(id);
      _cancels.remove(id);
      return true;
    }
    msg['attachments'] = encodeAttachments(ready, auto: caption.isEmpty, spoiler: spoiler);
    msg['text'] = caption.isEmpty ? attachmentsFallbackText(ready) : caption;
    final ok = await _send(groupId, id, msg);
    if (ok) {
      status.clear(id);
      _cancels.remove(id);
      for (final item in items) {
        final path = item['path'] as String?;
        if (path != null && path.isNotEmpty) await _deleteFile(path);
      }
    }
    return ok;
  }

  static bool _needsFile(ChatAttachKind k) =>
      k != ChatAttachKind.song && k != ChatAttachKind.place && k != ChatAttachKind.live;

  /// Кэш сообщения по ходу: готовое — с серверными ссылками, остальное — с
  /// путями на телефоне, выпавшее убрано. Пузырь показывает это сразу.
  static Map<String, dynamic> _cacheValue(List<Map<String, dynamic>> items,
      List<ChatAttachment?> done, List<bool> dropped, String caption, bool spoiler) {
    final list = <ChatAttachment>[];
    for (var i = 0; i < items.length; i++) {
      if (dropped[i]) continue;
      list.add(done[i] ?? localAttachmentOf(items[i]));
    }
    return encodeAttachments(list, auto: caption.isEmpty, spoiler: spoiler);
  }
}

/// Вложение для пузыря до загрузки: файл с телефона, размеры и имя.
ChatAttachment localAttachmentOf(Map<String, dynamic> item) {
  final kind = ChatAttachKind.values.where((k) => k.name == item['kind']).firstOrNull ??
      ChatAttachKind.file;
  final att = ChatAttachment.fromJson(item['att']);
  if (att != null && !ChatMediaSender._needsFile(kind)) return att;
  int i(String k) => (item[k] as num?)?.toInt() ?? 0;
  return ChatAttachment(
    kind: kind,
    url: item['path'] as String? ?? '',
    thumb: item['thumb'] as String? ?? '',
    w: i('w'),
    h: i('h'),
    ms: i('ms'),
    size: i('size'),
    name: item['name'] as String? ?? '',
    mime: item['mime'] as String? ?? '',
    title: att?.title ?? '',
    artist: att?.artist ?? '',
  );
}
