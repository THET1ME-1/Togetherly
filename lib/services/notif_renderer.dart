import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../models/avatar_frame.dart';
import '../models/push_cover.dart';
import 'catalog_service.dart';
import 'locale_service.dart';

/// Своё уведомление видом «А» (28.11.2026): обложку рисует Android
/// (`notif/NotifCover.kt`, канал `love_app/notif`), как у пуша сервера.
///
/// Канал есть только у движка приложения: в изоляте фоновой службы (телефоны
/// без сервисов Google) его нет, и уведомление уходит прежним видом.
class NotifRenderer {
  NotifRenderer._();

  static const MethodChannel _channel = MethodChannel('love_app/notif');

  /// Версия отрисовки этой сборки: с ней сервер шлёт Android пуш данными
  /// (`users.notif_v`, см. `fcmTokenBody`). 0 — сборка рисовать не умеет.
  /// iPhone пуш рисует расширение, метка ему не нужна.
  static int get version => !kIsWeb && Platform.isAndroid ? 1 : 0;

  /// Своё уведомление можно показать видом «А»: Android рисует
  /// `NotifCover`, iPhone — `NotifCoverBridge` тем же кодом, что расширение.
  static bool get canShow => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Виды пушей с обложкой: у каждого своя категория кнопок `tg_<вид>`.
  static const List<String> coverKinds = [
    'miss', 'mood', 'chat', 'memory', 'date', 'snowball', 'gift', 'comment', 'draw',
    'plusgift', 'plus', 'pair_reset', 'pair_reset_own', 'security', 'date_remind', 'evening', 'chest',
    // Зов в совместную ленту и значок в подарок.
    'reels', 'watch', 'badge',
    // Совместная карта: просьба показать место и «партнёр в вашем месте».
    'live_ask', 'place_arrive',
    // Гадание: партнёр ждёт вторую карту.
    'fortune',
    // История пары: «Ваш 2026» и следующие годы.
    'story',
    // Свои уведомления по расписанию.
    'capsule', 'celebration', 'mascot_miss', 'invite', 'days',
  ];

  /// Записи каталога, из которых обложка вида [kind] берёт картинку. Каталог
  /// на телефоне бывает неполным (целиком он не доходит на плохой сети), а
  /// без записи вместо Ту или котика встала бы иконка приложения.
  static List<String> artIdsFor(String kind, Map<String, Object?> ctx) {
    final giftKey = '${ctx['gift_key'] ?? ''}';
    return switch (kind) {
      'miss' => const ['art_act_miss'],
      'mood' || 'mood_lock' => const ['moti'],
      'snowball' => const ['art_act_wake'],
      'draw' => const ['art_act_draw'],
      'reels' || 'watch' => const ['art_act_phone'],
      'mascot_miss' => [
          'art_cloud_idle_sad',
          'art_act_sad',
          for (final key in ['wear_under', 'wear_over'])
            for (final id in (ctx[key] as List?) ?? const []) '$id',
        ],
      'invite' => const ['art_guide_wait'],
      'celebration' => ['${ctx['art_id'] ?? ''}'].where((id) => id.isNotEmpty).toList(),
      'gift' when giftKey.isNotEmpty => [giftKey.startsWith('frame_') ? giftKey : 'gift_$giftKey'],
      _ => const <String>[],
    };
  }

  /// Догрузить записи каталога для обложки, если телефон их не знает. Сеть
  /// не ответила за 4 с — обложка соберётся с тем, что есть.
  static Future<void> ensureArt(String kind, Map<String, Object?> ctx) async {
    final ids = artIdsFor(kind, ctx);
    if (ids.isEmpty) return;
    try {
      await CatalogService.instance.ensureCatalogIds(ids).timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('NotifRenderer: картинки каталога не догрузились: $e');
    }
  }

  /// Категории кнопок для iPhone. Подпись кнопки iPhone берёт из категории,
  /// а не из пуша, поэтому регистрируем их на языке приложения при запуске и
  /// при смене языка; подписи — те же, что у сервера (`push_cover.dart`).
  static List<Map<String, Object?>> iosCategories(String lang) => [
        for (final kind in coverKinds)
          {
            'kind': kind,
            'actions': buildPushCover(kind, lang, const {}, const _NoLook())?['actions'] ?? const [],
          },
      ];

