import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chest.dart';
import '../models/fair.dart';
import 'catalog_service.dart';
import 'chest_service.dart';
import 'pair_jar_service.dart';
import 'pocketbase_service.dart';

/// Ярмарка вместо двух сундуков (29.12.2026). Кому она открыта, решает сервер
/// (`/api/fair/state`, `on`); остальные видят прежние сундуки. Прошлый
/// прилавок лежит на телефоне и показывается сразу, свежий догоняет.
class FairService {
  FairService._();
  static final FairService instance = FairService._();

  /// Ключ ярмарки там, где код различает сундуки.
  static const String key = 'fair';

  /// Прилавок этого человека; null — ярмарка не открыта или ещё не узнали.
  final ValueNotifier<FairState?> state = ValueNotifier(null);

  String get _uid => PocketBaseService().userId ?? '';
  String? _of;
  Map<String, dynamic> _raw = const {};

  /// Прилавок с телефона, до ответа сервера.
  Future<void> restore() async {
    final uid = _uid;
    if (uid.isEmpty || _of == uid) return;
    _of = uid;
    state.value = null;
    try {
      final raw = (await SharedPreferences.getInstance()).getString('fair_$uid');
      if (raw != null && _of == uid && state.value == null) {
        _raw = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        state.value = FairState.fromJson(_raw);
      }
    } catch (_) {}
  }

  /// false — сервер не ответил, показываем прежнее.
  Future<bool> load({String? groupId}) async {
    await restore();
    final uid = _uid;
    try {
      final res = await PocketBaseService()
          .pb
          .send('/api/fair/state', query: {
            'tz': '${DateTime.now().timeZoneOffset.inMinutes}',
            'group': ?groupId,
          })
          .timeout(const Duration(seconds: 15));
      final j = Map<String, dynamic>.from(res as Map);
      await learn(j);
      if (uid != _uid) return false;
      final st = FairState.fromJson(j);
      PairJarService.instance.apply(st?.jar);
      state.value = st;
      _raw = j;
      await _keep(uid, st != null);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Записи каталога, без которых вещь на прилавке не нарисовать.
  static Future<void> learn(Map<String, dynamic>? j) async {
    final gifts = FairState.unknownGifts(j);
    try {
      if (gifts.isNotEmpty) await ChestService.learnGifts(gifts);
    } catch (_) {}
    final rows = j?['shelf'];
    if (rows is! List) return;
    final ids = [
      for (final r in rows)
        if (r is Map && const {'frame', 'badge', 'wear'}.contains(r['kind'])) '${r['key']}',
    ];
    final toys = rows.any((r) => r is Map && r['kind'] == 'toy');
    // Не ждём: место пустым не будет, картинка встанет, когда запись доедет.
    unawaited(CatalogService.instance.ensureCatalogIds(ids).catchError((_) {}));
    if (toys) unawaited(CatalogService.instance.ensureXmasArt().catchError((_) {}));
  }

  Future<void> _keep(String uid, bool on) async {
    final prefs = await SharedPreferences.getInstance();
    on ? await prefs.setString('fair_$uid', jsonEncode(_raw)) : await prefs.remove('fair_$uid');
  }

  /// Открытие прошло: ответ сервера сразу ложится на телефон, а на экране
  /// прилавок меняется, когда доиграет розыгрыш ([show]).
  FairState? opened(Map<String, dynamic> body) {
    final next = FairState.fromJson(body);
    if (next == null) return null;
    for (final k in const ['shelf', 'left', 'free', 'odds']) {
      if (body[k] != null) _raw = {..._raw, k: body[k]};
    }
    unawaited(_keep(_uid, true).catchError((_) {}));
    return state.value?.after(next) ?? next;
  }

  void show(FairState next) => state.value = next;

  @visibleForTesting
  void debugSet(FairState? value) {
    _of = _uid;
    state.value = value;
  }
}

/// Шанс Плюса на прилавке строкой («0,03%»); null — не разыгрывается.
String? fairPlusChance(List<ChestPrize> odds, ChestPrizeKind kind, String decimal) {
  final row = odds.where((p) => p.kind == kind).firstOrNull;
  return row == null ? null : chestPercent(row, odds, decimal: decimal);
}
