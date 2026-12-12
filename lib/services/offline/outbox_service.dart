import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sembast/sembast_io.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:video_compress/video_compress.dart';

import '../pb_data_service.dart';
import '../pb_media_service.dart';
import '../pocketbase_service.dart';
import 'backoff.dart';
import 'connectivity_service.dart';
import 'local_store.dart';
import '../../models/memory_reaction.dart';
import '../note_send_status.dart';
import '../chat/chat_media_sender.dart';

/// Очередь офлайн-записи (outbox).
///
/// Мутации сначала оптимистично попадают в локальный кэш (UI обновляется сразу),
/// затем кладутся СЮДА; при наличии сети очередь сливается на сервер по FIFO.
/// Хранится в том же sembast-файле, что и кэш (стор `outbox`, авто-инкрементный
/// ключ = порядок отправки), поэтому переживает перезапуск и чистится вместе с
/// кэшем при выходе/смене пользователя.
///
/// Идемпотентность: операции построены так, чтобы повтор после «ложного провала»
/// (ответ потерян, но сервер применил) не ломал данные — upsert по id, delete с
/// 404-как-успех, set-saved по желаемому состоянию. Исключение — counterInc
/// (инкремент счётчика-подсказки): возможен косметический дрейф, как и в текущем
/// онлайн-коде.
/// Предел на одну операцию очереди.
///
/// Двадцати секунд хватает любой записи в базу, но не кружку: его сперва
/// жмёт кодек (до трёх минут на слабом телефоне), потом он грузится. Пока
/// предел был общим, почти каждый кружок «проваливался» по таймауту, хотя
/// работа продолжалась, и очередь запускала вторую отправку поверх первой.
/// После пяти таких провалов кружок отравлялся — иногда уже доехав.
Duration outboxOpTimeout(String type) => switch (type) {
      'chatNote' => const Duration(minutes: 8),
      // Альбом из десяти видео: сжатие каждого и загрузка частями. Предел
      // большой, но не вечный: загрузка частями продолжит после повтора.
      'chatMedia' => const Duration(minutes: 30),
      'chatVoice' => const Duration(minutes: 3),
      // Картинка заливки тянет мегабайт-другой: двадцати секунд по мобильной
      // сети не хватает, а повтор заливает файл заново.
      'strokeImageAdd' => const Duration(minutes: 3),
      _ => const Duration(seconds: 20),
    };

class OutboxService {
  OutboxService._();
  static final OutboxService instance = OutboxService._();
  factory OutboxService() => instance;

  final StoreRef<int, Map<String, Object?>> _store =
      intMapStoreFactory.store('outbox');
  final StoreRef<int, Map<String, Object?>> _poison =
      intMapStoreFactory.store('outbox_poison');
  // Раньше 8: обречённая запись жила 1,2,4,…,32 c ≈ 2-3 мин до «отравления»,
  // всё это время держала счётчик → плашка «Синхронизация…» не уходила.
  // 5 попыток (1+2+4+8+16 ≈ 31 c) — обречённая операция быстро уезжает в poison
  // (кликабельная плашка «повторить»), а не висит в лимбо. Записи идемпотентны,
  // так что при реальном транзиенте до 5 попыток обычно хватает.
  static const int _maxAttempts = 5;

  bool _flushing = false;

  /// Пока слив в полёте, пришли новые операции — значит нужен ещё один проход.
  /// Без этого флага хвост очереди ждал следующего действия человека.
  bool _rerunRequested = false;
  int _retryAttempt = 0;
  Timer? _retryTimer;

  /// ТОЛЬКО для тестов: подменить применение операции, чтобы не ходить в сеть.
  @visibleForTesting
  Future<bool> Function(String type, Map<String, dynamic> payload)?
      applyOverride;

  /// Когда очередь впервые перестала пустеть — чтобы отличить долгую отправку
  /// от залипания и один раз рассказать о нём в Bugsink.
  DateTime? _busySince;
  bool _stuckReported = false;
  StreamSubscription<bool>? _connSub;

