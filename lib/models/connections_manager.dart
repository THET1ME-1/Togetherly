import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../dict_strings.dart';
import '../services/analytics_service.dart';
import '../utils/server_message.dart';
import '../services/pb_data_service.dart';
import '../services/pb_realtime_service.dart';
import '../services/pocketbase_service.dart';
import '../services/offline/offline_reset.dart';
import 'connection.dart';
import 'waiting_cancel.dart';

/// Индекс активной связи, приведённый к границам списка.
///
/// Индекс переживает перестройку списка и запросто указывает в пустоту: уборка
/// устаревших связей считала его как `length - 1` и при пустом списке получала
/// −1, а `activeConnection` проверял только верхнюю границу. Дальше `_connections[-1]`
/// ронял главную у всех, кто в этот момент открывал приложение (185 падений за
/// два часа 6 августа 2026 на 1.24.0+166). Единица при выходе за верхнюю границу —
/// прежнее поведение уборки: под нулём лежит соло-связь, а нужна настоящая пара.
int clampedActiveIndex(int index, int length) {
  if (length <= 0) return 0;
  if (index < 0) return 0;
  if (index >= length) return length > 1 ? 1 : 0;
  return index;
}

/// Пара из памяти телефона принадлежит прежнему аккаунту: меня среди её людей
/// нет. Такие остались у тех, кто сменил аккаунт до 27.12.2026. Список людей
/// пуст (старый кэш) — не знаем, пару не трогаем.
bool strangersPair({
  required String me,
  required String pairId,
  required List<String> members,
}) =>
    me.isNotEmpty && pairId.isNotEmpty && members.any((m) => m.isNotEmpty) && !members.contains(me);

/// Ушла ли пара из живого списка «моих групп».
///
/// Пропавшей считается только пара, которую список уже показывал. Пустой кэш
/// отдаёт пустой список раньше сервера, и при закрытом сервере пара из него
/// «распадалась»: главная показывала «Нет таймеров» и стирала виджеты
/// (TOG-24). Настоящий распад ловит и слушатель самой группы, по ответу сервера.
bool pairLeftList({
  required String pairId,
  required Set<String> shown,
  required Set<String> now,
}) =>
    pairId.isNotEmpty && shown.contains(pairId) && !now.contains(pairId);

/// Manages multiple connections/groups
///
/// Перенесён с Firebase на PocketBase: личность — из PB-сессии, обнаружение пар
/// — через живой список «моих групп» (`PbRealtimeService.watchMyGroups`,
/// фильтр `members ~ uid`), данные/запись — через `PbDataService`. Инвайт-коды
/// пока локальные (генерация/приём кода на PB — Фаза 2).
class ConnectionsManager extends ChangeNotifier {
  final List<Connection> _connections = [];
  int _activeConnectionIndex = 0;
  String _preferredPartnerUid = '';
  bool _loading = false;
  StreamSubscription? _groupsSub;
  // Prevents concurrent _startListeningForNewPairs callbacks from racing
  bool _processingPairUpdate = false;

  /// Последнее сообщение сервера/сессии при приёме кода — экран показывает его
  /// вместо generic «код не найден», чтобы реальная причина (истёкшая сессия,
  /// свой код, группа полна) была видна.
  String? lastAcceptMessage;

  /// Последний код не принят, пока не подтверждена почта: экран открывает лист
  /// подтверждения и шлёт код ещё раз.
  bool lastAcceptNeedsEmail = false;

  /// Почему сервер отказался заводить пару с пустым местом. Лист показывает эту
  /// строку у себя внутри: снекбар из нижнего листа уезжает ПОД лист, и отказ
  /// выглядит как «нажимаю — ничего не происходит».
  String? lastWaitingCreateError;

  /// Введённый код оказался кодом второго места: заявка ушла, ждём, пока
  /// хозяйка пары нажмёт «это он».
  bool lastAcceptWaiting = false;
  String lastAcceptWaitingCode = '';
  String lastAcceptOwnerName = '';
  // Last known pairing fingerprint — skip callback if the set of groups is same.
  // null = ещё не обрабатывали (первый emit пройдёт даже при пустом списке).
  String? _lastPairKey;

  // Группы, которые живой список уже показывал. См. [pairLeftList].
  final Set<String> _listedGroupIds = {};

  // ── Идентичность (PocketBase) ──
  String get _uid => PocketBaseService().userId ?? '';
  bool get _loggedIn => PocketBaseService().isLoggedIn;

  // ── Getters ──
  List<Connection> get connections => List.unmodifiable(_connections);
  int get activeConnectionIndex => _activeConnectionIndex;
  Connection? get activeConnection {
    if (_connections.isEmpty) return null;
    return _connections[clampedActiveIndex(
      _activeConnectionIndex,
      _connections.length,
    )];
  }

  bool get loading => _loading;
  String get preferredPartnerUid => _preferredPartnerUid;

  Future<void> setPreferredPartnerUid(String uid) async {
    _preferredPartnerUid = uid;
    await _saveLocal();
    notifyListeners();
  }

  bool get hasMultipleConnections => _connections.length > 1;

