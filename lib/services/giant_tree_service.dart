import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/giant_tree.dart';
import 'pocketbase_service.dart';

/// «Одна ёлка на всех» со стороны приложения: место пары, конверт и выбор
/// эмоции. Данные — у сервиса игр, тот же, что у сайта: токен PocketBase в
/// заголовке, пара — кукой `tg_pair` (сервис верит ей только среди пар
/// человека). Выбор на сайте виден здесь и наоборот.
class GiantTreeService {
  GiantTreeService._();
  static final GiantTreeService instance = GiantTreeService._();

  static const String _base = 'https://games.togetherly.day';
  static const Duration _timeout = Duration(seconds: 8);

  /// Подмена сети в тестах.
  @visibleForTesting
  http.Client? client;

  Map<String, String> _headers(String pairId) {
    var token = '';
    try {
      token = PocketBaseService().pb.authStore.token;
    } catch (_) {
      // без входа (и в тестах) — гостем; сервис ответит signed_in: false
    }
    return {
      'Content-Type': 'application/json',
      if (token.isNotEmpty) 'Authorization': token,
      if (pairId.isNotEmpty) 'Cookie': 'tg_pair=$pairId',
    };
  }

  /// Моё место и выбор, null — сеть, вход или сервис не ответили.
  Future<GiantTreeMe?> fetch(String pairId) async {
    try {
      final c = client ?? http.Client();
      final r = await c.get(Uri.parse('$_base/api/tree/me'), headers: _headers(pairId)).timeout(_timeout);
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      if (j is! Map<String, dynamic> || j['signed_in'] != true) return null;
      return GiantTreeMe.fromJson(j);
    } catch (e) {
      debugPrint('GiantTreeService.fetch: $e');
      return null;
    }
  }

  /// Выбрать эмоцию. Ответ — обновлённое состояние или код отказа сервиса
  /// (`taken` — её уже взял партнёр, `already`, `too_late`), `err` — сеть.
  Future<({GiantTreeMe? me, String error})> pick(String pairId, String key, GiantTreeMe was) async {
    try {
      final c = client ?? http.Client();
      final r = await c
          .post(Uri.parse('$_base/api/tree/emotion'), headers: _headers(pairId), body: jsonEncode({'key': key}))
          .timeout(_timeout);
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['picks'] is Map) {
        return (
          me: GiantTreeMe(
            uid: was.uid,
            place: was.place,
            tier: was.tier,
            picks: {
              for (final e in (j['picks'] as Map).entries)
                if (e.key is String && e.value is String) e.key as String: e.value as String,
            },
            pickUntilMs: was.pickUntilMs,
            names: was.names,
          ),
          error: '',
        );
      }
      return (me: null, error: j is Map && j['error'] is String ? j['error'] as String : 'err');
    } catch (e) {
      debugPrint('GiantTreeService.pick: $e');
      return (me: null, error: 'err');
    }
  }

  // ── что уже показано (на этом телефоне, по аккаунту) ──────────────────────

  Future<bool> letterSeen(String uid) async =>
      (await SharedPreferences.getInstance()).getBool('giant_letter_seen_$uid') ?? false;

  Future<void> markLetterSeen(String uid) async =>
      (await SharedPreferences.getInstance()).setBool('giant_letter_seen_$uid', true);

  Future<DateTime?> emotionsShownAt(String uid) async {
    final ms = (await SharedPreferences.getInstance()).getInt('giant_emo_shown_$uid');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> markEmotionsShown(String uid, DateTime at) async =>
      (await SharedPreferences.getInstance()).setInt('giant_emo_shown_$uid', at.millisecondsSinceEpoch);

  /// Розыгрыш прошёл? Статичный снимок ёлки (его отдаёт Caddy, Python этого не
  /// видит) — сервис игр спрашиваем только после него.
  Future<bool> drawDone() async {
    try {
      final c = client ?? http.Client();
      final r = await c.get(Uri.parse('$_base/tree/data/state.json')).timeout(_timeout);
      if (r.statusCode != 200) return false;
      final j = jsonDecode(r.body);
      return j is Map && j['state'] == 'done';
    } catch (_) {
      return false;
    }
  }

  /// Не чаще, чем раз в столько, спрашиваем сервис, пока ответ не окончательный.
  static const Duration recheckEvery = Duration(hours: 6);

  /// Что показать сейчас.
  ///
  /// Сервис игр — один процесс на Python рядом с комнатами, а приложение у
  /// десятков тысяч человек и проверяет при каждом возврате. Поэтому: до
  /// розыгрыша — только статичный снимок; после — сервис раз в [recheckEvery]
  /// на пару, а окончательный ответ («не победитель» или «всё показано и
  /// выбрано») запоминается насовсем и больше никуда не ходит.
  Future<({GiantPrompt prompt, GiantTreeMe? me})> check(String pairId, DateTime now) async {
    const none = (prompt: GiantPrompt.none, me: null);
    if (!giantChecksActive(now) || pairId.isEmpty) return none;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('giant_final_$pairId') ?? false) return none;
    final last = prefs.getInt('giant_checked_$pairId');
    if (last != null && now.difference(DateTime.fromMillisecondsSinceEpoch(last)) < recheckEvery) return none;
    if (!await drawDone()) return none;
    final me = await fetch(pairId);
    if (me == null || me.uid.isEmpty) return none;
    final seen = await letterSeen(me.uid);
    if (giantAnswerFinal(me, letterSeen: seen, now: now)) {
      await prefs.setBool('giant_final_$pairId', true);
    }
    final prompt = giantPromptFor(me, letterSeen: seen, now: now, emotionsShownAt: await emotionsShownAt(me.uid));
    // Пауза — только когда показывать нечего: конверт, отложенный из-за окна
    // поверх главной, должен выйти на следующем же возврате.
    if (prompt == GiantPrompt.none) await prefs.setInt('giant_checked_$pairId', now.millisecondsSinceEpoch);
    return (prompt: prompt, me: me);
  }
}
