import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ColorScheme;
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:home_widget/home_widget.dart';

import 'widget_note_outbox.dart';
import 'widget_updates.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pocketbase/pocketbase.dart' show RecordModel;
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/widget_couple_art.dart';
import 'avatar_service.dart';
import 'background_refresh_gate.dart';
import 'day_card_widget_service.dart';
import 'doing_service.dart';
import 'pb_data_service.dart';
import 'pb_media_service.dart';
import 'pocketbase_service.dart';
import 'widget_owner.dart';
import '../dict_strings.dart';
import '../utils/couple_days.dart';
import '../utils/widget_dates.dart';
import 'widget_photo_cache.dart';
import 'widget_photo_store.dart';
import 'widget_rows_pass.dart';
import 'widget_image_limit.dart';
import 'pair_widget_payload.dart';
import '../theme/app_theme.dart';
import 'pb_auth_service.dart';
import '../models/ios_widget_gaps.dart';
import '../models/countdown_widget.dart';
import '../models/counter_pause.dart';
import '../models/couple_start.dart';
import '../models/memory.dart';
import '../models/partner_task_photos.dart';
import '../models/timer_item.dart';
import '../models/mood_entry.dart';
import '../models/mood_widget_payload.dart';
import '../models/together_caption.dart';
import '../models/miss_widget_spec.dart';
import '../models/together_milestones.dart';
import '../models/year_progress.dart';
import 'mood_repository.dart';
import '../models/widget_data.dart';
import 'locale_service.dart';
import 'widget_theme_sync.dart';
import 'map/pair_map_widget_service.dart';

/// Отметка расширения iPhone «виджет стоит на экране». Совпадает с
/// `WidgetPresence.key` в ios/TogetherlyWidget/SharedStore.swift.
const String kWidgetOnScreenKey = 'widget_on_screen_at';

/// Сервис для синхронизации данных всех виджетов рабочего стола
/// (кроме основного парного виджета [LoveWidgetProvider],
///  который обновляется в [WidgetService]).
///
/// Каждый тип виджета привязан к конкретной группе (groupId).
/// При синхронизации виджет ВСЕГДА обновляется данными **своей** группы,
/// даже если сейчас активна другая группа.
///
/// Виджеты:
/// 1. DaysCounterWidgetProvider — счётчик дней вместе
/// 2. TimerWidgetProvider       — таймер / обратный отсчёт
/// 3. PhotoDayWidgetProvider    — фото дня из Memory Lane
/// 4. MoodWidgetProvider        — крупный виджет настроения
class HomeWidgetService {
  HomeWidgetService._();
  static final HomeWidgetService instance = HomeWidgetService._();

