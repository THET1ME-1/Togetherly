import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../pocketbase_service.dart';

/// Загрузка вложений чата (скрепка, 12.12.2026).
///
/// Маленький файл (≤ [smallLimit]) уходит одной формой прямо в `media`
/// PocketBase — потоком с диска, без чтения в память целиком, с прогрессом.
/// Большой — частями через hotpath (`/api/upload/*`): после обрыва телефон
/// спрашивает, сколько дошло, и продолжает с того же места. Номер загрузки
/// лежит в prefs по пути и размеру файла, поэтому продолжение переживает и
/// перезапуск приложения.
///
/// Ответ — ссылка `pb://media/<id>/<файл>` или null (сеть, сервер — очередь
/// повторит). Отказ, который повтором не лечится (файл больше предела),
/// бросает [ChatUploadRefused].
class ChatUploader {
  ChatUploader({
    http.Client? client,
    String? baseUrl,
    Future<String?> Function()? token,
    String Function()? uid,
    this.smallLimit = 8 * 1024 * 1024,
  })  : _client = client ?? http.Client(),
        _base = baseUrl ?? PocketBaseService.baseUrl,
        _token = token ?? _defaultToken,
        _uid = uid ?? (() => PocketBaseService().userId ?? '');

  final http.Client _client;
  final String _base;
  final Future<String?> Function() _token;
  final String Function() _uid;
  final int smallLimit;

  static Future<String?> _defaultToken() async {
    final t = PocketBaseService().pb.authStore.token;
    return t.isEmpty ? null : t;
  }

  Future<String?> upload(
    String path, {
    required String groupId,
    required String kind,
    String? mime,
    void Function(int sent, int total)? onProgress,
    ChatUploadCancel? cancel,
  }) async {
    final file = File(path);
    if (!await file.exists()) return null;
    final total = await file.length();
    final token = await _token();
    if (token == null || cancel?.cancelled == true) return null;
    try {
      if (total <= smallLimit) {
        return await _small(file, total, token, groupId, kind, mime, onProgress, cancel);
      }
      return await _chunked(file, total, token, groupId, kind, mime, onProgress, cancel);
    } on ChatUploadRefused {
      rethrow;
    } catch (e) {
      debugPrint('ChatUploader: $e');
      return null;
    }
  }

  Future<String?> _small(File file, int total, String token, String groupId, String kind,
      String? mime, void Function(int, int)? onProgress, ChatUploadCancel? cancel) async {
    final req = _CountingMultipart('POST', Uri.parse('$_base/api/collections/media/records'),
        onBytes: onProgress == null ? null : (sent) => onProgress(sent.clamp(0, total), total))
      ..headers['Authorization'] = token
      ..fields['uid'] = _uid()
      ..fields['group_id'] = groupId
      ..fields['kind'] = kind
      ..files.add(await http.MultipartFile.fromPath('file', file.path,
          filename: file.uri.pathSegments.last));
    if (cancel?.cancelled == true) return null;
    final res = await _client.send(req);
    final body = await res.stream.bytesToString();
    if (res.statusCode == 413 || (res.statusCode == 400 && body.contains('size'))) {
      throw ChatUploadRefused(body);
    }
    if (res.statusCode != 200) return null;
    final rec = jsonDecode(body) as Map<String, dynamic>;
    onProgress?.call(total, total);
    return 'pb://media/${rec['id']}/${rec['file']}';
  }

  Future<String?> _chunked(File file, int total, String token, String groupId, String kind,
      String? mime, void Function(int, int)? onProgress, ChatUploadCancel? cancel) async {
    final prefs = await SharedPreferences.getInstance();
    final key = chatUploadPrefsKey(file.path, total);
    final headers = {'Authorization': token, 'Content-Type': 'application/json'};

    var id = prefs.getString(key);
    var chunk = 4 * 1024 * 1024;
    var received = 0;
    if (id != null) {
      final r = await _client.get(Uri.parse('$_base/api/upload/$id'), headers: headers);
      if (r.statusCode == 200) {
        received = (jsonDecode(r.body)['received'] as num).toInt();
      } else if (r.statusCode == 404) {
        id = null; // сутки прошли, сервер убрал части — начинаем заново
      } else {
        return null;
      }
    }
    if (id == null) {
      final r = await _client.post(Uri.parse('$_base/api/upload/start'),
          headers: headers,
          body: jsonEncode({
            'name': file.uri.pathSegments.last,
            'size': total,
            'mime': mime ?? '',
            'groupId': groupId,
            'kind': kind,
          }));
      if (r.statusCode == 413 || r.statusCode == 400 || r.statusCode == 403) {
        throw ChatUploadRefused(r.body);
      }
      if (r.statusCode != 200) return null;
      final m = jsonDecode(r.body) as Map<String, dynamic>;
      id = m['id'] as String;
      chunk = (m['chunk'] as num?)?.toInt() ?? chunk;
      await prefs.setString(key, id);
    }

    final raf = await file.open();
    try {
      while (received < total) {
        if (cancel?.cancelled == true) return null;
        await raf.setPosition(received);
        final data = await raf.read(chunk.clamp(1, total - received));
        final r = await _client.put(
          Uri.parse('$_base/api/upload/$id?offset=$received'),
          headers: {'Authorization': token, 'Content-Type': 'application/octet-stream'},
          body: data,
        );
        if (r.statusCode == 200 || r.statusCode == 409) {
          // 409 — у сервера другое смещение (ответ на прошлый кусок потерялся):
          // продолжаем с того, что он говорит.
          received = (jsonDecode(r.body)['received'] as num).toInt();
          onProgress?.call(received, total);
          continue;
        }
        if (r.statusCode == 404) {
          await prefs.remove(key);
          return null;
        }
        if (r.statusCode == 413) throw ChatUploadRefused(r.body);
        return null;
      }
    } finally {
      await raf.close();
    }

    final r = await _client.post(Uri.parse('$_base/api/upload/$id/finish'), headers: headers);
    if (r.statusCode != 200) return null;
    await prefs.remove(key);
    return (jsonDecode(r.body) as Map<String, dynamic>)['ref'] as String?;
  }
}

/// Ключ номера загрузки в prefs: путь и размер — другой файл с тем же именем
/// не продолжит чужую загрузку.
String chatUploadPrefsKey(String path, int size) => 'chat_upload:$size:$path';

/// Отмена загрузки из окна отправки (крестик на кольце).
class ChatUploadCancel {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}

/// Сервер отказал так, что повтор не поможет: больше предела, не та пара.
class ChatUploadRefused implements Exception {
  const ChatUploadRefused(this.body);
  final String body;
  @override
  String toString() => 'ChatUploadRefused($body)';
}

/// Форма, которая считает ушедшие байты: кольцо загрузки идёт по делу, а не
/// по таймеру.
class _CountingMultipart extends http.MultipartRequest {
  _CountingMultipart(super.method, super.url, {this.onBytes});

  final void Function(int sent)? onBytes;

  @override
  http.ByteStream finalize() {
    final stream = super.finalize();
    if (onBytes == null) return stream;
    var sent = 0;
    return http.ByteStream(stream.map((chunk) {
      sent += chunk.length;
      onBytes!(sent);
      return chunk;
    }));
  }
}
