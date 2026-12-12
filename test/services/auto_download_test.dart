import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/services/chat/auto_download.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «Скачивать сразу», «Хранить на телефоне» и качество отправки (экран 10
/// макета, 12.12.2026).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('по умолчанию: Wi-Fi — всё до 100 МБ, мобильная — фото и видео до 15, роуминг — ничего', () {
    const p = AutoDownloadPrefs.defaults;
    bool ok(ChatAttachKind k, int mb, ChatNet net) => p.allows(k, mb * 1024 * 1024, net);
    expect(ok(ChatAttachKind.file, 99, ChatNet.wifi), isTrue);
    expect(ok(ChatAttachKind.file, 101, ChatNet.wifi), isFalse);
    expect(ok(ChatAttachKind.video, 14, ChatNet.mobile), isTrue);
    expect(ok(ChatAttachKind.video, 16, ChatNet.mobile), isFalse);
    expect(ok(ChatAttachKind.file, 1, ChatNet.mobile), isFalse);
    expect(ok(ChatAttachKind.photo, 1, ChatNet.roaming), isFalse);
    expect(ok(ChatAttachKind.photo, 1, ChatNet.none), isFalse);
    // Песня из поиска — ссылка, качать нечего.
    expect(ok(ChatAttachKind.song, 0, ChatNet.wifi), isFalse);
  });

  test('сохраняется и читается', () async {
    final p = AutoDownloadPrefs.defaults.copyWith(
      mobile: const AutoRule(kinds: {AutoKind.photo}, maxMb: 5),
      keep: KeepFor.week,
      quality: SendQuality.economy,
    );
    await p.save();
    final back = await AutoDownloadPrefs.load();
    expect(back.mobile.kinds, {AutoKind.photo});
    expect(back.mobile.maxMb, 5);
    expect(back.keep, KeepFor.week);
    expect(back.quality, SendQuality.economy);
    expect(back.wifi.maxMb, 100);
  });

  test('качество отправки: «авто» — экономно только на мобильной', () {
    expect(SendQuality.auto.resolve(onMobile: true).name, 'economy');
    expect(SendQuality.auto.resolve(onMobile: false).name, 'sharp');
    expect(SendQuality.sharp.resolve(onMobile: true).name, 'sharp');
  });

  test('срок хранения: старше — стирается, «всегда» — ничего', () async {
    final dir = await Directory.systemTemp.createTemp('chat_files_');
    addTearDown(() => dir.delete(recursive: true));
    final now = DateTime(2026, 12, 12);
    final old = File('${dir.path}/a/old.pdf')..createSync(recursive: true);
    old.writeAsBytesSync([1, 2, 3]);
    old.setLastModifiedSync(now.subtract(const Duration(days: 9)));
    final fresh = File('${dir.path}/b/new.pdf')..createSync(recursive: true);
    fresh.writeAsBytesSync([1]);
    fresh.setLastModifiedSync(now.subtract(const Duration(days: 2)));

    expect(await pruneOlderThan(dir, KeepFor.forever, now: now), 0);
    expect(await pruneOlderThan(dir, KeepFor.week, now: now), 3);
    expect(old.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
  });
}