  // ── Initialization ──
  Future<void> init({required String myName}) async {
    _loading = true;

    await _loadLocal();

    // Ensure solo connection exists at index 0 (can't be deleted)
    _ensureSoloConnection();

    // If no connections exist (besides solo), create a default one
    if (_connections.length <= 1) {
      await _createNewConnection();
    }

    // Пара из кэша объявляется сразу, а сервер поправит её следом. Ответа
    // сервера ждать нельзя: в закрытой сети он молчит минутами, и всё это время
    // главная читала пустое состояние как распад пары — «Нет таймеров», виджет
    // таймера стёрт, счётчик дней убран из шторки (TOG-24).
    notifyListeners();

    // Снимок: в теле есть await'ы (refreshPairStatus), во время которых
    // _connections может перестроиться.
    for (var connection in _connections.toList()) {
      if (_loggedIn &&
          connection.inviteCode.isEmpty &&
          !connection.isSolo) {
        await _ensureServerCode(connection);
      }

      // Only refresh pair status for connections that already have a pairId.
      if (_loggedIn && connection.pairId.isNotEmpty) {
        await connection.refreshPairStatus();
      }
    }

    // Remove stale connections: paired groups that have no partners left.
    await _cleanupStaleConnections();

    await _saveLocal();
    _loading = false;
    notifyListeners();

    // Start listening for real-time pair changes (membership discovery).
    _startListeningForNewPairs();
  }

  // ══════════════════════════════════════════════
  //  ACCEPT CODE — universal entry point
  // ══════════════════════════════════════════════

  /// Accept an invite code and create / join a group (PocketBase).
  /// Works regardless of whether the active connection is already paired.
  /// Returns true on success.
  Future<bool> acceptCodeAndCreateGroup(String code) async {
    code = code.toUpperCase().trim();
    debugPrint('acceptCodeAndCreateGroup: code=$code');
    lastAcceptNeedsEmail = false;

    // Check self-codes across ALL connections
    for (var c in _connections) {
      if (c.isSelfCode(code)) {
        debugPrint('acceptCodeAndCreateGroup: self code, ignoring');
        // Без сообщения экран показал бы «код не найден» — и человек искал бы
        // проблему в коде, а не в том, что это его собственный.
        lastAcceptMessage = ruEn('Это ваш собственный код', 'This is your own code');
        return false;
      }
    }

    final result = await PbDataService().acceptInviteCode(code, myUid: _uid);
    debugPrint(
      'acceptCodeAndCreateGroup: result=${result['success']}, msg=${result['message']}',
    );
    // Текст отказа приходит с сервера по-русски — на экран он идёт на языке
    // приложения (`serverMessageText`).
    final serverText = result['message'] as String?;
    lastAcceptNeedsEmail = result['needsEmail'] == true;
    lastAcceptMessage = serverText == null
        ? null
        : serverMessageText(serverText,
            fallback: ruEn('Не удалось принять код', 'Couldn’t accept the code'));

    // Код второго места («он в армии»): вместо мгновенного входа — заявка,
    // которую подтверждает хозяйка пары. Иначе код, засветившийся в сторис,
    // увёл бы чужого человека в чужую переписку.
    if (result['waiting'] == true) {
      final claim = await PbDataService().waitingClaim(code);
      if (claim == null) {
        final failed = ruEn('Не удалось отправить заявку', 'Couldn’t send the request');
        lastAcceptMessage = serverMessageText(
            PbDataService().lastWaitingError ?? '', fallback: failed);
        lastAcceptWaiting = false;
        return false;
      }
      if (claim['status'] == 'member') {
        // Мы уже в этой паре — просто подхватываем её.
        final pid = (claim['pairId'] ?? '').toString();
        if (pid.isNotEmpty) await _adoptPair(pid);
        return true;
      }
      lastAcceptWaiting = true;
      lastAcceptWaitingCode = code;
      lastAcceptOwnerName = (claim['ownerName'] ?? '').toString();
      lastAcceptMessage = null;
      notifyListeners();
      return false;
    }
    lastAcceptWaiting = false;

    if (result['success'] != true) return false;

    final pairId = result['pairId'] as String? ?? '';
    if (pairId.isEmpty) {
      lastAcceptMessage = ruEn('Сервер не вернул пару — попробуйте ещё раз',
          'The server didn’t return the pair — please try again');
      return false;
    }

    // Already have this group? (discovery listener might have picked it up)
    final existingConn = _connections.cast<Connection?>().firstWhere(
      (c) => c!.pairId == pairId,
      orElse: () => null,
    );
    if (existingConn != null) {
      _activeConnectionIndex = _indexOfOrKeep(existingConn);
      await _saveLocal();
      notifyListeners();
      return true;
    }

    // Find first unpaired non-solo connection to reuse, or create new one.
    Connection? target = _connections.cast<Connection?>().firstWhere(
      (c) => !c!.isSolo && !c.isPaired && c.pairId.isEmpty,
      orElse: () => null,
    );
    if (target == null) {
      target = Connection(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        onChanged: _onConnectionChanged,
      );
      _connections.add(target);
    }

    final oldInviteCode = target.inviteCode;

    // Apply data from result
    target.isPaired = true;
    target.pairId = pairId;
    target.partnerName = result['partnerName'] ?? '';
    target.partnerAvatarUrl = result['partnerAvatar'] ?? '';
    target.startDate = result['startDate'] as DateTime? ?? DateTime.now();

    final rtStr = result['relationshipType'] as String?;
    if (rtStr != null) {
      target.relationshipType = RelationshipType.values.firstWhere(
        (e) => e.name == rtStr,
        orElse: () => RelationshipType.couple,
      );
    }
    target.customRelationshipLabel =
        result['customRelationshipLabel'] as String? ?? '';
    target.customRelationshipEmoji =
        result['customRelationshipEmoji'] as String? ?? '';
    final customTypes = result['customRelationshipTypes'] as List<dynamic>?;
    if (customTypes != null) {
      target.customRelationshipTypes = customTypes
          .map(
            (e) => Map<String, String>.from(
              (e as Map).map((k, v) => MapEntry(k.toString(), v.toString())),
            ),
          )
          .toList();
    }
    final membersList = result['members'] as List<dynamic>?;
    if (membersList != null) {
      target.members = membersList
          .map(
            (m) => GroupMember(
              uid: (m as Map)['uid']?.toString() ?? '',
              name: m['name']?.toString() ?? '',
              avatar: m['avatar']?.toString() ?? '',
            ),
          )
          .toList();
    }

    // Fresh group-tied invite code (replaces the used one).
    final newCode = await PbDataService().generateInviteCode(
      ownerUid: _uid,
      groupId: pairId,
      oldCode: oldInviteCode.isNotEmpty ? oldInviteCode : null,
    );
    // Пусто при провале сервера — НЕ раздаём локальный код, которого нет в
    // invite_codes (иначе третий участник получил бы «код не найден»). UI даст
    // перевыпустить; серверный create само-лечит протухший токен.
    target.inviteCode = newCode;

    _activeConnectionIndex = _indexOfOrKeep(target);
    target.startListening();

    await _saveLocal();
    notifyListeners();
    debugPrint('acceptCodeAndCreateGroup: SUCCESS, paired=$pairId');
    unawaited(AnalyticsService.instance.logPairConnected(groupId: pairId));
    return true;
  }

