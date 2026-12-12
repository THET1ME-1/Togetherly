import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../models/chat_attachment.dart';
import '../pb_media_service.dart';

/// Чем кончилось открытие файла.
enum ChatFileOpen { ok, noApp, failed }

/// Путь файла внутри `cache/chat_files/`: папка — номер записи `media` (у
/// неотправленного — короткий отпечаток пути), имя — как у человека, без
/// пути и знаков, которые файловая система не примет.
String chatFileRelPath(String url, String name) {
  final m = RegExp(r'^pb://media/([a-z0-9]+)/([^/?#]+)').firstMatch(url);
  final folder = m?.group(1) ?? (url.hashCode & 0x7fffffff).toRadixString(36);
  var clean = name.split(RegExp(r'[/\\]')).last.replaceAll(RegExp(r'[:*?"<>|\x00-\x1f]'), '_').trim();
  if (clean.isEmpty || clean == '.' || clean == '..') {
    clean = m?.group(2) ?? url.split('/').last;
  }
  return '$folder/$clean';
}

/// Файлы из чата: скачать с долей и открыть системным приложением (своим
/// каналом `love_app/chat_file`, без плагина с лишними разрешениями).
/// Скачанное живёт в кэше: повторное открытие идёт с диска, очистка памяти
/// телефона его стирает.
class ChatFileService {
  ChatFileService._();
  static final ChatFileService instance = ChatFileService._();

  static const _channel = MethodChannel('love_app/chat_file');

  /// Доля скачанного по номеру сообщения — пузырь рисует по ней кольцо.
  final ValueNotifier<Map<String, double>> progress = ValueNotifier(const {});
  final Map<String, Future<ChatFileOpen>> _running = {};

  static Future<Directory> filesDir() async =>
      Directory('${(await getTemporaryDirectory()).path}/chat_files');

  Future<ChatFileOpen> open(String messageId, ChatAttachment a) =>
      _running[messageId] ??= _open(messageId, a).whenComplete(() => _running.remove(messageId));

  /// «Скачивать сразу»: файл ложится в кэш заранее, открытие пойдёт с диска.
  Future<bool> prefetch(String messageId, ChatAttachment a) async {
    if (_running.containsKey(messageId)) return false;
    final f = await _ensureLocal(messageId, a).whenComplete(() => _setProgress(messageId, null));
    return f != null;
  }

  Future<File?> _ensureLocal(String messageId, ChatAttachment a) async {
    final file = File('${(await filesDir()).path}/${chatFileRelPath(a.url, a.name)}');
    final ready = await file.exists() && (a.size <= 0 || await file.length() == a.size);
    if (ready) return file;
    await file.parent.create(recursive: true);
    if (a.isUploaded) return await _download(messageId, a, file) ? file : null;
    // Ещё не отправленный — копия с телефона: чужому приложению отдаём
    // только свою папку кэша.
    await File(a.url).copy(file.path);
    return file;
  }

  Future<ChatFileOpen> _open(String messageId, ChatAttachment a) async {
    try {
      final file = await _ensureLocal(messageId, a);
      if (file == null) return ChatFileOpen.failed;
      final r = await _channel.invokeMethod<String>('open', {'path': file.path, 'mime': a.mime});
      return switch (r) {
        'ok' => ChatFileOpen.ok,
        'no_app' => ChatFileOpen.noApp,
        _ => ChatFileOpen.failed,
      };
    } catch (e) {
      debugPrint('ChatFileService.open: $e');
      return ChatFileOpen.failed;
    } finally {
      _setProgress(messageId, null);
    }
  }

  Future<bool> _download(String messageId, ChatAttachment a, File into) async {
    final src = await PbMediaService.instance.resolveUrlAuthed(a.url);
    if (src == null || src.isEmpty) return false;
    final client = http.Client();
    final part = File('${into.path}.part');
    try {
      final res = await client.send(http.Request('GET', Uri.parse(src))).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) return false;
      final total = res.contentLength ?? a.size;
      var got = 0;
      _setProgress(messageId, 0);
      final sink = part.openWrite();
      try {
        await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) _setProgress(messageId, got / total);
        }
      } finally {
        await sink.close();
      }
      await part.rename(into.path);
      return true;
    } catch (e) {
      debugPrint('ChatFileService: не скачалось — $e');
      if (await part.exists()) await part.delete();
      return false;
    } finally {
      client.close();
    }
  }

  void _setProgress(String id, double? v) {
    final next = Map<String, double>.of(progress.value);
    if (v == null) {
      if (next.remove(id) == null) return;
    } else {
      next[id] = v;
    }
    progress.value = next;
  }
}
