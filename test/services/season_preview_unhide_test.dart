import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/avatar_frame.dart';
import 'package:love_app/models/profile_icon.dart';
import 'package:love_app/services/season_preview.dart';

/// Владелец 29.11.2026, предпросмотр Нового года на своём аккаунте: в таблице
/// шансов зимнего сундука рамки и значки шли кодовыми именами
/// («ny_cane_snow», «badge_winter_mitten») без картинок, а вещь Ту — с
/// названием. Набор спрятан до сезона (`enabled = false`), телефон тестера его
/// догружал, но разбор рамки и значка выбрасывал любую выключенную запись.
/// Запись из набора, открытого этому человеку, считается включённой.
void main() {
  Map<String, dynamic> frame({bool enabled = false, String? set = 'winter'}) => {
        'id': 'frame_ny_cane_snow',
        'kind': 'frame',
        'enabled': enabled,
        'data': {
          'key': 'ny_cane_snow',
          'name': {'ru': 'Леденец в снегу', 'en': 'Snowy candy cane'},
          'sm': 'https://example.com/sm.webp',
          if (set != null) 'set': set,
        },
      };

  Map<String, dynamic> badge() => {
        'id': 'badge_winter_mitten',
        'kind': 'badge',
        'enabled': false,
        'data': {
          'key': 'winter_mitten',
          'name': {'ru': 'Варежка', 'en': 'Mitten'},
          'sm': 'https://example.com/sm.webp',
          'set': 'winter',
        },
      };

  test('рамка открытого тестеру набора разбирается', () {
    final row = previewUnhide(frame(), const ['winter']);
    expect(AvatarFrame.fromCatalog(row), isNotNull);
  });

  test('значок открытого тестеру набора разбирается', () {
    final row = previewUnhide(badge(), const ['winter']);
    expect(ProfileIcon.fromCatalog(row), isNotNull);
  });

  test('без предпросмотра спрятанное остаётся спрятанным', () {
    expect(AvatarFrame.fromCatalog(previewUnhide(frame(), const [])), isNull);
    expect(ProfileIcon.fromCatalog(previewUnhide(badge(), const [])), isNull);
  });

  test('чужой набор и запись без набора не открываются', () {
    expect(AvatarFrame.fromCatalog(previewUnhide(frame(), const ['autumn'])), isNull);
    expect(AvatarFrame.fromCatalog(previewUnhide(frame(set: null), const ['winter'])), isNull);
  });

  test('включённая запись не меняется', () {
    final row = frame(enabled: true);
    expect(identical(previewUnhide(row, const ['winter']), row), isTrue);
  });
}