  // ══════════════════════════════════════════════
  //  ПАРА С ПУСТЫМ МЕСТОМ
  // ══════════════════════════════════════════════

  /// Завести пару, где второе место пока держит заглушка. Возвращает код
  /// второго места или пусто при отказе сервера.
  Future<String> createWaitingPair({
    required String name,
    String? avatar,
    DateTime? returnDate,
  }) async {
    lastWaitingCreateError = null;
    final res = await PbDataService().waitingCreate(
      name: name,
      avatar: avatar,
      returnDate: returnDate,
    );
    if (res == null) {
      final msg = PbDataService().lastWaitingError ?? '';
      lastWaitingCreateError = msg.isEmpty
          ? null
          : serverMessageText(msg,
              fallback: ruEn('Не удалось создать пару', 'Couldn’t create the pair'));
      return '';
    }
    final pairId = res['pairId'] ?? '';
    if (pairId.isEmpty) return '';

    Connection? target = _connections.cast<Connection?>().firstWhere(
      (c) => !c!.isSolo && !c.isPaired && c.pairId.isEmpty,
      orElse: () => null,
    );
    if (target == null) {
      target = Connection(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        onChanged: _onConnectionChanged,
      );
      _connections.add(target);
    }
    target.pairId = pairId;
    await target.refreshPairStatus();
    target.startListening();
    _activeConnectionIndex = _indexOfOrKeep(target);
    await _saveLocal();
    notifyListeners();
    return res['code'] ?? '';
  }

  /// Подтвердить или отклонить заявку на второе место.
  Future<bool> answerClaim(String pairId, {required bool approve}) async {
    final ok = await PbDataService().waitingApprove(pairId, approve: approve);
    if (!ok) return false;
    final conn = _connections.cast<Connection?>().firstWhere(
      (c) => c!.pairId == pairId,
      orElse: () => null,
    );
    await conn?.refreshPairStatus();
    await _saveLocal();
    notifyListeners();
    return true;
  }

  /// Выдать новый код второго места (старый перестаёт работать).
  Future<String> resetClaimToken(String pairId) async {
    final code = await PbDataService().waitingReset(pairId);
    if (code == null) return '';
    final conn = _connections.cast<Connection?>().firstWhere(
      (c) => c!.pairId == pairId,
      orElse: () => null,
    );
    await conn?.refreshPairStatus();
    notifyListeners();
    return code;
  }

