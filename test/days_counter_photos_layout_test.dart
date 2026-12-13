// Виджет «Дни вместе» с 13.12.2026 — две комнатки, как «Чем заняты»: весь
// рисунок рисует `DaysRoomsPainter` на холсте и кладёт в одну ImageView.
// Режим «Наши фото» (жалоба @qwinken 25.08.2026: «когда выбираешь показывать
// свои фото — дату не видно») теперь не отдельная разметка: фото стоят в
// комнатках посередине высоты, а дата — плашкой у нижнего края.
//
// Тест стережёт то, что ломается молча:
//  * RemoteViews падает на действии с неизвестным id — каждый `R.id.…` из
//    провайдера должен быть в разметке;
//  * фото не наезжают на плашку даты: их размер ограничен высотой.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  const provider = 'android/app/src/main/kotlin/com/togetherly/love/DaysCounterWidgetProvider.kt';
  const painter = 'android/app/src/main/kotlin/com/togetherly/love/DaysRoomsPainter.kt';

  test('разметка знает все id, которыми пользуется провайдер', () {
    final used = RegExp(r'R\.id\.(\w+)').allMatches(_read(provider)).map((m) => m.group(1)!).toSet();
    final have = RegExp(r'android:id="@\+?id/(\w+)"')
        .allMatches(_read('android/app/src/main/res/layout/days_counter_widget.xml'))
        .map((m) => m.group(1)!)
        .toSet();
    expect(used.difference(have), isEmpty,
        reason: 'нет этих id в разметке — на столе будет «Невозможно загрузить виджет»');
  });

  test('фото рисуются в комнатках, а не отдельной разметкой', () {
    final src = _read(provider);
    expect(src.contains('days_counter_widget_photos'), isFalse);
    expect(src.contains('DaysRoomsPainter.Side('), isTrue);
    expect(File('android/app/src/main/res/layout/days_counter_widget_photos.xml').existsSync(), isFalse);
  });

  test('фото ограничены высотой: между плашками сверху и снизу', () {
    // h − 22u: по 8u плашки и 2,2u поля сверху и снизу плюс зазор.
    expect(_read(painter).contains('minOf(PHOTO_MAX * u, h - 22f * u)'), isTrue);
  });
}
