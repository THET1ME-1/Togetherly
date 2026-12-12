// «Играть вместе» открывает сайт игр с парой, выбранной в приложении:
// у кого связей несколько, сайт зовёт в игру именно её.
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/watch_room_service.dart';

void main() {
  test('выбранная пара едет параметром', () {
    expect(WatchRoomService.gamesUrlFor('r05b65ded7fa71a'),
        'https://games.togetherly.day/?pair=r05b65ded7fa71a');
  });

  test('без пары — прежний адрес', () {
    expect(WatchRoomService.gamesUrlFor(''), WatchRoomService.gamesUrl);
  });
}
