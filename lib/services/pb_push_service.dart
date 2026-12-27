import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:pocketbase/pocketbase.dart';

import '../utils/notification_permission.dart';
import '../models/chat_attachment.dart' show attachmentsCoverPhoto;
import '../models/chat_msg.dart';
import '../models/avatar_frame.dart';
import '../models/gift.dart';
import '../models/gift_effect.dart';
import '../models/push_cover.dart';
import '../models/push_slot.dart';
import 'avatar_frames.dart';
import 'frame_gift_service.dart';
import 'notif_renderer.dart';
import '../dict_strings.dart';
import '../l10n/point_push_text.dart';
import '../l10n/push_cover_texts.dart';
import 'chat_service.dart';
import '../models/cloud_mascot.dart' show CloudEvent;
import '../widgets/mascot/cloud_mascot_view.dart' show CloudEvents;
import '../widgets/fortune/fortune_layer.dart';
import 'centrifugo_service.dart';
import 'locale_service.dart';
import 'pocketbase_service.dart';
import 'snowball_service.dart';

/// Пуш-уведомления БЕЗ Firebase (миграция Firebase→PB, Этап 6, слой Пуш).
///
/// Заменяет связку «event-документ → Cloud Function → FCM → клиент». Теперь:
/// партнёр пишет в PB (chat_messages / mood_entries / miss_you / memories) → PB
/// публикует дельту в Centrifugo → подписчик её получает по WebSocket →
/// приложение поднимает ЛОКАЛЬНОЕ уведомление. Ноль FCM/Google. Для доставки в
/// фоне сервис крутится в Android foreground-сервисе (держит WS живым) — см.
/// cutover-интеграцию.
///
/// Тексты уведомлений зеркалят прежние Cloud Functions (onMissYouEvent/
/// onWidgetDataEvent/onChatMessageEvent).
class PbPushService {
  PbPushService._();
  static final PbPushService instance = PbPushService._();
  factory PbPushService() => instance;

  /// Группа открытого сейчас чата — пуш о новом сообщении этой группы не
  /// показываем (чат и так на экране). Раньше жил в FirebaseService.
  static String? activeChatGroupId;

  final FlutterLocalNotificationsPlugin _ln = FlutterLocalNotificationsPlugin();
  static const String _channelId = 'partner_notifications';

  // Канал и его описание видит человек в системных настройках — значит и они
  // на его языке, а не на языке того, кто прислал сообщение.
  static String get _channelName => trKey('pushChannelName');
  static String get _channelDescription => trKey('pushChannelDescription');

  bool _inited = false;
  final List<UnsubscribeFunc> _subs = [];

  // Для обложки «А» своего уведомления: пара, партнёр и его аватар — то же,
  // что сервер кладёт в пуш (`push_cover.py`).
  String _groupId = '';
  String _partnerUid = '';
  String _partnerAvatar = '';
  // дедуп: последний показанный счётчик «скучаю» и настроение партнёра
  int? _lastMissCount;
  String? _lastMood;

