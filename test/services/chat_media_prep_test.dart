import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/chat/media_prep.dart';

/// Подготовка фото и видео к отправке в чат (скрепка, 12.12.2026). Числа —
/// из листа «Как хранить и считать» принятого макета.
void main() {
  test('качество по умолчанию: Wi-Fi — чётко, мобильная сеть — экономно', () {
    expect(defaultChatQuality(onMobile: false), ChatQuality.sharp);
    expect(defaultChatQuality(onMobile: true), ChatQuality.economy);
  });

  test('потолки сторон и качество WebP', () {
    expect(ChatQuality.sharp.maxSide, 2560);
    expect(ChatQuality.economy.maxSide, 1280);
    expect(ChatQuality.sharp.webpQuality, 85);
    expect(ChatQuality.economy.webpQuality, 80);
    expect(kChatThumbSide, 480);
    expect(kChatBlurSide, 24);
  });

  test('вписать в потолок: длинная сторона не больше, пропорции те же', () {
    expect(fitWithin(const Size(4032, 3024), 2560), const Size(2560, 1920));
    expect(fitWithin(const Size(3024, 4032), 1280), const Size(960, 1280));
    expect(fitWithin(const Size(800, 600), 2560), const Size(800, 600),
        reason: 'маленькое не растягиваем');
    expect(fitWithin(Size.zero, 2560), Size.zero);
  });

  test('что всегда переводим в WebP', () {
    for (final p in ['a.heic', 'b.HEIF', 'c.dng', 'd.cr2', 'e.nef', 'f.arw', 'g.tiff', 'h.bmp']) {
      expect(needsTranscode(p, null), isTrue, reason: p);
    }
    expect(needsTranscode('x.jpg', 'image/heic'), isTrue);
    expect(needsTranscode('x.jpg', null), isFalse);
    expect(needsTranscode('x.png', 'image/png'), isFalse);
  });

  test('вид по имени и типу', () {
    expect(pickedKindOf('a.mp4', null), ChatPickedKind.video);
    expect(pickedKindOf('a.MOV', null), ChatPickedKind.video);
    expect(pickedKindOf('a.jpg', null), ChatPickedKind.photo);
    expect(pickedKindOf('a.heic', null), ChatPickedKind.photo);
    expect(pickedKindOf('a.bin', 'video/webm'), ChatPickedKind.video);
    expect(pickedKindOf('a.pdf', 'application/pdf'), ChatPickedKind.other);
  });

  group('оценка объёма для подписи «≈ 9,1 МБ»', () {
    test('фото: чётко около 0,5 МБ, экономно около 0,2', () {
      expect(estimatePhotoBytes(ChatQuality.sharp), 512 * 1024);
      expect(estimatePhotoBytes(ChatQuality.economy), 200 * 1024);
    });
    test('видео по битрейту: минута чётко около 30 МБ, экономно около 12', () {
      final sharp = estimateVideoBytes(const Duration(minutes: 1), ChatQuality.sharp);
      final eco = estimateVideoBytes(const Duration(minutes: 1), ChatQuality.economy);
      expect(sharp / (1024 * 1024), closeTo(30, 1.5));
      expect(eco / (1024 * 1024), closeTo(11.7, 1.5));
    });
    test('оригинал видео меньше оценки — берём оригинал', () {
      expect(estimateVideoBytes(const Duration(minutes: 1), ChatQuality.sharp, original: 5 * 1024 * 1024),
          5 * 1024 * 1024);
    });
  });

  test('повёрнутое видео меняет ширину и высоту местами', () {
    expect(orientedSize(1920, 1080, 90), const Size(1080, 1920));
    expect(orientedSize(1920, 1080, 270), const Size(1080, 1920));
    expect(orientedSize(1920, 1080, 0), const Size(1920, 1080));
    expect(orientedSize(1920, 1080, 180), const Size(1920, 1080));
  });

  test('видео длиннее предела не отправляется', () {
    expect(videoTooLong(const Duration(minutes: 10, seconds: 1), videoMinutes: 10), isTrue);
    expect(videoTooLong(const Duration(minutes: 10), videoMinutes: 10), isFalse);
  });
}