  /// Число операций в очереди (для индикатора «ожидает синхронизации»).
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);

  /// Число «живых» операций — свежих (attempts == 0), ещё ни разу не падавших.
  /// Плашка-спиннер «Синхронизация…» завязана на ЭТО, а не на pendingCount:
  /// запись, зависшая в backoff после провала, больше НЕ держит спиннер (иначе
  /// одна обречённая операция крутила «вечную синхронизацию» до отравления).
  final ValueNotifier<int> activeCount = ValueNotifier<int>(0);

  /// Число «ядовитых» операций (сервер упорно отвергает) — для UI повтора.
  final ValueNotifier<int> poisonCount = ValueNotifier<int>(0);

  /// Ключи записей (collection:id) с НЕотправленными правками. Кэш-слой
  /// ([PbRealtimeService]) не перезатирает их серверными данными до подтверждения
  /// отправки — иначе оптимистичная правка «откатывается» серверным стейлом
  /// (маскот телепортируется назад, настроение/статус возвращается).
  final Set<String> _pendingKeys = <String>{};

  /// Есть ли в очереди неотправленная правка записи [id] коллекции [collection].
  bool isPending(String collection, String id) =>
      id.isNotEmpty && _pendingKeys.contains('$collection:$id');

  /// Открытые окна [watchPending]: каждое копит ключи всех записей, что
  /// побывали в очереди, пока окно открыто.
  final List<PendingWatch> _watches = [];

  /// Открыть окно наблюдения за очередью. [isPending] отвечает только про
  /// «сейчас»: запись может встать в очередь и уехать на сервер целиком между
  /// двумя такими вопросами, и сверка ленты удаляла её как лишнюю (14.10.2026).
  /// Окно помнит её до [PendingWatch.close].
  PendingWatch watchPending() {
    final w = PendingWatch._(this, _pendingKeys);
    _watches.add(w);
    return w;
  }

  /// Ключи записей, чья отправка сдалась после [_maxAttempts] попыток. Без них
  /// такая запись выглядела отправленной: из очереди она пропадает, а на
  /// сервер так и не доехала.
  final Set<String> _poisonKeys = <String>{};

  /// Отправка записи [id] сдалась и ждёт повтора руками.
  bool isPoisoned(String collection, String id) =>
      id.isNotEmpty && _poisonKeys.contains('$collection:$id');

  /// Вернуть в очередь только операции одной записи (кнопка «Повторить» у
  /// конкретного сообщения), остальные отравленные не трогаем.
  Future<void> retryPoisonFor(String collection, String id) async {
    final db = await LocalStore.instance.database();
    if (db == null) return;
    final key = '$collection:$id';
    for (final s in await _poison.find(db)) {
      if (_parseOp(s.value)?.rkey != key) continue;
      await _store.add(db, {
        'type': s.value['type'],
        'payload': s.value['payload'],
        'attempts': 0,
      });
      await _poison.record(s.key).delete(db);
    }
    await _updatePending();
    unawaited(flush());
  }

  /// Ключи операций, которые прямо сейчас обрабатывает flush (сетевые вызовы
  /// параллельных полос) — коалесинг в них НЕ мёржит (иначе гонка: применилось
  /// бы старое, а новое потерялось при delete).
  final Set<int> _inflightKeys = <int>{};

  /// Максимум одновременных «полос» слива. Полоса = FIFO-цепочка операций одной
  /// записи (rkey); операции без rkey — каждая своя полоса. Полосы независимы по
  /// порядку → сливаем параллельно: очередь после офлайна уходит в ~K раз быстрее
  /// (N×RTT → N/K×RTT), а завистая операция тормозит только свою полосу. K
  /// маленькое, чтобы не штормить сервер (писатель SQLite всё равно один).
  static const int _maxParallelLanes = 4;

  Future<void> init() async {
    _connSub ??= ConnectivityService.instance.onOnlineChanged.listen((online) {
      if (online) unawaited(flush());
    });
    await _updatePending();
    unawaited(flush()); // дослать то, что осталось с прошлой офлайн-сессии
  }

  /// Поставить операцию в очередь. Онлайн → сразу пробуем слить.
  Future<void> enqueue(String type, Map<String, dynamic> payload) async {
    final db = await LocalStore.instance.database();
    if (db == null) return;
    // Коалесинг: склеиваем/заменяем совместимые операции, чтобы не копить дубли
    // (повторные инкременты, многократные правки одного поля и т.п.).
    final merged = await _coalesce(db, type, payload);
    if (!merged) {
      await _store.add(db, {'type': type, 'payload': payload, 'attempts': 0});
    }
    await _updatePending();
    if (ConnectivityService.instance.isOnline) unawaited(flush());
  }

  /// Слить очередь. Защищён от параллельного запуска.
  ///
  /// Очередь раскладывается на «полосы»: операции ОДНОЙ записи (rkey) образуют
  /// FIFO-цепочку (позднюю правку нельзя применить раньше ранней), операции без
  /// rkey ни с чем не конфликтуют — каждая в своей полосе. Полосы независимы →
  /// сливаются ПАРАЛЛЕЛЬНО (кап [_maxParallelLanes]): очередь после офлайна
  /// уходит в ~K раз быстрее, а упавшая/зависшая операция придерживает только
  /// СВОЮ полосу (раньше одна медленная операция — напр. группа через patch-map
  /// под нагрузкой — держала за собой настроение/чат/воспоминания, и плашка
  /// «Синхронизация…» залипала).
  Future<void> flush() async {
    if (_flushing) {
      // Слив уже идёт: операции, поставленные прямо сейчас, в текущий проход не
      // попадут (полосы разложены в начале). Запоминаем, что нужен ещё один.
      _rerunRequested = true;
      return;
    }
    if (!ConnectivityService.instance.isOnline) return;
    // Флаг ставится ДО первого await. Раньше он вставал после ожидания базы,
    // и два вызова подряд (enqueue зовёт flush сам) проходили проверку оба:
    // одна операция уходила дважды, у мазка без id записи это две копии на
    // сервере (TOG-12, на одном холсте мазки лежали по 12 раз).
    _flushing = true;
    final db = await LocalStore.instance.database();
    if (db == null) {
      _flushing = false;
      return;
    }
    var anyFailed = false;
    try {
      final all = await _store.find(
        db,
        finder: Finder(sortOrders: [SortOrder(Field.key)]),
      );
      // Раскладка на полосы. Разбор записи ЗАЩИЩЁН: одна повреждённая запись
      // (например, payload иной формы из старой версии приложения) не должна
      // абортить весь flush. Раньше брошенное здесь исключение вылетало во
      // внешний catch → НИ ОДНА операция не обрабатывалась, очередь замораживалась
      // навсегда. Битую запись просто выбрасываем — она невосстановима.
      final lanes = <List<int>>[]; // полоса = ключи операций в FIFO-порядке
      final laneByRkey = <String, List<int>>{};
      for (final snap in all) {
        final parsed = _parseOp(snap.value);
        if (parsed == null) {
          debugPrint('Outbox: повреждённая запись ${snap.key} удалена из очереди');
          await _store.record(snap.key).delete(db);
          continue;
        }
        final rkey = parsed.rkey;
        if (rkey == null) {
          lanes.add([snap.key]);
        } else {
          final lane = laneByRkey[rkey];
          if (lane != null) {
            lane.add(snap.key);
          } else {
            final l = [snap.key];
            laneByRkey[rkey] = l;
            lanes.add(l);
          }
        }
      }
      // Пул воркеров: до _maxParallelLanes полос одновременно. Dart однопоточен —
      // между await нет гонок по общему стейту, «параллелится» только ожидание
      // сети (K сетевых вызовов в полёте).
      var next = 0;
      Future<void> worker() async {
        while (next < lanes.length) {
          final lane = lanes[next++];
          if (await _flushLane(db, lane)) anyFailed = true;
        }
      }
      final n =
          lanes.length < _maxParallelLanes ? lanes.length : _maxParallelLanes;
      await Future.wait([for (var i = 0; i < n; i++) worker()]);
      if (anyFailed) {
        _scheduleRetry();
      } else {
        _retryAttempt = 0;
      }
    } catch (e) {
      debugPrint('Outbox.flush error: $e');
      _scheduleRetry();
    } finally {
      _inflightKeys.clear();
      _flushing = false;
      await _updatePending();
      // Хвост, приехавший во время прохода, досылаем сразу: иначе он лежит с
      // attempts == 0, держит счётчик «живых» операций и плашку до следующего
      // действия человека.
      if (_rerunRequested) {
        _rerunRequested = false;
        if (ConnectivityService.instance.isOnline &&
            pendingCount.value > 0) {
          unawaited(flush());
        }
      }
    }
  }

  /// Слить одну полосу (FIFO-цепочку операций одной записи). true → полоса
  /// не дослана (провал/обрыв сети) и нужен retry-проход.
  Future<bool> _flushLane(Database db, List<int> lane) async {
    for (var i = 0; i < lane.length; i++) {
      if (!ConnectivityService.instance.isOnline) {
        return true; // сеть пропала — остальное дошлём при возврате сети
      }
      final key = lane[i];
      // ПЕРЕЧИТЫВАЕМ операцию из БД непосредственно перед отправкой: пока полоса
      // ждала своей очереди, enqueue мог коалесингом смёржить в неё новую правку —
      // применение стейл-снапшота с начала flush тихо теряло бы смерженное
      // (применили старое → удалили запись вместе с новым payload).
      final value = await _store.record(key).get(db);
      if (value == null) continue; // уже удалена (аннигиляция create+delete)
      final parsed = _parseOp(value);
      if (parsed == null) {
        debugPrint('Outbox: повреждённая запись $key удалена из очереди');
        await _store.record(key).delete(db);
        continue;
      }
      _inflightKeys.add(key); // коалесинг не должен мёржить в обрабатываемую
      bool ok;
      try {
        // Жёсткий потолок на операцию: ни один зависший сетевой вызов не должен
        // заморозить полосу (был баг «Синхронизация…(N)» не уходила, пока flush
        // вечно ждал повисший без таймаута запрос). По таймауту/исключению →
        // как провал → ретрай; операции идемпотентны по id.
        final apply = applyOverride ?? _apply;
        ok = await apply(parsed.type, parsed.payload)
            .timeout(outboxOpTimeout(parsed.type), onTimeout: () => false);
      } catch (_) {
        ok = false;
      } finally {
        _inflightKeys.remove(key);
      }
      if (ok) {
        await _store.record(key).delete(db);
        continue;
      }
      // Провал: считаем попытки. Сервис-методы PB глотают ошибку и возвращают
      // false (не отличить транзиент от перманента) → отправляем в «отравленные»
      // по лимиту попыток, чтобы одна битая операция не висела вечно.
      final next = parsed.attempts + 1;
      if (next >= _maxAttempts) {
        await _poison.add(db, {
          ...value,
          'attempts': next,
          'failedAt': DateTime.now().toIso8601String(),
        });
        await _store.record(key).delete(db);
        // Следующие правки этой записи идут тем же проходом и спрашивают
        // [isPoisoned]: без отметки сейчас они сочли бы запись пропавшей.
        if (parsed.rkey case final rkey?) _poisonKeys.add(rkey);
        debugPrint('Outbox: операция «${parsed.type}» отравлена после $next попыток');
        continue; // запись разблокирована — даём ход следующим её правкам
      }
      await _store.record(key).update(db, {'attempts': next});
      // Не применяем позднюю правку раньше ранней: остаток полосы ждёт
      // следующего flush.
      return true;
    }
    return false;
  }

  /// Очередь, которая не пустеет минутами, — это дефект, а не «медленная сеть»:
  /// человек видит вечную плашку «Синхронизация…». Один раз сообщаем, что
  /// именно висит, иначе причину не найти.
  Future<void> _reportIfStuck() async {
    final active = activeCount.value;
    if (active == 0) {
      _busySince = null;
      _stuckReported = false;
      return;
    }
    _busySince ??= DateTime.now();
    if (_stuckReported) return;
    if (DateTime.now().difference(_busySince!) < const Duration(minutes: 2)) {
      return;
    }
    _stuckReported = true;

    final types = <String, int>{};
    try {
      final db = await LocalStore.instance.database();
      if (db == null) return;
      for (final snap in await _store.find(db)) {
        final t = (snap.value['type'] ?? '?').toString();
        types[t] = (types[t] ?? 0) + 1;
      }
    } catch (_) {}

    unawaited(Sentry.captureMessage(
      'outbox stuck: $active операций не уходят',
      withScope: (scope) {
        scope.level = SentryLevel.warning;
        scope.setExtra('active', active.toString());
        scope.setExtra('poison', poisonCount.value.toString());
        scope.setExtra('types', types.toString());
      },
    ));
  }

  /// Запись (collection:id), которую затрагивает операция — для сохранения
  /// порядка правок одной записи при не-блокирующем сливе. null → операция ни с
  /// чем не конфликтует по порядку (можно слать независимо).
  String? _recordKeyOf(String type, Map<String, dynamic> p) {
    String? k(String col, Object? id) {
      final s = id?.toString() ?? '';
      return s.isEmpty ? null : '$col:$s';
    }
    switch (type) {
      case 'memoryUpsert':
      case 'memoryDelete':
        return k('memories', p['id']);
      case 'memorySetSaved':
      case 'memorySetReaction':
      case 'memoryBumpComments':
      case 'memorySticker':
        return k('memories', p['memoryId']);
      case 'commentUpsert':
      case 'commentDelete':
        return k('memory_comments', p['id']);
      case 'moodUpsert':
        return k('mood_entries', (p['entry'] as Map?)?['id']);
      case 'moodDelete':
        return k('mood_entries', p['id']);
      case 'strokeAdd':
      case 'strokeImageAdd':
      case 'strokeDelete':
        return k('canvas_strokes', p['id']);
      case 'cycleUpsert':
        return k('cycle_entries', (p['entry'] as Map?)?['id']);
      case 'cycleDelete':
        return k('cycle_entries', p['id']);
      // Переключение видимости и стирание трогают все записи разом, поэтому
      // делят один ключ с самими записями — иначе порядок разъедется.
      case 'cycleShareAll':
      case 'cycleWipe':
        return k('cycle_entries', p['groupId']);
      case 'wishUpsert':
        return k('wishes', (p['wish'] as Map?)?['id']);
      case 'wishMark':
      case 'wishDelete':
        return k('wishes', p['id']);
      case 'wishReserve':
        return k('wish_reservations', (p['res'] as Map?)?['id']);
      case 'wishReserveDelete':
        return k('wish_reservations', p['id']);
      case 'wishCategoryUpsert':
        return k('wish_categories', (p['kind'] as Map?)?['id']);
      case 'wishCategoryDelete':
        return k('wish_categories', p['id']);
      case 'dateUpsert':
        return k('pair_dates', (p['date'] as Map?)?['id']);
      case 'dateDelete':
        return k('pair_dates', p['id']);
      case 'pointUpsert':
        return k('pair_points', (p['point'] as Map?)?['id']);
      case 'pointDelete':
        return k('pair_points', p['id']);
      case 'chatUpsert':
      case 'chatVoice':
      case 'chatNote':
      case 'chatMedia':
      case 'chatUpdate':
      case 'chatSetReaction':
        return k('chat_messages', p['id']);
      case 'mascotUpsert':
        return k('mascots', (p['mascot'] as Map?)?['id']);
      case 'mascotDelete':
      case 'mascotUpdateFields':
        return k('mascots', p['mascotId']);
      // все правки полей самой группы делят один ключ — их порядок важен.
      case 'counterInc':
      case 'groupUpdateFields':
      case 'groupSetMemberMood':
      case 'groupSetMemberAilment':
      case 'groupSetStatus':
        return k('groups', p['groupId']);
      default:
        return null;
    }
  }

  /// Безопасный разбор записи очереди. Возвращает null, если запись повреждена
  /// (payload не Map / неожиданная форма у moodUpsert/mascotUpsert и т.п.) —
  /// тогда вызывающий её выбрасывает, а не роняет весь проход очереди.
  _ParsedOp? _parseOp(Map<String, Object?> value) {
    try {
      final type = value['type'] as String? ?? '';
      final payload =
          Map<String, dynamic>.from((value['payload'] as Map?) ?? const {});
      final attempts = (value['attempts'] as num?)?.toInt() ?? 0;
      return _ParsedOp(type, payload, attempts, _recordKeyOf(type, payload));
    } catch (_) {
      return null;
    }
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    final ms = backoffMs(_retryAttempt);
    _retryAttempt++;
    _retryTimer = Timer(Duration(milliseconds: ms), () {
      if (ConnectivityService.instance.isOnline) unawaited(flush());
    });
  }

  Future<void> _updatePending() async {
    final db = await LocalStore.instance.database();
    if (db == null) {
      pendingCount.value = 0;
      activeCount.value = 0;
      poisonCount.value = 0;
      _pendingKeys.clear();
      _poisonKeys.clear();
      return;
    }
    final snaps = await _store.find(db);
    pendingCount.value = snaps.length;
    // «Живые» = ещё не падавшие: спиннер должен реагировать на реальный синк, а
    // не на записи, застрявшие в backoff (attempts > 0).
    var active = 0;
    for (final s in snaps) {
      if (((s.value['attempts'] as num?)?.toInt() ?? 0) == 0) active++;
    }
    activeCount.value = active;
    unawaited(_reportIfStuck());
    final poison = await _poison.find(db);
    _poisonKeys
      ..clear()
      ..addAll([
        for (final s in poison)
          if (_parseOp(s.value)?.rkey case final k?) k,
      ]);
    poisonCount.value = poison.length;
    // Пересчитываем «грязные» ключи: записи с неотправленными правками, которые
    // кэш-слой не должен перезатирать серверным стейлом. Разбор защищён
    // (_parseOp) — битая запись не должна ронять пересчёт счётчика.
    final keys = <String>{};
    for (final s in snaps) {
      final k = _parseOp(s.value)?.rkey;
      if (k != null) keys.add(k);
    }
    _pendingKeys
      ..clear()
      ..addAll(keys);
    for (final w in _watches) {
      w._seen.addAll(keys);
    }
  }

  /// Полная очистка очереди (logout/смена пользователя).
  Future<void> clear() async {
    final db = await LocalStore.instance.database();
    if (db != null) {
      await _store.delete(db);
      await _poison.delete(db);
    }
    pendingCount.value = 0;
    activeCount.value = 0;
    poisonCount.value = 0;
  }

  /// Снять ждущие операции одной записи — крестик на кольце загрузки
  /// вложений: отправка отменена, досылать нечего. Обрабатываемая сейчас
  /// операция останавливается своим флагом отмены и после этого не повторится.
  Future<void> dropPendingFor(String collection, String id) async {
    final db = await LocalStore.instance.database();
    if (db == null || id.isEmpty) return;
    final key = '$collection:$id';
    for (final s in await _store.find(db)) {
      if (_parseOp(s.value)?.rkey == key) await _store.record(s.key).delete(db);
    }
    await _updatePending();
  }

  /// Выбросить сдавшиеся операции одной записи: её удалили, и досылать нечего
  /// (TOG-79, обращение 569 — удалённый кружок держал плашку «Не сохранилось»).
  Future<void> dropPoisonFor(String collection, String id) async {
    final db = await LocalStore.instance.database();
    if (db == null || id.isEmpty) return;
    final key = '$collection:$id';
    for (final s in await _poison.find(db)) {
      if (_parseOp(s.value)?.rkey == key) await _poison.record(s.key).delete(db);
    }
    await _updatePending();
  }

  /// Подмена [dropAllPoison] в тестах плашки: настоящей базы там нет.
  @visibleForTesting
  static Future<void> Function()? debugDropAll;

  /// Выбросить все сдавшиеся операции — «Убрать» на плашке после
  /// подтверждения, что эти правки не уйдут. Без этого плашка, которую не
  /// лечит повтор, висела до выхода из аккаунта.
  Future<void> dropAllPoison() async {
    if (debugDropAll != null) return debugDropAll!();
    final db = await LocalStore.instance.database();
    if (db == null) return;
    await _poison.delete(db);
    await _updatePending();
  }

  /// Повторить «ядовитые» операции (тап в индикаторе): вернуть в очередь со
  /// сбросом попыток и слить.
  Future<void> retryPoison() async {
    final db = await LocalStore.instance.database();
    if (db == null) return;
    final items = await _poison.find(db,
        finder: Finder(sortOrders: [SortOrder(Field.key)]));
    for (final s in items) {
      // Копии правки одной записи склеиваем тем же правилом, что и при
      // постановке в очередь: сдавшаяся правка туда не возвращается, и каждая
      // новая правка той же записи ложилась рядом отдельной копией. У одного
      // телефона так набралось 359 копий одной правки (10.11.2026), и каждая
      // отрабатывала свои пять попыток.
      final parsed = _parseOp(s.value);
      final merged = parsed != null &&
          await _coalesce(db, parsed.type, parsed.payload);
      if (!merged) {
        await _store.add(db, {
          'type': s.value['type'],
          'payload': s.value['payload'],
          'attempts': 0,
        });
      }
      await _poison.record(s.key).delete(db);
    }
    await _updatePending();
    unawaited(flush());
  }

  // ── коалесинг очереди ───────────────────────────────────────────────────────
  /// Склеить новую операцию с уже стоящей (если совместимы). true — смержили в
  /// существующую (новую добавлять не нужно). Операции, обрабатываемые flush
  /// (`_inflightKeys`), не трогаем.
  Future<bool> _coalesce(
      Database db, String type, Map<String, dynamic> p) async {
    switch (type) {
      // Человек отменил штрих, который ещё не улетел на сервер. Задача на его
      // добавление снимается прямо здесь: иначе очередь пришлёт штрих позже, и
      // он вернётся на холст сам собой — та самая жалоба «отменённые штрихи
      // восстанавливаются», только с другого конца.
      case 'strokeCancel':
        await _dropQueued(db, 'strokeImageAdd', p, (a, b) => a['id'] == b['id']);
        return _dropQueued(
            db, 'strokeAdd', p, (a, b) => a['id'] == b['id']);
      case 'counterInc':
        return _replaceOrMerge(
          db,
          type,
          p,
          (a, b) => a['groupId'] == b['groupId'] && a['field'] == b['field'],
          merge: (o, n) => {
            ...o,
            'by': ((o['by'] as num?)?.toInt() ?? 0) +
                ((n['by'] as num?)?.toInt() ?? 0),
          },
        );
      case 'groupUpdateFields':
        return _replaceOrMerge(
          db,
          type,
          p,
          (a, b) => a['groupId'] == b['groupId'],
          merge: (o, n) => {
            ...o,
            'cols': {
              ...?(o['cols'] as Map?)?.cast<String, dynamic>(),
              ...?(n['cols'] as Map?)?.cast<String, dynamic>(),
            },
          },
        );
      case 'chatUpdate':
        return _replaceOrMerge(
          db,
          type,
          p,
          (a, b) => a['id'] == b['id'],
          merge: (o, n) => {
            ...o,
            'fields': {
              ...?(o['fields'] as Map?)?.cast<String, dynamic>(),
              ...?(n['fields'] as Map?)?.cast<String, dynamic>(),
            },
          },
        );
      case 'groupSetMemberMood':
      case 'groupSetMemberAilment':
        return _replaceOrMerge(db, type, p,
            (a, b) => a['groupId'] == b['groupId'] && a['uid'] == b['uid']);
      case 'groupSetStatus':
        return _replaceOrMerge(
            db, type, p, (a, b) => a['groupId'] == b['groupId']);
      case 'chatSetReaction':
        return _replaceOrMerge(db, type, p,
            (a, b) => a['id'] == b['id'] && a['uid'] == b['uid']);
      case 'memorySetSaved':
      case 'memorySetReaction':
        return _replaceOrMerge(db, type, p,
            (a, b) => a['memoryId'] == b['memoryId'] && a['uid'] == b['uid']);
      case 'memoryUpsert':
        return _replaceOrMerge(db, type, p, (a, b) => a['id'] == b['id']);
      // Наклейку двигают и убирают подряд: серверу нужно последнее
      // состояние. Убрать ещё не улетевшую — удаление незнакомой наклейки
      // сервер принимает молча.
      case 'memorySticker':
        return _replaceOrMerge(db, type, p,
            (a, b) => a['memoryId'] == b['memoryId'] && a['sid'] == b['sid']);
      // Желание правят и отмечают подряд — в очередь нужна только последняя
      // версия записи, промежуточные состояния серверу не интересны.
      case 'wishUpsert':
        return _replaceOrMerge(db, type, p,
            (a, b) => (a['wish'] as Map?)?['id'] == (b['wish'] as Map?)?['id']);
      case 'wishMark':
        return _replaceOrMerge(db, type, p, (a, b) => a['id'] == b['id']);
      case 'wishCategoryUpsert':
        return _replaceOrMerge(db, type, p,
            (a, b) => (a['kind'] as Map?)?['id'] == (b['kind'] as Map?)?['id']);
      // Дату правят подряд (название, повтор, напоминания) — серверу нужна
      // последняя версия записи.
      case 'dateUpsert':
        return _replaceOrMerge(db, type, p,
            (a, b) => (a['date'] as Map?)?['id'] == (b['date'] as Map?)?['id']);
      // Точку двигают и правят подряд — серверу нужна последняя версия.
      case 'pointUpsert':
        return _replaceOrMerge(db, type, p,
            (a, b) => (a['point'] as Map?)?['id'] == (b['point'] as Map?)?['id']);
      // «Дарю» нажимают туда-обратно: серверу нужно последнее состояние.
      case 'wishReserve':
        return _replaceOrMerge(db, type, p,
            (a, b) => (a['res'] as Map?)?['id'] == (b['res'] as Map?)?['id']);
      case 'memoryDelete':
        // create+delete аннигиляция: убрать ещё не отправленный memoryUpsert того
        // же id (создавать-затем-удалять на сервере не нужно). Сам delete ставим
        // (404 = успех, если записи на сервере уже/ещё нет).
        final pend = await _store.find(db);
        for (final s in pend) {
          if (_inflightKeys.contains(s.key)) continue;
          if (s.value['type'] == 'memoryUpsert') {
            final pp = _parseOp(s.value)?.payload;
            if (pp != null && pp['id'] == p['id']) {
              await _store.record(s.key).delete(db);
            }
          }
        }
        return false;
      default:
        return false;
    }
  }

  /// Убрать из очереди ещё не улетевшую задачу [type], опознав её по [sameKey].
  /// Возвращает true, если что-то сняли (или снимать было нечего): вызывающая
  /// операция сама в очередь не попадает — она гасит чужую, а не создаёт свою.
  Future<bool> _dropQueued(
    Database db,
    String type,
    Map<String, dynamic> payload,
    bool Function(Map<String, dynamic> existing, Map<String, dynamic> incoming)
        sameKey,
  ) async {
    final pend = await _store.find(db,
        finder: Finder(sortOrders: [SortOrder(Field.key)]));
    for (final s in pend) {
      if (_inflightKeys.contains(s.key) || s.value['type'] != type) continue;
      final parsed = _parseOp(s.value);
      if (parsed == null) continue;
      if (sameKey(parsed.payload, payload)) {
        await _store.record(s.key).delete(db);
        return true;
      }
    }
    return true;
  }

  Future<bool> _replaceOrMerge(
    Database db,
    String type,
    Map<String, dynamic> payload,
    bool Function(Map<String, dynamic> existing, Map<String, dynamic> incoming)
        sameKey, {
    Map<String, dynamic> Function(
            Map<String, dynamic> old, Map<String, dynamic> incoming)?
        merge,
  }) async {
    final pend = await _store.find(db,
        finder: Finder(sortOrders: [SortOrder(Field.key)]));
    for (final s in pend) {
      if (_inflightKeys.contains(s.key) || s.value['type'] != type) continue;
      final parsed = _parseOp(s.value);
      if (parsed == null) continue; // битую запись пропускаем (flush её удалит)
      final existing = parsed.payload;
      if (sameKey(existing, payload)) {
        final next = merge != null ? merge(existing, payload) : payload;
        await _store.record(s.key).update(db, {'payload': next});
        return true;
      }
    }
    return false;
  }

  // ── исполнение операций ────────────────────────────────────────────────────
  Future<bool> _apply(String type, Map<String, dynamic> p) async {
    final data = PbDataService();
    switch (type) {
      case 'memoryUpsert':
        return data.upsertMemory(
          p['groupId'] as String? ?? '',
          p['id'] as String? ?? '',
          Map<String, dynamic>.from(p['data'] as Map? ?? const {}),
        );
      case 'memoryDelete':
        final media = PbMediaService();
        for (final ref in (p['mediaRefs'] as List? ?? const [])) {
          if (ref is String && media.isPbRef(ref)) {
            try {
              await media.delete(ref);
            } catch (_) {}
          }
        }
        return data.deleteMemory(p['id'] as String? ?? '', hard: true);
      case 'strokeDelete':
        // Отмена штриха в общей раскраске. Раньше она уходила прямым запросом,
        // и отказ сервера возвращал штрих на холст — жалоба «отменённые штрихи
        // могут восстановиться». Очередь доводит удаление до конца сама и
        // переживает перезапуск приложения.
        return data.deleteStroke(p['id'] as String? ?? '');
      case 'strokeAdd':
        // Коммит штриха, который не дошёл с первого раза. В пиксельной
        // раскраске клетка — отдельный штрих, их десятки в секунду, и отказ
        // сети стирал нарисованное прямо из-под руки. Очередь досылает штрих
        // сама. id записи посчитан телефоном, поэтому повтор после таймаута
        // упирается в «уже есть», а не заводит копию (TOG-12: копии мазка
        // оставались после ластика, и стёртое возвращалось).
        final rec = await data.createStroke(
          p['groupId'] as String? ?? '',
          p['canvasId'] as String? ?? '',
          Map<String, dynamic>.from(p['stroke'] as Map? ?? const {}),
          id: p['id'] as String?,
        );
        return rec != null;
      case 'strokeImageAdd':
        return _applyStrokeImageAdd(p);
      case 'memorySetSaved':
        return _applySetSaved(
          p['memoryId'] as String? ?? '',
          p['uid'] as String? ?? '',
          p['saved'] == true,
        );
      case 'memorySetReaction':
        return _applySetReaction(
          p['memoryId'] as String? ?? '',
          p['uid'] as String? ?? '',
          p['reaction'] as String? ?? '',
        );
      case 'memorySticker':
        return _applySticker(p);
      case 'counterInc':
        return data.incrementGroupCounter(
          p['groupId'] as String? ?? '',
          p['field'] as String? ?? '',
          (p['by'] as num?)?.toInt() ?? 0,
        );
      // ── настроения ──
      case 'moodUpsert':
        return data.upsertMood(
          p['groupId'] as String? ?? '',
          p['uid'] as String? ?? '',
          Map<String, dynamic>.from(p['entry'] as Map? ?? const {}),
        );
      case 'moodDelete':
        return data.deleteMood(p['id'] as String? ?? '');
      // ── календарь цикла ──
      case 'cycleUpsert':
        return data.upsertCycle(
          p['groupId'] as String? ?? '',
          p['uid'] as String? ?? '',
          Map<String, dynamic>.from(p['entry'] as Map? ?? const {}),
        );
      case 'cycleDelete':
        return data.deleteCycle(p['id'] as String? ?? '');
      case 'cycleShareAll':
        return data.setCycleShared(
          p['groupId'] as String? ?? '',
          p['uid'] as String? ?? '',
          (p['shared'] as bool?) ?? false,
        );
      case 'cycleWipe':
        return data.wipeCycle(
          p['groupId'] as String? ?? '',
          p['uid'] as String? ?? '',
        );
      // ── общие желания ──
      case 'wishUpsert':
        return data.upsertWish(
          p['groupId'] as String? ?? '',
          Map<String, dynamic>.from(p['wish'] as Map? ?? const {}),
        );
      case 'wishMark':
        return data.markWish(
          p['id'] as String? ?? '',
          Map<String, dynamic>.from(p['fields'] as Map? ?? const {}),
        );
      case 'wishDelete':
        return data.deleteWish(p['id'] as String? ?? '');
      case 'wishReserve':
        return data.upsertWishReservation(
          p['groupId'] as String? ?? '',
          Map<String, dynamic>.from(p['res'] as Map? ?? const {}),
        );
      case 'wishReserveDelete':
        return data.deleteWishReservation(p['id'] as String? ?? '');
      case 'wishCategoryUpsert':
        return data.upsertWishCategory(
          p['groupId'] as String? ?? '',
          Map<String, dynamic>.from(p['kind'] as Map? ?? const {}),
        );
      case 'wishCategoryDelete':
        return data.deleteWishCategory(p['id'] as String? ?? '');
      // ── наши даты ──
      case 'dateUpsert':
        return data.upsertPairDate(
          p['groupId'] as String? ?? '',
          Map<String, dynamic>.from(p['date'] as Map? ?? const {}),
        );
      case 'dateDelete':
        return data.deletePairDate(p['id'] as String? ?? '');
      // ── наши точки ──
      case 'pointUpsert':
        return data.upsertPairPoint(
          p['groupId'] as String? ?? '',
          Map<String, dynamic>.from(p['point'] as Map? ?? const {}),
        );
      case 'pointDelete':
        return data.deletePairPoint(p['id'] as String? ?? '');
      // ── комментарии ──
      case 'commentUpsert':
        return data.upsertComment(
          p['groupId'] as String? ?? '',
          p['memoryId'] as String? ?? '',
          p['id'] as String? ?? '',
          Map<String, dynamic>.from(p['data'] as Map? ?? const {}),
        );
      case 'commentDelete':
        return data.deleteComment(p['id'] as String? ?? '');
      case 'memoryBumpComments':
        return _applyBumpComments(
          p['groupId'] as String? ?? '',
          p['memoryId'] as String? ?? '',
          (p['by'] as num?)?.toInt() ?? 0,
        );
      // ── чат ──
      case 'chatUpsert':
        return data.chatSend(
          p['groupId'] as String? ?? '',
          p['id'] as String? ?? '',
          Map<String, dynamic>.from(p['msg'] as Map? ?? const {}),
        );
      case 'chatVoice':
        return _applyChatVoice(p);
      case 'chatNote':
        return _applyChatNote(p);
      case 'chatMedia':
        return ChatMediaSender.instance.apply(p);
      // Сообщения нет на сервере: править нечего, операция выполнена. Если же
      // его создание лежит в «отравленных», правка ждёт повтора вместе с ним.
      case 'chatUpdate':
        final id = p['id'] as String? ?? '';
        return data.chatUpdate(
          id,
          Map<String, dynamic>.from(p['fields'] as Map? ?? const {}),
          missingIsDone: !isPoisoned('chat_messages', id),
        );
      case 'chatSetReaction':
        final id = p['id'] as String? ?? '';
        return data.setChatReaction(
          id,
          p['uid'] as String? ?? '',
          p['emoji'] as String?, // null/'' → снять (setChatReaction идемпотентен)
          missingIsDone: !isPoisoned('chat_messages', id),
        );
      // ── маскоты ──
      case 'mascotUpsert':
        return data.upsertMascot(p['groupId'] as String? ?? '',
            Map<String, dynamic>.from(p['mascot'] as Map? ?? const {}));
      case 'mascotDelete':
        return data.deleteMascot(
            p['groupId'] as String? ?? '', p['mascotId'] as String? ?? '');
      case 'mascotUpdateFields':
        return data.updateMascotFields(
            p['groupId'] as String? ?? '',
            p['mascotId'] as String? ?? '',
            Map<String, dynamic>.from(p['cols'] as Map? ?? const {}));
      // ── поля группы (настроение/самочувствие/статус/маскот) ──
      case 'groupSetMemberMood':
        final gid = p['groupId'] as String? ?? '';
        final uid = p['uid'] as String? ?? '';
        final mood = p['mood'];
        return mood == null
            ? data.clearMemberMood(gid, uid)
            : data.setMemberMood(gid, uid, mood);
      case 'groupSetMemberAilment':
        final gid = p['groupId'] as String? ?? '';
        final uid = p['uid'] as String? ?? '';
        final ail = p['ailment'];
        return ail == null
            ? data.clearMemberAilment(gid, uid)
            : data.setMemberAilment(
                gid, uid, Map<String, dynamic>.from(ail as Map));
      case 'groupSetStatus':
        final gid = p['groupId'] as String? ?? '';
        final st = p['status'];
        return st == null
            ? data.clearGroupStatus(gid)
            : data.setGroupStatus(gid, Map<String, dynamic>.from(st as Map));
      case 'groupUpdateFields':
        return data.updateGroupFields(p['groupId'] as String? ?? '',
            Map<String, dynamic>.from(p['cols'] as Map? ?? const {}));
      default:
        debugPrint('Outbox: неизвестный тип «$type» — пропускаю');
        return true; // не зацикливаем неизвестное
    }
  }

  /// RMW счётчика комментариев в json `data` воспоминания (бейдж в ленте).
  /// Не идемпотентен (как и counterInc) — возможен косметический дрейф бейджа.
  /// Голосовое: сперва файл в `media`, следом само сообщение.
  ///
  /// Двухшаговость нужна из-за очереди: она возит json, а голос — блоб. Файл
  /// лежит в постоянной папке приложения (не во временной, её чистит система),
  /// и удаляется только после того, как ссылка `pb://` записана в кэш. Пропал
  /// файл — операция снимается с очереди: возить нечего, а вечно повторять
  /// нельзя, иначе очередь встанет колом и утянет за собой весь чат.
  /// Заливка или картинка на общем холсте, которая не дошла сразу: сперва файл
  /// в `media`, потом штрих со ссылкой на него под id, который знает экран
  /// (TOG-12). Раньше сбой загрузки убирал заливку с холста без повтора, и в
  /// раскраске нарисованное пропадало через секунду.
  Future<bool> _applyStrokeImageAdd(Map<String, dynamic> p) async {
    final id = p['id'] as String? ?? '';
    final groupId = p['groupId'] as String? ?? '';
    final canvasId = p['canvasId'] as String? ?? '';
    if (id.isEmpty || groupId.isEmpty) return true;
    final stroke = Map<String, dynamic>.from(p['stroke'] as Map? ?? const {});
    final path = p['path'] as String? ?? '';
    final file = File(path);
    if (path.isEmpty || !await file.exists()) {
      debugPrint('outbox.strokeImageAdd: файла нет ($path), операция снимается');
      return true;
    }
    final ref = await PbMediaService.instance.uploadFile(
      path,
      uid: PocketBaseService().userId,
      groupId: groupId,
      kind: 'canvas',
    );
    if (ref == null) return false; // сеть или сервер — повторим позже
    stroke['imageUrl'] = ref;
    final rec = await PbDataService().createStroke(groupId, canvasId, stroke, id: id);
    return rec != null;
  }

  Future<bool> _applyChatVoice(Map<String, dynamic> p) async {
    final id = p['id'] as String? ?? '';
    final groupId = p['groupId'] as String? ?? '';
    if (id.isEmpty || groupId.isEmpty) return true;
    final msg = Map<String, dynamic>.from(p['msg'] as Map? ?? const {});
    final path = p['path'] as String? ?? '';

    var url = (msg['voiceUrl'] as String?) ?? '';
    if (!url.startsWith('pb://')) {
      final file = File(path);
      if (path.isEmpty || !await file.exists()) {
        debugPrint('outbox.chatVoice: файла нет ($path), операция снимается');
        return true;
      }
      final uploaded = await PbMediaService.instance.uploadFile(
        path,
        uid: msg['uid'] as String?,
        groupId: groupId,
        kind: 'voice',
      );
      if (uploaded == null) return false; // сеть/сервер — повторим позже
      url = uploaded;
      msg['voiceUrl'] = url;
      // Кэш переводим на серверную ссылку сразу: файл на устройстве вот-вот
      // исчезнет, а пузырь должен продолжать играть.
      await LocalStore.instance.patchRecordFields('chat_messages', id, {
        'voice_url': url,
      });
    }

    final ok = await PbDataService().chatSend(groupId, id, msg);
    if (ok && path.isNotEmpty) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {/* не удалился — уберёт система */}
    }
    return ok;
  }

  /// Фигурка: обложка, потом видео, потом сама запись.
  ///
  /// Порядок не случаен. Обложка весит десятки килобайт и доезжает почти
  /// мгновенно, поэтому у партнёра фигурка появляется картинкой, а не пустой
  /// формой. Видео перед заливкой сжимается тем же кодеком устройства, что и
  /// воспоминания: тридцать секунд с камеры весят 8–15 МБ, после сжатия
  /// 2–4 МБ. Сжатие иногда виснет на кодеке намертво — поэтому таймаут, а по
  /// нему грузим оригинал: лучше тяжёлый файл, чем застрявшая очередь.
  Future<bool> _applyChatNote(Map<String, dynamic> p) async {
    final id = p['id'] as String? ?? '';
    final groupId = p['groupId'] as String? ?? '';
    if (id.isEmpty || groupId.isEmpty) return true;
    final msg = Map<String, dynamic>.from(p['msg'] as Map? ?? const {});
    final path = p['path'] as String? ?? '';
    final thumbPath = p['thumbPath'] as String? ?? '';

    // ── обложка ──
    var thumb = (msg['noteThumb'] as String?) ?? '';
    if (thumb.isNotEmpty && !thumb.startsWith('pb://')) {
      final f = File(thumbPath);
      if (thumbPath.isNotEmpty && await f.exists()) {
        final up = await PbMediaService.instance.uploadFile(
          thumbPath,
          uid: msg['uid'] as String?,
          groupId: groupId,
          kind: 'note_thumb',
        );
        if (up != null) {
          thumb = up;
          msg['noteThumb'] = up;
          await LocalStore.instance.patchRecordFields('chat_messages', id, {
            'note_thumb': up,
          });
        }
        // Не залилась — не беда: фигурка подождёт видео. Дальше не повторяем,
        // иначе обложка держала бы всё сообщение.
      } else {
        msg['noteThumb'] = '';
      }
    }

    // ── видео ──
    var url = (msg['noteUrl'] as String?) ?? '';
    if (!url.startsWith('pb://')) {
      final file = File(path);
      if (path.isEmpty || !await file.exists()) {
        debugPrint('outbox.chatNote: файла нет ($path), операция снимается');
        return true;
      }
      var toUpload = path;
      File? shrunk;
      final status = NoteSendStatus.instance;
      status.set(id, const NoteSendState(NoteSendPhase.compressing));
      // Доля готовности кодека — чтобы под кружком шли проценты, а не
      // безликое «отправляется» на минуту.
      final progressSub = VideoCompress.compressProgress$.subscribe((v) {
        status.set(id,
            NoteSendState(NoteSendPhase.compressing, (v / 100).clamp(0.0, 1.0)));
      });
      try {
        final info = await VideoCompress.compressVideo(
          path,
          // 540p: фигурка на экране занимает около 230 dp, это ~700 px на
          // плотном экране — 720p там не видно, а весит вдвое больше. Тридцать
          // секунд выходят примерно в 3,5 МБ, обычная фигурка на 10 секунд —
          // около мегабайта. Место в бакете дороже незаметной разницы.
          quality: VideoQuality.Res960x540Quality,
          deleteOrigin: false,
          includeAudio: true,
        // Минута видео на слабом телефоне жмётся дольше двух минут.
        ).timeout(const Duration(minutes: 3));
        final out = info?.file;
        if (out != null && await out.exists()) {
          shrunk = out;
          toUpload = out.path;
        }
      } catch (e) {
        debugPrint('outbox.chatNote: сжатие не вышло, грузим как есть: $e');
      } finally {
        progressSub.unsubscribe();
      }
      status.set(id, const NoteSendState(NoteSendPhase.uploading));
      final uploaded = await PbMediaService.instance.uploadFile(
        toUpload,
        uid: msg['uid'] as String?,
        groupId: groupId,
        kind: 'note',
      );
      try {
        if (shrunk != null && await shrunk.exists()) await shrunk.delete();
      } catch (_) {/* уберёт система */}
      if (uploaded == null) {
        status.clear(id); // подождёт в очереди, подпись станет «ждёт»
        return false; // сеть/сервер — повторим позже
      }
      url = uploaded;
      msg['noteUrl'] = url;
      // Файл на устройстве вот-вот исчезнет, а фигурка должна продолжать
      // играть — переводим кэш на серверную ссылку сразу.
      await LocalStore.instance.patchRecordFields('chat_messages', id, {
        'note_url': url,
      });
    }

    final ok = await PbDataService().chatSend(groupId, id, msg);
    NoteSendStatus.instance.clear(id);
    if (ok) {
      for (final path in [path, thumbPath]) {
        if (path.isEmpty) continue;
        try {
          final f = File(path);
          if (await f.exists()) await f.delete();
        } catch (_) {/* не удалился — уберёт система */}
      }
    }
    return ok;
  }

  Future<bool> _applyBumpComments(
      String groupId, String memoryId, int by) async {
    if (memoryId.isEmpty || by == 0) return true;
    final data = PbDataService();
    final rec = await data.loadMemoryById(memoryId);
    if (rec == null) return true;
    final raw = rec.data['data'];
    final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    map['commentsCount'] = ((map['commentsCount'] as num?)?.toInt() ?? 0) + by;
    return data.upsertMemory(
        rec.data['group_id'] as String? ?? groupId, memoryId, map);
  }

  /// Идемпотентный RMW «избранное»: читаем АКТУАЛЬНОЕ серверное состояние и
  /// приводим присутствие своего uid к желаемому [saved] (а не пишем стейл-список
  /// из кэша) — не затираем правку партнёра, и повтор операции безопасен.
  Future<bool> _applySetSaved(String memoryId, String uid, bool saved) async {
    if (memoryId.isEmpty || uid.isEmpty) return true;
    final data = PbDataService();
    final rec = await data.loadMemoryById(memoryId);
    if (rec == null) return true; // удалено на сервере — считаем выполненным
    final raw = rec.data['data'];
    final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final list = (map['savedBy'] is List)
        ? List<String>.from((map['savedBy'] as List).map((e) => e.toString()))
        : <String>[];
    final has = list.contains(uid);
    if (saved && !has) {
      list.add(uid);
    } else if (!saved && has) {
      list.remove(uid);
    } else {
      return true; // уже в нужном состоянии — идемпотентно
    }
    map['savedBy'] = list;
    return data.upsertMemory(
        rec.data['group_id'] as String? ?? '', memoryId, map);
  }

  /// Реакция на сервере пересчитывается по свежей записи, а не затирает её
  /// целиком: пока операция лежала в очереди, партнёр мог отметить своё.
  Future<bool> _applySetReaction(
      String memoryId, String uid, String reaction) async {
    if (memoryId.isEmpty || uid.isEmpty) return true;
    final data = PbDataService();
    final rec = await data.loadMemoryById(memoryId);
    if (rec == null) return true; // удалено на сервере — считаем выполненным
    final raw = rec.data['data'];
    final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final current = parseReactions(map['reactions']);
    if ((current[uid] ?? '') == reaction) return true; // уже так — идемпотентно
    final next = Map<String, String>.from(current);
    if (reaction.isEmpty) {
      next.remove(uid);
    } else {
      next[uid] = reaction;
    }
    map['reactions'] = next;
    return data.upsertMemory(
        rec.data['group_id'] as String? ?? '', memoryId, map);
  }

  /// Наклейка уходит своей операцией сервера (см. `memoryStickerOp`).
  ///
  /// Ответ в кэш не кладём: там уже стоит то же самое, а за этой операцией в
  /// очереди может ждать следующая наклейка той же записи — серверная копия
  /// на миг стёрла бы её с экрана. Отказ по сути (своих уже три, чужая,
  /// записи нет) с повтором не пройдёт: кэш возвращаем к серверной записи,
  /// иначе на экране висела бы наклейка, которой нет.
  Future<bool> _applySticker(Map<String, dynamic> p) async {
    final memoryId = p['memoryId'] as String? ?? '';
    if (memoryId.isEmpty) return true;
    final body = p['del'] == true
        ? <String, dynamic>{'sticker_del': p['sid']}
        : <String, dynamic>{
            'sticker_put': Map<String, dynamic>.from(p['put'] as Map? ?? const {}),
          };
    final data = PbDataService();
    final res = await data.memoryStickerOp(memoryId, body);
    if (res.record != null) return true;
    if (!res.refused) return false;
    final fresh = await data.loadMemoryById(memoryId);
    if (fresh != null) await LocalStore.instance.upsert('memories', fresh);
    return true;
  }
}

/// Разобранная запись очереди (см. [OutboxService._parseOp]).
class _ParsedOp {
  final String type;
  final Map<String, dynamic> payload;
  final int attempts;
  final String? rkey;
  const _ParsedOp(this.type, this.payload, this.attempts, this.rkey);
}

/// Окно наблюдения за очередью (см. [OutboxService.watchPending]).
class PendingWatch {
  PendingWatch._(this._owner, Set<String> now) : _seen = {...now};

  final OutboxService _owner;
  final Set<String> _seen;

  /// Была ли запись в очереди хоть раз с открытия окна.
  bool saw(String collection, String id) =>
      id.isNotEmpty && _seen.contains('$collection:$id');

  void close() => _owner._watches.remove(this);
}
