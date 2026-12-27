import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../locale_service.dart';

/// Названия стран на языках приложения (Unicode CLDR, файл собирает
/// `tool/gen_map_assets.py --countries`).
class CountryNames {
  CountryNames._(this._langs, this._names);

  final List<String> _langs;
  final Map<String, List<dynamic>> _names;

  static Future<CountryNames>? _loaded;
  static Future<CountryNames> load() =>
      _loaded ??= rootBundle.loadString('assets/map/country_names.json').then(parse);

  static CountryNames parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return CountryNames._((j['langs'] as List).cast<String>(), (j['names'] as Map).cast<String, List<dynamic>>());
  }

  String of(String code, [String? lang]) {
    final row = _names[code];
    if (row == null) return code;
    final i = _langs.indexOf(lang ?? LocaleService.instance.language.code);
    return row[i < 0 ? 0 : i] as String;
  }

  static String norm(String s) => s.toLowerCase().replaceAll('ё', 'е').replaceAll(RegExp(r'[-\s’ʼ]+'), ' ').trim();

  /// Поиск на языке приложения и по-английски; сначала те, что с этого
  /// начинаются.
  List<String> search(String query) {
    final q = norm(query);
    final hits = [
      for (final c in _names.keys)
        if (norm(of(c)).contains(q) || norm(of(c, 'en')).contains(q)) c,
    ];
    int rank(String c) => norm(of(c)).startsWith(q) ? 0 : 1;
    return hits..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : of(a).compareTo(of(b)));
  }

  List<String> get sorted => _names.keys.toList()..sort((a, b) => norm(of(a)).compareTo(norm(of(b))));
}
