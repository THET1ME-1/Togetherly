import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/days_rooms.dart';

/// Раскладка «Дней вместе»: владелец 13.12.2026 — «меньше круг в центре, он
/// налезает на людей». Кончик носа (x = 83 из 768 у неотражённого холста)
/// обязан оставаться левее кружка на любом размере виджета.
void main() {
  for (final size in const [(338.0, 158.0), (360.0, 224.0), (300.0, 300.0), (420.0, 180.0)]) {
    test('лицо не заходит под кружок: ${size.$1}×${size.$2}', () {
      final u = size.$1 / 100;
      final a = daysAvatarSide(size.$1, size.$2);
      final nose = DaysRoomsSpec.inset * u + a * (1 - 83 / 768);
      final discLeft = (50 - DaysRoomsSpec.discRadius) * u;
      expect(nose, lessThan(discLeft));
      // аватар помещается по высоте
      expect(a, lessThanOrEqualTo(size.$2));
    });
  }

  test('на обычном 4×2 аватар занимает больше трёх четвертей высоты', () {
    expect(daysAvatarSide(338, 158), greaterThan(158 * 0.75));
  });

  test('картинка для натива шире холста на запас причёски', () {
    expect(daysAvatarArtSide(300), closeTo(400, 0.01));
  });
}
