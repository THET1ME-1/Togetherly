import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/point_push_text.dart';

/// Пуш «Наших точек» в приложении — те же слова, что у сервера, с родом.
void main() {
  test('род из профиля: пришла, пришёл, без пола — нейтрально', () {
    expect(pointPushTitle(leave: false, gender: 'female', name: 'Аня', point: 'Дом', lang: 'ru'), 'Аня пришла: Дом');
    expect(pointPushTitle(leave: false, gender: 'male', name: 'Саша', point: 'Дом', lang: 'ru'), 'Саша пришёл: Дом');
    expect(pointPushTitle(leave: false, gender: '', name: 'Саша', point: 'Дом', lang: 'ru'), 'Саша на месте: Дом');
  });

  test('уход и сокращения сервера (f/m)', () {
    expect(pointPushTitle(leave: true, gender: 'f', name: 'Аня', point: 'Работа', lang: 'ru'), 'Аня ушла: Работа');
    expect(pointPushTitle(leave: true, gender: 'm', name: 'Ян', point: 'Работа', lang: 'uk'), 'Ян пішов: Работа');
  });

  test('незнакомый язык — английский', () {
    expect(pointPushTitle(leave: false, gender: 'f', name: 'Ann', point: 'Home', lang: 'xx'), 'Ann arrived: Home');
  });
}
