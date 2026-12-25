import '../dict_strings.dart' show trKey;
import '../models/memory.dart';
import '../models/room_video.dart';
import 'memory_repository.dart';
import 'pb_auth_service.dart';
import 'watch_history_service.dart';

/// «Смотрели вместе» в ленте воспоминаний (TOG-128): обычная запись «видео по
/// ссылке», поэтому её видят и прежние сборки.
class WatchMemory {
  WatchMemory._();

  static final Set<String> _saved = {};

  static Future<bool> save({required String groupId, required String url, String title = '', String moods = ''}) async {
    if (groupId.isEmpty || !url.startsWith('http')) return false;
    final key = '$groupId|$url';
    if (_saved.contains(key)) return true;

    // Название и обложку страница знает не всегда — берём из истории.
    final known = (await WatchHistoryService.all(groupId))?.where((e) => e.url == url).firstOrNull;
    final thumb = (known?.thumb ?? '').isNotEmpty ? known!.thumb : roomVideoThumb(url);
    final profile = PbAuthService().currentProfile() ?? const {};
    final memory = await MemoryRepository().add(
      groupId: groupId,
      authorName: (profile['displayName'] as String?) ?? '',
      authorAvatar: (profile['avatarUrl'] as String?) ?? '',
      type: MemoryType.videoLink,
      videoUrl: url,
      imageUrl: thumb.isEmpty ? null : thumb,
      title: title.isNotEmpty ? title : known?.label ?? roomVideoSite(url),
      // Реакции вечера второй строкой: «Смешно 3 · Люблю 2».
      caption: [trKey('wl.together'), if (moods.isNotEmpty) moods].join('\n'),
    );
    if (memory == null) return false;
    _saved.add(key);
    return true;
  }
}