  /// Передумали ждать: пара с пустым местом распускается, код гаснет.
  ///
  /// Завести ожидание человек мог, а убрать — нет: карточка «Ждём» висела на
  /// экране связи вместе с кодом второго места, и деть её было некуда.
  /// Распускает сервер (`/api/waiting/cancel`) — клиенту `claim_token` и
  /// `waiting_mode` закрыты стражем.
  ///
  /// Освободившаяся связь ОСТАЁТСЯ на месте пустой, а не удаляется: в ней живёт
  /// код приглашения, и человеку сразу есть куда позвать настоящего партнёра.
  /// Удалить её насовсем можно как любую другую — долгим нажатием на пилюлю.
  Future<bool> cancelWaitingPair(String pairId) async {
    if (pairId.isEmpty) return false;
    final data = PbDataService();
    final ok = await data.waitingCancel(pairId);
    final outcome = waitingCancelOutcome(
      ok: ok,
      message: data.lastWaitingError ?? '',
    );
    if (outcome == WaitingCancelOutcome.failed) return false;

    final conn = _connections.cast<Connection?>().firstWhere(
      (c) => c!.pairId == pairId,
      orElse: () => null,
    );
    if (outcome == WaitingCancelOutcome.alreadyPaired) {
      // Партнёр успел войти по коду, пока человек смотрел на карточку. Ждать
      // больше некого: снимаем ожидание у себя и перечитываем пару, чтобы на
      // экране появился живой партнёр, а не «Больше не жду», которое всё
      // равно отобьётся (шесть отказов за секунду в журнале 18.08.2026).
      conn?.clearWaiting();
      await conn?.refreshPairStatus();
      await _saveLocal();
      notifyListeners();
      return true;
    }

    conn?.markUnpaired();
    await conn?.regenerateCode();
    await _saveLocal();
    notifyListeners();
    return true;
  }

  /// Поправить заглушку: имя, фото, дату возвращения.
  Future<bool> updatePlaceholder({
    required String pairId,
    String? name,
    String? avatar,
    DateTime? returnDate,
    bool clearReturnDate = false,
  }) async {
    final ok = await PbDataService().waitingUpdate(
      groupId: pairId,
      name: name,
      avatar: avatar,
      returnDate: returnDate,
      clearReturnDate: clearReturnDate,
    );
    if (!ok) return false;
    final conn = _connections.cast<Connection?>().firstWhere(
      (c) => c!.pairId == pairId,
      orElse: () => null,
    );
    await conn?.refreshPairStatus();
    notifyListeners();
    return true;
  }

  /// Подхватить готовую группу в свободную связь (нас уже приняли).
  Future<void> _adoptPair(String pairId) async {
    final existing = _connections.cast<Connection?>().firstWhere(
      (c) => c!.pairId == pairId,
      orElse: () => null,
    );
    if (existing != null) {
      _activeConnectionIndex = _indexOfOrKeep(existing);
      await existing.refreshPairStatus();
      await _saveLocal();
      notifyListeners();
      return;
    }
    Connection? target = _connections.cast<Connection?>().firstWhere(
      (c) => !c!.isSolo && !c.isPaired && c.pairId.isEmpty,
      orElse: () => null,
    );
    if (target == null) {
      target = Connection(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        onChanged: _onConnectionChanged,
      );
      _connections.add(target);
    }
    target.pairId = pairId;
    await target.refreshPairStatus();
    target.startListening();
    _activeConnectionIndex = _indexOfOrKeep(target);
    await _saveLocal();
    notifyListeners();
  }

  /// Проверить, не приняли ли нашу заявку. Экран ожидания зовёт это по таймеру:
  /// пока заявку не подтвердили, группа нам не видна и realtime по ней молчит.
  Future<String> checkWaitingClaim() async {
    if (lastAcceptWaitingCode.isEmpty) return 'none';
    final res = await PbDataService().waitingState(lastAcceptWaitingCode);
    final status = (res['status'] ?? 'none').toString();
    if (status == 'approved') {
      final pid = (res['pairId'] ?? '').toString();
      if (pid.isNotEmpty) await _adoptPair(pid);
      lastAcceptWaiting = false;
      lastAcceptWaitingCode = '';
      notifyListeners();
    } else if (status == 'rejected' || status == 'gone') {
      lastAcceptWaiting = false;
      lastAcceptWaitingCode = '';
      notifyListeners();
    }
    return status;
  }

  /// Check if code is self-code for any connection
  bool isSelfCodeAny(String code) {
    for (var c in _connections) {
      if (c.isSelfCode(code)) return true;
    }
    return false;
  }

