import 'dart:math' as math;

import 'avatar_look.dart';

/// Раскладка виджета «Дни вместе» (13.12.2026): две комнатки, как «Чем заняты».
///
/// Единица `u` — сотая ширины виджета. Те же числа — в нативе:
/// `DaysRoomsPainter.kt` (Android) и `DaysStreakStatsWidgets.swift` (iPhone).
/// Поменял здесь — поменяй там.
class DaysRoomsSpec {
  const DaysRoomsSpec._();

  /// Бумажная полоска между комнатками, внешнее и внутреннее скругление.
  static const double gap = 1.1;
  static const double outer = 7.7;
  static const double inner = 2.6;

  /// Плашки сверху («2 года вместе») и снизу (дата).
  static const double chipHeight = 8;
  static const double chipEdge = 2.2;
  static const double chipPad = 2.6;
  static const double chipText = 3.05;

  /// Кружок на стыке: радиус и размеры сердца, числа и слова «дня».
  static const double discRadius = 9.5;
  static const double numberText = 5.8;
  static const double unitText = 2.5;
  static const double heart = 3;

  /// Аватар: не больше 43u (иначе лицо заходит под кружок) и не выше 0,81
  /// высоты виджета; холст отстоит от внешнего края комнатки на [inset].
  static const double avatarMax = 43;
  static const double avatarOfHeight = 0.81;
  static const double inset = 1;

  /// Фото профиля в режиме «Наши фото».
  static const double photoMax = 28;
}

/// Сторона холста аватара в виджете шириной [width] и высотой [height].
double daysAvatarSide(double width, double height) =>
    math.min(DaysRoomsSpec.avatarMax * width / 100, DaysRoomsSpec.avatarOfHeight * height);

/// Сторона картинки аватара с запасом под причёску, которую кладёт
/// приложение для натива (холст художницы плюс [kAvatarHairPad] с каждой
/// стороны).
double daysAvatarArtSide(double avatarSide) => avatarSide * (1 + 2 * kAvatarHairPad);
