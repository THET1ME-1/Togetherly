import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/utils/notification_permission.dart';

/// Системное окно «Разрешить уведомления» — не во время входа и не поверх
/// кода приглашения (01.12.2026, владелец: «не вовремя постоянно уведомление
/// всплывает»). Пока главная не открыла шлагбаум, службы окно не зовут.
void main() {
  tearDown(debugResetNotificationAsk);

  test('до главной окно не показывается', () async {
    var asked = 0;
    debugNotificationAsk = () async {
      asked++;
      return true;
    };
    expect(await requestNotificationPermissionSafely(null), isFalse);
    expect(asked, 0);
  });

  test('главная открыла — окно один раз, дальше ответ из памяти', () async {
    var asked = 0;
    debugNotificationAsk = () async {
      asked++;
      return true;
    };
    openNotificationAsk();
    expect(await requestNotificationPermissionSafely(null), isTrue);
    expect(await requestNotificationPermissionSafely(null), isTrue);
    expect(asked, 1);
  });
}