  /// Remove connections that are paired but have no partners (orphaned groups).
  /// This handles stale groups created during debug testing sessions where the
  /// group only has the current user as a member.
  Future<void> _cleanupStaleConnections() async {
    final toRemove = <Connection>[];

    // 1) Orphaned groups — paired but no partners left.
    // Снимок: внутри await (leaveGroup), во время которого _connections может
    // перестроиться → иначе «Concurrent modification».
    for (final conn in _connections.toList()) {
      if (conn.isSolo) continue;
      if (conn.pairId.isEmpty) continue;
      // Пара с пустым местом («он в армии») выглядит точно так же: группа есть,
      // партнёра в ней нет. Правило общее с живым снимком группы —
      // `shouldLeaveOrphanGroup`, иначе одно место чинится, а второе убивает.
      if (!shouldLeaveOrphanGroup(
        isPaired: conn.isPaired,
        partnersCount: conn.partners.length,
        waitingMode: conn.waitingMode,
      )) {
        continue;
      }

      debugPrint(
        '_cleanupStaleConnections: removing orphaned group ${conn.pairId}',
      );
      await PbDataService().leaveGroup(conn.pairId, _uid);
      toRemove.add(conn);
    }

    // 2) Duplicate groups — same partner set in another connection. Серверный
    //    детерминированный мердж (mergeDuplicateGroups) — Фаза 2. Пока просто
    //    НЕ показываем второй коннект на тех же партнёров (и не трогаем данные
    //    на сервере): оставляем первый, второй убираем из локального списка.
    final firstConnByPartnerKey = <String, Connection>{};
    for (final conn in List<Connection>.from(_connections)) {
      if (conn.isSolo || toRemove.contains(conn)) continue;
      if (!conn.isPaired || conn.partners.isEmpty) continue;

      final partnerUids = conn.partners.map((p) => p.uid).toList()..sort();
      final partnerKey = partnerUids.join(',');

      final first = firstConnByPartnerKey[partnerKey];
      if (first == null) {
        firstConnByPartnerKey[partnerKey] = conn;
        continue;
      }

      debugPrint(
        '_cleanupStaleConnections: duplicate pair groups '
        '${first.pairId} / ${conn.pairId} — hiding duplicate (merge = Phase 2)',
      );
      // Не диспозим листенер группы у дубликата деструктивно на сервере —
      // только убираем локальную карточку, чтобы не двоилось в UI.
      conn.dispose();
      toRemove.add(conn);
    }

    // 3) Пустые «ожидающие партнёра» дубли — непарные non-solo без pairId.
    //    Ровно один такой нужен (показать инвайт-код и QR), остальные — мусор
    //    от повторных тапов «создать подключение» (баг «создало 5 подключений»).
    //    Оставляем первый, лишние убираем из локального списка.
    Connection? firstEmpty;
    for (final conn in List<Connection>.from(_connections)) {
      if (conn.isSolo || toRemove.contains(conn)) continue;
      if (conn.isPaired || conn.pairId.isNotEmpty) continue;
      if (firstEmpty == null) {
        firstEmpty = conn;
        continue;
      }
      debugPrint(
        '_cleanupStaleConnections: collapsing empty unpaired duplicate',
      );
      conn.dispose();
      toRemove.add(conn);
    }

    for (final conn in toRemove) {
      conn.dispose();
      _connections.remove(conn);
    }

    // Если активным осталось пустое/непарное подключение, а спаренное есть —
    // переключаемся на него (иначе «дни вместе 0» и пустой парный виджет).
    _preferPairedActive();

    if (toRemove.isNotEmpty) {
      // Ensure at least one non-solo connection exists
      if (_connections.where((c) => !c.isSolo).isEmpty) {
        await _createNewConnection();
      }
      // Keep active index in bounds
      _activeConnectionIndex = clampedActiveIndex(
        _activeConnectionIndex,
        _connections.length,
      );
      await _saveLocal();
      notifyListeners();
    }
  }

  /// Если активное подключение пустое/непарное (solo или «ожидает партнёра»),
  /// а спаренное существует — делаем активным первое спаренное. Чинит симптом
  /// «дни вместе 0 / парный виджет пустой», когда пара уже есть на сервере, но
  /// активный индекс указывает на пустышку (после багов с дублями/пассивным
  /// приёмом инвайта).
  void _preferPairedActive() {
    final act = activeConnection;
    final actIsEmpty =
        act == null || act.isSolo || (!act.isPaired && act.pairId.isEmpty);
    if (!actIsEmpty) return;
    final pairedIdx = _connections.indexWhere(
      (c) => !c.isSolo && c.isPaired && c.partners.isNotEmpty,
    );
    if (pairedIdx >= 0) {
      _activeConnectionIndex = pairedIdx;
    }
  }

  /// Живой список моих групп в PocketBase. Когда партнёр принимает инвайт и
  /// добавляет меня в группу — она приезжает сюда; когда выходит/распускает —
  /// исчезает. Заменяет Firestore user-doc листенер (pairIds).
  void _startListeningForNewPairs() {
    _groupsSub?.cancel();
    if (!_loggedIn) return;

    _groupsSub = PbRealtimeService().watchMyGroups(_uid).listen((recs) async {
      // Skip if the SET of my groups didn't change (group-doc шлёт событие на
      // любое изменение поля — настроение, счётчик; нас интересует членство).
      final ids = recs.map((r) => r.id).toList()..sort();
      final pairKey = ids.join(',');
      if (pairKey == _lastPairKey) return;
      _lastPairKey = pairKey;

      // Prevent concurrent callbacks from racing.
      if (_processingPairUpdate) return;
      _processingPairUpdate = true;
      try {
        await _handlePairUpdate(recs);
      } finally {
        _processingPairUpdate = false;
      }
    }, onError: (e) => debugPrint('_startListeningForNewPairs error: $e'));
  }

