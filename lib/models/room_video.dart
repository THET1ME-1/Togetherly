/// Сыграет ли ссылка в комнате совместного просмотра (TOG-123).
///
/// Те же площадки, что разбирает `parseSource` в `watch/room/room.js`: по
/// этому ответу «Поделиться → Togetherly» решает, звать смотреть или класть
/// ссылку в «Хочу с тобой». Сверяет `test/models/room_video_test.dart`.
bool isRoomVideo(String raw) {
  final url = Uri.tryParse(raw.trim());
  if (url == null || (url.scheme != 'http' && url.scheme != 'https')) return false;
  final host = url.host.toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');
  final path = url.path;
  bool on(String domain) => host == domain || host.endsWith('.$domain');

  if (on('youtu.be') || on('youtube.com')) return youtubeId(raw).isNotEmpty;
  if (on('vimeo.com')) return RegExp(r'/\d+').hasMatch(path);
  if (on('vk.com') || on('vk.ru') || on('vkvideo.ru')) {
    return RegExp(r'video-?\d+_\d+').hasMatch('$path?${url.query}');
  }
  if (on('rutube.ru')) {
    return RegExp(r'/(video/private|video|shorts|play/embed)/[0-9a-f]+', caseSensitive: false).hasMatch(path);
  }
  if (on('disk.yandex.ru') || on('disk.yandex.com') || on('yadi.sk')) return path.length > 1;
  if (host == 'drive.google.com') return RegExp(r'/file/d/[^/]+').hasMatch(path);
  if (host == 'mega.nz' || host == 'mega.io') return RegExp(r'/(file|embed)/[^/]+').hasMatch(path);
  // Dropbox отдаёт и картинки с документами: в комнату идёт только видео.
  return RegExp(r'\.(mp4|m4v|webm|ogv|ogg|mov)$', caseSensitive: false).hasMatch(path);
}

/// Номер ролика YouTube или пустая строка.
String youtubeId(String raw) {
  final url = Uri.tryParse(raw.trim());
  if (url == null) return '';
  final host = url.host.toLowerCase();
  final parts = url.pathSegments.where((p) => p.isNotEmpty).toList();
  var id = '';
  if (host == 'youtu.be' || host == 'www.youtu.be') {
    id = parts.isEmpty ? '' : parts.first;
  } else if (host == 'youtube.com' || host.endsWith('.youtube.com')) {
    id = url.queryParameters['v'] ?? '';
    if (id.isEmpty && parts.length > 1 && const {'embed', 'shorts', 'live'}.contains(parts.first)) id = parts[1];
  }
  return RegExp(r'^[A-Za-z0-9_-]{6,20}$').hasMatch(id) ? id : '';
}

/// Обложка ролика, если её можно назвать без запроса. Есть только у YouTube.
String roomVideoThumb(String raw) {
  final id = youtubeId(raw);
  return id.isEmpty ? '' : 'https://img.youtube.com/vi/$id/hqdefault.jpg';
}

/// Площадка для подписи, когда названия ролика нет: «youtube.com».
String roomVideoSite(String raw) =>
    (Uri.tryParse(raw.trim())?.host ?? '').toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');

/// Ссылка на ролик из того, что вставили в поле: лишний текст вокруг
/// отбрасывается, забытое `https://` дописывается. Не играет — пусто.
String roomVideoLink(String raw) {
  final text = raw.trim();
  final found = RegExp(r'https?://[^\s<>"]+', caseSensitive: false).firstMatch(text)?.group(0) ??
      RegExp(r'(?:[a-z0-9-]+\.)+[a-z]{2,}/[^\s<>"]+', caseSensitive: false).firstMatch(text)?.group(0);
  if (found == null) return '';
  final url = found.toLowerCase().startsWith('http') ? found : 'https://$found';
  return isRoomVideo(url) ? url : '';
}

/// Все ссылки на ролики из вставленного текста, без повторов, по порядку.
List<String> roomVideoLinks(String raw) => {
      for (final part in raw.split(RegExp(r'\s+|(?=https?://)', caseSensitive: false)))
        if (roomVideoLink(part) case final url when url.isNotEmpty) url,
    }.toList();