  static bool _listening = false;

  /// Зарегистрировать категории iPhone и обновлять их при смене языка.
  static Future<void> registerIosCategories() async {
    if (kIsWeb || !Platform.isIOS) return;
    Future<void> push() async {
      try {
        await _channel.invokeMethod('categories', iosCategories(LocaleService.instance.language.code));
      } on MissingPluginException {
        // Канал есть только у движка приложения.
      } on PlatformException catch (e) {
        debugPrint('NotifRenderer: категории не легли: ${e.code}');
      }
    }

    if (!_listening) {
      _listening = true;
      LocaleService.instance.addListener(() => unawaited(push()));
    }
    await push();
  }

  /// Своё уведомление по расписанию видом «А». Android: обложка хранится до
  /// срабатывания и рисуется тем же `NotifCover`, что пуш (`NotifAlarm`;
  /// плагин рисует запланированное сам, мимо обложки). iPhone: системное
  /// расписание с картинкой, скачанной сейчас (`NotifCoverBridge.schedule`).
  /// Номер тот же, что у плагина, — его отмена снимает и наше. Без канала
  /// или если обложки у вида нет — прежним `zonedSchedule`.
  ///
  /// [kind] — вид обложки (`capsule`, `celebration`, `mascot_miss`,
  /// `invite`), [ctx] — что ещё знает обложка (`art_id` у праздника).
  static Future<void> schedule({
    required FlutterLocalNotificationsPlugin plugin,
    required int id,
    required tz.TZDateTime when,
    required String title,
    required String body,
    required NotificationDetails details,
    required String channel,
    required String kind,
    Map<String, Object?> ctx = const {},
    AndroidScheduleMode mode = AndroidScheduleMode.inexactAllowWhileIdle,
    String? payload,
    // Ежедневно в то же время (Android); [dailyTitles] — заголовок на каждый
    // день, начиная с дня [titlesFrom] (без него — с дня [when]): Dart в
    // момент срабатывания не запущен, а число меняется.
    bool daily = false,
    List<String> dailyTitles = const [],
    DateTime? titlesFrom,
    // Постоянная тихая плашка («Дни вместе»).
    bool ongoing = false,
    bool silent = false,
  }) async {
    // Как у плагина: время в прошлом — ошибка, а не показ сразу. Своё
    // расписание (будильник, расписание iPhone) показало бы его немедленно.
    if (!when.isAfter(tz.TZDateTime.now(when.location))) {
      throw ArgumentError.value(when, 'when', 'Must be a date in the future');
    }
    if (canShow) {
      await ensureArt(kind, ctx);
      final cover = buildPushCover(
          kind, LocaleService.instance.language.code, {...ctx, 'title': title, 'body': body}, const CatalogCoverLook());
      if (cover != null) {
        try {
          // Прежняя постановка плагином (до этой сборки) сработала бы второй.
          // Снимаем, только если она правда ждёт: отмена плагина убирает и
          // показанное с тем же номером (постоянную плашку «Дней вместе»).
          final pending = await plugin.pendingNotificationRequests();
          if (pending.any((p) => p.id == id)) await plugin.cancel(id: id);
          final ok = await _channel.invokeMethod<bool>('schedule', {
            'id': id,
            'when': when.millisecondsSinceEpoch,
            'cover': jsonEncode(cover),
            'title': title,
            'body': body,
            // Без метки: отмена плагином по номеру снимает и показанное.
            'tag': '',
            'channel': channel,
            'exact': mode == AndroidScheduleMode.exactAllowWhileIdle || mode == AndroidScheduleMode.exact,
            'daily': daily,
            'titles': dailyTitles,
            'titles_from': (titlesFrom ?? when).millisecondsSinceEpoch,
            'ongoing': ongoing,
            'silent': silent,
          });
          if (ok == true) return;
        } on MissingPluginException {
          // Изолят без канала — прежним путём.
        } on PlatformException catch (e) {
          debugPrint('NotifRenderer.schedule: ${e.code}');
        }
      }
    }
    await plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: when,
      notificationDetails: details,
      androidScheduleMode: mode,
      payload: payload,
      matchDateTimeComponents: daily ? DateTimeComponents.time : null,
    );
  }

  /// Снять своё уведомление по расписанию: и плагина, и своё.
  static Future<void> cancelScheduled(FlutterLocalNotificationsPlugin plugin, int id) async {
    await plugin.cancel(id: id);
    if (!canShow) return;
    try {
      await _channel.invokeMethod<bool>('cancelScheduled', {'id': id});
    } on MissingPluginException {
      // Изолят без канала.
    } on PlatformException catch (e) {
      debugPrint('NotifRenderer.cancelScheduled: ${e.code}');
    }
  }

  /// Показать своё уведомление вида [kind] сразу. false — нет канала или
  /// обложки у вида, тогда звать прежний показ.
  static Future<bool> showKind({
    required String kind,
    required String title,
    required String body,
    required int id,
    required String channel,
    Map<String, Object?> ctx = const {},
    String tag = '',
    bool ongoing = false,
    bool silent = false,
  }) async {
    if (!canShow) return false;
    await ensureArt(kind, ctx);
    final cover = buildPushCover(
        kind, LocaleService.instance.language.code, {...ctx, 'title': title, 'body': body}, const CatalogCoverLook());
    if (cover == null) return false;
    return show(
        cover: cover, title: title, body: body, tag: tag, id: id, channel: channel, ongoing: ongoing, silent: silent);
  }

  /// Показать [cover]. false — не вышло (нет канала, ошибка), тогда звать
  /// прежний показ.
  static Future<bool> show({
    required Map<String, Object?> cover,
    required String title,
    required String body,
    required String tag,
    required int id,
    String channel = 'partner_notifications',
    bool ongoing = false,
    bool silent = false,
  }) async {
    if (!canShow) return false;
    try {
      final shown = await _channel.invokeMethod<bool>('show', {
        'cover': jsonEncode(cover),
        'title': title,
        'body': body,
        'tag': tag,
        'id': id,
        'channel': channel,
        'ongoing': ongoing,
        'silent': silent,
      });
      return shown ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('NotifRenderer: ${e.code} ${e.message}');
      return false;
    }
  }
}

