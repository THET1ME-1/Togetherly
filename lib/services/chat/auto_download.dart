import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/chat_attachment.dart';
import 'media_prep.dart';

/// Через что телефон в сети сейчас.
enum ChatNet { wifi, mobile, roaming, none }

/// Что качать сразу: фото целиком, видео, файлы и аудио.
enum AutoKind { photo, video, file }

AutoKind? autoKindOf(ChatAttachKind k) => switch (k) {
      ChatAttachKind.photo => AutoKind.photo,
      ChatAttachKind.video => AutoKind.video,
      ChatAttachKind.file || ChatAttachKind.audio => AutoKind.file,
      _ => null,
    };

/// Правило одной сети: какие виды и до какого веса.
class AutoRule {
  const AutoRule({required this.kinds, required this.maxMb});
  final Set<AutoKind> kinds;
  final int maxMb;

  static const off = AutoRule(kinds: {}, maxMb: 0);

  Map<String, dynamic> toJson() => {'k': [for (final k in kinds) k.name], 'mb': maxMb};

  static AutoRule fromJson(dynamic j, AutoRule fallback) {
    if (j is! Map) return fallback;
    final kinds = <AutoKind>{
      if (j['k'] is List)
        for (final n in j['k'] as List) ...AutoKind.values.where((k) => k.name == n),
    };
    return AutoRule(kinds: kinds, maxMb: (j['mb'] as num?)?.toInt() ?? fallback.maxMb);
  }
}

/// Сколько держать скачанные файлы чата на телефоне.
enum KeepFor {
  week(Duration(days: 7)),
  month(Duration(days: 30)),
  forever(null);

  const KeepFor(this.age);
  final Duration? age;
}

/// Качество отправки по умолчанию; «авто» — чётко, на мобильной экономно.
enum SendQuality {
  auto,
  sharp,
  economy;

  ChatQuality resolve({required bool onMobile}) => switch (this) {
        SendQuality.sharp => ChatQuality.sharp,
        SendQuality.economy => ChatQuality.economy,
        SendQuality.auto => defaultChatQuality(onMobile: onMobile),
      };
}

/// Настройки «Память телефона» для чата.
class AutoDownloadPrefs {
  const AutoDownloadPrefs({required this.wifi, required this.mobile, required this.roaming, required this.keep, required this.quality});

  final AutoRule wifi;
  final AutoRule mobile;
  final AutoRule roaming;
  final KeepFor keep;
  final SendQuality quality;

  static const defaults = AutoDownloadPrefs(
    wifi: AutoRule(kinds: {AutoKind.photo, AutoKind.video, AutoKind.file}, maxMb: 100),
    mobile: AutoRule(kinds: {AutoKind.photo, AutoKind.video}, maxMb: 15),
    roaming: AutoRule.off,
    keep: KeepFor.month,
    quality: SendQuality.auto,
  );

  static const _key = 'chat_auto_download_v1';

  AutoRule ruleFor(ChatNet net) => switch (net) {
        ChatNet.wifi => wifi,
        ChatNet.mobile => mobile,
        ChatNet.roaming => roaming,
        ChatNet.none => AutoRule.off,
      };

  /// Качать ли сразу это вложение такого веса по этой сети.
  bool allows(ChatAttachKind kind, int bytes, ChatNet net) {
    final k = autoKindOf(kind);
    if (k == null) return false;
    final r = ruleFor(net);
    return r.kinds.contains(k) && bytes <= r.maxMb * 1024 * 1024;
  }

  AutoDownloadPrefs copyWith({AutoRule? wifi, AutoRule? mobile, AutoRule? roaming, KeepFor? keep, SendQuality? quality}) =>
      AutoDownloadPrefs(
        wifi: wifi ?? this.wifi,
        mobile: mobile ?? this.mobile,
        roaming: roaming ?? this.roaming,
        keep: keep ?? this.keep,
        quality: quality ?? this.quality,
      );

  static Future<AutoDownloadPrefs> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return defaults;
    try {
      final j = jsonDecode(raw) as Map;
      return AutoDownloadPrefs(
        wifi: AutoRule.fromJson(j['wifi'], defaults.wifi),
        mobile: AutoRule.fromJson(j['mobile'], defaults.mobile),
        roaming: AutoRule.fromJson(j['roaming'], defaults.roaming),
        keep: KeepFor.values.where((k) => k.name == j['keep']).firstOrNull ?? defaults.keep,
        quality: SendQuality.values.where((q) => q.name == j['quality']).firstOrNull ?? defaults.quality,
      );
    } catch (_) {
      return defaults;
    }
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode({
        'wifi': wifi.toJson(),
        'mobile': mobile.toJson(),
        'roaming': roaming.toJson(),
        'keep': keep.name,
        'quality': quality.name,
      }));
}

/// Сеть сейчас. Роуминг знает только Android; на iPhone мобильные данные в
/// роуминге система сама выключает по умолчанию.
Future<ChatNet> currentChatNet() async {
  final res = await Connectivity().checkConnectivity();
  if (res.contains(ConnectivityResult.wifi) || res.contains(ConnectivityResult.ethernet)) return ChatNet.wifi;
  if (!res.contains(ConnectivityResult.mobile)) return ChatNet.none;
  if (Platform.isAndroid) {
    try {
      if (await const MethodChannel('love_app/chat_file').invokeMethod<bool>('roaming') == true) return ChatNet.roaming;
    } catch (_) {}
  }
  return ChatNet.mobile;
}

/// Стереть файлы старше срока; отдаёт освобождённые байты. Пустые папки
/// уходят следом.
Future<int> pruneOlderThan(Directory dir, KeepFor keep, {DateTime? now}) async {
  final age = keep.age;
  if (age == null || !await dir.exists()) return 0;
  final edge = (now ?? DateTime.now()).subtract(age);
  var freed = 0;
  await for (final e in dir.list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    try {
      final st = await e.stat();
      if (st.modified.isBefore(edge)) {
        freed += st.size;
        await e.delete();
      }
    } on FileSystemException {
      // Файл занят или уже удалён — следующий проход.
    }
  }
  await for (final e in dir.list(followLinks: false)) {
    if (e is Directory && await e.list().isEmpty) await e.delete();
  }
  return freed;
}