  /// Инициализация плагина локальных уведомлений + канал + разрешение (А13+).
  Future<void> init() async {
    if (_inited) return;
    const android = AndroidInitializationSettings('@drawable/ic_notification');
    const ios = kDarwinInitNoAsk;
    await _ln.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
    );
    final androidImpl = _ln.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.createNotificationChannel(
      AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.high,
      ),
    );
    await requestNotificationPermissionSafely(androidImpl);
    _inited = true;
  }

  /// Настройки уведомлений текущего юзера (его профиль решает, что показывать).
  bool _pref(String col) {
    final v = PocketBaseService().currentUser?.data[col];
    return v is bool ? v : true; // по умолчанию включено
  }

  /// Тихая ночь: подарок «Сладких снов» гасит уведомления до восьми утра.
  /// Партнёр дарит тишину, а не просто картинку.
  bool get _muted {
    final until =
        (PocketBaseService().currentUser?.data['mute_until'] as num?)?.toInt();
    return isEffectActive(until, DateTime.now());
  }

  // Сериализация start/stop. Подписки в _subs мутируются и из start(), и из
  // stop(), а stop() итерирует список с `await` внутри. Без взаимоблокировки
  // два пересекающихся start() (быстрая смена пары, повторный resume, гонка
  // главного изолята и foreground-сервиса) роняли ConcurrentModificationError
  // (см. Bugsink: pb_push_service.dart:stop) и плодили дубли подписок.
  // Цепочка-мьютекс гарантирует строго последовательное выполнение операций.
  Future<void> _lock = Future<void>.value();

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final prev = _lock;
    _lock = completer.future.then((_) {}, onError: (_) {});
    prev.whenComplete(() async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Запускает подписки на события партнёра в группе. [partnerUid] — чей
  /// активности уведомляем (только не свои). Сериализовано с [stop].
  Future<void> start({
    required String groupId,
    required String myUid,
    required String partnerUid,
    String? partnerName,
    String partnerAvatarUrl = '',
  }) =>
      _synchronized(() => _startLocked(
            groupId: groupId,
            myUid: myUid,
            partnerUid: partnerUid,
            partnerName: partnerName,
            partnerAvatarUrl: partnerAvatarUrl,
          ));

  Future<void> _startLocked({
    required String groupId,
    required String myUid,
    required String partnerUid,
    String? partnerName,
    String partnerAvatarUrl = '',
  }) async {
    if (groupId.isEmpty) return;
    await init();
    await _stopLocked();
    _groupId = groupId;
    _partnerUid = partnerUid;
    _partnerAvatar = partnerAvatarUrl;

    // Имя партнёра могли не передать (пара только собралась, профиль ещё не
    // доехал). Подпись «Партнёр» берём из словаря: уведомление читает не тот,
    // кто его вызвал, а хозяин телефона.
    final partner = (partnerName == null || partnerName.trim().isEmpty)
        ? trKey('pushPartnerFallback')
        : partnerName;

    // 1) Чат
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'chat_messages', (e) {
      try {
        if (e.action != 'create') return;
        final r = e.record;
        if (r == null || r.data['user_uid'] != partnerUid) return;
        if (activeChatGroupId == groupId) return; // чат открыт — не дублируем
        if (r.data['deleted'] == true || !_pref('notif_chat')) return;
        final name = (r.data['user_name'] ?? partner).toString();
        final text = (r.data['text'] ?? '').toString();
        // У голосового текста нет: в шторке показываем подпись с длительностью,
        // иначе уведомление приходило бы пустым конвертом.
        final voiceUrl = (r.data['voice_url'] ?? '').toString();
        final msg = ChatMsg.fromPb(r);
        final body = voiceUrl.isNotEmpty
            ? ChatService.voiceQuote(msg, LocaleService.current.voiceMessage)
            : msg.hasAttachments
                ? chatNotifBody(msg)
                : (text.isEmpty ? '✉️' : text);
        // Фото и видео из скрепки — миниатюрой в переписке шторки, как у
        // кружка его кадр.
        // «Спрятать» — без картинки: уведомление видно на экране блокировки.
        final attPhoto = msg.attachSpoiler ? '' : attachmentsCoverPhoto(msg.attachments);
        _notify(r.id.hashCode, name, body, thread: 'chat', cover: {
          'from_name': name,
          'body': body,
          'message_id': r.id,
          'from_uid': partnerUid,
          'ts': r.data['ts'],
          'avatar': _partnerAvatar,
          'frame': AvatarFrames.instance.frameOf(partnerUid) ?? '',
          // Кружок видеосообщения — его кадр картинкой в переписке,
          // голосовое — волной, как пузырь в чате.
          'photo': attPhoto.isNotEmpty ? attPhoto : (r.data['note_thumb'] ?? ''),
          'peaks': '${r.data['voice_url'] ?? ''}'.isEmpty ? '' : (r.data['voice_peaks'] ?? ''),
        });
      } catch (err) {
        debugPrint('PbPush chat callback error: $err');
      }
    }));

    // 2) Реакция/настроение дня (mood_entries партнёра). Раньше слушали
    //    widget_data.mood_label, но «реакцию на день» правит mood_entries —
    //    его и слушаем (источник истины календаря настроений; ловит и смену
    //    реакции прошлого дня, а не только текущей на виджете).
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'mood_entries', (e) {
      try {
        if (e.action != 'create' && e.action != 'update') return;
        final r = e.record;
        if (r == null || r.data['user_uid'] != partnerUid) return;
        if (!_pref('notif_mood')) return;
        final label = (r.data['label'] ?? '').toString();
        final key = '${r.id}|$label';
        if (key == _lastMood) return; // дедуп повторных эмитов того же
        _lastMood = key;
        _notify(
            ('mood$partnerUid').hashCode,
            partner,
            label.isEmpty
                ? trKey('pushMoodMarked')
                : '${trKey('pushMoodOfDay')}: $label',
            thread: 'mood',
            cover: {
              'from_name': partner,
              'mood_id': r.data['mood_id'] ?? '',
              'label': label,
            });
      } catch (err) {
        debugPrint('PbPush mood callback error: $err');
      }
    }));

    // 3) «Скучаю» (miss_you партнёра)
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'miss_you', (e) {
      try {
        final r = e.record;
        if (r == null || r.data['user_uid'] != partnerUid) return;
        final cnt = (r.data['count'] as num?)?.toInt() ?? 0;
        if (_lastMissCount != null && cnt <= _lastMissCount!) return; // только рост
        // Облачко на главной ловит сердце партнёра, даже когда пуши о
        // «Скучаю» выключены: это не уведомление, а жизнь на экране.
        CloudEvents.instance.fire(CloudEvent.missGet);
        final vibe = (r.data['last_vibe'] ?? 'miss_you').toString();
        final custom = (r.data['last_vibe_text'] ?? '').toString();
        // custom доставляется всегда; остальное — по настройке notif_miss_you
        if (vibe != 'custom' && !_pref('notif_miss_you')) return; // check BEFORE state mutation
        _lastMissCount = cnt;
        final missBody = _vibeBody(vibe, custom);
        _notify(('miss$partnerUid$cnt').hashCode, partner, missBody,
            thread: 'miss', cover: {'from_name': partner, 'body': missBody});
      } catch (err) {
        debugPrint('PbPush miss_you callback error: $err');
      }
    }));

    // 3б) Снежок партнёра (тема «Новый год»): шлепок на весь экран поверх
    //     любого экрана. Это не уведомление, а жизнь на экране, как сердце
    //     «Скучаю» у облачка, поэтому настройка пушей его не глушит.
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'snowballs', (e) {
      try {
        if (e.action != 'create') return;
        final r = e.record;
        if (r == null || r.data['from_uid'] != partnerUid) return;
        SnowballService.instance.received(r.id);
      } catch (err) {
        debugPrint('PbPush snowball callback error: $err');
      }
    }));

    // 3в) Партнёр просит показать, где я («Попросить» на совместной карте).
    //     Пуш сервер шлёт только тем, кого нет в сети; в приложении — своё
    //     уведомление на том же месте шторки (`live_ask`), нажатие — карта.
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'live_asks', (e) {
      try {
        if (e.action != 'create') return;
        final r = e.record;
        if (r == null || r.data['from_uid'] != partnerUid) return;
        _notify(('live${r.id}').hashCode, LocaleService.current.liveMapTitle,
            trKey('wp.askedYou').replaceAll('{name}', partner),
            thread: 'live_ask', cover: {'from_name': partner});
      } catch (err) {
        debugPrint('PbPush live_ask callback error: $err');
      }
    }));

    // 3в′) Гадание: партнёр вытянул карту и зовёт. За столом звать не надо —
    //      там его гадание начинается само (`FortuneController`).
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'fortunes', (e) {
      try {
        final r = e.record;
        final moon = r?.id == 'moon' && r?.data['k'] == 'call';
        final rune = r?.id == 'rune' && r?.data['k'] == 'send';
        if (r == null || (r.id != 'call' && !moon && !rune) || r.data['by'] != partnerUid) return;
        if (FortuneController.atTable) return;
        final lang = LocaleService.instance.language.code;
        String say(String key) => (kPushCoverTexts[key]![lang] ?? kPushCoverTexts[key]!['ru']!).replaceAll('{name}', partner);
        if (moon) {
          _notify('fortune$groupId'.hashCode, say('moon_call_title'), say('moon_call_body'),
              thread: 'fortune', cover: {'from_name': partner, 'moon': 1});
          return;
        }
        if (rune) {
          _notify('fortune$groupId'.hashCode, say('rune_title'), say('rune_body'),
              thread: 'fortune', cover: {'from_name': partner, 'rune': 1});
          return;
        }
        // Совместимость зовёт отвечать, а не тянуть карту.
        final duo = r.data['duo'] == 1;
        _notify('fortune$groupId'.hashCode, say(duo ? 'duo_title' : 'fortune_title'), say(duo ? 'duo_body' : 'fortune_body'),
            thread: 'fortune', cover: {'from_name': partner, if (duo) 'duo': 1});
      } catch (err) {
        debugPrint('PbPush fortune callback error: $err');
      }
    }));

    // 3г) Партнёр пришёл в нашу точку или ушёл из неё (совместная карта,
    //     TOG-7). Решает сервер по точкам, которые пара отметила сама; в
    //     приложении — своё уведомление на месте шторки `place_arrive`.
    //     Выключатель перевёрнут: `notif_place_off`.
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'place_arrivals', (e) {
      try {
        if (e.action != 'create') return;
        final r = e.record;
        if (r == null || r.data['from_uid'] != partnerUid) return;
        if (PocketBaseService().currentUser?.data['notif_place_off'] == true) return;
        final point = '${r.data['point'] ?? ''}'.trim();
        // Те же слова, что в пуше сервера, род — из события (`g`: f, m, x).
        final title = pointPushTitle(
          leave: r.data['kind'] == 'leave',
          gender: '${r.data['g'] ?? ''}',
          name: partner,
          point: point,
        );
        final body = kPushCoverTexts['point_body']?[LocaleService.instance.language.code] ?? trKey('wp.points');
        final icon = '${r.data['icon'] ?? ''}'.trim();
        _notify(('place${r.id}').hashCode, title, body, thread: 'place_arrive', cover: {
          'from_name': partner,
          'title': title,
          'body': body,
          'symbol': icon.isEmpty ? 'location_on' : icon,
        });
      } catch (err) {
        debugPrint('PbPush place_arrive callback error: $err');
      }
    }));

    // 4) Новое воспоминание (memories партнёра)
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'memories', (e) {
      try {
        if (e.action != 'create') return;
        final r = e.record;
        if (r == null || r.data['author_uid'] != partnerUid) return;
        if (r.data['deleted'] == true || !_pref('notif_new_memory')) return;
        final name = (r.data['author_name'] ?? partner).toString();
        _notify(('mem${r.id}').hashCode, name, trKey('pushNewMemory'),
            thread: 'memory', cover: memoryCoverContext(_jsonMap(r.data['data']), name, id: r.id));
      } catch (err) {
        debugPrint('PbPush memory callback error: $err');
      }
    }));

    // 5) Подарок от партнёра (gifts). Слушаем только доставку: отклик меняет ту
    //    же запись на state=reacted, и повторное уведомление там не нужно.
    _subs.add(await CentrifugoService.instance
        .subscribeDelta('pair:$groupId', 'gifts', (e) {
      try {
        if (e.action != 'create') return;
        final r = e.record;
        if (r == null || r.data['recipient_uid'] != myUid) return;
        if (r.data['state'] != 'sent') return;
        if (!_pref('notif_gifts')) return; // поля нет в профиле → _pref даёт true
        final giftKey = (r.data['gift_key'] ?? '').toString();
        // Партнёр отдал рамку: в тексте её название, а не подарка.
        final frameKey = FrameGiftService.frameKeyOf(giftKey);
        if (frameKey != null) {
          final name = AvatarFrame.byKey(frameKey)?.name ?? frameKey;
          final text = trKey('framePushBody').replaceAll('{frame}', name);
          _notify(('gift${r.id}').hashCode, partner, text,
              thread: 'gift',
              cover: {'from_name': partner, 'gift_key': giftKey, 'title': text});
          return;
        }
        final gift = GiftCatalog.byKey(giftKey);
        if (gift == null) return; // подарок из будущей версии приложения
        final text = LocaleService.current.giftPushBody(gift.title);
        // Ракета проходит сквозь подаренную тихую ночь: она для срочного.
        _notify(('gift${r.id}').hashCode, partner, text,
            pierceQuiet: gift.piercesQuietHours,
            thread: 'gift',
            // Номер подарка: «Поблагодарить» из шторки отвечает на него.
            cover: {'from_name': partner, 'gift_key': giftKey, 'title': text, 'gift_id': r.id});
      } catch (err) {
        debugPrint('PbPush gift callback error: $err');
      }
    }));

    debugPrint('PbPush: подписки запущены (group=$groupId, partner=$partnerUid)');
  }


  /// Тело уведомления по типу вайба (зеркало Cloud Functions buildVibePayload).
  String _vibeBody(String vibe, String text) {
    switch (vibe) {
      case 'thinking_of_you':
        return trKey('pushThinkingOfYou');
      case 'want_hug':
        return trKey('pushWantHug');
      case 'custom':
        return text.isNotEmpty ? text : '✉️';
      default:
        return trKey('pushMissesYou');
    }
  }

  /// Публичный показ локального уведомления (бейджи, награды и т.п.).
  /// Заменяет прежний FirebaseService.showLocalNotification. Гарантирует
  /// инициализацию плагина перед показом.
  ///
  /// [kind] — вид обложки «А» (`badge` — значок в подарок): уведомление
  /// рисуется тем же видом, что пуши, а место в шторке остаётся своим ([id]).
  Future<void> showLocal({
    required int id,
    required String title,
    required String body,
    String? kind,
  }) async {
    await init();
    await _notify(id, title, body,
        coverKind: kind, cover: kind == null ? null : {'title': title, 'body': body});
  }

  /// json-поле записи из канала: карта или её строка.
  static Map<String, dynamic>? _jsonMap(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.isNotEmpty) {
      try {
        final v = jsonDecode(raw);
        if (v is Map) return Map<String, dynamic>.from(v);
      } catch (_) {}
    }
    return null;
  }

  /// [thread] — вид события, с которым сервер шлёт такой же пуш FCM; на
  /// Android своё уведомление встаёт на его место в шторке ([pushSlot]).
  ///
  /// [cover] — что известно о событии для обложки «А» (как у `push_cover.py`).
  /// На Android уведомление рисует `NotifCover` тем же видом, что пуш; не
  /// вышло — прежним видом. Вид обложки — [coverKind], без него [thread].
  ///
  /// У событий партнёра отправитель (номер, аватар, рамка) добавляется сам,
  /// как его кладёт сервер (`_notify_group`): без него iPhone не поставит
  /// аватар партнёра слева, и своё уведомление отличалось бы от пуша.
  Future<void> _notify(int id, String title, String body,
      {bool pierceQuiet = false,
      String? thread,
      String? coverKind,
      Map<String, Object?>? cover}) async {
    if (_muted && !pierceQuiet) {
      debugPrint('PbPush: тихая ночь — уведомление не показываем');
      return;
    }
    // Уведомления выключены в системе — это выбор человека, а не сбой. iPhone
    // отвечает «Error 2003, Source is not authorized», и без перехвата это
    // было 436 отчётов в сутки (Bugsink, 23.10.2026).
    final slot = pushSlot(thread: thread, ownId: id, android: Platform.isAndroid);
    final kind = coverKind ?? thread;
    if (cover != null && kind != null && NotifRenderer.canShow) {
      final fromPartner = kCoverFromPartner.contains(kind) && _partnerUid.isNotEmpty;
      await NotifRenderer.ensureArt(kind, cover);
      final built = buildPushCover(
        kind,
        LocaleService.instance.language.code,
        {
          'group_id': _groupId,
          if (fromPartner) ...{
            'from_uid': _partnerUid,
            'avatar': _partnerAvatar,
            'frame': AvatarFrames.instance.frameOf(_partnerUid) ?? '',
          },
          ...cover,
        },
        const CatalogCoverLook(),
      );
      if (built != null &&
          await NotifRenderer.show(
            cover: built,
            title: title,
            body: body,
            tag: slot.tag ?? kind,
            id: slot.id,
          )) {
        return;
      }
    }
    try {
      await _ln.show(
        id: slot.id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            icon: '@drawable/ic_notification',
            tag: slot.tag,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
      );
    } on PlatformException catch (e) {
      debugPrint('PbPush: уведомление не показано: ${e.code} ${e.message}');
    }
  }

  Future<void> stop() => _synchronized(_stopLocked);

  Future<void> _stopLocked() async {
    // Снимок + немедленная очистка живого списка ДО итерации: даже если новый
    // start() как-то добавит подписку в _subs, мы итерируем неизменяемую копию,
    // а он пишет уже в свежий список — ConcurrentModificationError невозможен.
    final subs = List<UnsubscribeFunc>.of(_subs);
    _subs.clear();
    for (final u in subs) {
      try {
        await u();
      } catch (err) {
        debugPrint('PbPush unsubscribe error: $err');
      }
    }
    _lastMissCount = null;
    _lastMood = null;
  }
}