  Future<void> _handlePairUpdate(List<RecordModel> recs) async {
    final recById = {for (final r in recs) r.id: r};
    final remotePairIds = recById.keys.toSet();
    _listedGroupIds.addAll(remotePairIds);

    // Ищем pairId, которые ещё не привязаны ни к одному connection
    final claimedIds = _connections
        .where((c) => c.pairId.isNotEmpty)
        .map((c) => c.pairId)
        .toSet();

    final myUid = _uid;
    for (var remotePairId in remotePairIds) {
      if (claimedIds.contains(remotePairId)) continue;

      // Pre-check: skip if all this group's partners are already in another
      // connection (duplicate group left by debug sessions). Не трогаем сервер.
      final rec = recById[remotePairId];
      final membersList =
          (rec?.data['members'] as List?)?.map((e) => e.toString()).toList() ??
              const <String>[];
      final newPartnerUids = membersList
          .where((uid) => uid.isNotEmpty && uid != myUid)
          .toSet();

      if (newPartnerUids.isNotEmpty) {
        final existingPartnerUids = _connections
            .where((c) => c.isPaired && c.partners.isNotEmpty)
            .expand((c) => c.partners.map((p) => p.uid))
            .toSet();

        if (newPartnerUids.every((uid) => existingPartnerUids.contains(uid))) {
          debugPrint(
            'Real-time: duplicate group $remotePairId — partners already in '
            'another connection, skipping',
          );
          continue;
        }
      }

      // Нашли новую пару — назначаем первому unpaired non-solo connection.
      bool wasNewlyCreated = false;
      Connection? unpaired = _connections.cast<Connection?>().firstWhere(
        (c) => !c!.isSolo && !c.isPaired && c.pairId.isEmpty,
        orElse: () => null,
      );

      if (unpaired == null) {
        unpaired = Connection(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          onChanged: _onConnectionChanged,
        );
        _connections.add(unpaired);
        wasNewlyCreated = true;
      }

      debugPrint('Real-time: detected new pair $remotePairId');
      await unpaired.claimPair(remotePairId);

      // Validate: a claimed group must have at least one partner besides us.
      // Исключение — пара с пустым местом: партнёра в ней нет по замыслу.
      if (!unpaired.isPaired ||
          (unpaired.partners.isEmpty && !unpaired.waitingMode)) {
        debugPrint(
          'Real-time: stale/invalid group $remotePairId (no partners), '
          'cleaning up',
        );
        unpaired.markUnpaired();
        if (wasNewlyCreated) {
          _connections.remove(unpaired);
        }
        continue;
      }

      // Партнёр принял НАШ код — пара «приземлилась» на это подключение, но
      // активным мог оставаться пустой дубль → на главном «дни вместе 0» и
      // пустой парный виджет. Делаем спаренное подключение активным.
      _preferPairedActive();

      await _saveLocal();
      notifyListeners();
      unawaited(
        AnalyticsService.instance.logPairConnected(groupId: remotePairId),
      );
    }

    // Обрабатываем удалённые pairId — партнёр мог выйти/распустить и группа
    // исчезла из моего списка.
    bool removedAny = false;
    for (var connection in _connections) {
      if (connection.isPaired &&
          pairLeftList(
            pairId: connection.pairId,
            shown: _listedGroupIds,
            now: remotePairIds,
          )) {
        debugPrint(
          'Real-time: pairId ${connection.pairId} gone, marking as unpaired',
        );
        connection.markUnpaired();
        removedAny = true;
      }
    }
    if (removedAny) {
      await _saveLocal();
      notifyListeners();
    }
  }

  /// Ensures solo connection exists at index 0 (for single user mode)
  void _ensureSoloConnection() {
    // Check if solo connection already exists
    final existingSolo = _connections.cast<Connection?>().firstWhere(
      (c) => c!.isSolo,
      orElse: () => null,
    );

    if (existingSolo != null) {
      // Лечим повреждённый соло-коннекшн: если у него есть pairId, значит
      // старый баг записал туда партнёрскую группу. Переселяем её в новый
      // нормальный коннекшн, а соло очищаем.
      if (existingSolo.pairId.isNotEmpty || existingSolo.isPaired) {
        final orphanedPairId = existingSolo.pairId;
        final alreadyExists = orphanedPairId.isNotEmpty &&
            _connections.any(
              (c) => !c.isSolo && c.pairId == orphanedPairId,
            );

        if (!alreadyExists && orphanedPairId.isNotEmpty) {
          // Создаём новый нормальный коннекшн и переносим все данные соло
          final rescued = Connection(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            isPaired: existingSolo.isPaired,
            pairId: orphanedPairId,
            startDate: existingSolo.startDate,
            partnerName: existingSolo.partnerName,
            partnerAvatarUrl: existingSolo.partnerAvatarUrl,
            members: List.of(existingSolo.members),
            inviteCode: existingSolo.inviteCode,
            relationshipType: existingSolo.relationshipType,
            onChanged: _onConnectionChanged,
          );
          _connections.add(rescued);
          debugPrint(
            '_ensureSoloConnection: rescued orphaned pairId=$orphanedPairId into new connection',
          );
        }

        // Сбрасываем соло до чистого состояния
        existingSolo.isPaired = false;
        existingSolo.pairId = '';
        existingSolo.startDate = null;
        existingSolo.partnerName = '';
        existingSolo.partnerAvatarUrl = '';
        existingSolo.members.clear();
        existingSolo.inviteCode = '';
        debugPrint('_ensureSoloConnection: reset corrupted solo connection');
      }

      // Move solo to index 0 if not already there
      if (_connections.first != existingSolo) {
        _connections.remove(existingSolo);
        _connections.insert(0, existingSolo);
      }
      return;
    }

    // Create new solo connection
    final soloConnection = Connection(
      id: 'solo',
      isSolo: true,
      onChanged: _onConnectionChanged,
    );

    _connections.insert(0, soloConnection);

    // Adjust active index if needed (if we had active non-solo, keep it offset by 1)
    if (_activeConnectionIndex > 0) {
      _activeConnectionIndex++;
    } else if (_activeConnectionIndex == 0 && _connections.length > 1) {
      // Default to first real connection, not solo
      _activeConnectionIndex = 1;
    }
  }