/// Без картинок: для категорий iPhone нужны только подписи кнопок.
class _NoLook implements CoverLook {
  const _NoLook();
  @override
  String? still(String catalogId) => null;
  @override
  String? moti(String moodId) => null;
  @override
  double frameHole(String key) => AvatarFrame.avatarR;
}

/// Картинки обложки из каталога приложения — те же записи, что у сервера.
class CatalogCoverLook implements CoverLook {
  const CatalogCoverLook();

  @override
  String? still(String catalogId) {
    final catalog = CatalogService.instance;
    if (catalogId.startsWith('frame_')) {
      final key = catalogId.substring('frame_'.length);
      for (final f in catalog.frames) {
        if (f.key == key) return _https(f.stillUrl);
      }
      return null;
    }
    // Ключ картинки в каталоге — `data.key`: `art_act_miss` → `act_miss`,
    // `gift_heart` → `heart`.
    final key = catalogId.startsWith('art_')
        ? catalogId.substring('art_'.length)
        : catalogId.startsWith('gift_')
            ? catalogId.substring('gift_'.length)
            : catalogId;
    return _https(catalog.giftArt(key)?.stillUrl);
  }

  @override
  String? moti(String moodId) {
    // Только «Моти»: запасной набор с розовыми рожицами в уведомление не
    // ставим (слово владельца), лучше иконка приложения.
    final pack = CatalogService.instance.packById('moti');
    if (pack.id != 'moti') return null;
    for (final m in pack.moods) {
      if (m.id == moodId) return _https(m.imagePath);
    }
    return null;
  }

  @override
  double frameHole(String key) =>
      AvatarFrame.byKey(key)?.hole ?? AvatarFrame.bundledHole[key] ?? AvatarFrame.avatarR;

  static String? _https(String? url) => (url != null && url.startsWith('https://')) ? url : null;
}
