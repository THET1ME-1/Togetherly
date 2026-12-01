import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Глобальный single-flight + кэш для запроса разрешения POST_NOTIFICATIONS
/// (Android 13+).
///
/// Несколько сервисов уведомлений (настроение, дни вместе, праздники, маскот)
/// могут запросить разрешение почти одновременно. Нативная сторона Android
/// отклоняет параллельные запросы исключением
/// `PlatformException(permissionRequestInProgress)` — раньше оно улетало в
/// Crashlytics как Fatal. Здесь запрос сериализуется на уровне всего приложения
/// (общий Future для конкурентных вызовов), результат кэшируется, а исключения
/// перехватываются.
bool _granted = false;
Future<bool>? _inFlight;

/// Шлагбаум системного окна «Разрешить уведомления».
///
/// Службы уведомлений заводятся при входе, и окно всплывало поверх
/// приветствия и кода приглашения (01.12.2026, владелец: «не вовремя постоянно
/// уведомление всплывает»). Пока шлагбаум закрыт, окно не показывается:
/// службы узнают лишь, выдано ли разрешение раньше. Открывает главная, когда
/// на ней спокойно ([openNotificationAsk]).
bool _askOpen = false;

/// Можно звать системное окно. Зовёт главная, когда человек дошёл до неё.
void openNotificationAsk() => _askOpen = true;

/// Подмена нативного запроса — только тестам.
@visibleForTesting
Future<bool> Function()? debugNotificationAsk;

@visibleForTesting
void debugResetNotificationAsk() {
  _askOpen = false;
  _granted = false;
  _inFlight = null;
  debugNotificationAsk = null;
}

/// Возвращает true, если разрешение на уведомления выдано. Безопасно при
/// параллельных и повторных вызовах из разных сервисов. До [openNotificationAsk]
/// окно не показывает, только проверяет, выдано ли разрешение.
Future<bool> requestNotificationPermissionSafely(
  AndroidFlutterLocalNotificationsPlugin? androidPlugin,
) async {
  if (_granted) return true;
  if (!_askOpen) {
    try {
      return await androidPlugin?.areNotificationsEnabled() ?? false;
    } catch (_) {
      return false;
    }
  }
  // Запрос уже идёт — переиспользуем его, не дёргаем нативку второй раз.
  final pending = _inFlight;
  if (pending != null) return pending;

  final future = () async {
    try {
      final ask = debugNotificationAsk;
      final granted = ask != null
          ? await ask()
          : await androidPlugin?.requestNotificationsPermission() ?? true;
      _granted = granted;
      return granted;
    } on PlatformException catch (e) {
      // permissionRequestInProgress и пр. — не краш; попробуем в следующий раз.
      debugPrint('requestNotificationPermissionSafely failed (${e.code})');
      return false;
    } catch (e) {
      debugPrint('requestNotificationPermissionSafely error: $e');
      return false;
    } finally {
      _inFlight = null;
    }
  }();
  _inFlight = future;
  return future;
}

/// Инициализация плагина на iPhone без системного окна: по умолчанию
/// `initialize` сам просит разрешение, и окно всплывало при входе. Просит
/// главная через [askNotificationsNow].
const DarwinInitializationSettings kDarwinInitNoAsk = DarwinInitializationSettings(
  requestAlertPermission: false,
  requestBadgePermission: false,
  requestSoundPermission: false,
);

/// Открыт ли шлагбаум — для служб, которые просят разрешение своим путём
/// (фоновая служба «на связи»).
bool get notificationAskIsOpen => _askOpen;

/// Разрешение на iPhone тем же шлагбаумом, что [requestNotificationPermissionSafely].
Future<bool> requestIosNotificationPermissionSafely(
  IOSFlutterLocalNotificationsPlugin? ios, {
  bool badge = true,
  bool sound = true,
}) async {
  if (ios == null || !_askOpen) return false;
  try {
    return await ios.requestPermissions(alert: true, badge: badge, sound: sound) ?? false;
  } catch (e) {
    debugPrint('requestIosNotificationPermissionSafely: $e');
    return false;
  }
}

/// Открыть шлагбаум и спросить разрешение сейчас — один раз за запуск.
/// Зовёт главная, когда на ней спокойно.
Future<void> askNotificationsNow() async {
  openNotificationAsk();
  final plugin = FlutterLocalNotificationsPlugin();
  await requestNotificationPermissionSafely(
      plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>());
  await requestIosNotificationPermissionSafely(
      plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>());
}