  /// Выдать связи серверный инвайт-код. Вызывается только когда кода ещё нет —
  /// старый код не передаём (не плодим удаления). Привязка к группе, если связь
  /// уже парная.
  ///
  /// Провал сервера (нет сети на старте, протухший токен) оставляет код ПУСТЫМ.
  /// Раньше здесь подставлялся `Connection.generateLocalCode()` — код, которого
  /// нет в `invite_codes`: партнёр видел «Код не найден» при живом с виду коде,
  /// а сам код оседал в prefs навсегда (повторная генерация идёт только на
  /// пустом). Пустой код экран подключения перевыпускает сам (`initState` →
  /// `regenerateCode`), и то же правило уже действует в `claimPair` и
  /// `acceptCodeAndCreateGroup`.
  Future<void> _ensureServerCode(Connection c) async {
    c.inviteCode = await PbDataService().generateInviteCode(
      ownerUid: _uid,
      groupId: c.pairId.isNotEmpty ? c.pairId : null,
    );
  }

  // ── Connection Management ──
  Future<Connection> _createNewConnection() async {
    final newConnection = Connection(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      onChanged: _onConnectionChanged,
    );

    _connections.add(newConnection);
    await _saveLocal();
    notifyListeners();
    return newConnection;
  }

  Future<Connection> addNewConnection({
    RelationshipType type = RelationshipType.friends,
    String customLabel = '',
    String customEmoji = '',
  }) async {
    // Идемпотентность: если уже есть пустое (непарное, без партнёра, без
    // pairId) подключение — переиспользуем его вместо создания нового. Иначе
    // повторные вызовы (ретрай/двойной тап) плодили по несколько пустых
    // «ожидающих партнёра» подключений → «создало 5 подключений».
    final existing = _connections.cast<Connection?>().firstWhere(
          (c) => !c!.isSolo && !c.isPaired && c.pairId.isEmpty,
          orElse: () => null,
        );
    if (existing != null) {
      existing.relationshipType = type;
      if (type == RelationshipType.custom) {
        existing.customRelationshipLabel = customLabel;
        existing.customRelationshipEmoji = customEmoji;
      }
      if (_loggedIn && existing.inviteCode.isEmpty) {
        await _ensureServerCode(existing);
      }
      _activeConnectionIndex = _indexOfOrKeep(existing);
      await _saveLocal();
      notifyListeners();
      return existing;
    }

    final connection = await _createNewConnection();
    connection.relationshipType = type;
    if (type == RelationshipType.custom) {
      connection.customRelationshipLabel = customLabel;
      connection.customRelationshipEmoji = customEmoji;
    }

    // Always generate a fresh unique invite code for the new connection.
    if (_loggedIn) {
      await _ensureServerCode(connection);
    }

    // Auto-switch to the new connection
    _activeConnectionIndex = _connections.length - 1;

    await _saveLocal();
    notifyListeners();
    return connection;
  }

  Future<void> removeConnection(String connectionId) async {
    final index = _connections.indexWhere((c) => c.id == connectionId);
    if (index == -1) return;

    // Can't remove solo connection
    if (_connections[index].isSolo) return;

    // Can't remove the last connection
    if (_connections.length == 1) return;

    final connection = _connections[index];

    // Unpair if paired
    if (connection.isPaired) {
      await connection.unpair();
    }

    connection.dispose();
    // Удаляем по объекту, а не по индексу: за время `await unpair()` listener
    // мог изменить _connections, и захваченный index устарел бы.
    _connections.remove(connection);

    // Adjust active index if needed
    if (_activeConnectionIndex >= _connections.length) {
      _activeConnectionIndex =
          _connections.isEmpty ? 0 : _connections.length - 1;
    }

    await _saveLocal();
    notifyListeners();
  }

  /// Единый обработчик изменений любой связи. Помимо сохранения/нотификации
  /// убирает связи, помеченные [Connection.justDisbanded] — т.е. группы,
  /// распущенные ПАРТНЁРОМ: так группа исчезает у обоих, а не висит пустой
  /// карточкой у того, кто не нажимал «Удалить».
  void _onConnectionChanged() {
    _removeDisbandedConnections();
    _saveLocal();
    notifyListeners();
  }

  /// Удаляет из локального списка связи, распущенные партнёром (solo не трогаем).
  void _removeDisbandedConnections() {
    final disbanded =
        _connections.where((c) => c.justDisbanded && !c.isSolo).toList();
    if (disbanded.isEmpty) return;
    for (final c in disbanded) {
      c.dispose();
      _connections.remove(c);
    }
    if (_activeConnectionIndex >= _connections.length) {
      _activeConnectionIndex =
          _connections.isEmpty ? 0 : _connections.length - 1;
    }
  }

