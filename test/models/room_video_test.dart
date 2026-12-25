import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/room_video.dart';

void main() {
  test('ссылки, которые играет комната', () {
    for (final url in [
      'https://youtu.be/dQw4w9WgXcQ?si=abc',
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=5s',
      'https://m.youtube.com/watch?v=dQw4w9WgXcQ',
      'https://youtube.com/shorts/dQw4w9WgXcQ',
      'https://vk.com/video-123_456',
      'https://vk.com/feed?z=video-123_456%2Fpl',
      'https://vkvideo.ru/video-123_456',
      'https://m.vkvideo.ru/video123_456',
      'https://rutube.ru/video/0a1b2c3d/',
      'https://rutube.ru/video/private/0a1b2c3d/?p=key',
      'https://vimeo.com/76979871',
      'https://disk.yandex.ru/i/abcdef',
      'https://drive.google.com/file/d/1AbC/view?usp=sharing',
      'https://mega.nz/file/abc#key',
      'https://site.ru/films/film.MP4?token=1',
      'https://www.dropbox.com/s/abc/film.mp4?dl=0',
    ]) {
      expect(isRoomVideo(url), isTrue, reason: url);
    }
  });

  test('остальное по-прежнему уходит в «Хочу с тобой»', () {
    for (final url in [
      'https://www.ozon.ru/product/123',
      'https://www.youtube.com/@channel',
      'https://vk.com/wall-1_2',
      'https://drive.google.com/drive/folders/1AbC',
      'https://www.dropbox.com/s/abc/photo.jpg?dl=0',
      'https://notyoutube.com/watch?v=dQw4w9WgXcQ',
      'pb://media/x/film.mp4',
      '',
      'просто текст',
    ]) {
      expect(isRoomVideo(url), isFalse, reason: url);
    }
  });

  test('ссылка из поля: лишний текст, забытая схема', () {
    expect(roomVideoLink(' Глянь https://youtu.be/dQw4w9WgXcQ вечером'), 'https://youtu.be/dQw4w9WgXcQ');
    expect(roomVideoLink('youtu.be/dQw4w9WgXcQ'), 'https://youtu.be/dQw4w9WgXcQ');
    expect(roomVideoLink('https://ozon.ru/product/1'), isEmpty);
    expect(roomVideoLink('кино'), isEmpty);
  });

  test('несколько ссылок разом: без повторов и мусора, слипшиеся делятся', () {
    expect(
      roomVideoLinks('https://youtu.be/dQw4w9WgXcQ\nhttps://vk.com/video-1_2 ещё https://ozon.ru/p/1 youtu.be/abcdefg'
          ' https://youtu.be/dQw4w9WgXcQhttps://rutube.ru/video/0a1b/'),
      ['https://youtu.be/dQw4w9WgXcQ', 'https://vk.com/video-1_2', 'https://youtu.be/abcdefg', 'https://rutube.ru/video/0a1b/'],
    );
  });

  test('обложка и подпись площадки', () {
    expect(roomVideoThumb('https://youtu.be/dQw4w9WgXcQ'), 'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
    expect(roomVideoThumb('https://vk.com/video-1_2'), isEmpty);
    expect(roomVideoSite('https://www.rutube.ru/video/1/'), 'rutube.ru');
  });
}