  /// Стоит ли наш виджет на рабочем столе или экране блокировки.
  ///
  /// Шаг «поставить виджет» в первых действиях закрывался только кнопкой
  /// «Добавить на рабочий стол» в каталоге. На iPhone её нет, виджет ставят с
  /// рабочего стола, и шаг висел открытым у людей с виджетами на экране
  /// (обращение 268, 16.10.2026); на Android так же выпадал виджет из меню
  /// лончера. Спрашиваем систему, а на iPhone ещё и отметку расширения: она
  /// ставится, когда система строит таймлайн поставленного виджета.
  Future<bool> anyWidgetOnScreen() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      if ((await HomeWidget.getInstalledWidgets()).isNotEmpty) return true;
    } catch (e) {
      debugPrint('HomeWidgetService.anyWidgetOnScreen: $e');
    }
    if (!Platform.isIOS) return false;
    try {
      final seen = await HomeWidget.getWidgetData<String>(kWidgetOnScreenKey);
      return seen != null && seen.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Виджеты Android-only; refreshPhotoOfDay/_readWidgetData идут в ОСНОВНОМ
  /// изоляте (нативный фоновый рефреш — отдельный путь в main.dart). PB-чтения
  /// здесь работают на инициализированном в main клиенте.

  /// Читает widget_data одного участника из PocketBase (коллекция widget_data) →
  /// модель WidgetData. null если строки нет.
  Future<WidgetData?> _readWidgetData(
    String groupId,
    String userUid,
  ) async {
    if (groupId.isEmpty || userUid.isEmpty) return null;
    final rec = await _widgetRowOf(groupId, userUid);
    return rec == null ? null : WidgetData.fromPb(rec);
  }

  /// Записи виджетов на время фонового прохода; вне прохода `null`.
  ///
  /// Проход обновляет парный виджет, настроение, заметку и фото подряд, и
  /// каждая часть читала `widget_data` пары сама: около пяти одинаковых
  /// запросов со спящего телефона (TOG-90). В проходе запрос один на пару.
  WidgetRowsPass? _pass;

  /// Записи виджетов обоих участников: в проходе общие, иначе с сервера.
  Future<List<RecordModel>> _widgetRows(String groupId) =>
      _pass?.rows(groupId) ?? PbDataService().loadWidgetsForGroup(groupId);

  /// Запись виджетов одного участника: в проходе из общих, иначе с сервера.
  Future<RecordModel?> _widgetRowOf(String groupId, String uid) =>
      _pass?.rowOf(groupId, uid) ?? PbDataService().loadWidget(groupId, uid);

  /// Резолвит (uid, name) партнёра из участников группы (PocketBase pair-map).
  /// Возвращает null при ошибке/отсутствии группы; uid='' если партнёр не
  /// найден (одиночная группа).
  Future<({String uid, String name})?> _resolvePartnerFromGroup(
    String groupId,
    String currentUserUid,
  ) async {
    try {
      final pair =
          await PbDataService().loadPairMapById(groupId, currentUserUid);
      if (pair == null) return null;
      final members = (pair['members'] as List?) ?? const [];
      for (final m in members) {
        if (m is Map && m['uid'] != null && m['uid'] != currentUserUid) {
          return (uid: m['uid'].toString(), name: (m['name'] ?? '').toString());
        }
      }
      return (uid: '', name: '');
    } catch (e) {
      debugPrint('HomeWidgetService._resolvePartnerFromGroup failed: $e');
      return null;
    }
  }

  // TTL-кэш для _getPartnerWidgetData / _getMyWidgetData.
  // refreshPhotoOfDay вызывается для каждого photo-day виджета в цикле
  // (syncAllBoundWidgets) + на каждое реальное изменение photo полей —
  // без кэша это N×collection .get() + N×doc .get() на каждый sync.
  // 30s — фото меняются заметно реже, а карусель/виджет всё равно перерисуется
  // при следующем listener-event на widgetData.
  static const Duration _widgetDataCacheTtl = Duration(seconds: 30);
  final Map<String, _CachedWidgetData> _partnerDataCache = {};
  final Map<String, _CachedWidgetData> _myDataCache = {};

  // Последние известные гендерные данные — используются в syncTimerAndDays,
  // чтобы Days Counter всегда показывал правильную картинку пары даже когда
  // полный syncAllBoundWidgets ещё не вызывался.
  String _cachedMyGender = '';
  String _cachedPartnerGender = '';

  /// Последний известный пол — для подписей, которые в русском меняют форму
  /// («Устал» и «Устала»). Приходит вместе с синхронизацией счётчика дней.
  /// Кеш наполняет только синк виджета дней: без него плитки настроения
  /// подписывали парня «Устала». Тогда пол — из профиля.
  String get cachedMyGender =>
      _cachedMyGender.isNotEmpty ? _cachedMyGender : MoodGenders.mine;
  String get cachedPartnerGender => _cachedPartnerGender;

  /// Ключ владельца данных виджетов в настройках приложения.
  static const _widgetOwnerKey = 'widget_data_owner_uid';

  /// Стереть всё, что виджеты знают: значения, привязки к парам, картинки.
  ///
  /// Хранилище виджетов общее для устройства, а не для аккаунта: и
  /// `HomeWidgetPreferences` на Android, и контейнер App Group на iOS живут
  /// сами по себе. Без очистки виджет новой пары показывает прежнюю.
  Future<void> wipeWidgetData() async {
    try {
      if (Platform.isAndroid) {
        await _widgetChannel.invokeMethod('wipeWidgetData');
      } else if (Platform.isIOS) {
        await _iosMediaChannel.invokeMethod('wipeWidgetData');
      }
    } catch (e) {
      debugPrint('HomeWidgetService.wipeWidgetData: не вышло — $e');
    }
    // Склад картинок лежит рядом с данными приложения и нативной чисткой не
    // затрагивается. Смена человека — стираем и его, чужие лица тут не нужны.
    try {
      final dir = await getApplicationSupportDirectory();
      for (final f in dir.listSync()) {
        if (f is File && f.path.contains('/widget_src_')) {
          f.deleteSync();
        }
      }
    } catch (e) {
      debugPrint('HomeWidgetService.wipeWidgetData: склад не стёрся — $e');
    }
    _cachedMyGender = '';
    _cachedPartnerGender = '';
    invalidateWidgetDataCache();
  }

  /// Привязывает данные виджетов к владельцу [uid]; сменился человек — стираем.
  ///
  /// Тот же приём, что у офлайн-кэша (`LocalStore.ensureOwner`). Жалоба
  /// 14.08.2026: у человека два аккаунта на одном телефоне, и виджет пары с
  /// Настей показал фото Вики из другого аккаунта.
  ///
  /// Правило — `widgetOwnerAction` (под тестами). Пустой uid означает выход, и
  /// это тоже повод стереть: до 18.08.2026 такой вызов молча выходил, поэтому
  /// после выхода пара оставалась висеть на столе.
  Future<void> ensureOwner(String? uid) async {
    // Пустой uid тут означает «пока не знаю»: на холодном старте сессия
    // восстанавливается позже, и стирать по такому вызову нельзя. Настоящий
    // выход приходит событием сессии и разбирается в [applyOwnerEvent].
    if (uid == null || uid.isEmpty) return;
    await applyOwnerEvent(uid);
  }

  /// Разобрать событие сессии: вход, смену человека или выход.
  ///
  /// Пустой [uid] здесь значит именно выход — PocketBase шлёт это событие,
  /// когда сессию сбрасывают.
  Future<void> applyOwnerEvent(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(_widgetOwnerKey);
    switch (widgetOwnerAction(previous: previous, current: uid)) {
      case WidgetOwnerAction.none:
        return;
      case WidgetOwnerAction.remember:
        await prefs.setString(_widgetOwnerKey, uid);
      case WidgetOwnerAction.wipeAndRemember:
        debugPrint('HomeWidgetService: сменился человек, стираем виджеты');
        await wipeWidgetData();
        await prefs.setString(_widgetOwnerKey, uid);
      case WidgetOwnerAction.wipeAndForget:
        debugPrint('HomeWidgetService: вышли из аккаунта, стираем виджеты');
        await wipeWidgetData();
        await prefs.remove(_widgetOwnerKey);
    }
  }

  /// Следить за сменой человека, пока приложение живёт.
  ///
  /// Одной проверки в `main()` не хватало: она срабатывает только на холодном
  /// старте, а человек выходит и входит в другой аккаунт без перезапуска —
  /// тогда на столе оставались имя, настроение и фото прошлой пары (жалоба
  /// 18.08.2026). PocketBase шлёт событие на каждый вход, выход и обновление
  /// токена, поэтому слушаем его, а повторы с тем же uid отсеивает правило.
  StreamSubscription<String?>? _ownerSub;

  void watchOwner() {
    _ownerSub ??= PocketBaseService().authChanges.listen(
      (uid) {
        // `null` — «не знаю, кто это»: запись сессии не восстановилась, а токен
        // жив. Раньше такое событие читалось как выход и стирало виджеты у
        // человека, который никуда не выходил (18.08.2026).
        if (uid == null) return;
        unawaited(applyOwnerEvent(uid));
      },
      onError: (Object e) => debugPrint('HomeWidgetService.watchOwner: $e'),
    );
  }

  /// Сбросить кэш widget-данных (вызывать когда заведомо знаем, что фото поменялось).
  void invalidateWidgetDataCache() {
    _partnerDataCache.clear();
    _myDataCache.clear();
  }

  // ════════════════════════════════════════════════════════════════════════
  //  ФОНОВОЕ ОБНОВЛЕНИЕ ВИДЖЕТОВ (изолят foreground-сервиса, БЕЗ FCM)
  // ════════════════════════════════════════════════════════════════════════

  /// Серверо-управляемое обновление виджетов из ФОНОВОГО изолята
  /// (foreground-сервис PushBackgroundService), когда приложение свёрнуто/
  /// выгружено. Здесь НЕТ in-memory состояния главного изолята (TimerService/
  /// MoodService/PairData), поэтому всё читается напрямую из PocketBase. Делает
  /// мгновенным обновление парного Love-виджета (статус/настроение/сообщение/
  /// музыка я+партнёр), фото-виджетов и крупного mood-виджета при изменении
  /// партнёром данных — без открытия приложения.
  ///
  /// Идемпотентно и устойчиво к сбоям: каждая часть в своём try, чтобы падение
  /// одного виджета не срывало остальные. Android-only.
  /// [refreshPhotos] — перекачивать ли фото-виджеты. Фото в `_cachePhotoFromUrl`
  /// скачиваются заново на КАЖДЫЙ вызов, поэтому периодический watchdog зовёт с
  /// false (дёшево: только парный/mood-виджет из PB), а событие об изменении
  /// widget_data и стартовая синхронизация — с true.
  Future<void> backgroundRefreshAll({
    required String groupId,
    required String myUid,
    required String partnerUid,
    bool refreshPhotos = true,
  }) async {
    // iOS сюда попадает из безголового движка, поднятого тихим пушем
    // (`widgetPushRefresh`): своего фонового обновления у WidgetKit нет, и без
    // этого фото партнёра на рабочем столе застывало до следующего запуска
    // приложения.
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (groupId.isEmpty || myUid.isEmpty) return;
    // Фоновый изолят (WorkManager / foreground-сервис) НЕ инициализирует
    // LocaleService — это делает только главный изолят в main.dart. Без этого
    // MoodOption.localizedLabel в _refreshMoodWidgetFromServer падает в дефолт
    // EN и mood-виджет обновлялся с английскими метками, пока приложение не
    // откроют. Инициализируем локаль здесь (идемпотентно), чтобы фон писал
    // метки настроения на языке пользователя.
    await LocaleService.instance.init();
    // В фоне нужны СВЕЖИЕ данные на каждое событие — сбрасываем TTL-кэш.
    invalidateWidgetDataCache();
    // Записи виджетов пары читаем один раз на весь проход.
    final pass = WidgetRowsPass(PbDataService().loadWidgetsForGroupOrThrow);
    _pass = pass;
    try {
      await _refreshAllParts(groupId, myUid, partnerUid, refreshPhotos);
      await _markRefreshed(pass, groupId);
    } finally {
      // Проход, начатый следом, уже поставил свои записи: их не трогаем.
      if (identical(_pass, pass)) _pass = null;
    }
  }

  /// Отметка «виджеты обновлены»: по ней запасная задача Android решает,
  /// пора ли будить Dart снова (`WidgetRefreshTick.kt`). Не дозвонились до
  /// записей пары — прохода, считай, не было, отметку не ставим.
  Future<void> _markRefreshed(WidgetRowsPass pass, String groupId) async {
    try {
      await pass.rows(groupId);
      await HomeWidget.saveWidgetData<String>(
        kWidgetsRefreshedAtKey,
        '${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (e) {
      debugPrint('HomeWidgetService: отметку обновления не поставили — $e');
    }
  }

  /// Части фонового прохода по очереди, каждая в своём try: сбой одного
  /// виджета не срывает остальные.
  Future<void> _refreshAllParts(
    String groupId,
    String myUid,
    String partnerUid,
    bool refreshPhotos,
  ) async {
    // Парный виджет — по ВСЕМ связям человека, а не только по открытой в
    // приложении. Пока фон брал единственную пару из `love_widget_group_id`,
    // виджет второй связи застывал до переключения (правило и предел —
    // pairsToRefresh в pair_widget_payload.dart).
    List<String> allGroups = const [];
    try {
      allGroups = await PbDataService().activeGroupIdsForUser(myUid);
    } catch (e) {
      debugPrint('HomeWidgetService.backgroundRefreshAll groups failed: $e');
    }
    for (final target
        in pairsToRefresh(groups: allGroups, activeGroupId: groupId)) {
      try {
        await refreshLoveWidgetFromServer(
          target.groupId,
          myUid,
          target.groupId == groupId ? partnerUid : '',
          shared: target.shared,
        );
      } catch (e) {
        debugPrint('HomeWidgetService.backgroundRefreshAll love failed: $e');
      }
    }
    if (refreshPhotos) {
      try {
        await refreshPhotoOfDay(groupId);
      } catch (e) {
        debugPrint('HomeWidgetService.backgroundRefreshAll photo failed: $e');
      }
    }
    try {
      await _refreshMoodWidgetFromServer(groupId, myUid, partnerUid);
    } catch (e) {
      debugPrint('HomeWidgetService.backgroundRefreshAll mood failed: $e');
    }
    if (Platform.isIOS && refreshPhotos) {
      try {
        await _refreshIosPhotoWidgetsFromServer(groupId, myUid, partnerUid);
      } catch (e) {
        debugPrint('HomeWidgetService.backgroundRefreshAll ios photos: $e');
      }
    }
    if (Platform.isIOS) {
      try {
        await _refreshLockCountersFromServer(groupId, myUid, partnerUid);
      } catch (e) {
        debugPrint('HomeWidgetService.backgroundRefreshAll lock: $e');
      }
    }
    // Заметка на двоих: без этого листик на рабочем столе у второго ждал входа
    // в приложение (TOG-13).
    try {
      await _syncNoteFromCloud(groupId);
    } catch (e) {
      debugPrint('HomeWidgetService.backgroundRefreshAll note: $e');
    }
    // «Где мы»: картинку карты перерисовываем раз в 15 минут (WorkManager) и
    // по тихому пушу на iPhone. Служба сама решает, нужно ли: виджета нет или
    // ничего не сдвинулось — не рисует.
    try {
      await PairMapWidgetService.instance.refreshInBackground(
        groupId: groupId,
        myUid: myUid,
        partnerUid: partnerUid,
      );
    } catch (e) {
      debugPrint('HomeWidgetService.backgroundRefreshAll map: $e');
    }
  }

  /// Фото-виджеты iPhone из записей `widget_data` — для фонового обновления,
  /// где нет ни `WidgetService`, ни живых подписок.
  Future<void> _refreshIosPhotoWidgetsFromServer(
    String groupId,
    String myUid,
    String partnerUid,
  ) async {
    List<String> shared(WidgetData? d) {
      if (d == null) return const [];
      final out = <String>[];
      for (final url in d.photoForPartnerUrls) {
        if (url.isNotEmpty && !out.contains(url)) out.add(url);
      }
      final single = d.photoForPartnerUrl ?? '';
      if (single.isNotEmpty && !out.contains(single)) out.add(single);
      final pair = d.photoUrl ?? '';
      if (pair.isNotEmpty && !out.contains(pair)) out.add(pair);
      return out;
    }

    final myRec = await _widgetRowOf(groupId, myUid);
    final partnerRec = partnerUid.isEmpty
        ? null
        : await _widgetRowOf(groupId, partnerUid);
    final mine = myRec == null ? null : WidgetData.fromPb(myRec);
    final theirs = partnerRec == null ? null : WidgetData.fromPb(partnerRec);

    // Запись не приехала (нет сети, отказ сервера, полумёртвая сессия) — это
    // «не знаю», а не «фото нет»: половину не трогаем, иначе фоновый проход
    // сотрёт снимок с рабочего стола. См. pair_widget_payload.dart.
    await syncIosPhotoWidgets(
      myPhotos: mine == null ? null : shared(mine),
      partnerPhotos: theirs == null ? null : shared(theirs),
      partnerName: theirs?.displayName ?? '',
      gridPhotos: theirs?.photoGridUrls,
    );
  }

  /// Парный Love-виджет (LoveWidgetProvider): мои и партнёрские статус/
  /// настроение/сообщение/музыка из коллекции `widget_data`. Та же логика, что
  /// в нативном фоновом колбэке [_homeWidgetBackgroundCallback] (main.dart) —
  /// вынесена сюда, чтобы переиспользоваться и из изолята foreground-сервиса.
  Future<void> refreshLoveWidgetFromServer(
    String groupId,
    String myUid,
    String partnerUid, {
    bool shared = true,
  }) async {
    // Обе половины одной выборкой: партнёра ищем по записям группы, а не по
    // `love_widget_partner_uid`. Тот ключ пуст у всех, кто собрал пару до его
    // появления, и по нему фон не обновлял половину партнёра вовсе. Заодно это
    // один запрос вместо двух, а фону идти по всем связям человека.
    final rows = await _widgetRows(groupId);
    WidgetData? my;
    WidgetData? partner;
    for (final rec in rows) {
      final d = WidgetData.fromPb(rec);
      if (d.uid == myUid) {
        my = d;
      } else if (partner == null || d.uid == partnerUid) {
        partner = d;
      }
    }

    // Ключи собирает ТОТ ЖЕ сборщик, что и передний план. Пока здесь стоял свой
    // список из десяти текстовых ключей, при закрытом приложении обновлялись
    // только статус, настроение, сообщение и музыка: фото, аватарки, значки
    // настроения и имена не менялись НИКОГДА. Сторож —
    // test/services/pair_widget_background_test.dart.
    //
    // [shared] — обновлять ли заодно старые общие ключи. Пар у человека может
    // быть несколько, и фон проходит по всем: в общие ключи пишет только та,
    // что открыта в приложении, иначе связи снова затирали бы друг друга.
    final texts = pairWidgetPayload(my: my, partner: partner);
    if (shared) {
      for (final e in texts.entries) {
        await HomeWidget.saveWidgetData<String>(e.key, e.value);
      }
    }
    for (final e in pairWidgetKeysFor(groupId, texts).entries) {
      await HomeWidget.saveWidgetData<String>(e.key, e.value);
    }

    final media = pairWidgetMedia(my: my, partner: partner);
    Future<void> put(String key, String value) async {
      if (shared) await HomeWidget.saveWidgetData<String>(key, value);
      await HomeWidget.saveWidgetData<String>(
          pairWidgetKey(groupId, key), value);
    }

    if (media.myPhoto != null) await put('my_photo_url', media.myPhoto!);
    if (media.partnerPhoto != null) {
      await put('partner_photo_url', media.partnerPhoto!);
    }
    if (media.myAvatar != null) await put('my_avatar_url', media.myAvatar!);
    if (media.partnerAvatar != null) {
      await put('partner_avatar_url', media.partnerAvatar!);
    }
    if (groupId.isNotEmpty) {
      if (shared) {
        await HomeWidget.saveWidgetData<String>(
            kPairWidgetLatestGroupKey, groupId);
      }
      await HomeWidget.saveWidgetData<String>(pairWidgetReadyKey(groupId), '1');
    }

    // Тексты — на стол сразу, отдельным обновлением. На iPhone сюда приводит
    // тихий пуш, а он даёт считанные секунды: движок гасят по таймауту, и без
    // этого шага оборванная закачка утащила бы за собой и свежий статус.
    await WidgetUpdates.update(
      name: 'LoveWidgetProvider',
      androidName: 'LoveWidgetProvider',
    );

    // Картинки кладём файлами в контейнер: виджет умеет только файлы. Половину
    // без данных не трогаем — правило одно на оба пути (pair_widget_payload).
    // Предел по времени тут не роскошь: неудачная закачка не должна съесть всё
    // отпущенное пробуждение — что успели, то и покажем, остальное догонит
    // следующий проход (он же и не пойдёт в сеть за тем, что уже на диске).
    final images = Future.wait([
      _savePairImage(groupId, 'my_photo_path', media.myPhoto, shared),
      _savePairImage(groupId, 'partner_photo_path', media.partnerPhoto, shared),
      _savePairImage(groupId, 'my_avatar_path', media.myAvatar, shared),
      _savePairImage(
          groupId, 'partner_avatar_path', media.partnerAvatar, shared),
      _savePairEmoji(
          groupId, 'my_mood_emoji_path', media.myMoodEmoji, shared),
      _savePairEmoji(groupId, 'partner_mood_emoji_path',
          media.partnerMoodEmoji, shared),
    ]);
    try {
      await images.timeout(const Duration(seconds: 40));
    } catch (e) {
      debugPrint('refreshLoveWidgetFromServer: картинки не успели — $e');
      // Ждать дольше нельзя, но и бросать закачку жалко: на Android процесс
      // живёт дольше пробуждения, и снимок обычно доезжает через несколько
      // секунд после того, как тексты уже на столе. Догоняем отдельным
      // обновлением, иначе свежая фотография пролежала бы в контейнере до
      // следующего прохода.
      unawaited(images.then((_) async {
        try {
          await WidgetUpdates.update(
            name: 'LoveWidgetProvider',
            androidName: 'LoveWidgetProvider',
          );
          debugPrint('refreshLoveWidgetFromServer: картинки догнали');
        } catch (e, st) {
          // Картинки доехали, а перерисовать виджет не вышло: на столе
          // останется старое фото до следующего прохода. Раньше это глоталось
          // молча, и жалоба «фото в виджете не меняется» не оставляла следа.
          debugPrint('refreshLoveWidgetFromServer: перерисовать не вышло — $e');
          unawaited(Sentry.captureException(e, stackTrace: st, withScope: (s) {
            s.level = SentryLevel.warning;
            s.setTag('widget', 'love_redraw_after_images');
          }));
        }
      }).catchError((Object e) {
        debugPrint('refreshLoveWidgetFromServer: догнать не вышло — $e');
      }));
    }

    await WidgetUpdates.update(
      name: 'LoveWidgetProvider',
      androidName: 'LoveWidgetProvider',
    );

    // Сетка фото — из того же пробуждения. В фоне её не обновлял никто: она
    // жила только на экране виджетов, и снимки партнёра доезжали до неё лишь
    // тогда, когда человек сам туда заглянет.
    try {
      await refreshPhotoGrid(groupId).timeout(const Duration(seconds: 40));
    } catch (e) {
      debugPrint('refreshLoveWidgetFromServer: сетка не успела — $e');
    }
  }

  // Файл готовим ПО КЛЮЧУ ПАРЫ: и запись кэша, и имя файла берут ключ. Пока он
  // был общим на все связи, фон, дойдя до второй пары, переписывал запись кэша
  // первой и сносил её снимок уборкой старых файлов — пары воевали за один
  // файл, и виджет первой оставался с путём в пустоту.
  Future<void> _savePairImage(
      String groupId, String key, String? url, bool shared) async {
    final path = await pairImagePath(pairWidgetKey(groupId, key), url);
    if (path == null) return;
    if (shared) await HomeWidget.saveWidgetData<String>(key, path);
    await HomeWidget.saveWidgetData<String>(pairWidgetKey(groupId, key), path);
  }

  Future<void> _savePairEmoji(
      String groupId, String key, String? assetPath, bool shared) async {
    final path = await pairEmojiPath(pairWidgetKey(groupId, key), assetPath);
    if (path == null) return;
    if (shared) await HomeWidget.saveWidgetData<String>(key, path);
    await HomeWidget.saveWidgetData<String>(pairWidgetKey(groupId, key), path);
  }

  /// Крупный mood-виджет (MoodWidgetProvider) из фона: эмодзи/метку/тир/цвет
  /// настроения восстанавливаем по `widget_data.mood_emoji` через MoodOption —
  /// без MoodService главного изолята. syncMood сам no-op, если настроений нет.
  Future<void> _refreshMoodWidgetFromServer(
    String groupId,
    String myUid,
    String partnerUid,
  ) async {
    final myWd = await _readWidgetData(groupId, myUid);
    final partnerWd =
        partnerUid.isEmpty ? null : await _readWidgetData(groupId, partnerUid);
    // Одно правило на все три места, где собирается виджет настроения:
    // подпись по полу владельца («Устал», а не «Устала»), оценка и цвет — по
    // картинке из каталога. См. moodHalfPayload.
    final mine = moodHalfPayload(
      widgetMoodEmoji: myWd?.moodEmoji ?? '',
      widgetMoodLabel: myWd?.moodLabel ?? '',
      gender: myWd?.gender ?? '',
    );
    final theirs = moodHalfPayload(
      widgetMoodEmoji: partnerWd?.moodEmoji ?? '',
      widgetMoodLabel: partnerWd?.moodLabel ?? '',
      gender: partnerWd?.gender ?? '',
    );
    await syncMood(
      groupId: groupId,
      moodEmojiAssetPath: mine.imagePath,
      moodLabel: mine.label,
      moodScore: mine.score,
      moodColor: mine.colorHex,
      userName: myWd?.displayName ?? '',
      partnerMoodEmojiAssetPath: theirs.imagePath,
      partnerMoodLabel: theirs.label,
      partnerMoodScore: theirs.score,
      partnerMoodColor: theirs.colorHex,
      partnerUserName: partnerWd?.displayName ?? '',
    );
    // Экран блокировки читает свои ключи и в фоне не наполнялся ничем:
    // `syncMoodTiles` живёт на переднем плане, а тихий пуш приводит сюда.
    // Метки настроений — ровно то, что показывает LockMoodWidget.
    final g = groupId.isEmpty ? 'solo' : groupId;
    await HomeWidget.saveWidgetData<String>('tgmood_${g}_my_label', mine.label);
    await HomeWidget.saveWidgetData<String>(
        'tgmood_${g}_partner_label', theirs.label);
    await HomeWidget.saveWidgetData<String>(
        'tgmood_${g}_partner_name', partnerWd?.displayName ?? '');
    await HomeWidget.saveWidgetData<String>('tgmood_latest_group', g);
    await _reloadLockWidget('LockMoodWidget');
    // Плитки «Настроение» на Android читают те же ключи, но сами не
    // перерисовываются: без этого шага они держали «не отмечено», пока не
    // откроют приложение (проверено на эмуляторе 04.11.2026).
    if (Platform.isAndroid) {
      for (final n in const ['MoodTilesWidget2x2Provider', 'MoodTilesWidget4x2Provider']) {
        await WidgetUpdates.update(name: n, androidName: n, qualifiedAndroidName: 'com.togetherly.love.$n');
      }
    }
  }

  /// Счётчики «Скучаю» и дни вместе для экрана блокировки в ФОНЕ.
  ///
  /// Их пишут `syncMiss` и `syncTogether`, но зовут их только экраны. При
  /// закрытом приложении сюда приводит тихий пуш, и без этого шага виджеты
  /// экрана блокировки показывали числа того дня, когда приложение открывали
  /// последний раз.
  Future<void> _refreshLockCountersFromServer(
      String groupId, String myUid, String partnerUid) async {
    if (groupId.isEmpty || myUid.isEmpty) return;
    try {
      final counts = await PbDataService().getMissYouCounts(groupId);
      final g = groupId;
      await HomeWidget.saveWidgetData<String>(
          'miss_${g}_my_count', '${counts[myUid] ?? 0}');
      await HomeWidget.saveWidgetData<String>(
          'miss_${g}_partner_count', '${counts[partnerUid] ?? 0}');
      await HomeWidget.saveWidgetData<String>('miss_latest_group', g);
      await _reloadLockWidget('LockMissWidget');
      // Дни расширение считает само от метки старта — её достаточно освежить.
      await _reloadLockWidget('LockDaysWidget');
    } catch (e) {
      debugPrint('HomeWidgetService: счётчики блокировки не обновились: $e');
    }
  }

  Future<void> _updateAllPhotoWidgetProviders() async {
    await WidgetUpdates.update(
      name: 'PhotoDayWidgetProvider',
      androidName: 'PhotoDayWidgetProvider',
    );
    await WidgetUpdates.update(
      name: 'SelfPhotoWidgetProvider',
      androidName: 'SelfPhotoWidgetProvider',
    );
    await WidgetUpdates.update(
      name: 'PartnerPhotoWidgetProvider',
      androidName: 'PartnerPhotoWidgetProvider',
    );
  }

  /// Последний известный флаг романтической темы — fallback в syncTimer.
  bool _lastIsRomantic = true;

  /// Последний известный индекс темы приложения — fallback в syncTimer.
  int _lastThemeIndex = 0;


  // ════════════════════════════════════════════════════════════════════════
  //  ПРИВЯЗКА ВИДЖЕТОВ К ГРУППАМ
  // ════════════════════════════════════════════════════════════════════════

  static const _boundGroupPrefix = 'widget_bound_group_';
  static const _photoSaveMemoryPrefix = 'photo_day_save_memory_';
  static const _photoRefreshSeedPrefix = 'photo_day_refresh_seed_';
  static const _photoDayPendingConfigsKey = 'photo_day_pending_configs';
  static const _widgetChannel = MethodChannel('love_app/widgets');

  /// iOS-мост: копирование медиа виджетов в контейнер App Group
  /// (AppDelegate.copyToAppGroup). Расширение виджета — отдельный процесс со
  /// своей песочницей и читать файлы из getApplicationSupportDirectory НЕ может;
  /// картинку видно, только если она лежит в общем App Group контейнере.
  static const _iosMediaChannel = MethodChannel('love_app/ios_widget_media');

  /// Делает локальный файл [localPath] доступным расширению виджета.
  /// • iOS — копирует в контейнер App Group и возвращает путь ВНУТРИ контейнера
  ///   (только он читается виджетом); сбой/пусто → '' (sandbox-путь виджету всё
  ///   равно бесполезен, лучше пустое фото, чем «битый» путь).
  /// • Android — путь как есть (виджету доступно обычное app-storage).
  /// [name] — стабильное имя файла в контейнере (перезапись = обновление фото).
  /// Публичная обёртка [_toWidgetReadablePath] — для [WidgetService] (парный
  /// виджет), чтобы не дублировать iOS App Group мост.
  Future<String> appGroupReadablePath(String localPath, String name) =>
      _toWidgetReadablePath(localPath, name);

  /// Фото по ссылке в файле, который видит виджет: ужатое и закэшированное.
  /// Открыто для служб отдельных виджетов (`DoingService`).
  Future<String> cacheWidgetPhoto(String url, String key, {int maxSide = 400}) =>
      _cachePhotoFromUrl(url, key, maxSide: maxSide);

  /// Удаляет из контейнера App Group файлы виджет-медиа с именем на [prefix]
  /// (iOS). Нужно, чтобы старые фото не копились и WidgetKit не держал картинку
  /// по устаревшему пути при смене фото.
  Future<void> clearAppGroupMedia(String prefix) async {
    if (!Platform.isIOS || prefix.isEmpty) return;
    try {
      // Уборка — дело десятое, ждать её нельзя: свежий снимок важнее
      // вычищенных остатков, а канал платформы иногда молчит.
      await _iosMediaChannel
          .invokeMethod('clearAppGroupMedia', {'prefix': prefix}).timeout(_ioStep);
    } catch (e) {
      debugPrint('HomeWidgetService.clearAppGroupMedia failed: $e');
    }
  }

  // ════════════════════════════════════════════════════════════════════════
  //  КАРТИНКИ ПАРНОГО ВИДЖЕТА
  // ════════════════════════════════════════════════════════════════════════

  /// Готовит картинку половины парного виджета и отдаёт путь для контейнера.
  ///
  /// `null` в ответе значит «ключ не трогать»: половина не загружена, и стирать
  /// её нельзя (правило в pair_widget_payload.dart). Пустая строка — картинку
  /// убрали осознанно, файл в контейнере тоже вычищен.
  ///
  /// Живёт здесь, а не в [WidgetService], ровно потому, что нужен обоим: на
  /// переднем плане ключ пишет служба с проверкой пары, а в фоне —
  /// [refreshLoveWidgetFromServer], где никакого [WidgetService] нет вовсе. Пока
  /// код лежал только в службе, фон не обновлял ни фото, ни аватарки, ни значки
  /// настроения — «меняется только текст» (жалобы 01–03.09.2026).
  /// Сколько всего отводим на одну картинку виджета.
  ///
  /// Внутри — сеть, кодек, диск и мост в контейнер, и каждый из них на живом
  /// телефоне умеет не возвращаться вовсе: зависший future исключения не
  /// бросает, `try/catch` его не ловит. Пока такой шаг стоит, стоит подготовка
  /// ВСЕХ картинок виджета — а тексты уезжают на рабочий стол сразу. Отсюда
  /// «меняется только текст, фотография прежняя». Предел превращает вечное
  /// ожидание в честный отказ: прежний снимок остаётся на месте, а следующий
  /// проход синхронизации пробует заново.
  static const Duration _imageBudget = Duration(seconds: 45);

  /// Предел одному обращению к диску или мосту виджета.
  static const Duration _ioStep = Duration(seconds: 10);

  Future<String?> pairImagePath(String key, String? url) async {
    try {
      return await _preparePairImage(key, url).timeout(_imageBudget);
    } on TimeoutException {
      debugPrint('pairImagePath($key): не уложились в ${_imageBudget.inSeconds}с');
      // Ключ не трогаем: на столе останется прежний снимок, а не пустота.
      final prefs = await SharedPreferences.getInstance();
      final prev = prefs.getString('${key}_cached_wpath') ?? '';
      final exists = prev.isNotEmpty && File(prev).existsSync();
      return photoFallbackOnFailure(
        cachedPath: prev,
        cachedFileExists: exists,
        cachedFileSize: exists ? File(prev).lengthSync() : 0,
      );
    }
  }

  Future<String?> _preparePairImage(String key, String? url) async {
    // null — половина не загружена, трогать её картинку нельзя: иначе каждый
    // холодный старт и каждый тихий пуш стирают фото с рабочего стола.
    if (url == null) return null;
    if (url.isEmpty) {
      // Фото убрали → чистим старые файлы этого ключа в контейнере, иначе iOS
      // держал бы закэшированную картинку по прежнему пути.
      await clearAppGroupMedia(key);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('${key}_cached_url');
      await prefs.remove('${key}_cached_wpath');
      return '';
    }
    try {
      final isPb = PbMediaService().isPbRef(url);
      // Легаси gs:// (Firebase) / sb:// (Supabase) больше не резолвим — Firebase
      // убран. Такие старые ссылки в виджет не подгрузятся.
      if (!isPb && (url.startsWith('gs://') || url.startsWith('sb://'))) {
        return '';
      }

      final prefs = await SharedPreferences.getInstance();
      final cachedUrl = prefs.getString('${key}_cached_url') ?? '';
      final cachedWPath = prefs.getString('${key}_cached_wpath') ?? '';

      // Кэш годится только если файл реально на месте: записи переживают
      // очистку контейнера, а файл — нет, и виджет оставался с путём в пустоту.
      // Правило — в widget_photo_cache.dart, под тестами.
      final cachedExists =
          cachedWPath.isNotEmpty && File(cachedWPath).existsSync();
      // Размер важнее существования: оборванная запись оставляет нулевой файл,
      // и он залипал навсегда — «файл на месте» значило «в сеть не идём».
      final cachedSize = cachedExists ? File(cachedWPath).lengthSync() : 0;
      if (photoCacheDecision(
            url: url,
            cachedUrl: cachedUrl,
            cachedPath: cachedWPath,
            cachedFileExists: cachedExists,
            cachedFileSize: cachedSize,
          ) ==
          PhotoCacheAction.useCached) {
        return cachedWPath;
      }

      // Уникальное имя = ключ + хэш ссылки. iOS WidgetKit кэширует картинку по
      // ПУТИ файла: при записи каждого нового фото в ОДИН и тот же файл виджет
      // держит старое изображение и не перерисовывается (баг «фото не
      // обновляется, пока стоит другое; уберёшь одно — второе оживает»). Меняя
      // путь при каждой смене фото, заставляем WidgetKit грузить свежее.
      final sig = url.hashCode.toUnsigned(32).toRadixString(16);
      final uniqueName = '${key}_$sig';

      // Один склад на всё приложение: экран и второй виджет-сервис берут ту же
      // картинку отсюда же, поэтому в сеть идёт только первый (widget_photo_store).
      // pb:// (PocketBase protected media) → HTTPS с file-токеном. Токен
      // просим, только если снимка нет на складе. Токена нет — качать нечего:
      // без него сервер отвечает 404, а прежний снимок на рабочем столе лучше
      // пустоты.
      var noToken = false;
      final bytes = await WidgetPhotoStore.instance.bytesFor(url, () async {
        if (!isPb) return url;
        final resolved = await PbMediaService().resolveUrlAuthed(url);
        if (resolved == null || resolved.isEmpty) noToken = true;
        return resolved;
      });

      if (bytes == null || bytes.length < kMinWidgetPhotoBytes) {
        if (noToken) return null;
        debugPrint('pairImagePath($key): на складе пусто для $url');
        // Прежнее живое фото лучше пустоты: один неудачный запрос не должен
        // стирать снимок с рабочего стола.
        return photoFallbackOnFailure(
          cachedPath: cachedWPath,
          cachedFileExists: cachedExists,
          cachedFileSize: cachedSize,
        );
      }

      final dir = await getApplicationSupportDirectory().timeout(_ioStep);
      final file = File('${dir.path}/$uniqueName.jpg');
      // Ужимаем ДО записи: расширению виджета отводят около 30 МБ, а снимок с
      // камеры в разжатом виде занимает под пятьдесят — расширение убивают, и
      // вместо фотографии остаётся серый прямоугольник. Предел зависит от
      // ключа: фото 1200 точек, аватарка 400 (widget_image_limit.dart).
      final payload = await _shrinkForWidget(bytes, widgetImageMaxSide(key));
      if (payload == null) {
        // Ужать не вышло. Класть оригинал нельзя — виджет умрёт по памяти;
        // оставляем на столе прежний снимок.
        debugPrint('pairImagePath($key): снимок не ужался, ключ не трогаем');
        return photoFallbackOnFailure(
          cachedPath: cachedWPath,
          cachedFileExists: cachedExists,
          cachedFileSize: cachedSize,
        );
      }
      await file.writeAsBytes(payload).timeout(_ioStep);

      // Старые файлы этого ключа (контейнер + локальные) убираем ДО записи нового
      // пути, чтобы не копились и не оставалось «залипшего» кэша по старому пути.
      // Уборка — дело десятое: подождём немного и пойдём дальше, свежий снимок
      // важнее вычищенных остатков.
      try {
        await clearAppGroupMedia(key).timeout(_ioStep);
      } catch (e) {
        debugPrint('pairImagePath($key): уборка контейнера не успела — $e');
      }
      _cleanupOldPairPhotos(dir, key, '$uniqueName.jpg');

      final widgetPath =
          await _toWidgetReadablePath(file.path, uniqueName).timeout(_ioStep);
      await prefs.setString('${key}_cached_url', url);
      await prefs.setString('${key}_cached_wpath', widgetPath);
      debugPrint('pairImagePath: $key → $widgetPath');
      return widgetPath;
    } catch (e) {
      // Сюда попадает и недоступный мост App Group (MissingPluginException в
      // фоновом изоляте): затирать путь пустотой нельзя, иначе фото исчезает.
      debugPrint('pairImagePath($key) failed: $e');
      final prefs = await SharedPreferences.getInstance();
      final prev = prefs.getString('${key}_cached_wpath') ?? '';
      final exists = prev.isNotEmpty && File(prev).existsSync();
      return photoFallbackOnFailure(
        cachedPath: prev,
        cachedFileExists: exists,
        cachedFileSize: exists ? File(prev).lengthSync() : 0,
      );
    }
  }

  /// Значок настроения половины: путь к файлу в контейнере или `null`, если
  /// половину трогать нельзя. Правило то же, что у [pairImagePath].
  ///
  /// Настроение приходит либо ассетом сборки, либо ссылкой на картинку из
  /// каталога — нативный виджет умеет только файлы, поэтому и то и другое
  /// кладём на диск.
  Future<String?> pairEmojiPath(String key, String? assetPath) async {
    if (assetPath == null) return null;
    if (assetPath.isEmpty) return '';
    if (assetPath.startsWith('http://') || assetPath.startsWith('https://')) {
      return _pairEmojiFromUrl(key, assetPath);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedAsset = prefs.getString('${key}_cached_asset') ?? '';
      final cachedPath = prefs.getString('${key}_cached_path') ?? '';

      if (cachedAsset == assetPath &&
          cachedPath.isNotEmpty &&
          File(cachedPath).existsSync()) {
        return await _toWidgetReadablePath(cachedPath, key);
      }

      // Грузим ассет; если его нет в этой сборке (партнёр прислал эмодзи из
      // пака, которого у нас нет — постепенный раскат) — падаем на эквивалент
      // из классического пака, чтобы показать смайлик, а не пустоту с одной
      // лишь текстовой меткой.
      ByteData? byteData;
      try {
        byteData = await rootBundle.load(assetPath);
      } catch (_) {
        final fallback = MoodOption.classicFallbackFor(assetPath);
        if (fallback != null) byteData = await rootBundle.load(fallback);
      }
      if (byteData == null) return '';

      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/$key.png');
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await prefs.setString('${key}_cached_asset', assetPath);
      await prefs.setString('${key}_cached_path', file.path);
      return await _toWidgetReadablePath(file.path, key);
    } catch (e) {
      debugPrint('pairEmojiPath($key) failed: $e');
      return '';
    }
  }

  Future<String?> _pairEmojiFromUrl(String key, String url) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedAsset = prefs.getString('${key}_cached_asset') ?? '';
      final cachedPath = prefs.getString('${key}_cached_path') ?? '';
      if (cachedAsset == url &&
          cachedPath.isNotEmpty &&
          File(cachedPath).existsSync()) {
        return await _toWidgetReadablePath(cachedPath, key);
      }
      // Картинку настроения просят оба виджет-сервиса — берём со склада.
      final resp =
          await WidgetPhotoStore.instance.bytesFor(url, () async => url);
      if (resp != null && resp.isNotEmpty) {
        final dir = await getApplicationSupportDirectory();
        final file = File('${dir.path}/$key.webp');
        await file.writeAsBytes(resp);
        await prefs.setString('${key}_cached_asset', url);
        await prefs.setString('${key}_cached_path', file.path);
        return await _toWidgetReadablePath(file.path, key);
      }
    } catch (e) {
      debugPrint('_pairEmojiFromUrl($key) failed: $e');
    }
    // Фолбэк: классический ассет по id (имя файла URL = id настроения).
    final fallback = MoodOption.classicFallbackFor(url);
    if (fallback != null) return pairEmojiPath(key, fallback);
    return '';
  }

  /// Удаляет старые локальные файлы `<key>_*.jpg` (кроме [keepName]) из [dir] —
  /// чтобы уникальные имена фото не копились на диске.
  void _cleanupOldPairPhotos(Directory dir, String key, String keepName) {
    try {
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        final name = f.path.split(Platform.pathSeparator).last;
        if (name.startsWith('${key}_') &&
            name.endsWith('.jpg') &&
            name != keepName) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<String> _toWidgetReadablePath(String localPath, String name) async {
    if (localPath.isEmpty || !Platform.isIOS) return localPath;
    try {
      // Мост в App Group — обычный канал платформы, и он умеет не отвечать:
      // расширение виджета держат считанные секунды, а на занятом телефоне
      // ответ приходит не всегда. Без предела здесь вставала подготовка
      // картинки целиком — та же беда, что чинилась на Android.
      final res = await _iosMediaChannel.invokeMethod<String>(
        'copyToAppGroup',
        {'srcPath': localPath, 'name': name},
      ).timeout(_ioStep);
      return (res != null && res.isNotEmpty) ? res : '';
    } on TimeoutException {
      // Наружу пробрасываем: у вызывающего есть прежний снимок, и он лучше
      // пустоты. Молча вернуть '' значило бы стереть фотографию с экрана.
      debugPrint('HomeWidgetService._toWidgetReadablePath: мост молчит ($name)');
      rethrow;
    } catch (e) {
      debugPrint('HomeWidgetService._toWidgetReadablePath failed: $e');
      return '';
    }
  }

  /// Привязать тип виджета к группе (вызывается при пине).
  Future<void> bindWidgetToGroup(String widgetType, String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_boundGroupPrefix$widgetType', groupId);

    debugPrint('HomeWidgetService: $widgetType bound to group $groupId');
  }

  Future<List<int>> _widgetIdsFallback(String key) async {
    try {
      return widgetIdsFromPrefs(await HomeWidget.getWidgetData<String>(key));
    } catch (e) {
      debugPrint('HomeWidgetService._widgetIdsFallback($key): $e');
      return const [];
    }
  }

  Future<List<int>> getPhotoDayWidgetIds() async {
    if (!Platform.isAndroid) return const [];
    try {
      final ids = await _widgetChannel.invokeListMethod<dynamic>(
        'getPhotoDayWidgetIds',
      );
      return ids
              ?.map((id) => id is int ? id : int.tryParse(id.toString()))
              .whereType<int>()
              .toList() ??
          const [];
    } on MissingPluginException {
      // Фоновый движок: канала главного окна тут нет, номера кладут сами
      // виджеты (WidgetIdRegistry.kt).
      return _widgetIdsFallback('widget_ids_photo_day');
    } catch (e) {
      debugPrint('HomeWidgetService.getPhotoDayWidgetIds failed: $e');
      return const [];
    }
  }

  Future<List<int>> getPhotoGridWidgetIds() async {
    if (!Platform.isAndroid) return const [];
    try {
      final ids = await _widgetChannel.invokeListMethod<dynamic>(
        'getPhotoGridWidgetIds',
      );
      return ids
              ?.map((id) => id is int ? id : int.tryParse(id.toString()))
              .whereType<int>()
              .toList() ??
          const [];
    } on MissingPluginException {
      // Фоновый движок: канала главного окна тут нет, номера кладут сами
      // виджеты (WidgetIdRegistry.kt).
      return _widgetIdsFallback('widget_ids_photo_grid');
    } catch (e) {
      debugPrint('HomeWidgetService.getPhotoGridWidgetIds failed: $e');
      return const [];
    }
  }

  String _photoDayWidgetKey(int widgetId, String suffix) =>
      'photo_day_widget_${widgetId}_$suffix';

  Future<void> enqueuePhotoDayWidgetConfig({
    required String groupId,
    required String mode,
    String kind = 'self',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getString(_photoDayPendingConfigsKey);
    final List<dynamic> pending = current == null || current.isEmpty
        ? []
        : (jsonDecode(current) as List<dynamic>);
    pending.add({
      'groupId': groupId,
      'mode': mode,
      'kind': kind,
      'path': '',
      'caption': '',
      'memoryId': '',
      'authorName': '',
      'authorUid': '',
      'viewerUid': '',
      'viewerName': '',
      'refreshSeed': 0,
    });
    await prefs.setString(_photoDayPendingConfigsKey, jsonEncode(pending));
  }

  Future<String> getPhotoDayWidgetMode(
    int widgetId, {
    String? fallbackGroupId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final widgetMode = prefs.getString(_photoDayWidgetKey(widgetId, 'mode'));
    if (widgetMode != null && widgetMode.isNotEmpty) return widgetMode;
    return 'custom';
  }

  Future<List<int>> getSelfPhotoWidgetIds() async {
    if (!Platform.isAndroid) return const [];
    try {
      final ids = await _widgetChannel.invokeListMethod<dynamic>(
        'getSelfPhotoWidgetIds',
      );
      return ids
              ?.map((id) => id is int ? id : int.tryParse(id.toString()))
              .whereType<int>()
              .toList() ??
          const [];
    } on MissingPluginException {
      // Фоновый движок: канала главного окна тут нет, номера кладут сами
      // виджеты (WidgetIdRegistry.kt).
      return _widgetIdsFallback('widget_ids_self_photo');
    } catch (e) {
      debugPrint('HomeWidgetService.getSelfPhotoWidgetIds failed: $e');
      return const [];
    }
  }

  Future<List<int>> getPartnerPhotoWidgetIds() async {
    if (!Platform.isAndroid) return const [];
    try {
      final ids = await _widgetChannel.invokeListMethod<dynamic>(
        'getPartnerPhotoWidgetIds',
      );
      return ids
              ?.map((id) => id is int ? id : int.tryParse(id.toString()))
              .whereType<int>()
              .toList() ??
          const [];
    } on MissingPluginException {
      // Фоновый движок: канала главного окна тут нет, номера кладут сами
      // виджеты (WidgetIdRegistry.kt).
      return _widgetIdsFallback('widget_ids_partner_photo');
    } catch (e) {
      debugPrint('HomeWidgetService.getPartnerPhotoWidgetIds failed: $e');
      return const [];
    }
  }

  Future<void> setPhotoDayWidgetMode(int widgetId, String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_photoDayWidgetKey(widgetId, 'mode'), mode);
  }

  Future<String> getPhotoDayWidgetKind(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_photoDayWidgetKey(widgetId, 'kind'));
    if (stored != null && stored.isNotEmpty) return stored;
    final homeWidgetStored = await HomeWidget.getWidgetData<String>(
      _photoDayWidgetKey(widgetId, 'kind'),
    );
    if (homeWidgetStored != null && homeWidgetStored.isNotEmpty) {
      await prefs.setString(_photoDayWidgetKey(widgetId, 'kind'), homeWidgetStored);
      return homeWidgetStored;
    }
    final legacyDisplay = prefs.getString(
      _photoDayWidgetKey(widgetId, 'display'),
    );
    return legacyDisplay == 'partner' ? 'partner' : 'self';
  }

  Future<String?> getPhotoDayWidgetStoredKind(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_photoDayWidgetKey(widgetId, 'kind'));
    if (stored == null || stored.isEmpty) return null;
    return stored;
  }

  Future<String> getPhotoDayWidgetDisplay(int widgetId) async {
    final kind = await getPhotoDayWidgetKind(widgetId);
    return kind == 'partner' ? 'partner' : 'mine';
  }

  Future<Map<String, String>?> _getPartnerWidgetData(
    String groupId,
    String currentUserUid,
  ) async {
    if (groupId.isEmpty || currentUserUid.isEmpty) return null;

    final cacheKey = '$groupId|$currentUserUid';
    final cached = _partnerDataCache[cacheKey];
    if (cached != null && cached.isFresh) return cached.data;

    // 1. UID партнёра: сначала из native-хранилища (его пишет WidgetService при
    //    bind и читает фоновый isolate) — чтобы НЕ читать group-doc на каждый
    //    refresh. Это был дублирующий /groups read на каждый рефреш фото-виджета,
    //    в т.ч. в фоновом isolate с холодным кэшем (топ чтений в Firebase).
    String partnerUid =
        (await HomeWidget.getWidgetData<String>('love_widget_partner_uid')) ??
            '';
    String partnerName = '';
    if (partnerUid.isEmpty || partnerUid == currentUserUid) {
      // Fallback: вывести партнёра из участников группы (старый путь, +1 чтение).
      partnerUid = '';
      final resolved = await _resolvePartnerFromGroup(groupId, currentUserUid);
      if (resolved == null || resolved.uid.isEmpty) {
        _partnerDataCache[cacheKey] = _CachedWidgetData(null);
        return null;
      }
      partnerUid = resolved.uid;
      partnerName = resolved.name;
    }

    // 2. Читаем документ партнёра напрямую, а не всю коллекцию
    try {
      final wd = await _readWidgetData(groupId, partnerUid);

      if (wd != null) {
        final urls = await _withPartnerTaskPhotos(
          wd.photoForPartnerUrls,
          groupId: groupId,
          partnerUid: partnerUid,
        );
        final result = {
          'photoUrl': wd.photoForPartnerUrl ?? '',
          'photoUrls': urls.join(','),
          'authorName': wd.displayName,
          'authorUid': partnerUid,
        };
        _partnerDataCache[cacheKey] = _CachedWidgetData(result);
        return result;
      }
    } catch (e) {
      debugPrint('_getPartnerWidgetData doc read failed: $e');
    }

    // Партнёр ещё не открывал виджеты — возвращаем имя из memberNames. Фото
    // из заданий дня у него при этом могут быть.
    final taskUrls = await _withPartnerTaskPhotos(
      const [],
      groupId: groupId,
      partnerUid: partnerUid,
    );
    final result = {
      'photoUrl': '',
      'photoUrls': taskUrls.join(','),
      'authorName': partnerName.isNotEmpty ? partnerName : '',
      'authorUid': partnerUid.isNotEmpty ? partnerUid : '',
    };
    _partnerDataCache[cacheKey] = _CachedWidgetData(result);
    return result;
  }

  Future<Map<String, String>?> _getMyWidgetData(
    String groupId,
    String currentUserUid,
  ) async {
    if (groupId.isEmpty || currentUserUid.isEmpty) return null;

    final cacheKey = '$groupId|$currentUserUid';
    final cached = _myDataCache[cacheKey];
    if (cached != null && cached.isFresh) return cached.data;

    final wd = await _readWidgetData(groupId, currentUserUid);
    if (wd == null) {
      _myDataCache[cacheKey] = _CachedWidgetData(null);
      return null;
    }

    final result = {
      'authorName': wd.displayName,
      'authorUid': currentUserUid,
    };
    _myDataCache[cacheKey] = _CachedWidgetData(result);
    return result;
  }

  Future<void> _clearPhotoOfDay({
    required int widgetId,
    String? groupId,
    String authorName = '',
    String authorUid = '',
  }) async {
    await _savePhotoDayWidgetData(widgetId, {
      'path': '',
      'caption': '',
      'memory_id': '',
      'author': authorName,
      'author_uid': authorUid,
      if (groupId != null) 'group_id': groupId,
    });

    await _updateAllPhotoWidgetProviders();
  }

  Future<void> clearPhotoDayWidget(int widgetId, String groupId) async {
    await _clearPhotoOfDay(widgetId: widgetId, groupId: groupId);
  }

  Future<List<int>> getPhotoDayWidgetIdsByKind(String kind) async {
    final ids = await getPhotoDayWidgetIds();
    final filtered = <int>[];
    for (final id in ids) {
      if (await getPhotoDayWidgetKind(id) == kind) {
        filtered.add(id);
      }
    }
    return filtered;
  }

  Future<String?> getPhotoDayWidgetName(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_photoDayWidgetKey(widgetId, 'name'));
  }

  Future<void> setPhotoDayWidgetName(int widgetId, String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_photoDayWidgetKey(widgetId, 'name'), name);
  }

  Future<String?> getPhotoDayWidgetGroupId(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_photoDayWidgetKey(widgetId, 'group_id'));
    if (stored != null && stored.isNotEmpty) return stored;

    final homeWidgetStored = await HomeWidget.getWidgetData<String>(
      _photoDayWidgetKey(widgetId, 'group_id'),
    );
    if (homeWidgetStored != null && homeWidgetStored.isNotEmpty) {
      await prefs.setString(
        _photoDayWidgetKey(widgetId, 'group_id'),
        homeWidgetStored,
      );
      return homeWidgetStored;
    }

    return stored;
  }

  Future<String?> getPhotoDayWidgetCustomPath(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_photoDayWidgetKey(widgetId, 'custom_path'));
  }

  Future<void> setPhotoDayWidgetCustomPath(int widgetId, String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_photoDayWidgetKey(widgetId, 'custom_path'), path);
  }

  Future<int> getPhotoDayWidgetRefreshSeed(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_photoDayWidgetKey(widgetId, 'refresh_seed')) ?? 0;
  }

  Future<int> incrementPhotoDayWidgetRefreshSeed(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    final next =
        (prefs.getInt(_photoDayWidgetKey(widgetId, 'refresh_seed')) ?? 0) + 1;
    await prefs.setInt(_photoDayWidgetKey(widgetId, 'refresh_seed'), next);
    return next;
  }

  Future<String> getPhotoDayWidgetRotationType(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_photoDayWidgetKey(widgetId, 'rotation_type')) ??
        'unlock';
  }

  Future<void> setPhotoDayWidgetRotationType(int widgetId, String type) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_photoDayWidgetKey(widgetId, 'rotation_type'), type);
    // Дублируем в HomeWidgetPreferences, чтобы нативный PhotoDayRotationReceiver мог прочитать.
    await HomeWidget.saveWidgetData<String>(
      _photoDayWidgetKey(widgetId, 'rotation_type'),
      type,
    );
  }

  Future<int> getPhotoDayWidgetRotationInterval(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_photoDayWidgetKey(widgetId, 'rotation_interval')) ??
        60;
  }

  Future<void> setPhotoDayWidgetRotationInterval(
    int widgetId,
    int minutes,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _photoDayWidgetKey(widgetId, 'rotation_interval'),
      minutes,
    );
    // Дублируем в HomeWidgetPreferences, чтобы нативный PhotoDayRotationReceiver мог прочитать.
    await HomeWidget.saveWidgetData<int>(
      _photoDayWidgetKey(widgetId, 'rotation_interval'),
      minutes,
    );
  }

  /// URL-ы фото конкретного виджета (независимо от других экземпляров).
  /// Хранится в SharedPreferences под ключом `photo_day_widget_{id}_urls`.
  Future<List<String>> getPhotoDayWidgetUrls(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_photoDayWidgetKey(widgetId, 'urls'));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .map((e) => e?.toString() ?? '')
            .where((s) => s.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> setPhotoDayWidgetUrls(int widgetId, List<String> urls) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _photoDayWidgetKey(widgetId, 'urls'),
      jsonEncode(urls),
    );
  }

  Future<void> clearPhotoDayWidgetUrls(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_photoDayWidgetKey(widgetId, 'urls'));
  }

  Future<Map<String, String?>> getPhotoDayWidgetPreview(int widgetId) async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'path': prefs.getString(_photoDayWidgetKey(widgetId, 'path')),
      'memoryId': prefs.getString(_photoDayWidgetKey(widgetId, 'memory_id')),
      'authorName': prefs.getString(_photoDayWidgetKey(widgetId, 'author')),
      'authorUid': prefs.getString(_photoDayWidgetKey(widgetId, 'author_uid')),
      'mode': prefs.getString(_photoDayWidgetKey(widgetId, 'mode')),
      'kind': prefs.getString(_photoDayWidgetKey(widgetId, 'kind')),
      'groupId': prefs.getString(_photoDayWidgetKey(widgetId, 'group_id')),
    };
  }

  Future<void> _savePhotoDayWidgetData(
    int widgetId,
    Map<String, String> values,
  ) async {
    // Один кадр отменяет карусель. Иначе ключ `paths` остаётся от прежнего
    // набора, и нативная ротация раз в 15 минут возвращает на стол старые
    // снимки: «Фото партнёра отображает старые фото, новые не показывает»
    // (обращение 12, 12.09.2026). Пустой `paths` ротация пропускает.
    if (values.containsKey('path') && !values.containsKey('paths')) {
      values = {...values, 'paths': ''};
    }
    for (final entry in values.entries) {
      final key = _photoDayWidgetKey(widgetId, entry.key);
      if (entry.key == 'refresh_seed' || entry.key == 'rotation_interval') {
        await HomeWidget.saveWidgetData<int>(
          key,
          int.tryParse(entry.value) ?? 0,
        );
      } else {
        await HomeWidget.saveWidgetData<String>(key, entry.value);
      }
    }

    // Слова пустого виджета. В разметке вшито «Фото дня · Нет воспоминаний», и
    // «Фото партнёра» на столе выглядел чужим: человек решал, что виджет не
    // добавился, и ставил ещё один (@hi_no_kate, 04.09.2026). Язык знает только
    // приложение, поэтому подписи пишет оно.
    final kind = values['kind'];
    if (kind != null && kind.isNotEmpty) {
      final t = LocaleService.current;
      final partner = kind == 'partner';
      await HomeWidget.saveWidgetData<String>(
        _photoDayWidgetKey(widgetId, 'empty_title'),
        partner ? t.photoWidgetEmptyTitlePartner : t.photoWidgetEmptyTitleMine,
      );
      await HomeWidget.saveWidgetData<String>(
        _photoDayWidgetKey(widgetId, 'empty_hint'),
        partner ? t.photoWidgetEmptyHintPartner : t.photoWidgetEmptyHintMine,
      );
    }
  }

  Future<bool> getPhotoDaySaveMemory(String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('$_photoSaveMemoryPrefix$groupId') ?? true;
  }

  Future<void> setPhotoDaySaveMemory(String groupId, bool save) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_photoSaveMemoryPrefix$groupId', save);
  }

  Future<int> getPhotoRefreshSeed(String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('$_photoRefreshSeedPrefix$groupId') ?? 0;
  }

  Future<int> incrementPhotoRefreshSeed(String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    final next = (prefs.getInt('$_photoRefreshSeedPrefix$groupId') ?? 0) + 1;
    await prefs.setInt('$_photoRefreshSeedPrefix$groupId', next);
    return next;
  }

  /// Получить groupId, к которому привязан виджет. null = не привязан.
  Future<String?> getBoundGroup(String widgetType) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_boundGroupPrefix$widgetType');
  }

  // ════════════════════════════════════════════════════════════════════════
  //  1. СЧЁТЧИК ДНЕЙ ВМЕСТЕ
  // ════════════════════════════════════════════════════════════════════════

  /// Синхронизирует данные для виджета «Дни вместе».
  ///
  /// [groupId]    — идентификатор группы (обязательный).
  /// [daysCount]  — количество дней (int).
  /// [coupleNames] — «Алекс & Юля».
  /// [emoji]       — эмодзи отношений (❤️).
  /// [startDate]   — дата начала в читаемом формате (01.06.2024).
  Future<void> syncDaysCounter({
    required String groupId,
    required int daysCount,
    required String coupleNames,
    String emoji = '❤️',
    String startDate = '',
    String myGender = '',
    String partnerGender = '',
    DateTime? start,
    required CounterPauses pauses,
  }) async {
    try {
      // Solo mode uses 'solo' as sentinel so Kotlin WidgetGroupHelper
      // gets a non-empty days_counter_latest_group and can find the data.
      final g = groupId.isEmpty ? 'solo' : groupId;
      await HomeWidget.saveWidgetData<String>(
        'days_${g}_count',
        daysCount.toString(),
      );
      await HomeWidget.saveWidgetData<String>('days_${g}_couple_names', coupleNames);
      await HomeWidget.saveWidgetData<String>('days_${g}_relationship_emoji', emoji);
      await HomeWidget.saveWidgetData<String>('days_${g}_start_date', startDate);
      await _saveDaysStartMs(g, start, pauses);
      // Пустым не затираем: у натива пустая строка значащая — она означает
      // «пара по умолчанию», то есть парень и девушка.
      if (shouldWriteGender(myGender)) {
        await HomeWidget.saveWidgetData<String>('days_${g}_my_gender', myGender);
      }
      if (shouldWriteGender(partnerGender)) {
        await HomeWidget.saveWidgetData<String>('days_${g}_partner_gender', partnerGender);
      }
      // Верхняя подпись собирается здесь, а натив только рисует: у него нет ни
      // локализации, ни календарных границ лет. Пустая строка — сознательное
      // молчание в первый месяц, отсутствие ключа — виджет с прежней сборки.
      if (start != null) {
        final now = DateTime.now();
        await HomeWidget.saveWidgetData<String>(
          'days_${g}_caption',
          togetherAlreadyCaption(
            // Годы подписи — те же, что и дни под ней: без пауз.
            YearProgress.between(pauses.countFrom(start, now), now),
            LocaleService.current,
          ),
        );
        // Нижняя плашка комнаток: «С 2 октября 2024» на языке приложения.
        await HomeWidget.saveWidgetData<String>('days_${g}_since', widgetSinceLong(start));
      }
      // Кешируем для syncTimerAndDays — тот не имеет доступа к данным профиля
      if (myGender.isNotEmpty) _cachedMyGender = myGender;
      if (partnerGender.isNotEmpty) _cachedPartnerGender = partnerGender;
      // Kotlin WidgetGroupHelper looks up "days_counter_latest_group" (dataType = widgetType)
      await HomeWidget.saveWidgetData<String>('days_counter_latest_group', g);
      // Картинка пары из аватаров (если свой собран): партнёру без аватара
      // нужен его пол, он только что стал известен.
      unawaited(AvatarService.instance.syncWidget());
      await WidgetUpdates.update(
        name: 'DaysCounterWidgetProvider',
        androidName: 'DaysCounterWidgetProvider',
      );
      debugPrint('HomeWidgetService: days counter synced — $daysCount days (group=$groupId)');
    } catch (e) {
      debugPrint('HomeWidgetService.syncDaysCounter failed: $e');
    }
  }

  /// Метка начала для «Дней вместе»: по ней натив считает дни сам.
  ///
  /// Готовое число (`days_<группа>_count`) пишет только живое приложение, и на
  /// iPhone оно застывало до следующего запуска: ночью 18.09.2026 таймер пары
  /// показывал 440, а виджет рядом — вчерашние 439. Теперь расширение и
  /// Android берут день по своим часам, как «Вместе» и кольцо года. Ноль —
  /// считать не от чего или это обратный отсчёт (он идёт сутками, а не
  /// клетками календаря), тогда виджет показывает присланное число.
  Future<void> _saveDaysStartMs(String g, DateTime? start, CounterPauses pauses) =>
      _saveClock('days_$g', start != null && start.isAfter(DateTime.now()) ? null : start, pauses);

  /// Часы счётчика для виджета: `start_ms` — от чего считать (законченные паузы
  /// уже вычтены), `frozen_ms` — день, на котором счёт стоит, 0 — идёт.
  /// Настоящую дату начала виджет берёт из готовой подписи.
  Future<void> _saveClock(String prefix, DateTime? start, CounterPauses pauses,
      {String startKey = 'start_ms'}) async {
    final frozen = start == null ? null : pauses.frozenAt(start, DateTime.now());
    await HomeWidget.saveWidgetData<String>('${prefix}_$startKey',
        '${start == null ? 0 : pauses.countStart(start).millisecondsSinceEpoch}');
    await HomeWidget.saveWidgetData<String>(
        '${prefix}_frozen_ms', '${frozen?.millisecondsSinceEpoch ?? 0}');
  }

  static const _daysPhotosEnabledKey = 'days_widget_photos_enabled';

  /// Ключ состояния тумблера. У человека бывает несколько пар, а виджет
  /// «Дни вместе» у каждой свой: общий ключ показывал в одной паре положение,
  /// выставленное в другой. Старый общий ключ остаётся запасным ответом, чтобы
  /// у тех, кто уже включил фото, тумблер не сбросился.
  String _daysPhotosKeyFor(String groupId) =>
      '${_daysPhotosEnabledKey}_${groupId.isEmpty ? 'solo' : groupId}';

  /// Включены ли свои фото пары на виджете «Дни вместе» (локальный кэш состояния).
  Future<bool> isDaysCounterPhotosEnabled({String groupId = ''}) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_daysPhotosKeyFor(groupId)) ??
        prefs.getBool(_daysPhotosEnabledKey) ??
        false;
  }

  /// Включает/выключает показ фото пары на виджете «Дни вместе».
  ///
  /// При включении кэширует обе аватарки в локальные файлы и пишет их пути +
  /// флаг `days_${g}_use_photos`. Нативный виджет читает их и рисует кружочки
  /// вместо нарисованной пары. Если хотя бы одной аватарки нет — откатываемся
  /// на рисунок (use_photos='0').
  ///
  /// Возвращает, что получилось на самом деле. Раньше метод молчал, а состояние
  /// тумблера писалось по запросу: аватарки не скачались — на столе оставался
  /// рисунок, а в приложении тумблер стоял «включено». Жалоба звучала как
  /// «функция замены на аватарки не работает, переключатель не отключается»
  /// (01.09.2026).
  Future<bool> setDaysCounterPhotos({
    required String groupId,
    required bool enabled,
    required String myAvatarUrl,
    required String partnerAvatarUrl,
  }) async {
    final g = groupId.isEmpty ? 'solo' : groupId;
    try {
      final prefs = await SharedPreferences.getInstance();

      String myPath = '';
      String partnerPath = '';
      if (enabled) {
        // Ждём аватарки не дольше полуминуты: по медленной сети ожидание
        // затягивалось, а экран всё это время держал тумблер заблокированным.
        myPath = await _cachePhotoFromUrl(myAvatarUrl, 'days_avatar_my_$g',
                maxSide: 400)
            .timeout(const Duration(seconds: 30), onTimeout: () => '');
        partnerPath = await _cachePhotoFromUrl(
                partnerAvatarUrl, 'days_avatar_partner_$g',
                maxSide: 400)
            .timeout(const Duration(seconds: 30), onTimeout: () => '');
      }
      // Включаем только когда обе аватарки реально закэшировались.
      final usePhotos = daysPhotosApplied(
        requested: enabled,
        myPath: myPath,
        partnerPath: partnerPath,
      );
      // Запоминаем ФАКТ, а не просьбу: иначе тумблер обещает фото, которых на
      // рабочем столе нет.
      await prefs.setBool(_daysPhotosKeyFor(groupId), usePhotos);
      await prefs.setBool(_daysPhotosEnabledKey, usePhotos);

      await HomeWidget.saveWidgetData<String>(
        'days_${g}_use_photos',
        usePhotos ? '1' : '0',
      );
      await HomeWidget.saveWidgetData<String>('days_${g}_my_avatar_path', myPath);
      await HomeWidget.saveWidgetData<String>(
        'days_${g}_partner_avatar_path',
        partnerPath,
      );
      await HomeWidget.saveWidgetData<String>('days_counter_latest_group', g);
      await WidgetUpdates.update(
        name: 'DaysCounterWidgetProvider',
        androidName: 'DaysCounterWidgetProvider',
      );
      debugPrint(
        'HomeWidgetService.setDaysCounterPhotos: enabled=$enabled usePhotos=$usePhotos group=$g',
      );
      return usePhotos;
    } catch (e) {
      debugPrint('HomeWidgetService.setDaysCounterPhotos failed: $e');
      return false;
    }
  }

  // ════════════════════════════════════════════════════════════════════════
  //  1b. ОГОНЁК ПАРЫ  (серия дней подряд)
  // ════════════════════════════════════════════════════════════════════════

  /// Синхронизирует виджет «Огонёк пары» — сколько дней подряд пара заходила.
  ///
  /// [streakDays]     — текущая серия (дней подряд).
  /// [recordStreak]   — рекорд серии (для подписи «Рекорд: N»).
  /// [lastOpenedDate] — дата последнего совместного захода «YYYY-MM-DD».
  ///   По ней нативный виджет сам решает, «горит» серия или потухла, поэтому
  ///   счётчик корректно обнуляется даже без открытия приложения.
  Future<void> syncStreak({
    required int streakDays,
    int recordStreak = 0,
    String lastOpenedDate = '',
  }) async {
    try {
      await HomeWidget.saveWidgetData<String>(
        'streak_days',
        streakDays.toString(),
      );
      await HomeWidget.saveWidgetData<String>(
        'streak_record',
        recordStreak.toString(),
      );
      await HomeWidget.saveWidgetData<String>(
        'streak_last_date',
        lastOpenedDate,
      );
      await WidgetUpdates.update(
        name: 'StreakWidgetProvider',
        androidName: 'StreakWidgetProvider',
      );
      debugPrint(
        'HomeWidgetService: streak synced — $streakDays days '
        '(record=$recordStreak, last=$lastOpenedDate)',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncStreak failed: $e');
    }
  }

  // ════════════════════════════════════════════════════════════════════════
  //  2. ТАЙМЕР / ОБРАТНЫЙ ОТСЧЁТ
  // ════════════════════════════════════════════════════════════════════════

  /// Синхронизирует данные выбранного таймера.
  ///
  /// Передаётся [TimerItem] — текущий дефолтный или выбранный таймер.
  /// [groupId] — идентификатор группы (обязательный).
  Future<void> syncTimer(
    TimerItem timer, {
    required String groupId,
    bool? isRomantic,
    int? themeIndex,
  }) async {
    try {
      // Solo mode uses 'solo' as sentinel so Kotlin WidgetGroupHelper
      // gets a non-empty latest_group and can find the data.
      final g = groupId.isEmpty ? 'solo' : groupId;
      debugPrint(
        'HomeWidgetService.syncTimer: START title=${timer.title} startMs=${timer.startDate.millisecondsSinceEpoch} group=$g',
      );
      // Если вызов не передал тему/романтичность (напр. синк из TimerService по
      // серии/дате) — берём ПОСЛЕДНИЕ известные, чтобы не сбрасывать активную
      // тему лепесткового виджета на дефолт.
      final romantic = isRomantic ?? _lastIsRomantic;
      final theme = themeIndex ?? _lastThemeIndex;
      _lastIsRomantic = romantic;
      _lastThemeIndex = theme;

      await HomeWidget.saveWidgetData<String>('timer_${g}_title', timer.title);
      await HomeWidget.saveWidgetData<String>(
        'timer_${g}_days',
        timer.daysElapsed.toString(),
      );
      await HomeWidget.saveWidgetData<String>(
        'timer_${g}_is_countdown',
        timer.isCountdown ? '1' : '0',
      );
      await HomeWidget.saveWidgetData<String>(
        'timer_${g}_date',
        timer.formattedStartDate,
      );
      // Дата старта в мс — нужна PetalTimerWidgetProvider для вычисления лепестков
      await _saveClock('timer_$g', timer.dialStart(DateTime.now()), timer.activePauses);
      // Флаг темы: 1 = романтическая (сердце/розовый), 0 = нейтральная (звезда/жёлтый)
      await HomeWidget.saveWidgetData<String>(
        'timer_${g}_is_romantic',
        romantic ? '1' : '0',
      );
      // Индекс темы приложения (0=pink,1=purple,2=blue,3=orange,4=green) для лепесткового виджета
      await HomeWidget.saveWidgetData<String>(
        'timer_${g}_petal_theme',
        theme.toString(),
      );
      // Точные цвета активной темы (fg = акцент/primary, bg = фон лепестков),
      // чтобы ЛЮБАЯ из 20 тем совпадала с приложением, а не схлопывалась в
      // 5-цветную натив-палитру по индексу.
      final pt = AppThemes.byIndex(theme);
      String petalHex(int argb) =>
          '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
      await HomeWidget.saveWidgetData<String>(
        'timer_${g}_petal_bg',
        petalHex(pt.timerDialBackground.value),
      );
      await HomeWidget.saveWidgetData<String>(
        'timer_${g}_petal_fg',
        petalHex(pt.primary.value),
      );
      // Подписи лепестков отдаём готовыми: нативная сторона живёт без Flutter и
      // до `locale_service` не дотягивается, поэтому «лет / мес / дн / ч / мин /
      // сек» были зашиты по-русски и оставались русскими даже когда всё
      // приложение на английском (жалоба 14.08.2026: «некоторые слова + ч, мин
      // на виджете с лепестком таймером на русском, когда само приложение на
      // англ»). Порядок фиксированный, разделитель — вертикальная черта.
      await HomeWidget.saveWidgetData<String>(
        'timer_${g}_petal_labels',
        [
          LocaleService.current.yearsLabel,
          LocaleService.current.monthsShortLabel,
          LocaleService.current.daysShortLabel,
          LocaleService.current.hoursLabel,
          LocaleService.current.minLabel,
          LocaleService.current.secLabel,
        ].join('|'),
      );
      // Save latest group for fallback binding (use 'solo' sentinel for solo mode)
      await HomeWidget.saveWidgetData<String>('timer_latest_group', g);
      await HomeWidget.saveWidgetData<String>('petal_timer_latest_group', g);
      await WidgetUpdates.update(
        name: 'TimerWidgetProvider',
        androidName: 'TimerWidgetProvider',
      );
      await WidgetUpdates.update(
        name: 'PetalTimerWidgetProvider',
        androidName: 'PetalTimerWidgetProvider',
      );
      debugPrint(
        'HomeWidgetService: timer synced — ${timer.title}, days=${timer.daysElapsed}, startMs=${timer.startDate.millisecondsSinceEpoch}, group=$g',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncTimer failed: $e');
    }
  }

  /// Синхронизирует Timer-виджет И Days Counter одним вызовом.
  /// Вызывается из TimerService._syncWidgetTimer, чтобы оба виджета
  /// Данные виджета «Вместе» (новый каталог).
  ///
  /// Дни берём из АКТИВНОГО таймера — того же, что показывает круг на главной,
  /// а не от даты регистрации пары в приложении.
  /// Дорожка вех для виджета «Вместе»: готовые строки, натив ничего не считает.
  ///
  /// Склонения и слово «через» жили в Kotlin по-русски, и немец читал русский
  /// текст. Правило прежнее: приложение собирает фразу, натив её печатает.
  Future<void> _saveTrack(
    String g,
    DateTime? start,
    DateTime? anniversaryDate,
    CounterPauses pauses,
  ) async {
    if (start == null) return;
    final s = LocaleService.current;
    final now = DateTime.now();
    // Сотни дней — по счёту с паузами, годовщина — в свою дату.
    final track = milestoneTrack(
      start: pauses.countFrom(start, now),
      today: now,
      anniversary: anniversaryDate ?? start,
    );
    final l = trackLabels(track, s, s.dayLogDate);
    final pairs = <String, String>{
      'days_label': s.tgDaysTogetherCaption(track.days),
      'mile_percent': '${track.percent}',
      'mile_prev_title': l.previousTitle,
      'mile_prev_sub': l.previousSub,
      'mile_today_title': l.todayTitle,
      'mile_today_sub': l.todaySub,
      'mile_next_title': l.nextTitle,
      'mile_next_sub': l.nextSub,
      'mile_anni_title': l.anniversaryTitle,
      'mile_anni_sub': l.anniversarySub,
    };
    for (final e in pairs.entries) {
      await HomeWidget.saveWidgetData<String>('together_${g}_${e.key}', e.value);
    }
  }

  Future<void> syncTogether({
    required String groupId,
    required int days,
    required String startDate,
    /// Дата начала. Расширение считает дни от неё само, поэтому «Вместе» и
    /// его собрат на экране блокировки не застывают, пока приложение закрыто.
    DateTime? start,
    String myInitial = '',
    String partnerInitial = '',
    String names = '',
    String anniversary = '',
    String myAvatarUrl = '',
    String partnerAvatarUrl = '',

    /// Своя дата из профиля: люди празднуют знакомство, а не день, когда
    /// пара сошлась в приложении.
    DateTime? anniversaryDate,
    required CounterPauses pauses,
  }) async {
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;
      await HomeWidget.saveWidgetData<String>('together_${g}_days', '$days');
      await _saveTrack(g, start, anniversaryDate, pauses);
      await HomeWidget.saveWidgetData<String>('together_${g}_start_date', startDate);
      // Число выше остаётся для сборок расширения постарше; свежие считают
      // дни сами — от этой метки, каждый день, без приложения.
      if (start != null) await _saveClock('together_$g', start, pauses);

      // Настоящие аватарки для размера 2×2. Кружок с инициалом остаётся
      // фолбэком: пути пустые — виджет рисует букву, как в хендофе.
      if (myAvatarUrl.isNotEmpty || partnerAvatarUrl.isNotEmpty) {
        final myPath = myAvatarUrl.isEmpty
            ? ''
            : await _cachePhotoFromUrl(myAvatarUrl, 'together_avatar_my_$g',
                maxSide: 400);
        final partnerPath = partnerAvatarUrl.isEmpty
            ? ''
            : await _cachePhotoFromUrl(
                partnerAvatarUrl, 'together_avatar_partner_$g',
                maxSide: 400);
        await HomeWidget.saveWidgetData<String>(
            'together_${g}_my_avatar_path', myPath);
        await HomeWidget.saveWidgetData<String>(
            'together_${g}_partner_avatar_path', partnerPath);
      }
      if (myInitial.isNotEmpty) {
        await HomeWidget.saveWidgetData<String>('together_${g}_my_initial', myInitial);
        _cachedMyInitial = myInitial;
      }
      if (partnerInitial.isNotEmpty) {
        await HomeWidget.saveWidgetData<String>(
            'together_${g}_partner_initial', partnerInitial);
        _cachedPartnerInitial = partnerInitial;
      }
      if (names.isNotEmpty) {
        await HomeWidget.saveWidgetData<String>('together_${g}_names', names);
        _cachedCoupleNames = names;
      }
      if (anniversary.isNotEmpty) {
        await HomeWidget.saveWidgetData<String>(
            'together_${g}_anniversary', anniversary);
      }
      await HomeWidget.saveWidgetData<String>('together_latest_group', g);
      // Размеров три и провайдера три — будим каждый, иначе обновится только
      // тот виджет, что стоит на рабочем столе в «основном» размере.
      for (final n in const ['TogetherWidget2x2Provider',
          'TogetherWidget4x2Provider', 'TogetherWidget4x4Provider']) {
        await WidgetUpdates.update(
          name: n,
          androidName: n,
          qualifiedAndroidName: 'com.togetherly.love.$n',
        );
      }
      // Те же числа стоят на экране блокировки iPhone.
      await _reloadLockWidget('LockDaysWidget');
    } catch (e) {
      debugPrint('HomeWidgetService.syncTogether failed: $e');
    }
  }

  /// Разбудить виджет экрана блокировки.
  ///
  /// Он читает те же ключи App Group, что и собрат на рабочем столе, но
  /// перерисуется, только когда система получит `reloadTimelines(ofKind:)` —
  /// то есть когда его позовут по имени. Пока звали лишь домашние kind,
  /// экран блокировки жил на расписании провайдера и показывал вчерашние
  /// числа (жалоба 19.08.2026). На Android таких виджетов нет вовсе, поэтому
  /// зовём только на iPhone.
  Future<void> _reloadLockWidget(String kind) async {
    if (!Platform.isIOS) return;
    try {
      await WidgetUpdates.update(name: kind);
    } catch (e) {
      debugPrint('HomeWidgetService: $kind не обновился: $e');
    }
  }

  /// Данные виджетов «Кольцо года» и «Календарь лет» (новый каталог).
  ///
  /// Оба показывают одну и ту же разметку совместного времени, поэтому и
  /// кладутся одним вызовом: разъехавшиеся кольцо и сетка на соседних
  /// виджетах видно сразу.
  ///
  /// Сами дни, месяцы и доля кольца сюда НЕ пишутся: их считает нативный
  /// `YearMath` от даты начала, иначе счётчик застывал бы до следующего
  /// открытия приложения. Отсюда уходит только то, что само по себе не
  /// меняется — дата начала и счётчик воспоминаний.
  ///
  /// [start] — дата начала; null означает, что пара её не задала, и виджеты
  /// показывают просьбу указать дату вместо нулей.
  Future<void> syncYearWidgets({
    required String groupId,
    required DateTime? start,
    required int memoriesCount,
    required CounterPauses pauses,
    String startDateLabel = '',
    String anniversaryLabel = '',
  }) async {
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;

      Future<void> put(String key, String value) async {
        await HomeWidget.saveWidgetData<String>('ring_${g}_$key', value);
        await HomeWidget.saveWidgetData<String>('grid_${g}_$key', value);
      }

      // Здесь `start_ms` — настоящая дата: кольцо и годовщина идут от неё, а
      // дни и месяцы — от `count_ms`.
      await put('start_ms', '${start?.millisecondsSinceEpoch ?? 0}');
      for (final w in const ['ring', 'grid']) {
        await _saveClock('${w}_$g', start, pauses, startKey: 'count_ms');
      }
      await put('memories', '$memoriesCount');
      await put('start_date', startDateLabel);

      await HomeWidget.saveWidgetData<String>('year_ring_latest_group', g);
      await HomeWidget.saveWidgetData<String>('year_grid_latest_group', g);

      // Размер — отдельный провайдер, будим каждый: иначе обновится только
      // тот виджет, что стоит на рабочем столе.
      for (final n in const [
        'YearRingWidget2x2Provider',
        'YearRingWidget4x2Provider',
        'YearGridWidget2x2Provider',
        'YearGridWidget4x2Provider',
      ]) {
        await WidgetUpdates.update(
          name: n,
          androidName: n,
          qualifiedAndroidName: 'com.togetherly.love.$n',
        );
      }
    } catch (e) {
      debugPrint('HomeWidgetService.syncYearWidgets failed: $e');
    }
  }

  /// Данные виджета «Скучаю» (новый каталог).
  /// Данные виджета «Настроение» из нового каталога.
  ///
  /// [week] — семь пар «моё/партнёра» в процентах высоты столбика, от
  /// понедельника к воскресенью; -1 означает «в этот день никто не отмечался»,
  /// и столбик не рисуется вовсе. Строкой, потому что `home_widget` умеет
  /// класть только скаляры.
  Future<void> syncMoodTiles({
    required String groupId,
    String myLabel = '',
    String myMoodId = '',
    String partnerLabel = '',
    String partnerName = '',
    List<List<int>> week = const [],
    int matchedDays = 0,
  }) async {
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;
      await HomeWidget.saveWidgetData<String>('tgmood_${g}_my_label', myLabel);
      await HomeWidget.saveWidgetData<String>('tgmood_${g}_my_id', myMoodId);
      await HomeWidget.saveWidgetData<String>(
          'tgmood_${g}_partner_label', partnerLabel);
      await HomeWidget.saveWidgetData<String>(
          'tgmood_${g}_partner_name', partnerName);
      await HomeWidget.saveWidgetData<String>(
        'tgmood_${g}_week',
        week.map((d) => '${d.first}/${d.last}').join(','),
      );
      await HomeWidget.saveWidgetData<String>(
          'tgmood_${g}_matched', '$matchedDays');
      await HomeWidget.saveWidgetData<String>('tgmood_latest_group', g);

      for (final n in const ['MoodTilesWidget2x2Provider',
          'MoodTilesWidget4x2Provider']) {
        await WidgetUpdates.update(
          name: n,
          androidName: n,
          qualifiedAndroidName: 'com.togetherly.love.$n',
        );
      }
      await _reloadLockWidget('LockMoodWidget');
    } catch (e) {
      debugPrint('HomeWidgetService.syncMoodTiles failed: $e');
    }
  }

  /// Записывает настроение, выбранное кнопкой на виджете.
  ///
  /// Виджет подсвечивает выбор сразу по тапу, поэтому здесь остаётся запись в
  /// календарь. Отметка `pending_mood` снимается только после успеха: если
  /// движок не поднялся или сервер недоступен, приложение допишет при
  /// следующем запуске (см. [flushPendingMood]).
  Future<void> applyMoodFromWidget({
    required String groupId,
    required String moodId,
  }) async {
    final g = groupId.isEmpty ? 'solo' : groupId;
    if (g == 'solo') return;
    try {
      final option = MoodOption.byId(moodId);
      if (option == null) return;
      final saved = await MoodRepository().add(
        groupId: g,
        moodId: option.id,
        imagePath: option.imagePath,
        label: option.label,
        timestamp: DateTime.now(),
      );
      if (saved == null) return;

      await HomeWidget.saveWidgetData<String>('tgmood_${g}_pending_mood', '');
      // Нажатие по виджету поднимает фоновый движок без профиля: пол берём
      // из того, что приложение записало для виджета дней.
      final gender = cachedMyGender.isNotEmpty
          ? cachedMyGender
          : await HomeWidget.getWidgetData<String>('days_${g}_my_gender') ?? '';
      await HomeWidget.saveWidgetData<String>(
          'tgmood_${g}_my_label', option.localizedLabelFor(gender));
      await HomeWidget.saveWidgetData<String>('tgmood_${g}_my_id', option.id);
      for (final n in const ['MoodTilesWidget2x2Provider',
          'MoodTilesWidget4x2Provider']) {
        await WidgetUpdates.update(
          name: n,
          androidName: n,
          qualifiedAndroidName: 'com.togetherly.love.$n',
        );
      }
    } catch (e) {
      debugPrint('HomeWidgetService.applyMoodFromWidget failed: $e');
    }
  }

  /// Дописывает настроение, отмеченное на виджете, если та запись не дошла.
  Future<void> flushPendingMood(String groupId) async {
    final g = groupId.isEmpty ? 'solo' : groupId;
    if (g == 'solo') return;
    try {
      final pending =
          await HomeWidget.getWidgetData<String>('tgmood_${g}_pending_mood') ?? '';
      if (pending.isEmpty) return;
      await applyMoodFromWidget(groupId: g, moodId: pending);
    } catch (e) {
      debugPrint('HomeWidgetService.flushPendingMood failed: $e');
    }
  }

  /// Данные виджета «До встречи»: ближайшие обратные отсчёты пары.
  ///
  /// В виджет уходят сами события с их моментом ([CountdownEvent]), а дни,
  /// часы и минуты натив считает по своим часам — правило [countdownAt].
  /// Готовые числа пишутся рядом только для первой отрисовки: пока их писал
  /// один экран «Виджеты», они застывали, и виджет приходилось ставить
  /// заново (обращение 197).
  Future<void> syncCountdownEvents({
    required String groupId,
    required List<CountdownEvent> events,
    DateTime? from,
  }) async {
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;
      final fromMs = from?.millisecondsSinceEpoch ?? 0;
      final tick = countdownAt(
        events,
        nowMs: DateTime.now().millisecondsSinceEpoch,
        fromMs: fromMs,
      );
      await HomeWidget.saveWidgetData<String>(
          'tgcd_${g}_events', encodeCountdownEvents(events));
      await HomeWidget.saveWidgetData<String>('tgcd_${g}_from_ms', '$fromMs');
      await HomeWidget.saveWidgetData<String>(
          'tgcd_${g}_title', tick?.event.title ?? '');
      await HomeWidget.saveWidgetData<String>(
          'tgcd_${g}_date', tick?.event.dateLabel ?? '');
      await HomeWidget.saveWidgetData<String>('tgcd_${g}_days', '${tick?.days ?? 0}');
      await HomeWidget.saveWidgetData<String>('tgcd_${g}_hours', '${tick?.hours ?? 0}');
      await HomeWidget.saveWidgetData<String>(
          'tgcd_${g}_minutes', '${tick?.minutes ?? 0}');
      await HomeWidget.saveWidgetData<String>(
          'tgcd_${g}_percent', '${tick?.percent ?? 0}');
      await HomeWidget.saveWidgetData<String>('tgcd_latest_group', g);

      for (final n in const ['CountdownWidget2x2Provider',
          'CountdownWidget4x2Provider']) {
        await WidgetUpdates.update(
          name: n,
          androidName: n,
          qualifiedAndroidName: 'com.togetherly.love.$n',
        );
      }
    } catch (e) {
      debugPrint('HomeWidgetService.syncCountdownEvents failed: $e');
    }
  }

  Future<void> syncMiss({
    required String groupId,
    required int myCount,
    required int partnerCount,
    String partnerName = '',
    String partnerInitial = '',
    String lastTime = '',
    bool sentToday = false,
    String partnerAvatarUrl = '',
  }) async {
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;
      await HomeWidget.saveWidgetData<String>('miss_${g}_my_count', '$myCount');
      // Фотография партнёра для полоски 4×1; пусто — останется кружок с буквой.
      if (partnerAvatarUrl.isNotEmpty) {
        final path =
            await _cachePhotoFromUrl(partnerAvatarUrl, 'miss_avatar_partner_$g');
        await HomeWidget.saveWidgetData<String>(
            'miss_${g}_partner_avatar_path', path);
      }
      await HomeWidget.saveWidgetData<String>(
          'miss_${g}_partner_count', '$partnerCount');
      await HomeWidget.saveWidgetData<String>('miss_${g}_partner_name', partnerName);
      await HomeWidget.saveWidgetData<String>(
          'miss_${g}_partner_initial', partnerInitial);
      await HomeWidget.saveWidgetData<String>('miss_${g}_last_time', lastTime);
      await HomeWidget.saveWidgetData<String>(
          'miss_${g}_sent_today', sentToday ? '1' : '0');

      // Слова собирает приложение: «Скучаю», «Отправлено» и «последний раз
      // в 20:41» лежали в Kotlin и Swift по-русски, и немец читал русский.
      // Числа — тоже: у пары их бывает пять знаков, и виджет обязан знать,
      // как их сократить (см. models/miss_widget_spec.dart).
      final s = LocaleService.current;
      final texts = <String, String>{
        'my_text': missCountText(myCount),
        'partner_text': missCountText(partnerCount),
        'me_label': s.tgMissMe,
        'send_label': sentToday ? s.tgMissSent : s.tgMissTitle,
        'when_label': sentToday
            ? s.tgMissJustNow
            : lastTime.isEmpty
                ? ''
                : s.tgMissLastAt.replaceAll('{time}', lastTime),
        'today_label': s.tgMissToday,
      };
      for (final e in texts.entries) {
        await HomeWidget.saveWidgetData<String>('miss_${g}_${e.key}', e.value);
      }
      await HomeWidget.saveWidgetData<String>('miss_latest_group', g);
      for (final n in const ['MissWidget2x2Provider',
          'MissWidget4x2Provider', 'MissWidget4x1Provider']) {
        await WidgetUpdates.update(
          name: n,
          androidName: n,
          qualifiedAndroidName: 'com.togetherly.love.$n',
        );
      }
      await _reloadLockWidget('LockMissWidget');
    } catch (e) {
      debugPrint('HomeWidgetService.syncMiss failed: $e');
    }
  }

  // ── Заметка на двоих ─────────────────────────────────────────────────────

  /// Кладёт заметку на листики рабочего стола.
  ///
  /// Заметка общая: у каждого своя запись `widget_data`, а виджет показывает
  /// свежую из двух. Так правка партнёра не затирается моей и наоборот —
  /// последнее слово за тем, кто писал позже.
  Future<void> syncNote({
    required String groupId,
    required String text,
    required String author,
    required String time,
    String myName = '',
  }) async {
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;
      await HomeWidget.saveWidgetData<String>('note_${g}_text', text);
      await HomeWidget.saveWidgetData<String>('note_${g}_author', author);
      await HomeWidget.saveWidgetData<String>('note_${g}_time', time);
      await HomeWidget.saveWidgetData<String>('note_${g}_my_name', myName);
      await HomeWidget.saveWidgetData<String>('note_my_name', myName);
      await HomeWidget.saveWidgetData<String>('note_latest_group', g);
      await _updateNoteWidgets();
    } catch (e) {
      debugPrint('HomeWidgetService.syncNote failed: $e');
    }
  }

  /// Свежая заметка пары с сервера — в хранилище виджетов и на листики.
  ///
  /// Зовут её событие карточки партнёра и лист правки: иначе текст партнёра
  /// доезжал только с полной синхронизацией на входе в приложение (TOG-13).
  Future<void> refreshNote(String groupId) => _syncNoteFromCloud(groupId);

  /// Тянет заметку из облака и раскладывает по листикам.
  Future<void> _syncNoteFromCloud(String groupId) async {
    if (groupId.isEmpty || groupId == 'solo') return;
    Future<void>? doing;
    try {
      final uid = PocketBaseService().userId ?? '';
      if (uid.isEmpty) return;
      // Сперва своя неотправленная: иначе прежняя с сервера легла бы поверх.
      final clear = await flushPendingNote(groupId);
      final records = await _widgetRows(groupId);
      // «Чем заняты» читает те же записи: отдаём их, чтобы не ходить на
      // сервер второй раз. Заметка синхронизируется и в приложении, и в фоне,
      // поэтому виджет занятий обновляется там же. Идёт рядом с заметкой, а
      // дожидаемся его в конце: тихий пуш гасит движок сразу после ответа, и
      // недокачанный кадр партнёра так и не попал бы на рабочий стол.
      unawaited(DayCardWidgetService.instance.sync(groupId).catchError((Object _) {}));
      doing = DoingService.instance.sync(groupId, records: records).catchError((Object e) {
        debugPrint('HomeWidgetService: «Чем заняты» не синхронизировался — $e');
      });
      if (!clear) return;
      final note = latestNote(records.map((r) => r.data));
      final me = PbAuthService().currentProfile();
      var myName = (me?['displayName'] as String?) ?? '';
      if (myName.isEmpty) {
        // В фоне профиля нет: берём имя, записанное прошлой синхронизацией,
        // иначе листик перестал бы узнавать свою заметку.
        myName =
            await HomeWidget.getWidgetData<String>('note_${groupId}_my_name') ??
                '';
      }
      if (note == null) {
        await syncNote(
          groupId: groupId, text: '', author: '', time: '', myName: myName);
        return;
      }
      final hh = note.at.hour.toString().padLeft(2, '0');
      final mm = note.at.minute.toString().padLeft(2, '0');
      await syncNote(
        groupId: groupId,
        text: note.text,
        author: note.author,
        time: '$hh:$mm',
        myName: myName,
      );
    } catch (e) {
      debugPrint('HomeWidgetService._syncNoteFromCloud failed: $e');
    } finally {
      await doing;
    }
  }

  late final WidgetNoteOutbox _noteOutbox = WidgetNoteOutbox(
    read: (key) => HomeWidget.getWidgetData<String>(key),
    write: (key, value) => HomeWidget.saveWidgetData<String>(key, value),
    send: _sendNote,
  );

  Future<bool> _sendNote(String groupId, Map<String, dynamic> note) async {
    final uid = PocketBaseService().userId ?? '';
    if (uid.isEmpty) return false;
    return PbDataService().editWidgetData(groupId, uid, (data) => {...data, 'note': note});
  }

  /// Досылает заметку с рабочего стола, если она не ушла сразу. true —
  /// неотправленного не осталось.
  Future<bool> flushPendingNote(String groupId) async {
    if (groupId.isEmpty || groupId == 'solo') return true;
    try {
      return await _noteOutbox.flush(groupId);
    } catch (e) {
      debugPrint('HomeWidgetService.flushPendingNote failed: $e');
      return false;
    }
  }

  /// Сохраняет заметку: сразу на листик и в очередь, потом на сервер. Сети нет
  /// или процесс погасили — заметка остаётся в очереди и уйдёт при следующем
  /// открытии (см. [WidgetNoteOutbox]).
  Future<void> saveNoteFromWidget({
    required String groupId,
    required String text,
  }) async {
    if (groupId.isEmpty || groupId == 'solo') return;
    if ((PocketBaseService().userId ?? '').isEmpty) return;

    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final me = PbAuthService().currentProfile();
    var myName = (me?['displayName'] as String?) ?? '';
    if (myName.isEmpty) {
      myName = await HomeWidget.getWidgetData<String>('note_${groupId}_my_name') ?? '';
    }

    await _noteOutbox.put(groupId, text: text, author: myName, atMs: now.millisecondsSinceEpoch);
    await syncNote(
      groupId: groupId,
      text: text,
      author: myName,
      time: '$hh:$mm',
      myName: myName,
    );
    await flushPendingNote(groupId);
  }

  /// Достаёт свежую заметку из данных обоих участников.
  ///
  /// Возвращает null, если её нет ни у кого: тогда листик остаётся с
  /// приглашением написать.
  ({String text, String author, DateTime at})? latestNote(
      Iterable<Map<String, dynamic>> widgetDataRecords) {
    ({String text, String author, DateTime at})? best;
    for (final rec in widgetDataRecords) {
      final data = rec['data'];
      if (data is! Map) continue;
      final note = data['note'];
      if (note is! Map) continue;
      final text = (note['text'] ?? '').toString();
      if (text.isEmpty) continue;
      final at = DateTime.fromMillisecondsSinceEpoch(
          (note['at'] as num?)?.toInt() ?? 0);
      if (best == null || at.isAfter(best.at)) {
        best = (text: text, author: (note['author'] ?? '').toString(), at: at);
      }
    }
    return best;
  }

  Future<void> _updateNoteWidgets() async {
    for (final n in const [
      'NoteWidget2x2Provider',
      'NoteWidget4x2Provider',
      'NoteWidget4x4Provider',
    ]) {
      await WidgetUpdates.update(
        name: n,
        androidName: n,
        qualifiedAndroidName: 'com.togetherly.love.$n',
      );
    }
  }

  /// Отметка после отправки прямо с рабочего стола: свой счётчик +1, состояние
  /// «отправлено» и время. Приложение при этом может быть закрыто, поэтому
  /// читаем прежние значения из данных виджета.
  /// Досылает «скучаю», о котором виджет отчитался, а сервер не услышал.
  ///
  /// Виджет переводит карточку в «отправлено» сразу по тапу — иначе кнопка
  /// кажется мёртвой, пока поднимается фоновый движок и переподключается
  /// PocketBase. Если та отправка не дошла (движок не стартовал, сессия
  /// протухла, не было сети), остаётся отметка `pending_send`, и приложение
  /// закрывает долг при первом же запуске. Без этого виджет говорил
  /// «отправлено», а счётчик в приложении не двигался.
  Future<void> flushPendingMiss(String groupId) async {
    final g = groupId.isEmpty ? 'solo' : groupId;
    if (g == 'solo') return;
    try {
      final pending =
          await HomeWidget.getWidgetData<String>('miss_${g}_pending_send');
      if (pending != '1') return;

      final uid = PocketBaseService().userId ?? '';
      if (uid.isEmpty) return;

      final ok = await PbDataService().incrementMissYou(g, uid, vibe: 'miss_you');
      if (!ok) return;

      await HomeWidget.saveWidgetData<String>('miss_${g}_pending_send', '0');
      debugPrint('HomeWidgetService.flushPendingMiss: досланo для $g');
    } catch (e) {
      // Не вышло — отметка остаётся, попробуем в следующий раз.
      debugPrint('HomeWidgetService.flushPendingMiss failed: $e');
    }
  }

  /// [alreadyCounted] — нативный виджет уже прибавил себе счётчик ради
  /// мгновенного отклика на тап; тогда здесь остаётся только пометить отправку.
  Future<void> markMissSentFromWidget(
    String groupId, {
    bool alreadyCounted = false,
  }) async {
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;
      final prev =
          await HomeWidget.getWidgetData<String>('miss_${g}_my_count') ?? '0';
      final next = (int.tryParse(prev) ?? 0) + (alreadyCounted ? 0 : 1);
      final now = DateTime.now();
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      await HomeWidget.saveWidgetData<String>('miss_${g}_my_count', '$next');
      await HomeWidget.saveWidgetData<String>('miss_${g}_sent_today', '1');
      await HomeWidget.saveWidgetData<String>('miss_${g}_last_time', '$hh:$mm');
      for (final n in const ['MissWidget2x2Provider',
          'MissWidget4x2Provider', 'MissWidget4x1Provider']) {
        await WidgetUpdates.update(
          name: n,
          androidName: n,
          qualifiedAndroidName: 'com.togetherly.love.$n',
        );
      }
    } catch (e) {
      debugPrint('HomeWidgetService.markMissSentFromWidget failed: $e');
    }
  }

  String _cachedMyInitial = '';
  String _cachedPartnerInitial = '';
  String _cachedCoupleNames = '';

  /// всегда обновлялись вместе при любом изменении активного таймера.
  Future<void> syncTimerAndDays(TimerItem timer, {required String groupId}) async {
    await syncTimer(timer, groupId: groupId);
    // Days Counter: обновляем дни, дату И гендерные данные из кеша,
    // чтобы картинка пары всегда соответствовала полу пользователей.
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;
      await HomeWidget.saveWidgetData<String>(
        'days_${g}_count',
        timer.daysElapsed.abs().toString(),
      );
      await HomeWidget.saveWidgetData<String>(
        'days_${g}_start_date',
        _formatDate(timer.startDate),
      );
      await _saveDaysStartMs(g, timer.isCountdown ? null : timer.startDate, timer.activePauses);
      // Пол из кэша, и ПУСТЫМ не затираем. Кэш заполняет `syncAllBoundWidgets`,
      // а этот метод зовётся и раньше — на холодном старте в ключи уходила
      // пустая строка. Для натива она значащая: не `female` и не `male`, значит
      // «парень и девушка», и пара из двух девушек видела на экране мальчика.
      // На Android это правил следующий фоновый проход, на iPhone фонового
      // обновления нет вовсе — пустота доживала до перезапуска приложения.
      if (shouldWriteGender(_cachedMyGender)) {
        await HomeWidget.saveWidgetData<String>('days_${g}_my_gender', _cachedMyGender);
      }
      if (shouldWriteGender(_cachedPartnerGender)) {
        await HomeWidget.saveWidgetData<String>(
            'days_${g}_partner_gender', _cachedPartnerGender);
      }
      await HomeWidget.saveWidgetData<String>('days_counter_latest_group', g);
      // «Вместе» из нового каталога считает дни от того же активного таймера,
      // а не от даты, когда пара сошлась в приложении.
      unawaited(syncTogether(
        groupId: groupId,
        days: timer.daysElapsed.abs(),
        startDate: widgetSinceLong(timer.startDate),
        start: timer.startDate,
        pauses: timer.activePauses,
        myInitial: _cachedMyInitial,
        partnerInitial: _cachedPartnerInitial,
        names: _cachedCoupleNames,
      ));
      await WidgetUpdates.update(
        name: 'DaysCounterWidgetProvider',
        androidName: 'DaysCounterWidgetProvider',
      );
      debugPrint(
        'HomeWidgetService.syncTimerAndDays: days=${timer.daysElapsed.abs()} myGender=$_cachedMyGender partnerGender=$_cachedPartnerGender group=$g',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncTimerAndDays days part failed: $e');
    }
  }

  /// Очистить данные таймера в виджете (соло-режим, нет таймеров)
  Future<void> clearTimerWidget() async {
    try {
      // Сбрасываем ключи соло-группы
      await HomeWidget.saveWidgetData<String>('timer_solo_title', '');
      await HomeWidget.saveWidgetData<String>('timer_solo_days', '0');
      await HomeWidget.saveWidgetData<String>('timer_solo_is_countdown', '0');
      await HomeWidget.saveWidgetData<String>('timer_solo_date', '');
      await HomeWidget.saveWidgetData<String>('timer_solo_start_ms', '0');
      await HomeWidget.saveWidgetData<String>('timer_latest_group', 'solo');
      await HomeWidget.saveWidgetData<String>('petal_timer_latest_group', 'solo');
      await WidgetUpdates.update(
        name: 'TimerWidgetProvider',
        androidName: 'TimerWidgetProvider',
      );
      await WidgetUpdates.update(
        name: 'PetalTimerWidgetProvider',
        androidName: 'PetalTimerWidgetProvider',
      );
      debugPrint('HomeWidgetService: timer widget cleared');
    } catch (e) {
      debugPrint('HomeWidgetService.clearTimerWidget failed: $e');
    }
  }

  // ════════════════════════════════════════════════════════════════════════
  //  3. ФОТО ДНЯ  (Memory Lane)
  // ════════════════════════════════════════════════════════════════════════

  Future<void> syncPhotoOfDayCarousel({
    required List<String> photoUrls, // can be network URLs or local file paths
    String authorName = '',
    String authorUid = '',
    int? widgetId,
    String? groupId,
  }) async {
    try {
      final viewerUid = PocketBaseService().userId ?? '';
      final viewerName = (PbAuthService().currentProfile()?['displayName'] as String? ?? '');

      List<String> localPaths = [];
      final dir = await getApplicationSupportDirectory();

      for (int i = 0; i < photoUrls.length; i++) {
        final url = photoUrls[i];
        if (url.startsWith('http') ||
            url.startsWith('gs://') ||
            url.startsWith('sb://') ||
            url.startsWith('pb://')) {
          // pb:// резолвится в http+token внутри _cachePhotoFromUrl и
          // скачивается локально; File(pb://) не существует, поэтому без этой
          // ветки фото не кэшировалось и нативный виджет получал пустой путь.
          final p = await _cachePhotoFromUrl(
            url,
            'photo_day_carousel_${widgetId}_$i',
          );
          if (p.isNotEmpty) localPaths.add(p);
        } else {
          final file = File(url);
          if (file.existsSync()) {
            final suffix = widgetId != null ? '_${widgetId}_$i' : '_$i';
            final target = File('${dir.path}/widget_photo_day$suffix.jpg');
            await file.copy(target.path);
            final readable =
                await _toWidgetReadablePath(target.path, 'photo_day$suffix');
            if (readable.isNotEmpty) localPaths.add(readable);
          }
        }
      }

      final pathsJson = jsonEncode(localPaths);

      // Flutter-side index management.
      // "unlock" rotation is handled entirely by the native alarm
      // (PhotoDayRotationReceiver + ELAPSED_REALTIME_WAKEUP alarm). Flutter must
      // NOT advance for "unlock" here — doing so on every sync causes the photo
      // to cycle rapidly and also shows the wrong initial photo on first setup.
      // Flutter only advances for "time" mode as a backup for when the device is
      // awake and the 15-min alarm fires less precisely than the interval.
      int displayIndex = 0;
      if (widgetId != null && localPaths.length > 1) {
        final prefs = await SharedPreferences.getInstance();
        final indexKey = 'fcidx_$widgetId';
        final storedIndex = prefs.getInt(indexKey) ?? 0;

        final rotationType = await getPhotoDayWidgetRotationType(widgetId);
        if (rotationType == 'time') {
          final tsKey = 'fclts_$widgetId';
          final rotationIntervalMin =
              await getPhotoDayWidgetRotationInterval(widgetId);
          final lastAdvanceMs = prefs.getInt(tsKey) ?? 0;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastAdvanceMs >= rotationIntervalMin * 60 * 1000) {
            displayIndex = (storedIndex + 1) % localPaths.length;
            await prefs.setInt(indexKey, displayIndex);
            await prefs.setInt(tsKey, nowMs);
            debugPrint(
              'HomeWidgetService: time-based advance widget $widgetId'
              ' → idx $displayIndex',
            );
          } else {
            displayIndex = storedIndex % localPaths.length;
          }
        } else {
          // "unlock" or "none": the native PhotoDayRotationReceiver owns the
          // current index and writes it to HomeWidgetPreferences.
          // Flutter's own `fcidx_N` lives in FlutterSharedPreferences — a
          // DIFFERENT file — so it never sees advances made by the native
          // receiver while the app was closed.  Read the authoritative native
          // index directly so we don't overwrite the receiver's progress on
          // every app open.
          final nativeIndex = await HomeWidget.getWidgetData<int>(
            _photoDayWidgetKey(widgetId, 'current_index'),
          );
          displayIndex = (nativeIndex ?? storedIndex) % localPaths.length;
          // Keep Flutter's cache in sync.
          await prefs.setInt(indexKey, displayIndex);
        }
      }

      if (widgetId != null) {
        // Determine kind from widgetId
        final kind = await getPhotoDayWidgetKind(widgetId);
        await _savePhotoDayWidgetData(widgetId, {
          'paths': pathsJson,
          'path': localPaths.isNotEmpty ? localPaths[displayIndex] : '',
          'author': authorName,
          'author_uid': authorUid,
          'viewer_uid': viewerUid,
          'viewer_name': viewerName,
          'kind': kind,
          if (groupId != null) 'group_id': groupId,
        });

        // Sync index to Kotlin so the native alarm resumes from the right position.
        try {
          await _widgetChannel.invokeMethod('updatePhotoDayCarousel', {
            'widgetId': widgetId,
            'paths': localPaths,
            'currentIndex': displayIndex,
          });
        } on MissingPluginException {
          // Фоновый движок: канала главного окна нет, кладём кадры и позицию
          // сами — иначе падение обрывало перерисовку всех фото-виджетов.
          await HomeWidget.saveWidgetData<String>(
            'photo_day_widget_${widgetId}_paths',
            jsonEncode(localPaths),
          );
          await HomeWidget.saveWidgetData<int>(
            'photo_day_widget_${widgetId}_current_index',
            displayIndex,
          );
        }
      }

      await _updateAllPhotoWidgetProviders();
      debugPrint(
        'HomeWidgetService: carousel synced — ${localPaths.length} photos',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncPhotoOfDayCarousel failed: $e');
    }
  }

  Future<void> syncPhotoOfDay({
    required String photoUrl,
    String caption = '',
    String memoryId = '',
    String authorName = '',
    String authorUid = '',
    File? localFile,
    int? widgetId,
    String? groupId,
    int? refreshSeed,
  }) async {
    try {
      String localPath = '';
      if (localFile != null) {
        // Если передали файл напрямую (с устройства) — копируем его в кэш виджета
        final dir = await getApplicationSupportDirectory();
        final suffix = widgetId != null ? '_$widgetId' : '';
        final file = File('${dir.path}/widget_photo_day$suffix.jpg');
        await localFile.copy(file.path);
        localPath = await _toWidgetReadablePath(file.path, 'photo_day$suffix');
      } else {
        localPath = await _cachePhotoFromUrl(
          photoUrl,
          widgetId != null ? 'photo_day_$widgetId' : 'photo_day',
        );
      }

      final viewerUid = PocketBaseService().userId ?? '';
      final viewerName = (PbAuthService().currentProfile()?['displayName'] as String? ?? '');

      if (widgetId != null) {
        // Determine kind from widgetId
        final kind = await getPhotoDayWidgetKind(widgetId);
        await _savePhotoDayWidgetData(widgetId, {
          'path': localPath,
          'caption': caption,
          'memory_id': memoryId,
          'author': authorName,
          'author_uid': authorUid,
          'viewer_uid': viewerUid,
          'viewer_name': viewerName,
          'kind': kind,
          if (groupId != null) 'group_id': groupId,
          if (refreshSeed != null) 'refresh_seed': refreshSeed.toString(),
        });
      } else {
        await HomeWidget.saveWidgetData<String>('photo_day_path', localPath);
        await HomeWidget.saveWidgetData<String>('photo_day_caption', caption);
        await HomeWidget.saveWidgetData<String>(
          'photo_day_memory_id',
          memoryId,
        );
        await HomeWidget.saveWidgetData<String>('photo_day_author', authorName);
        await HomeWidget.saveWidgetData<String>(
          'photo_day_author_uid',
          authorUid,
        );
        await HomeWidget.saveWidgetData<String>(
          'photo_day_viewer_uid',
          viewerUid,
        );
        await HomeWidget.saveWidgetData<String>(
          'photo_day_viewer_name',
          viewerName,
        );
      }
      // iPhone читает «Фото дня» своим ключом: у виджета там нет экземпляров с
      // настройками, как на Android, — есть один снимок и каталог выбора.
      if (Platform.isIOS) {
        await HomeWidget.saveWidgetData<String>('ios_photo_day_path', localPath);
        await HomeWidget.saveWidgetData<String>(
          'ios_photo_day_author',
          authorName,
        );
        await HomeWidget.saveWidgetData<String>(
          'ios_photo_catalog_day',
          localPath.isEmpty
              ? '[]'
              : jsonEncode([
                  {
                    'id': 'ios_day_0',
                    'label': caption.isEmpty ? ruEn('Фото дня', 'Photo of the day') : caption,
                    'path': localPath,
                  }
                ]),
        );
      }
      await _updateAllPhotoWidgetProviders();
      debugPrint(
        'HomeWidgetService: photo of day synced — $memoryId (path=$localPath)',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncPhotoOfDay failed: $e');
    }
  }

  /// Выбирает фото для виджета "Фото дня" и синхронизирует его.
  ///
  /// [forceNext] — если true, инкрементирует seed, чтобы выбрать следующее фото.
  /// [widgetId] — конкретный ID виджета (null = все виджеты этого groupId).
  /// [overrideKind] — явный тип виджета ('partner'/'self'), обходит SharedPreferences.
  ///   Используется для предотвращения race condition при первом запуске.
  /// Works for both group mode and single user mode (no group).
  Future<void> refreshPhotoOfDay(
    String groupId, {
    bool forceNext = false,
    int? widgetId,
    String? overrideKind,
  }) async {
    try {
      // If no widgetId specified, refresh all photo day widgets for this group
      if (widgetId == null) {
        final allIds = await getPhotoDayWidgetIds();
        // Определяем partner-виджеты заранее, чтобы принудительно передать kind='partner'.
        // Без этого race condition: если refreshPhotoOfDay сработает до Kotlin onUpdate(),
        // SharedPreferences будет пустым и kind вернётся как 'self', что сломает виджет навсегда.
        Set<int> partnerIds = const {};
        if (Platform.isAndroid) {
          partnerIds = (await getPartnerPhotoWidgetIds()).toSet();
        }
        for (final id in allIds) {
          final widgetGroupId = await getPhotoDayWidgetGroupId(id);
          // Sync if: no group bound, or bound to current group, or no groupId at all (single user)
          if (widgetGroupId == null ||
              widgetGroupId.isEmpty ||
              widgetGroupId == groupId) {
            await refreshPhotoOfDay(
              groupId,
              widgetId: id,
              forceNext: forceNext,
              overrideKind: partnerIds.contains(id) ? 'partner' : null,
            );
          }
        }
        return;
      }

      // Single user mode (no group): use widget's own stored URLs
      if (groupId.isEmpty) {
        await _syncPhotoDayWidgetSingleUser(widgetId, forceNext: forceNext);
        return;
      }

      // overrideKind предотвращает race condition: если kind ещё не записан Kotlin-ом,
      // getPhotoDayWidgetKind вернёт 'self' по умолчанию и permanently сломает виджет.
      final selectedKind = overrideKind ?? await getPhotoDayWidgetKind(widgetId);

      // Сохраняем текущий профиль (viewer) для различения моего/партнёрского фото
      final currentUserUid = PocketBaseService().userId ?? '';
      final currentUserName = (PbAuthService().currentProfile()?['displayName'] as String? ?? '');

      await _savePhotoDayWidgetData(widgetId, {
        'viewer_uid': currentUserUid,
        'viewer_name': currentUserName,
        'mode': 'custom',
        'kind': selectedKind,
        'group_id': groupId,
      });

      final List<String> ownWidgetUrls = await getPhotoDayWidgetUrls(widgetId);

      Map<String, String>? targetData;
      if (selectedKind == 'partner') {
        targetData = await _getPartnerWidgetData(groupId, currentUserUid);
      } else {
        targetData = await _getMyWidgetData(groupId, currentUserUid);
      }

      final targetPhotoUrl = targetData?['photoUrl'] ?? '';
      final targetPhotoUrlsRaw = targetData?['photoUrls'] ?? '';
      List<String> targetPhotoUrls = targetPhotoUrlsRaw.isNotEmpty
          ? targetPhotoUrlsRaw.split(',')
          : [];

      if (selectedKind != 'partner' && ownWidgetUrls.isNotEmpty) {
        targetPhotoUrls = ownWidgetUrls;
      }

      final bool targetHasCustomPhoto = selectedKind == 'partner'
          ? (targetPhotoUrl.isNotEmpty || targetPhotoUrls.isNotEmpty)
          : ownWidgetUrls.isNotEmpty;

      if (targetHasCustomPhoto) {
        debugPrint(
          'HomeWidgetService: showing photo '
          '(kind=$selectedKind) '
          'author=${targetData?['authorName']} uid=${targetData?['authorUid']}',
        );

        if (targetPhotoUrls.length > 1) {
          await syncPhotoOfDayCarousel(
            photoUrls: targetPhotoUrls,
            authorName: targetData?['authorName'] ?? '',
            authorUid: targetData?['authorUid'] ?? '',
            widgetId: widgetId,
            groupId: groupId,
          );
        } else {
          await syncPhotoOfDay(
            photoUrl: targetPhotoUrls.isNotEmpty
                ? targetPhotoUrls.first
                : targetPhotoUrl,
            caption: '',
            memoryId: '',
            authorName: targetData?['authorName'] ?? '',
            authorUid: targetData?['authorUid'] ?? '',
            widgetId: widgetId,
            groupId: groupId,
          );
        }
        return;
      }

      await _clearPhotoOfDay(
        widgetId: widgetId,
        groupId: groupId,
        authorName: targetData?['authorName'] ?? '',
        authorUid: targetData?['authorUid'] ?? '',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.refreshPhotoOfDay failed: $e');
    }
  }

  /// Синхронизация фото виджета для одиночного режима (без группы).
  /// Использует собственные URL-ы виджета.
  Future<void> _syncPhotoDayWidgetSingleUser(
    int widgetId, {
    bool forceNext = false,
  }) async {
    try {
      final currentUserUid = PocketBaseService().userId ?? '';
      final currentUserName = (PbAuthService().currentProfile()?['displayName'] as String? ?? '');

      final selectedKind = await getPhotoDayWidgetKind(widgetId);

      // 'solo' sentinel so getPhotoDayWidgetGroupId returns non-null/'solo',
      // which prevents pair-mode shouldSync from falsely matching this widget.
      await _savePhotoDayWidgetData(widgetId, {
        'viewer_uid': currentUserUid,
        'viewer_name': currentUserName,
        'mode': 'custom',
        'kind': selectedKind,
        'group_id': 'solo',
      });

      // For single user, use widget's own stored URLs
      final ownUrls = await getPhotoDayWidgetUrls(widgetId);
      final customPath = await getPhotoDayWidgetCustomPath(widgetId);

      if (ownUrls.isNotEmpty) {
        if (ownUrls.length > 1) {
          // Multiple photos — let the native rotation receiver handle cycling.
          // syncPhotoOfDayCarousel caches all files, saves `paths` and `path`,
          // and calls updatePhotoDayCarousel so the Kotlin receiver can rotate.
          await syncPhotoOfDayCarousel(
            photoUrls: ownUrls,
            authorName: currentUserName,
            authorUid: currentUserUid,
            widgetId: widgetId,
          );
          // syncPhotoOfDayCarousel already calls _updateAllPhotoWidgetProviders.
          debugPrint(
            'HomeWidgetService: photo day (single user) synced for widget $widgetId',
          );
          return;
        }

        // Single photo — cache and display directly.
        final selectedUrl = ownUrls.first;
        final localPath = (selectedUrl.startsWith('http') ||
                selectedUrl.startsWith('gs://') ||
                selectedUrl.startsWith('sb://') ||
                selectedUrl.startsWith('pb://'))
            ? await _cachePhotoFromUrl(selectedUrl, 'photo_day_solo_$widgetId')
            : selectedUrl;

        await _savePhotoDayWidgetData(widgetId, {
          'path': localPath,
          'author': currentUserName,
          'author_uid': currentUserUid,
        });
      } else if (customPath != null && customPath.isNotEmpty) {
        // Use custom local photo
        await _savePhotoDayWidgetData(widgetId, {
          'path': customPath,
          'refresh_seed': '0',
          'author': currentUserName,
          'author_uid': currentUserUid,
        });
      } else {
        // No photos - clear
        await _savePhotoDayWidgetData(widgetId, {
          'path': '',
          'refresh_seed': '0',
        });
      }

      await _updateAllPhotoWidgetProviders();
      debugPrint(
        'HomeWidgetService: photo day (single user) synced for widget $widgetId',
      );
    } catch (e) {
      debugPrint('HomeWidgetService._syncPhotoDayWidgetSingleUser failed: $e');
    }
  }

  /// Вызывается при удалении воспоминания, чтобы убрать его из виджете, если оно там отображалось
  Future<void> handleMemoryDeleted(
    String groupId,
    String deletedMemoryId,
  ) async {
    try {
      final currentMemoryId = await HomeWidget.getWidgetData<String>(
        'photo_day_memory_id',
      );
      if (currentMemoryId == deletedMemoryId) {
        debugPrint(
          'HomeWidgetService: Deleted memory was displayed in widget. Updating...',
        );

        // Временно очищаем виджет
        await HomeWidget.saveWidgetData<String>('photo_day_path', '');
        await HomeWidget.saveWidgetData<String>('photo_day_caption', '');
        await HomeWidget.saveWidgetData<String>('photo_day_memory_id', '');
        await HomeWidget.saveWidgetData<String>('photo_day_author', '');
        await _updateAllPhotoWidgetProviders();

        // Пытаемся загрузить новое случайное фото
        await refreshPhotoOfDay(groupId);
      }
    } catch (e) {
      debugPrint('HomeWidgetService.handleMemoryDeleted failed: $e');
    }
  }

  // ════════════════════════════════════════════════════════════════════════
  //  4. НАСТРОЕНИЕ
  // ════════════════════════════════════════════════════════════════════════

  /// Синхронизирует виджет настроения.
  ///
  /// [moodEmojiAssetPath]        — путь к ассету моего эмодзи (напр. 'assets/images/emoji/033-love.png').
  /// [moodLabel]                 — текстовое название моего настроения.
  /// [moodColor]                 — цвет моего настроения (hex).
  /// [userName]                  — моё имя.
  /// [partnerMoodEmojiAssetPath] — путь к ассету эмодзи партнёра.
  /// [partnerMoodLabel]          — текстовое название настроения партнёра.
  /// [partnerMoodColor]          — цвет настроения партнёра (hex).
  /// [partnerUserName]           — имя партнёра.
  /// [noMoodText]                — локализованный текст «нет настроения».
  /// [nameFallbackMe]            — локализованный «Я/Me».
  /// [nameFallbackPartner]       — локализованный «Партнёр/Partner».
  /// [ratingPrefix]              — локализованный «Оценка/Rating».
  Future<void> syncMood({
    required String groupId,
    required String moodEmojiAssetPath,
    required String moodLabel,
    required int moodScore,
    String moodColor = '',
    String userName = '',
    String partnerMoodEmojiAssetPath = '',
    String partnerMoodLabel = '',
    String partnerMoodColor = '',
    required int partnerMoodScore,
    String partnerUserName = '',
    String noMoodText = '',
    String nameFallbackMe = '',
    String nameFallbackPartner = '',
    String ratingPrefix = '',
  }) async {
    if (moodEmojiAssetPath.isEmpty &&
        moodLabel.isEmpty &&
        moodScore == 0 &&
        partnerMoodEmojiAssetPath.isEmpty &&
        partnerMoodLabel.isEmpty &&
        partnerMoodScore == 0) {
      debugPrint('HomeWidgetService.syncMood skipped: no mood data to save');
      return;
    }

    try {
      final g = groupId;
      // ── Моё настроение ──
      String myLocalPath = '';
      if (moodEmojiAssetPath.isNotEmpty) {
        myLocalPath = await _copyAssetToLocal(moodEmojiAssetPath);
      }
      await HomeWidget.saveWidgetData<String>('mood_emoji_path', myLocalPath);
      await HomeWidget.saveWidgetData<String>('mood_label', moodLabel);
      await HomeWidget.saveWidgetData<String>('mood_user_name', userName);
      await HomeWidget.saveWidgetData<int>('mood_score', moodScore);
      await HomeWidget.saveWidgetData<String>('mood_color', moodColor);
      await HomeWidget.saveWidgetData<int>('user_count', 2);
      await HomeWidget.saveWidgetData<String>('user_0_emoji_path', myLocalPath);
      await HomeWidget.saveWidgetData<String>('user_0_name', userName);
      await HomeWidget.saveWidgetData<String>('user_0_label', moodLabel);
      // Group-prefixed score, color and label keys (read by MoodWidgetProvider)
      await HomeWidget.saveWidgetData<int>('mood_${g}_user_0_score', moodScore);
      await HomeWidget.saveWidgetData<String>('mood_${g}_user_0_color', moodColor);
      await HomeWidget.saveWidgetData<String>('mood_${g}_user_0_label', moodLabel);

      // ── Настроение партнёра ──
      String partnerLocalPath = '';
      if (partnerMoodEmojiAssetPath.isNotEmpty) {
        partnerLocalPath = await _copyAssetToLocal(partnerMoodEmojiAssetPath);
      }
      await HomeWidget.saveWidgetData<String>(
        'partner_mood_emoji_path',
        partnerLocalPath,
      );
      await HomeWidget.saveWidgetData<String>(
        'partner_mood_label',
        partnerMoodLabel,
      );
      await HomeWidget.saveWidgetData<String>(
        'partner_mood_user_name',
        partnerUserName,
      );
      await HomeWidget.saveWidgetData<String>(
        'user_1_emoji_path',
        partnerLocalPath,
      );
      await HomeWidget.saveWidgetData<String>('user_1_name', partnerUserName);
      await HomeWidget.saveWidgetData<String>('user_1_label', partnerMoodLabel);
      // Group-prefixed score, color and label keys (read by MoodWidgetProvider)
      await HomeWidget.saveWidgetData<int>('mood_${g}_user_1_score', partnerMoodScore);
      await HomeWidget.saveWidgetData<String>('mood_${g}_user_1_color', partnerMoodColor);
      await HomeWidget.saveWidgetData<String>('mood_${g}_user_1_label', partnerMoodLabel);
      await HomeWidget.saveWidgetData<int>(
        'partner_mood_score',
        partnerMoodScore,
      );
      // Save latest group for fallback binding
      await HomeWidget.saveWidgetData<String>('mood_latest_group', groupId);

      // ── Локализованные строки для нативного виджета ──
      await HomeWidget.saveWidgetData<String>(
        'no_mood_text',
        noMoodText.isNotEmpty ? noMoodText : ruEn('Пока нет данных', 'No data yet'),
      );
      await HomeWidget.saveWidgetData<String>(
        'name_fallback_me',
        nameFallbackMe.isNotEmpty ? nameFallbackMe : ruEn('Вы', 'You'),
      );
      await HomeWidget.saveWidgetData<String>(
        'name_fallback_partner',
        nameFallbackPartner.isNotEmpty ? nameFallbackPartner : ruEn('Партнёр', 'Partner'),
      );
      await HomeWidget.saveWidgetData<String>(
        'rating_prefix',
        ratingPrefix.isNotEmpty ? ratingPrefix : ruEn('Оценка', 'Rating'),
      );

      await WidgetUpdates.update(
        name: 'MoodWidgetProvider',
        androidName: 'MoodWidgetProvider',
      );
      debugPrint(
        'HomeWidgetService: mood synced — me=$moodLabel, partner=$partnerMoodLabel',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncMood failed: $e');
    }
  }

  /// Синхронизирует данные настроения для MoodWidgetProvider (групповой формат до 4 человек).
  ///
  /// [members] — список мап, где ключи 'name' и 'emojiPath'.
  Future<void> syncGroupMood(List<Map<String, String>> members) async {
    try {
      await HomeWidget.saveWidgetData<int>('user_count', members.length);
      for (int i = 0; i < members.length; i++) {
        final member = members[i];
        final emojiAsset = member['emojiPath'] ?? '';
        String localPath = '';
        if (emojiAsset.isNotEmpty) {
          localPath = await _copyAssetToLocal(emojiAsset);
        }
        await HomeWidget.saveWidgetData<String>(
          'user_${i}_emoji_path',
          localPath,
        );
        await HomeWidget.saveWidgetData<String>(
          'user_${i}_name',
          member['name'] ?? '',
        );
      }

      await WidgetUpdates.update(
        name: 'MoodWidgetProvider',
        androidName: 'MoodWidgetProvider',
      );
      debugPrint(
        'HomeWidgetService: group mood synced for ${members.length} users',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncGroupMood failed: $e');
    }
  }

  // ════════════════════════════════════════════════════════════════════════
  //  5. RELATIONSHIP STATS
  // ════════════════════════════════════════════════════════════════════════

  /// Синхронизирует данные для виджета «Статистика отношений».
  /// [groupId] — идентификатор группы (обязательный).
  Future<void> syncRelationshipStats({
    required String groupId,
    required int daysTogether,
    required int memoriesCount,
    required int drawingsCount,
    required int missYouCount,
    String? daysLabel,
    String? memoriesLabel,
    String? drawingsLabel,
    String? missYouLabel,
  }) async {
    try {
      final g = groupId;
      await HomeWidget.saveWidgetData<String>(
        'stats_${g}_days',
        daysTogether.toString(),
      );
      await HomeWidget.saveWidgetData<String>(
        'stats_${g}_memories',
        memoriesCount.toString(),
      );
      await HomeWidget.saveWidgetData<String>(
        'stats_${g}_drawings',
        drawingsCount.toString(),
      );
      await HomeWidget.saveWidgetData<String>(
        'stats_${g}_miss_you',
        missYouCount.toString(),
      );

      if (daysLabel != null)
        await HomeWidget.saveWidgetData<String>('stats_${g}_days_label', daysLabel);
      if (memoriesLabel != null)
        await HomeWidget.saveWidgetData<String>(
          'stats_${g}_memories_label',
          memoriesLabel,
        );
      if (drawingsLabel != null)
        await HomeWidget.saveWidgetData<String>(
          'stats_${g}_drawings_label',
          drawingsLabel,
        );
      if (missYouLabel != null)
        await HomeWidget.saveWidgetData<String>(
          'stats_${g}_miss_you_label',
          missYouLabel,
        );

      // Save latest group for fallback binding
      await HomeWidget.saveWidgetData<String>('stats_latest_group', groupId);

      await WidgetUpdates.update(
        name: 'RelationshipStatsWidgetProvider',
        androidName: 'RelationshipStatsWidgetProvider',
      );
      debugPrint('HomeWidgetService: relationship stats synced (group=$groupId)');
    } catch (e) {
      debugPrint('HomeWidgetService.syncRelationshipStats failed: $e');
    }
  }

  // Кэш для refreshRelationshipStats: внутри платные Firestore операции
  // (group doc get) — а вызывается на каждый syncAllBoundWidgets.
  // Counts меняются медленно, дёргать их чаще раза в несколько минут нет смысла.
  // In-memory кэш сбрасывается при холодном старте — поэтому дублируем в SharedPreferences.
  static const Duration _relStatsCacheTtl = Duration(minutes: 5);
  final Map<String, _CachedRelStats> _relStatsCache = {};

  static String _relStatsPrefKey(String groupId, String field) =>
      'relStats_${groupId}_$field';

  Future<_CachedRelStats?> _loadRelStatsFromPrefs(String groupId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ts = prefs.getInt(_relStatsPrefKey(groupId, 'ts'));
      if (ts == null) return null;
      final age = DateTime.now().difference(
          DateTime.fromMillisecondsSinceEpoch(ts));
      if (age > _relStatsCacheTtl) return null;
      return _CachedRelStats(
        memoriesCount: prefs.getInt(_relStatsPrefKey(groupId, 'mem')) ?? 0,
        drawingsCount: prefs.getInt(_relStatsPrefKey(groupId, 'drw')) ?? 0,
        missYouCount: prefs.getInt(_relStatsPrefKey(groupId, 'msy')) ?? 0,
        timestamp: DateTime.fromMillisecondsSinceEpoch(ts),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveRelStatsToPrefs(String groupId, _CachedRelStats s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_relStatsPrefKey(groupId, 'ts'),
          s.timestamp.millisecondsSinceEpoch);
      await prefs.setInt(_relStatsPrefKey(groupId, 'mem'), s.memoriesCount);
      await prefs.setInt(_relStatsPrefKey(groupId, 'drw'), s.drawingsCount);
      await prefs.setInt(_relStatsPrefKey(groupId, 'msy'), s.missYouCount);
    } catch (_) {}
  }

  /// Загружает актуальную статистику из Firestore и синхронизирует виджет.
  Future<void> refreshRelationshipStats(
    String groupId, {
    DateTime? startDate,
    required CounterPauses pauses,
  }) async {
    if (groupId.isEmpty) return;
    try {
      int memoriesCount;
      int drawingsCount;
      int missYouCount;

      final inMemory = _relStatsCache[groupId];
      final cached = (inMemory != null && inMemory.isFresh)
          ? inMemory
          : await _loadRelStatsFromPrefs(groupId);

      if (cached != null) {
        memoriesCount = cached.memoriesCount;
        drawingsCount = cached.drawingsCount;
        missYouCount = cached.missYouCount;
        if (inMemory == null) _relStatsCache[groupId] = cached;
      } else {
        // Миграция §3: счётчики из group-дока PB (денормализованные колонки
        // memories_count/drawings_count), missYou — сумма по miss_you группы.
        final group = await PbDataService().loadGroupById(groupId);
        if (group == null) return;
        memoriesCount = (group.data['memories_count'] as num?)?.toInt() ?? 0;
        drawingsCount = (group.data['drawings_count'] as num?)?.toInt() ?? 0;
        final counts = await PbDataService().getMissYouCounts(groupId);
        missYouCount = counts.values.fold<int>(0, (a, b) => a + b);

        final fresh = _CachedRelStats(
          memoriesCount: memoriesCount,
          drawingsCount: drawingsCount,
          missYouCount: missYouCount,
        );
        _relStatsCache[groupId] = fresh;
        unawaited(_saveRelStatsToPrefs(groupId, fresh));
      }

      // 4. Days together
      final days = daysSinceStart(startDate, DateTime.now(), pauses: pauses);

      await syncRelationshipStats(
        groupId: groupId,
        daysTogether: days,
        memoriesCount: memoriesCount,
        drawingsCount: drawingsCount,
        missYouCount: missYouCount,
      );

      // «Кольцо года» и «Календарь лет» цепляются сюда же: счётчик
      // воспоминаний для плитки уже посчитан, а дата начала под рукой.
      await syncYearWidgets(
        groupId: groupId,
        start: startDate,
        pauses: pauses,
        memoriesCount: memoriesCount,
        startDateLabel: startDate == null ? '' : widgetSince(_formatDate(startDate)),
      );
    } catch (e) {
      debugPrint('HomeWidgetService.refreshRelationshipStats failed: $e');
    }
  }

  // ════════════════════════════════════════════════════════════════════════
  //  АВТОСИНХРОНИЗАЦИЯ ВСЕХ ВИДЖЕТОВ ПО ПРИВЯЗАННЫМ ГРУППАМ
  // ════════════════════════════════════════════════════════════════════════

  /// Синхронизирует каждый виджет данными из **его** привязанной группы.
  ///
  /// Если виджет привязан к группе, отличной от [activeGroupId], он **не
  /// обновляется** — на рабочем столе остаются данные, записанные последний
  /// раз, когда эта группа была активна. Это гарантирует, что переключение
  /// группы не затирает чужие виджеты.
  ///
  /// Обновляются только:
  ///  • виджеты, привязанные к [activeGroupId]
  ///  • виджеты, не привязанные ни к какой группе (null → текущая)
  Future<void> syncAllBoundWidgets({
    required String activeGroupId,
    required List<TimerItem> activeTimers,
    TimerItem? activeSysTimer,
    DateTime? activeStartDate,
    /// Годовщина из профиля пары. Без неё виджет считал от даты коннекта и
    /// показывал «9 дней» там, где приложение показывает 196.
    DateTime? anniversary,
    required String coupleNames,
    required String emoji,
    String myGender = '',
    String partnerGender = '',
    String relationshipStatusId = '',
    bool isRomantic = true,
    int themeIndex = 0,
    // Для аватарок на виджете «Вместе» 2×2. Пусто — останется кружок с буквой.
    String myAvatarUrl = '',
    String partnerAvatarUrl = '',
    // Палитра активной темы: нативные виджеты красятся ею вместо хардкода.
    ColorScheme? scheme,
  }) async {
    try {
      if (scheme != null) {
        await WidgetThemeSync.save(scheme);
      }

      // Виджет «Скучаю» показывает «отправлено» сразу по тапу. Если та
      // отправка не дошла до сервера (фоновый движок не поднялся, сессия
      // протухла, не было сети) — досылаем здесь: группа уже известна.
      unawaited(flushPendingMiss(activeGroupId));
      unawaited(flushPendingMood(activeGroupId));
      debugPrint(
        'HomeWidgetService.syncAllBoundWidgets: activeGroup=$activeGroupId',
      );

      // Выбираем «активный» таймер один раз — тот же самый идёт и в Timer-виджет,
      // и в Days Counter, чтобы они гарантированно показывали одно и то же.
      final activeTimer = await _resolveActiveTimer(activeTimers, activeGroupId);

      // ── Заметка на двоих ──
      // Текст общий: берём свежую запись из данных обоих участников, иначе
      // листик у второго остался бы с прошлым текстом.
      unawaited(_syncNoteFromCloud(activeGroupId));
      unawaited(DayCardWidgetService.instance.follow(activeGroupId).catchError((Object _) {}));

      // ── Новый каталог: «Вместе» ──
      // Без этого виджет на рабочем столе не знает даже своей группы и стоит
      // пустой до первого захода на экран виджетов.
      {
        // Дата считается общим правилом: пользовательский таймер как есть,
        // иначе самая ранняя из таймера, коннекта и годовщины.
        final customStart =
            (activeTimer != null && !activeTimer.isSystem) ? activeTimer.startDate : null;
        final start = widgetDaysStart(
          customTimerStart: customStart,
          systemTimerStart: activeTimer?.isSystem == true
              ? activeTimer!.startDate
              : activeSysTimer?.startDate,
          groupStart: activeStartDate,
          anniversary: anniversary,
        );
        final pauses = (activeTimer ?? activeSysTimer)?.activePauses ?? CounterPauses.none;
        final days = (activeTimer != null && !activeTimer.isSystem)
            ? activeTimer.daysElapsed.abs()
            : daysSinceStart(start, DateTime.now(), pauses: pauses);
        final parts = coupleNames.split(RegExp(r'\s*[+&·]\s*'));
        await syncTogether(
          groupId: activeGroupId,
          days: days,
          startDate: start == null ? '' : widgetSinceLong(start),
          start: start,
          pauses: pauses,
          myInitial: parts.isNotEmpty && parts.first.trim().isNotEmpty
              ? parts.first.trim()[0].toUpperCase()
              : '',
          partnerInitial: parts.length > 1 && parts[1].trim().isNotEmpty
              ? parts[1].trim()[0].toUpperCase()
              : '',
          // В макете «Вместе» разделитель — плюс («АНЯ + МИША»). Общий
          // coupleNames приходит с главного экрана через «&» и раньше
          // перебивал то, что писал экран виджетов.
          names: coupleNames.replaceAll(RegExp(r'\s*[&·]\s*'), ' + '),
          anniversary: start == null ? '' : widgetDateShort(start),
          myAvatarUrl: myAvatarUrl,
          partnerAvatarUrl: partnerAvatarUrl,
        );
      }

      // ── Days Counter ──
      debugPrint('  days_counter → syncing (activeGroup=$activeGroupId, timer=${activeTimer?.title})');
      await _syncDaysCounterWithTimer(
        activeGroupId: activeGroupId,
        activeTimer: activeTimer,
        activeSysTimer: activeSysTimer,
        activeStartDate: activeStartDate,
        anniversary: anniversary,
        activeTimers: activeTimers,
        coupleNames: coupleNames,
        emoji: emoji,
        myGender: myGender,
        partnerGender: partnerGender,
      );

      // ── Timer ──
      debugPrint('  timer → syncing (activeGroup=$activeGroupId, timer=${activeTimer?.title})');
      if (activeTimer != null) {
        await syncTimer(activeTimer, groupId: activeGroupId, isRomantic: isRomantic, themeIndex: themeIndex);
      } else {
        await _syncTimerFromMemory(
          activeTimers: activeTimers,
          groupId: activeGroupId,
          relationshipStatusId: relationshipStatusId,
          isRomantic: isRomantic,
          themeIndex: themeIndex,
        );
      }

      // ── Photo of Day ──
      final widgetIds = await getPhotoDayWidgetIds();
      if (widgetIds.isEmpty) {
        await refreshPhotoOfDay(activeGroupId);
      } else {
        // Определяем partner-виджеты заранее для корректного kind (см. refreshPhotoOfDay)
        Set<int> partnerIds = const {};
        if (Platform.isAndroid) {
          partnerIds = (await getPartnerPhotoWidgetIds()).toSet();
        }
        for (final widgetId in widgetIds) {
          final widgetGroupId = await getPhotoDayWidgetGroupId(widgetId);
          // Solo widgets get group_id='solo'; unbound widgets have null.
          // In solo mode: sync solo-marked and unbound widgets.
          // In pair mode: sync only unbound (null) and widgets bound to this group.
          final shouldSync = activeGroupId.isEmpty
              ? (widgetGroupId == null || widgetGroupId.isEmpty || widgetGroupId == 'solo')
              : (widgetGroupId == null || widgetGroupId == activeGroupId);
          if (shouldSync) {
            debugPrint(
              '  photo_day#$widgetId → syncing (group=$widgetGroupId)',
            );
            await refreshPhotoOfDay(
              activeGroupId,
              widgetId: widgetId,
              overrideKind: partnerIds.contains(widgetId) ? 'partner' : null,
            );
          }
        }
      }

      // ── Relationship Stats ──
      debugPrint('  relationship_stats → syncing (activeGroup=$activeGroupId)');
      // «Дни вместе» — от активного таймера, как Days Counter: свой таймер
      // как есть, иначе начало отношений общим правилом (не день коннекта).
      final counter = counterStart(
        chosen: activeTimer ?? activeSysTimer,
        systemTimer: activeSysTimer,
        groupStart: activeStartDate,
        anniversary: anniversary,
      );
      await refreshRelationshipStats(
        activeGroupId,
        startDate: counter.start,
        pauses: counter.pauses,
      );

      // ── Mood — привязан к пользователю, не к группе ──
      // (mood синхронизируется в WidgetService при изменении)
    } catch (e) {
      debugPrint('HomeWidgetService.syncAllBoundWidgets failed: $e');
    }
  }

  /// Публичная версия для вызова из widget_screen.dart (после пина виджета).
  Future<TimerItem?> resolveActiveTimerPublic(
    List<TimerItem> activeTimers,
    String groupId,
  ) => _resolveActiveTimer(activeTimers, groupId);

  /// Выбирает «активный» таймер для виджетов — тот же алгоритм, что и в
  /// _syncTimerFromMemory, чтобы Timer-виджет и Days Counter всегда показывали
  /// одно и то же.
  Future<TimerItem?> _resolveActiveTimer(
    List<TimerItem> activeTimers,
    String groupId,
  ) async {
    if (activeTimers.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final savedId = prefs.getString('widget_timer_id_$groupId');
    // Выбранный для виджета, иначе основной (системный или свой), иначе первый.
    for (final t in activeTimers) {
      if (savedId != null && t.id == savedId) return t;
    }
    for (final t in activeTimers) {
      if (t.isDefault) return t;
    }
    return activeTimers.first;
  }

  /// Синхронизирует Days Counter используя уже выбранный [activeTimer].
  /// Если [activeTimer] null — откатывается к системному таймеру / дате пары.
  Future<void> _syncDaysCounterWithTimer({
    required String activeGroupId,
    required TimerItem? activeTimer,
    required TimerItem? activeSysTimer,
    required DateTime? activeStartDate,
    required List<TimerItem> activeTimers,
    required String coupleNames,
    required String emoji,
    DateTime? anniversary,
    String myGender = '',
    String partnerGender = '',
  }) async {
    // Пользовательский таймер («до встречи») виджет показывает как есть.
    if (activeTimer != null && !activeTimer.isSystem) {
      await syncDaysCounter(
        groupId: activeGroupId,
        daysCount: activeTimer.daysElapsed.abs(),
        coupleNames: coupleNames,
        emoji: activeTimer.emoji,
        startDate: _formatDate(activeTimer.startDate),
        start: activeTimer.startDate,
        pauses: CounterPauses.none,
        myGender: myGender,
        partnerGender: partnerGender,
      );
      return;
    }
    // Срок отношений — общим правилом, тем же, что на главной и в профиле.
    // Дата коннекта в одиночку сюда попадать не должна: у пары с годовщиной
    // 17 февраля виджет показывал «9 дней» и 22 августа (жалоба 01.09.2026).
    final start = widgetDaysStart(
      systemTimerStart: activeTimer?.startDate ?? activeSysTimer?.startDate,
      groupStart: activeStartDate,
      anniversary: anniversary,
    );
    if (start != null) {
      final pauses = (activeTimer ?? activeSysTimer)?.activePauses ?? CounterPauses.none;
      await syncDaysCounter(
        groupId: activeGroupId,
        daysCount: daysSinceStart(start, DateTime.now(), pauses: pauses),
        coupleNames: coupleNames,
        emoji: activeTimer?.emoji ?? activeSysTimer?.emoji ?? emoji,
        startDate: _formatDate(start),
        start: start,
        pauses: pauses,
        myGender: myGender,
        partnerGender: partnerGender,
      );
      return;
    }
    // Ни одной даты нет — соло-режим и прежние ветки на своих таймерах.
    await _syncDaysCounterFromMemory(
      activeGroupId: activeGroupId,
      activeSysTimer: activeSysTimer,
      activeStartDate: activeStartDate,
      activeTimers: activeTimers,
      coupleNames: coupleNames,
      emoji: emoji,
      myGender: myGender,
      partnerGender: partnerGender,
    );
  }

  /// Синхронизирует счётчик дней из данных в памяти (текущая группа).
  Future<void> _syncDaysCounterFromMemory({
    required String activeGroupId,
    TimerItem? activeSysTimer,
    DateTime? activeStartDate,
    required List<TimerItem> activeTimers,
    required String coupleNames,
    required String emoji,
    String myGender = '',
    String partnerGender = '',
  }) async {
    // If a non-system timer is set as default, use it (user's custom primary timer).
    // This mirrors _syncTimerFromMemory so both widgets show the same timer's data.
    final customDefault = activeTimers.where((t) => t.isDefault && !t.isSystem).firstOrNull;
    if (customDefault != null) {
      await syncDaysCounter(
        groupId: activeGroupId,
        daysCount: customDefault.daysElapsed.abs(),
        coupleNames: coupleNames,
        emoji: customDefault.emoji,
        startDate: _formatDate(customDefault.startDate),
        start: customDefault.startDate,
        pauses: CounterPauses.none,
        myGender: myGender,
        partnerGender: partnerGender,
      );
    } else if (activeSysTimer != null) {
      final start = activeSysTimer.startDate;
      await syncDaysCounter(
        groupId: activeGroupId,
        daysCount: activeSysTimer.daysElapsed.abs(),
        coupleNames: coupleNames,
        emoji: activeSysTimer.emoji,
        startDate: _formatDate(start),
        start: start,
        pauses: activeSysTimer.activePauses,
        myGender: myGender,
        partnerGender: partnerGender,
      );
    } else if (activeStartDate != null) {
      await syncDaysCounter(
        groupId: activeGroupId,
        daysCount: calendarDaysBetween(activeStartDate, DateTime.now()),
        coupleNames: coupleNames,
        emoji: emoji,
        startDate: _formatDate(activeStartDate),
        start: activeStartDate,
        pauses: CounterPauses.none,
        myGender: myGender,
        partnerGender: partnerGender,
      );
    } else if (activeTimers.isNotEmpty) {
      // Solo mode: no system timer and no pair date — fall back to the default timer.
      final timer = activeTimers.firstWhere(
        (t) => t.isDefault,
        orElse: () => activeTimers.first,
      );
      await syncDaysCounter(
        groupId: activeGroupId,
        daysCount: timer.daysElapsed.abs(),
        coupleNames: coupleNames,
        emoji: timer.emoji,
        startDate: _formatDate(timer.startDate),
        start: timer.startDate,
        pauses: timer.activePauses,
        myGender: myGender,
        partnerGender: partnerGender,
      );
    }
  }

  /// Синхронизирует таймер из данных в памяти (текущая группа).
  Future<void> _syncTimerFromMemory({
    required List<TimerItem> activeTimers,
    required String groupId,
    String relationshipStatusId = '',
    bool isRomantic = true,
    int themeIndex = 0,
  }) async {
    if (activeTimers.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final savedId = prefs.getString('widget_timer_id_$groupId');
    TimerItem? timer;
    for (final t in activeTimers) {
      if (savedId != null && t.id == savedId) timer = t;
    }
    // Fallback: default timer first (includes system/relationship timer),
    // then first non-system, then any timer.
    timer ??= activeTimers.firstWhere(
      (t) => t.isDefault,
      orElse: () => activeTimers.firstWhere(
        (t) => !t.isSystem,
        orElse: () => activeTimers.first,
      ),
    );
    await syncTimer(timer, groupId: groupId, isRomantic: isRomantic, themeIndex: themeIndex);
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';


  // ════════════════════════════════════════════════════════════════════════
  //  ВСПОМОГАТЕЛЬНЫЕ
  // ════════════════════════════════════════════════════════════════════════

  /// Обновляет ВСЕ виджеты рабочего стола (включая парный).
  Future<void> updateAllProviders() async {
    try {
      await WidgetUpdates.update(
        name: 'LoveWidgetProvider',
        androidName: 'LoveWidgetProvider',
      );
      await WidgetUpdates.update(
        name: 'DaysCounterWidgetProvider',
        androidName: 'DaysCounterWidgetProvider',
      );
      await WidgetUpdates.update(
        name: 'TimerWidgetProvider',
        androidName: 'TimerWidgetProvider',
      );
      await _updateAllPhotoWidgetProviders();
      await WidgetUpdates.update(
        name: 'MoodWidgetProvider',
        androidName: 'MoodWidgetProvider',
      );
      await WidgetUpdates.update(
        name: 'RelationshipStatsWidgetProvider',
        androidName: 'RelationshipStatsWidgetProvider',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.updateAllProviders failed: $e');
    }
  }

  // ── Скачать фото по URL или gs:// пути в локальный кэш ──
  /// Уменьшает картинку до [maxSide] по длинной стороне.
  ///
  /// Расширению виджета памяти дают мало (десятки мегабайт на отрисовку), а
  /// снимок с камеры в разжатом виде занимает больше: система молча убивает
  /// расширение, и вместо виджета остаётся серый прямоугольник. На глаз разницы
  /// нет — виджет всё равно размером с пару сантиметров.
  /// Ужать картинку до [maxSide] точек по большей стороне.
  ///
  /// Публичный: тем же путём идут картинки парного виджета и аватарки из
  /// `WidgetService._downloadPhoto`, которые до 18.08.2026 клались оригиналом.
  /// `null` — ужать не удалось и класть в контейнер нечего: оригинал туда
  /// отправлять нельзя, он убивает виджет по памяти.
  Future<Uint8List?> shrinkForWidget(Uint8List bytes, int maxSide) =>
      _shrinkForWidget(bytes, maxSide);

  /// Ужимает снимок для контейнера виджета. `null` — положить нечего.
  ///
  /// Отдавать оригинал при осечке кодека нельзя: снимок с камеры в разжатом
  /// виде занимает под пятьдесят мегабайт при отведённых виджету тридцати, и
  /// система убивает расширение до отрисовки — человек видит пустоту и пишет,
  /// что виджеты не работают. Правило отбора — widget_image_limit.dart.
  Future<Uint8List?> _shrinkForWidget(Uint8List bytes, int maxSide) async {
    if (!Platform.isAndroid && !Platform.isIOS) return bytes;
    // Габариты нужны заранее: `minWidth`/`minHeight` у кодека — это МИНИМУМ, а
    // не предел. Снимок 3000×2000 с параметром 1200 он ужимает до 1800×1200 —
    // в разжатом виде 8,6 МБ, и парный виджет с двумя такими половинами уже не
    // влезает в отведённую память (замер на живом Android, 05.09.2026).
    final ui.Size? size = await _imageSize(bytes);
    int targetW = maxSide, targetH = maxSide;
    if (size != null && size.width > 0 && size.height > 0) {
      final double scale = maxSide / (size.width > size.height ? size.width : size.height);
      if (scale < 1) {
        targetW = (size.width * scale).round().clamp(1, maxSide);
        targetH = (size.height * scale).round().clamp(1, maxSide);
      } else {
        targetW = size.width.round();
        targetH = size.height.round();
      }
    }

    Uint8List? compressed;
    try {
      // Предел обязателен. Нативный кодек на части устройств зависает на
      // некоторых снимках и НИКОГДА не возвращает future, а `try/catch` такой
      // вызов не ловит: зависший future не бросает — он просто не завершается.
      // На этом пути стоит человек: сохранение фото-виджета ждёт обновления
      // виджета, а оно ждёт сжатия. Жалоба @hi_no_kate (04.09.2026) звучала
      // как «после добавления фото бесконечная загрузка». Ту же грабку уже
      // закрывали в `MediaService.uploadFile`.
      compressed = await FlutterImageCompress.compressWithList(
        bytes,
        minWidth: targetW,
        minHeight: targetH,
        quality: 85,
      ).timeout(const Duration(seconds: 20));
    } catch (e) {
      // Таймаут кодека или формат не по зубам (например, avif): не беда,
      // ниже стоит запасной путь на движке самого Flutter.
      debugPrint('HomeWidgetService._shrinkForWidget: кодек не справился ($e)');
    }

    if (compressed == null || compressed.isEmpty ||
        compressed.length > kMaxWidgetPhotoBytes) {
      // Запасной путь отдаёт JPEG, а не PNG: PNG кадра 1200×1200 весит два-четыре
      // мегабайта, `widgetPhotoPayload` его отбраковывал, и при крупном оригинале
      // в контейнер не попадало ничего — путь оставался пустым навсегда. На
      // 06.09.2026 так жили 45% iPhone, у которых фото стоит на сервере.
      // Считает пакет `image` в отдельном изоляте: на главном это заметная пауза.
      // Изолят тоже под предел: `compute` поднимает его через плагинный мост,
      // и когда мост занят, ответа можно не дождаться никогда.
      Uint8List? byEngine;
      try {
        byEngine = await compute(_shrinkJob, _ShrinkJob(bytes, targetW))
            .timeout(const Duration(seconds: 20));
      } catch (e) {
        debugPrint('HomeWidgetService._shrinkForWidget: изолят не справился ($e)');
      }
      if (byEngine != null && byEngine.isNotEmpty) compressed = byEngine;
    }
    return widgetPhotoPayload(original: bytes, compressed: compressed);
  }

  /// Габариты картинки без полного разжатия — по ним считается целевой размер.
  Future<ui.Size?> _imageSize(Uint8List bytes) async {
    try {
      // Оба вызова идут в движок и на занятом устройстве возвращаются не
      // сразу. Без предела здесь вставала вся подготовка картинки.
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes)
          .timeout(const Duration(seconds: 8));
      final descriptor = await ui.ImageDescriptor.encoded(buffer)
          .timeout(const Duration(seconds: 8));
      final size = ui.Size(descriptor.width.toDouble(), descriptor.height.toDouble());
      descriptor.dispose();
      return size;
    } catch (e) {
      debugPrint('HomeWidgetService._imageSize failed: $e');
      return null;
    }
  }

  /// Работа для изолята: уменьшение снимка пакетом `image`.
  static Uint8List? _shrinkJob(_ShrinkJob job) =>
      shrinkToJpeg(job.bytes, job.maxSide);

  /// Готовит снимок для НЕпарных виджетов («дни вместе», «скучаю», фото-виджеты,
  /// сетка). Внутри та же связка сети, кодека и диска, что и у парного виджета,
  /// и тот же риск: любой шаг может не вернуться вовсе. Держим общий предел,
  /// иначе один залипший вызов останавливает подготовку всех остальных картинок
  /// прохода — на столе остаются свежие тексты и прежние фотографии.
  Future<String> _cachePhotoFromUrl(
    String url,
    String key, {
    int maxSide = 1200,
  }) async {
    try {
      return await _cachePhotoFromUrlInner(url, key, maxSide: maxSide)
          .timeout(_imageBudget);
    } on TimeoutException {
      debugPrint('_cachePhotoFromUrl($key): не уложились в ${_imageBudget.inSeconds}с');
      try {
        final dir = await getApplicationSupportDirectory().timeout(_ioStep);
        final prev = File('${dir.path}/widget_$key.jpg');
        if (prev.existsSync()) {
          return await _toWidgetReadablePath(prev.path, 'cache_$key')
              .timeout(_ioStep);
        }
      } catch (_) {}
      return '';
    }
  }

  Future<String> _cachePhotoFromUrlInner(
    String url,
    String key, {
    int maxSide = 1200,
  }) async {
    if (url.isEmpty) return '';
    final dir = await getApplicationSupportDirectory().timeout(_ioStep);
    final file = File('${dir.path}/widget_$key.jpg');
    final prefs = await SharedPreferences.getInstance();

    // Ссылка та же и файл на месте — в сеть не идём. Виджеты обновляются на
    // каждое событие партнёра (статус, настроение, трек, дебаунс 600 мс), и
    // без этой проверки один и тот же аватар выкачивался заново по десятку раз
    // в минуту. На раздаче это давало 94 ГБ в сутки — треть трафика сервера.
    // Правило общее с widget_service, разбор — в widget_photo_cache.dart.
    if (photoCacheDecision(
          url: url,
          cachedUrl: prefs.getString('${key}_src') ?? '',
          cachedPath: file.path,
          cachedFileExists: file.existsSync(),
          // Нулевой файл кэшем не считается: он залипал навсегда и виджет
          // показывал пустоту, пока человек не сменит фото (жалобы 30–31.08).
          cachedFileSize: file.existsSync() ? file.lengthSync() : 0,
        ) ==
        PhotoCacheAction.useCached) {
      return await _toWidgetReadablePath(file.path, 'cache_$key');
    }

    // Общий склад по самой ссылке. Один и тот же аватар просят разные виджеты
    // («дни вместе», «скучаю», «вместе»), и каждый качал его себе: замер на
    // эмуляторе дал 7 закачек одного файла там, где хватает одной. Имя склада
    // держит хэш ссылки и сторону сжатия, поэтому копия годится любому ключу.
    final sig = url.hashCode.toUnsigned(32).toRadixString(16);
    final shared = File('${dir.path}/widget_src_${sig}_$maxSide.jpg');
    if (shared.existsSync() && shared.lengthSync() >= kMinWidgetPhotoBytes) {
      await shared.copy(file.path);
      await prefs.setString('${key}_src', url);
      return await _toWidgetReadablePath(file.path, 'cache_$key');
    }

    try {
      final needsToken = PbMediaService().needsFileToken(url);
      // Legacy gs:// (Firebase) / sb:// (Supabase) БОЛЬШЕ НЕ резолвим — проект
      // полностью на PocketBase. Старые такие фото в виджете не подгрузятся
      // (отдаём кэш, если он есть). Новое медиа приходит как pb://.
      if (!needsToken && (url.startsWith('gs://') || url.startsWith('sb://'))) {
        return file.existsSync()
            ? await _toWidgetReadablePath(file.path, 'cache_$key')
            : '';
      }

      // Сеть трогает общий склад, и только если на телефоне пусто. Показал
      // экран эту аватарку — здесь она возьмётся с диска (widget_photo_store).
      // pb:// (PocketBase protected media) → HTTPS с file-токеном; токен
      // просим только для закачки. Токена нет — склад отдаст пусто, и ниже
      // останется прежний снимок.
      final bytes = await WidgetPhotoStore.instance.bytesFor(url, () async {
        if (!needsToken) return url;
        return PbMediaService().resolveUrlAuthed(url);
      });

      // Пустые байты — не картинка: записать их значило бы закрыть дорогу
      // повторной загрузке до самой смены фото.
      if (bytes != null && bytes.length >= kMinWidgetPhotoBytes) {
        final shrunk = await _shrinkForWidget(bytes, maxSide);
        if (shrunk == null) {
          debugPrint('_cachePhotoFromUrl($key): снимок не ужался, файл не пишем');
          return file.existsSync()
              ? await _toWidgetReadablePath(file.path, 'cache_$key')
              : '';
        }
        await file.writeAsBytes(shrunk).timeout(_ioStep);
        await shared.writeAsBytes(shrunk).timeout(_ioStep);
        // Ссылку запоминаем ТОЛЬКО после удачной записи: иначе битая попытка
        // закрыла бы дорогу повторной загрузке до самой смены фото.
        await prefs.setString('${key}_src', url);
        debugPrint('HomeWidgetService: photo cached → ${file.path}');
        return await _toWidgetReadablePath(file.path, 'cache_$key');
      }
      // Download failed — fall back to previously cached file if it exists
      if (file.existsSync()) {
        debugPrint('HomeWidgetService: склад пуст для $url, оставляем прежний файл');
        return await _toWidgetReadablePath(file.path, 'cache_$key');
      }
    } catch (e) {
      debugPrint('HomeWidgetService._cachePhotoFromUrl failed: $e');
      if (file.existsSync()) return await _toWidgetReadablePath(file.path, 'cache_$key');
    }
    return '';
  }

  // ════════════════════════════════════════════════════════════════════════
  //  6. НАСТРОЕНИЕ НА ЭКРАНЕ БЛОКИРОВКИ
  // ════════════════════════════════════════════════════════════════════════

  static const _lockScreenMoodEnabledKey = 'lock_screen_mood_enabled';

  Future<bool> getLockScreenMoodEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_lockScreenMoodEnabledKey) ?? false;
  }

  Future<void> setLockScreenMoodEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_lockScreenMoodEnabledKey, enabled);
    lockScreenMoodVersion.value++;
  }

  /// Растёт на каждом переключении плашки настроения. Главная слушает и
  /// перерисовывает плашку сразу: выключатель в листе уведомлений профиля
  /// раньше только писал настройку, и плашка появлялась лишь со сменой
  /// настроения (обращение 697, 04.12.2026: «тумблер включён, а не видно»).
  final ValueNotifier<int> lockScreenMoodVersion = ValueNotifier<int>(0);

  /// Синхронизирует настроение для виджета экрана блокировки.
  ///
  /// [enabled]                   — включён ли виджет.
  /// [moodEmojiAssetPath]        — путь к ассету моего эмодзи.
  /// [moodLabel]                 — моё настроение.
  /// [userName]                  — моё имя.
  /// [partnerMoodEmojiAssetPath] — путь к ассету партнёра.
  /// [partnerMoodLabel]          — настроение партнёра.
  /// [partnerUserName]           — имя партнёра.
  Future<void> syncLockScreenMood({
    required bool enabled,
    required String moodEmojiAssetPath,
    required String moodLabel,
    String userName = '',
    String partnerMoodEmojiAssetPath = '',
    String partnerMoodLabel = '',
    String partnerUserName = '',
  }) async {
    try {
      await HomeWidget.saveWidgetData<String>(
        'lock_mood_enabled',
        enabled ? '1' : '0',
      );

      // Моё настроение
      String myLocalPath = '';
      if (enabled && moodEmojiAssetPath.isNotEmpty) {
        myLocalPath = await _copyAssetToLocal(moodEmojiAssetPath);
      }
      await HomeWidget.saveWidgetData<String>(
        'lock_mood_emoji_path',
        myLocalPath,
      );
      await HomeWidget.saveWidgetData<String>(
        'lock_mood_label',
        enabled ? moodLabel : '',
      );
      await HomeWidget.saveWidgetData<String>('lock_mood_user_name', userName);

      // Настроение партнёра
      String partnerLocalPath = '';
      if (enabled && partnerMoodEmojiAssetPath.isNotEmpty) {
        partnerLocalPath = await _copyAssetToLocal(partnerMoodEmojiAssetPath);
      }
      await HomeWidget.saveWidgetData<String>(
        'lock_partner_mood_emoji_path',
        partnerLocalPath,
      );
      await HomeWidget.saveWidgetData<String>(
        'lock_partner_mood_label',
        enabled ? partnerMoodLabel : '',
      );
      await HomeWidget.saveWidgetData<String>(
        'lock_partner_mood_user_name',
        partnerUserName,
      );

      await WidgetUpdates.update(
        name: 'LockScreenMoodWidgetProvider',
        androidName: 'LockScreenMoodWidgetProvider',
      );
      debugPrint(
        'HomeWidgetService: lock screen mood synced — '
        'enabled=$enabled, me=$moodLabel, partner=$partnerMoodLabel',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncLockScreenMood failed: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ── 7. Фото-сетка ──
  // ═══════════════════════════════════════════════════════════════════════════

  /// Читает настройки ПАРТНЁРА из Firestore (photoGridCount + photoGridUrls),
  /// скачивает/кэширует фото и отправляет их в нативный виджет.
  /// Данные сохраняются per-widgetId, чтобы каждый экземпляр был уникальным.
  Future<void> refreshPhotoGrid(String groupId) async {
    if (groupId.isEmpty) return;
    try {
      final currentUserUid = PocketBaseService().userId ?? '';
      if (currentUserUid.isEmpty) return;

      // Определяем UID партнёра из members группы (1 read)
      // вместо чтения всей коллекции widgetData (N reads).
      final resolved = await _resolvePartnerFromGroup(groupId, currentUserUid);
      if (resolved == null) {
        debugPrint('HomeWidgetService.refreshPhotoGrid: group read failed');
        return;
      }
      final partnerUid = resolved.uid;
      if (partnerUid.isEmpty) return;

      // Читаем только документ партнёра (1 read вместо N)
      final partnerData = await _readWidgetData(groupId, partnerUid);
      if (partnerData == null) {
        debugPrint('HomeWidgetService.refreshPhotoGrid: no partner data');
        return;
      }

      final count = partnerData.photoGridCount;
      final urls = partnerData.photoGridUrls;

      // Кэшируем фото один раз (одинаковые для всех экземпляров)
      final List<String> localPaths = [];
      for (int i = 0; i < 4; i++) {
        final url = i < urls.length ? urls[i] : '';
        if (url.isNotEmpty) {
          final localPath = await _cachePhotoFromUrl(url, 'photo_grid_$i');
          localPaths.add(localPath);
        } else {
          localPaths.add('');
        }
      }

      // Сохраняем per-widget ключи для каждого экземпляра
      final widgetIds = await getPhotoGridWidgetIds();
      if (widgetIds.isEmpty) {
        // Fallback: глобальные ключи (если виджетов нет ещё — для совместимости)
        await HomeWidget.saveWidgetData<int>('photo_grid_count', count);
        for (int i = 0; i < 4; i++) {
          await HomeWidget.saveWidgetData<String>(
            'photo_grid_$i',
            localPaths[i],
          );
        }
      } else {
        for (final widgetId in widgetIds) {
          await HomeWidget.saveWidgetData<int>(
            'photo_grid_${widgetId}_count',
            count,
          );
          for (int i = 0; i < 4; i++) {
            await HomeWidget.saveWidgetData<String>(
              'photo_grid_${widgetId}_$i',
              localPaths[i],
            );
          }
        }
      }

      await WidgetUpdates.update(
        name: 'PhotoGridWidgetProvider',
        androidName: 'PhotoGridWidgetProvider',
      );
      debugPrint(
        'HomeWidgetService.refreshPhotoGrid: count=$count, urls=$urls, widgets=$widgetIds',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.refreshPhotoGrid failed: $e');
    }
  }

  // ── Фото-виджеты iPhone ──────────────────────────────────────────────────
  //
  // Расширение виджета читает СВОИ ключи: `ios_self_photo_path`,
  // `ios_partner_photo_path`, `ios_photo_day_path`, сетку `ios_photo_grid_*` и
  // каталоги `ios_photo_catalog_*` (из них человек выбирает снимок в «Изменить
  // виджет»). Ни одного из них приложение не писало — их не было в Dart вовсе,
  // поэтому все четыре фото-виджета на iPhone стояли пустыми с самого выхода в
  // App Store: белый прямоугольник, у которого даже подпись была чужая.
  //
  // Android эти виджеты наполняет по экземплярам (`photo_day_widget_<id>_*`),
  // и переносить сюда ту же схему нельзя: на iOS экземпляр выбирает фото сам,
  // через AppIntent, а приложение обязано лишь выложить каталог и умолчание.
  ///
  /// `null` в списке снимков — половина ещё не загружена: её ключи и каталог
  /// не трогаем вовсе. Пустой список — данные живые, а снимков нет: тогда
  /// ключ честно стираем. Правило общее с парным виджетом, см.
  /// pair_widget_payload.dart: без него холодный старт с невосстановленной
  /// сессией стирал фото с рабочего стола iPhone.
  /// Сколько всего отводим на каталог фото-виджетов iPhone.
  ///
  /// Внутри до пятнадцати снимков, и каждый идёт своим чередом через сеть,
  /// кодек и мост в контейнер. Даже с пределом на одну картинку весь обход в
  /// худшем случае растянулся бы на десять минут, а пробуждение по тихому пушу
  /// длится секунды. Что успели — то и покажем, остальное догонит следующий
  /// проход: он уже не пойдёт в сеть за тем, что лежит на диске.
  static const Duration _iosCatalogBudget = Duration(seconds: 90);

  // ── Фото из заданий дня в «Фото партнёра» ──
  //
  // Настройка лежит в HomeWidgetPreferences, а не в обычных prefs: её читает
  // и фоновое обновление виджетов, где своего экрана нет.

  Future<bool> getPartnerTaskPhotos() async =>
      (await HomeWidget.getWidgetData<String>(kPartnerTaskPhotosKey)) == '1';

  Future<void> setPartnerTaskPhotos(bool on) async {
    await HomeWidget.saveWidgetData<String>(kPartnerTaskPhotosKey, on ? '1' : '0');
    _taskPhotosCache.clear();
    invalidateWidgetDataCache();
  }

  final Map<String, ({DateTime at, List<String> urls})> _taskPhotosCache = {};

  /// Карусель «Фото партнёра» плюс его снимки из заданий дня, если человек
  /// это включил. Лента читается не чаще раза в 10 минут на пару.
  Future<List<String>> _withPartnerTaskPhotos(
    List<String> sent, {
    String? groupId,
    String? partnerUid,
  }) async {
    try {
      if (!await getPartnerTaskPhotos()) return sent;
      final g = groupId ??
          (await HomeWidget.getWidgetData<String>('love_widget_group_id')) ??
          '';
      final p = partnerUid ??
          (await HomeWidget.getWidgetData<String>('love_widget_partner_uid')) ??
          '';
      if (g.isEmpty || p.isEmpty) return sent;
      final key = '$g|$p';
      final hit = _taskPhotosCache[key];
      List<String> tasks;
      if (hit != null &&
          DateTime.now().difference(hit.at) < const Duration(minutes: 10)) {
        tasks = hit.urls;
      } else {
        final recs = await PbDataService().loadMemories(g, limit: 60);
        final memories = <Memory>[];
        for (final r in recs) {
          try {
            memories.add(Memory.fromPb(r));
          } catch (_) {}
        }
        tasks = partnerTaskPhotos(memories, partnerUid: p);
        _taskPhotosCache[key] = (at: DateTime.now(), urls: tasks);
      }
      return mergePartnerCarousel(sent, tasks);
    } catch (e) {
      debugPrint('HomeWidgetService._withPartnerTaskPhotos failed: $e');
      return sent;
    }
  }

  Future<void> syncIosPhotoWidgets({
    required List<String>? myPhotos,
    required List<String>? partnerPhotos,
    String partnerName = '',
    String dayPhotoUrl = '',
    String dayAuthor = '',
    List<String>? gridPhotos,
  }) async {
    if (!Platform.isIOS) return;
    try {
      await _syncIosPhotoWidgets(
        myPhotos: myPhotos,
        partnerPhotos: partnerPhotos,
        partnerName: partnerName,
        dayPhotoUrl: dayPhotoUrl,
        dayAuthor: dayAuthor,
        gridPhotos: gridPhotos,
      ).timeout(_iosCatalogBudget);
    } on TimeoutException {
      debugPrint(
        'syncIosPhotoWidgets: каталог не уложился в ${_iosCatalogBudget.inSeconds}с',
      );
    }
  }

  Future<void> _syncIosPhotoWidgets({
    required List<String>? myPhotos,
    required List<String>? partnerPhotos,
    String partnerName = '',
    String dayPhotoUrl = '',
    String dayAuthor = '',
    List<String>? gridPhotos,
  }) async {
    if (partnerPhotos != null) {
      partnerPhotos = await _withPartnerTaskPhotos(partnerPhotos);
    }
    if (myPhotos == null && partnerPhotos == null && gridPhotos == null) return;
    // «Фото дня» на айфоне не наполнялось НИКОГДА: единственное место, где
    // пишется `ios_photo_day_path`, лежит за списком Android-виджетов
    // (`getPhotoDayWidgetIds` на iOS всегда пуст), и до него дело не доходило.
    // В самоотчётах из Bugsink ключ пуст у всех до единого (19.08.2026).
    // Настроек экземпляра у виджета здесь нет, поэтому снимок выбирается
    // правилом [iosDayPhoto] — оно под тестами.
    if (dayPhotoUrl.isEmpty) {
      final day = iosDayPhoto(
        mine: myPhotos,
        theirs: partnerPhotos,
        myName: PbAuthService().currentProfile()?['displayName'] as String? ?? '',
        partnerName: partnerName,
      );
      dayPhotoUrl = day.url;
      if (dayAuthor.isEmpty) dayAuthor = day.author;
    }
    try {
      // Каталог: до пяти снимков каждого вида, у фото партнёра до десяти —
      // виджет на iPhone листает их раз в 15 минут, как карусель на Android
      // (обращение 284). Каждый файл лежит в общем контейнере и занимает место.
      Future<List<Map<String, String>>> catalog(
        List<String> urls,
        String prefix,
        String label, {
        int limit = 5,
      }) async {
        final out = <Map<String, String>>[];
        for (var i = 0; i < urls.length && i < limit; i++) {
          final url = urls[i];
          if (url.isEmpty) continue;
          final path = await _cachePhotoFromUrl(url, '${prefix}_$i');
          if (path.isEmpty) continue;
          out.add({
            'id': '${prefix}_$i',
            'label': out.isEmpty ? label : '$label ${out.length + 1}',
            'path': path,
          });
        }
        return out;
      }

      final mine = myPhotos == null
          ? null
          : await catalog(myPhotos, 'ios_self', ruEn('Моё фото', 'My photo'));
      final theirs = partnerPhotos == null
          ? null
          : await catalog(
              partnerPhotos,
              'ios_partner',
              partnerName.isEmpty
                  ? ruEn('Фото партнёра', "Partner's photo")
                  : '${ruEn('Фото', 'Photo')} · $partnerName',
              limit: 10,
            );
      final day = dayPhotoUrl.isEmpty
          ? <Map<String, String>>[]
          : await catalog([dayPhotoUrl], 'ios_day', ruEn('Фото дня', 'Photo of the day'));

      Future<void> put(String key, String value) =>
          HomeWidget.saveWidgetData<String>(key, value);

      if (mine != null) {
        await put(
            'ios_self_photo_path', mine.isEmpty ? '' : mine.first['path']!);
        await put('ios_photo_catalog_self', jsonEncode(mine));
      }
      if (theirs != null) {
        await put('ios_partner_photo_path',
            theirs.isEmpty ? '' : theirs.first['path']!);
        await put('ios_partner_photo_author', partnerName);
        await put('ios_photo_catalog_partner', jsonEncode(theirs));
      }
      if (dayPhotoUrl.isNotEmpty || day.isNotEmpty) {
        await put('ios_photo_day_path', day.isEmpty ? '' : day.first['path']!);
        await put('ios_photo_day_author', dayAuthor);
        await put('ios_photo_catalog_day', jsonEncode(day));
      }

      // Сетка: до четырёх плиток, счётчик пишем числом — Store читает и число,
      // и строку, но число честнее.
      var filled = 0;
      if (gridPhotos != null) {
        final grid = <String>[];
        for (var i = 0; i < 4; i++) {
          final url = i < gridPhotos.length ? gridPhotos[i] : '';
          final path =
              url.isEmpty ? '' : await _cachePhotoFromUrl(url, 'ios_grid_$i');
          grid.add(path);
          await put('ios_photo_grid_$i', path);
        }
        filled = grid.where((p) => p.isNotEmpty).length;
        await HomeWidget.saveWidgetData<int>(
          'ios_photo_grid_count',
          filled == 0 ? 1 : filled,
        );
      }

      for (final name in const [
        'SelfPhotoWidgetProvider',
        'PartnerPhotoWidgetProvider',
        'PhotoDayWidgetProvider',
        'PhotoGridWidgetProvider',
      ]) {
        await WidgetUpdates.update(name: name, androidName: name);
      }
      debugPrint(
        'HomeWidgetService.syncIosPhotoWidgets: свои ${mine?.length ?? '—'}, '
        'партнёрские ${theirs?.length ?? '—'}, сетка $filled',
      );
    } catch (e) {
      debugPrint('HomeWidgetService.syncIosPhotoWidgets failed: $e');
    }
  }

  // ── Скопировать Flutter-ассет (emoji PNG) в локальный файл ──
  Future<String> _copyAssetToLocal(String assetPath) async {
    if (assetPath.isEmpty) return '';
    // Удалённое настроение из каталога (публичный URL) — нативный виджет умеет
    // только локальные файлы, поэтому качаем картинку в файл (один раз, кэш на
    // диске). При сбое — классический бандл-ассет по id (имя файла URL = id).
    if (assetPath.startsWith('http://') || assetPath.startsWith('https://')) {
      return _downloadToLocal(assetPath);
    }
    try {
      final dir = await getApplicationSupportDirectory();
      final fileName = assetPath.split('/').last;
      final file = File('${dir.path}/widget_mood_$fileName');

      // Если уже скопировано — не копируем повторно (но на iOS всё равно отдаём
      // путь из App Group контейнера, иначе виджет файл не прочитает).
      if (file.existsSync()) {
        return await _toWidgetReadablePath(file.path, 'mood_$fileName');
      }

      // Грузим ассет; если его нет в этой сборке (партнёр прислал эмодзи из
      // пака, которого у нас нет — постепенный раскат) — падаем на эквивалент
      // из классического пака, чтобы вместо пустоты показать смайлик.
      ByteData? bytes;
      try {
        bytes = await rootBundle.load(assetPath);
      } catch (_) {
        final fallback = MoodOption.classicFallbackFor(assetPath);
        if (fallback != null) bytes = await rootBundle.load(fallback);
      }
      if (bytes == null) return '';
      await file.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      debugPrint('HomeWidgetService: asset copied → ${file.path}');
      return await _toWidgetReadablePath(file.path, 'mood_$fileName');
    } catch (e) {
      debugPrint('HomeWidgetService._copyAssetToLocal failed: $e');
    }
    return '';
  }

  /// Скачать удалённую картинку настроения (URL каталога) в локальный файл для
  /// нативного виджета. Имя файла — по hash URL (разные паки с одинаковым именем
  /// файла не конфликтуют). При сбое сети — классический бандл-ассет по id.
  Future<String> _downloadToLocal(String url) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/widget_mood_url_${url.hashCode}.webp');
      final moodName = 'mood_url_${url.hashCode}';
      if (file.existsSync()) {
        return await _toWidgetReadablePath(file.path, moodName);
      }
      // Та же картинка настроения, что у widget_service: один склад на двоих.
      final resp =
          await WidgetPhotoStore.instance.bytesFor(url, () async => url);
      if (resp != null && resp.isNotEmpty) {
        await file.writeAsBytes(resp);
        debugPrint('HomeWidgetService: mood url downloaded → ${file.path}');
        return await _toWidgetReadablePath(file.path, moodName);
      }
    } catch (e) {
      debugPrint('HomeWidgetService._downloadToLocal failed: $e');
    }
    final fallback = MoodOption.classicFallbackFor(url);
    if (fallback != null) return _copyAssetToLocal(fallback);
    return '';
  }
}

class _CachedWidgetData {
  final Map<String, String>? data;
  final DateTime timestamp;
  _CachedWidgetData(this.data) : timestamp = DateTime.now();
  bool get isFresh =>
      DateTime.now().difference(timestamp) < HomeWidgetService._widgetDataCacheTtl;
}

class _CachedRelStats {
  final int memoriesCount;
  final int drawingsCount;
  final int missYouCount;
  final DateTime timestamp;
  _CachedRelStats({
    required this.memoriesCount,
    required this.drawingsCount,
    required this.missYouCount,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
  bool get isFresh =>
      DateTime.now().difference(timestamp) < HomeWidgetService._relStatsCacheTtl;
}

/// Задание для изолята: байты снимка и предел по большей стороне.
class _ShrinkJob {
  const _ShrinkJob(this.bytes, this.maxSide);
  final Uint8List bytes;
  final int maxSide;
}

/// Номера виджетов из записи, которую ведёт `WidgetIdRegistry.kt`: JSON-список
/// чисел. Мусор и пустота дают пустой список.
List<int> widgetIdsFromPrefs(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw);
    if (list is! List) return const [];
    return list
        .map((id) => id is int ? id : int.tryParse(id.toString()))
        .whereType<int>()
        .toList();
  } catch (_) {
    return const [];
  }
}
