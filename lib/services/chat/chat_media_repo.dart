import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/chat_msg.dart';
import '../device_time_zone.dart';
import '../pocketbase_service.dart';

/// Вкладки «Медиа чата» — имена те же, что у сервера (`ВКЛАДКИ`).
enum ChatMediaTab { visual, file, music, voice, places }

class MonthStat {
  const MonthStat(this.month, this.n, this.bytes);
  final String month;
  final int n;
  final int bytes;
}

int _i(dynamic v) => v is num ? v.toInt() : 0;

/// Ответ `/api/chat/media-stats`.
class ChatMediaStats {
  const ChatMediaStats(this._tabs, this.bytes, this._months);

  final Map<String, ({int n, int bytes})> _tabs;
  final int bytes;
  final Map<String, List<MonthStat>> _months;

  factory ChatMediaStats.fromJson(dynamic j) {
    if (j is! Map) return const ChatMediaStats({}, 0, {});
    final tabs = <String, ({int n, int bytes})>{};
    final rawTabs = j['tabs'];
    if (rawTabs is Map) {
      rawTabs.forEach((k, v) {
        if (v is Map) tabs['$k'] = (n: _i(v['n']), bytes: _i(v['bytes']));
      });
    }
    final months = <String, List<MonthStat>>{};
    final rawMonths = j['months'];
    if (rawMonths is Map) {
      rawMonths.forEach((k, v) {
        if (v is List) {
          months['$k'] = [
            for (final m in v)
              if (m is Map && m['month'] is String) MonthStat(m['month'] as String, _i(m['n']), _i(m['bytes'])),
          ];
        }
      });
    }
    return ChatMediaStats(tabs, _i(j['bytes']), months);
  }

  Map<String, dynamic> toJson() => {
        'tabs': {for (final e in _tabs.entries) e.key: {'n': e.value.n, 'bytes': e.value.bytes}},
        'bytes': bytes,
        'months': {
          for (final e in _months.entries)
            e.key: [for (final m in e.value) {'month': m.month, 'n': m.n, 'bytes': m.bytes}],
        },
      };

  int count(ChatMediaTab t) => _tabs[t.name]?.n ?? 0;

  MonthStat? month(ChatMediaTab t, String key) {
    for (final m in _months[t.name] ?? const <MonthStat>[]) {
      if (m.month == key) return m;
    }
    return null;
  }

  /// Самый ранний месяц со вложениями — «общее с августа 2025».
  String? get firstMonth {
    String? first;
    for (final list in _months.values) {
      for (final m in list) {
        if (first == null || m.month.compareTo(first) < 0) first = m.month;
      }
    }
    return first;
  }
}

String monthKeyOf(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

/// Свежие сверху, разложенные по месяцам по часам телефона.
List<({String month, List<T> items})> groupByMonth<T>(List<T> list, int Function(T) tsOf) {
  final out = <({String month, List<T> items})>[];
  for (final x in list) {
    final k = monthKeyOf(tsOf(x));
    if (out.isEmpty || out.last.month != k) {
      out.add((month: k, items: <T>[x]));
    } else {
      out.last.items.add(x);
    }
  }
  return out;
}

/// «Декабрь» в этом году, «Август 2025» — в прошлые.
String monthTitle(String key, {required DateTime now, required List<String> names}) {
  final parts = key.split('-');
  final y = int.tryParse(parts.first) ?? now.year;
  final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 1) : 1;
  final name = m < names.length ? names[m] : key;
  return y == now.year ? name : '$name $y';
}

/// Счёт и страницы «Медиа чата». Счёт сперва из кэша (экран встаёт сразу),
/// следом свежий с сервера.
class ChatMediaRepo {
  ChatMediaRepo._();
  static final ChatMediaRepo instance = ChatMediaRepo._();

  static String _key(String groupId) => 'chat_media_stats:$groupId';

  Future<ChatMediaStats?> cachedStats(String groupId) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(groupId));
    if (raw == null) return null;
    try {
      return ChatMediaStats.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<ChatMediaStats?> freshStats(String groupId) async {
    try {
      final tz = await deviceTimeZone();
      final res = await PocketBaseService()
          .pb
          .send('/api/chat/media-stats', query: {'groupId': groupId, 'tz': tz ?? 'UTC'})
          .timeout(const Duration(seconds: 10));
      final s = ChatMediaStats.fromJson(res);
      await (await SharedPreferences.getInstance()).setString(_key(groupId), jsonEncode(s.toJson()));
      return s;
    } catch (e) {
      debugPrint('ChatMediaRepo.stats: $e');
      return null;
    }
  }

  /// Страница вкладки свежими сверху; [before] — ts последнего показанного.
  Future<({List<ChatMsg> items, bool more})> page(String groupId, ChatMediaTab tab, {int? before, int limit = 60}) async {
    final res = await PocketBaseService()
        .pb
        .send('/api/chat/media', query: {
          'groupId': groupId,
          'tab': tab.name,
          'before': ?before?.toString(),
          'limit': '$limit',
        })
        .timeout(const Duration(seconds: 12));
    final raw = res is Map ? res['items'] : null;
    final items = <ChatMsg>[
      if (raw is List)
        for (final r in raw)
          if (r is Map) ChatMsg.fromPb(RecordModel.fromJson(Map<String, dynamic>.from(r))),
    ];
    return (items: items, more: res is Map && res['more'] == true);
  }
}