  Future<void> switchToConnection(int index) async {
    if (index < 0 || index >= _connections.length) return;
    _activeConnectionIndex = index;

    // Generate invite code if the connection doesn't have one.
    final connection = _connections[index];
    if (connection.inviteCode.isEmpty && !connection.isSolo && _loggedIn) {
      await _ensureServerCode(connection);
    }

    await _saveLocal();
    notifyListeners();
  }


  /// Куда встать после перестройки списка.
  ///
  /// `indexOf` отдаёт −1, когда связи в списке уже нет: за время `await` её
  /// успели убрать. Класть −1 в активный индекс нельзя — на нём падает всё,
  /// что обращается к списку по этому индексу.
  int _indexOfOrKeep(Connection? target) {
    if (target == null) return clampedActiveIndex(_activeConnectionIndex, _connections.length);
    final found = _connections.indexOf(target);
    if (found >= 0) return found;
    return clampedActiveIndex(_activeConnectionIndex, _connections.length);
  }

  Future<void> switchToNextConnection() async {
    if (_connections.length <= 1) return;
    _activeConnectionIndex =
        (clampedActiveIndex(_activeConnectionIndex, _connections.length) + 1) %
            _connections.length;

    // Generate invite code if the connection doesn't have one.
    final connection = _connections[
        clampedActiveIndex(_activeConnectionIndex, _connections.length)];
    if (connection.inviteCode.isEmpty && !connection.isSolo && _loggedIn) {
      await _ensureServerCode(connection);
    }

    await _saveLocal();
    notifyListeners();
  }

  /// Switch to solo mode (single user, no group)
  Future<void> switchToSolo() async {
    // Find solo connection index
    final soloIndex = _connections.indexWhere((c) => c.isSolo);
    if (soloIndex == -1) return;

    _activeConnectionIndex = soloIndex;
    await _saveLocal();
    notifyListeners();
    debugPrint('ConnectionsManager: switched to solo mode');
  }

  /// Check if currently in solo mode
  bool get isSoloMode {
    if (_connections.isEmpty) return false;
    // Через ту же меру, что и активная связь: индекс бывает −1 после неудачного
    // `indexOf`, а прежняя проверка стерегла только верхнюю границу — и
    // `_connections[-1]` ронял приложение (падения на 1.26.0+188 в ночь
    // 14 августа 2026, тот же RangeError, что чинили в августе у геттера).
    return _connections[
            clampedActiveIndex(_activeConnectionIndex, _connections.length)]
        .isSolo;
  }

  // ── Persistence ──
  Future<void> _saveLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final connectionsJson = _connections.map((c) => c.toJson()).toList();
      await prefs.setString('connections', jsonEncode(connectionsJson));
      await prefs.setInt('activeConnectionIndex', _activeConnectionIndex);
      await prefs.setString('preferredPartnerUid', _preferredPartnerUid);
    } catch (e) {
      debugPrint('Failed to save connections: $e');
    }
  }

  Future<void> _loadLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Check if stored uid matches current PocketBase uid
      final storedUid = prefs.getString('uid') ?? '';
      final currentUid = _uid;

      // If uids don't match, clear all connection data
      if (storedUid.isNotEmpty &&
          currentUid.isNotEmpty &&
          storedUid != currentUid) {
        debugPrint(
          'UID mismatch: stored=$storedUid, current=$currentUid. Clearing connections.',
        );
        await clearAllData();
        await resetOfflineState(); // сменился пользователь → чистим и офлайн-кэш
        return;
      }

      final connectionsStr = prefs.getString('connections');
      if (connectionsStr != null) {
        final List<dynamic> connectionsJson = jsonDecode(connectionsStr);
        _connections.clear();
        for (var json in connectionsJson) {
          final connection =
              Connection.fromJson(json, _onConnectionChanged);
          if (strangersPair(
            me: currentUid,
            pairId: connection.pairId,
            members: [for (final m in connection.members) m.uid],
          )) {
            debugPrint('Пара прежнего аккаунта на телефоне: ${connection.pairId}, убираем');
            connection.dispose();
            continue;
          }
          _connections.add(connection);
        }
      }

      _activeConnectionIndex = prefs.getInt('activeConnectionIndex') ?? 0;
      _preferredPartnerUid = prefs.getString('preferredPartnerUid') ?? '';

      // Ensure valid index
      if (_activeConnectionIndex >= _connections.length) {
        _activeConnectionIndex = 0;
      }
    } catch (e) {
      debugPrint('Failed to load connections: $e');
    }
  }

  /// Clear all connection data from SharedPreferences
  Future<void> clearAllData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('connections');
      await prefs.remove('activeConnectionIndex');
      await prefs.remove('preferredPartnerUid');
      _connections.clear();
      _activeConnectionIndex = 0;
      _preferredPartnerUid = '';
      notifyListeners();
      debugPrint('Cleared all connection data');
    } catch (e) {
      debugPrint('Failed to clear connection data: $e');
    }
  }

  @override
  void dispose() {
    _groupsSub?.cancel();
    for (var connection in _connections) {
      connection.dispose();
    }
    super.dispose();
  }
}
