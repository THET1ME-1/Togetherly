/// Страны пары на «Совместной карте» (макет 27.12.2026,
/// https://claude.ai/artifact/3bAuuB3V8XJbqpGUqoz5AP).
///
/// Страна закрашивается двумя путями: человек отметил её сам или добавил
/// оттуда воспоминание. «Были вместе» воспоминание не доказывает — об этом
/// карта один раз спрашивает.
library;

/// Чья страна. Порядок важности: вместе → оба порознь → один → хотим.
enum CountryKind {
  none,
  me,
  partner,

  /// Были оба, но не вместе — полоски из двух цветов.
  apart,

  /// Были вместе.
  together,

  /// Хочет один.
  want,

  /// Хотят оба.
  wantBoth;

  bool get visited => this == me || this == partner || this == apart || this == together;
  bool get wanted => this == want || this == wantBoth;
}

/// Фильтр счётчиков в панели.
enum CountryFilter {
  together,
  me,
  partner;

  bool shows(CountryKind k) => switch (this) {
        CountryFilter.together => k == CountryKind.together,
        CountryFilter.me => k == CountryKind.me || k == CountryKind.apart || k == CountryKind.together,
        CountryFilter.partner => k == CountryKind.partner || k == CountryKind.apart || k == CountryKind.together,
      };
}

/// Отметка одного человека.
class CountryMark {
  const CountryMark({this.been = 0, this.year, this.want = false});

  /// 1 — был, -1 — сам снял страну, закрашенную воспоминаниями, 0 — не отмечал.
  final int been;
  final int? year;
  final bool want;

  factory CountryMark.fromJson(Map<String, dynamic> j) => CountryMark(
        been: (j['been'] as num?)?.toInt() ?? 0,
        year: (j['year'] as num?)?.toInt(),
        want: j['want'] == true,
      );

  Map<String, dynamic> toJson() => {'been': been, 'year': year, 'want': want};
}

/// Общая страна пары.
class CountryTogether {
  const CountryTogether({this.year, this.by = '', this.dream = false, this.at = 0});

  final int? year;
  final String by;

  /// До этого сюда хотели оба: «Италия теперь ваша».
  final bool dream;

  /// Когда отметили, мс эпохи.
  final int at;

  factory CountryTogether.fromJson(Map<String, dynamic> j) => CountryTogether(
        year: (j['year'] as num?)?.toInt(),
        by: j['by'] as String? ?? '',
        dream: j['dream'] == true,
        at: (j['at'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {'year': year, 'by': by, 'dream': dream, 'at': at};
}

/// Всё о странах пары. Неизменяемое: правка отдаёт новый объект.
class PairCountries {
  const PairCountries({
    this.mine = const {},
    this.partner = const {},
    this.together = const {},
    this.memoryMine = const {},
    this.memoryPartner = const {},
    this.apart = const {},
  });

  static const empty = PairCountries();

  final Map<String, CountryMark> mine;
  final Map<String, CountryMark> partner;
  final Map<String, CountryTogether> together;

  /// Страны из воспоминаний: моих и партнёра (автор там был).
  final Set<String> memoryMine;
  final Set<String> memoryPartner;

  /// На вопрос «Были там вместе?» ответили «Нет» — больше не спрашиваем.
  final Set<String> apart;

  factory PairCountries.fromServer(Map<String, dynamic> j, {required String me, required String partnerUid}) {
    final people = (j['people'] as Map?)?.cast<String, dynamic>() ?? const {};
    Map<String, CountryMark> of(String uid) => {
          for (final e in ((people[uid] as Map?) ?? const {}).entries)
            e.key as String: CountryMark.fromJson((e.value as Map).cast<String, dynamic>()),
        };
    return PairCountries(
      mine: of(me),
      partner: partnerUid.isEmpty ? const {} : of(partnerUid),
      together: {
        for (final e in ((j['together'] as Map?) ?? const {}).entries)
          e.key as String: CountryTogether.fromJson((e.value as Map).cast<String, dynamic>()),
      },
    );
  }

  /// Для кэша — в том же виде, что отдаёт сервер.
  Map<String, dynamic> toServer({required String me, required String partnerUid}) => {
        'people': {
          me: {for (final e in mine.entries) e.key: e.value.toJson()},
          if (partnerUid.isNotEmpty) partnerUid: {for (final e in partner.entries) e.key: e.value.toJson()},
        },
        'together': {for (final e in together.entries) e.key: e.value.toJson()},
      };

  PairCountries copyWith({
    Map<String, CountryMark>? mine,
    Map<String, CountryMark>? partner,
    Map<String, CountryTogether>? together,
    Set<String>? memoryMine,
    Set<String>? memoryPartner,
    Set<String>? apart,
  }) =>
      PairCountries(
        mine: mine ?? this.mine,
        partner: partner ?? this.partner,
        together: together ?? this.together,
        memoryMine: memoryMine ?? this.memoryMine,
        memoryPartner: memoryPartner ?? this.memoryPartner,
        apart: apart ?? this.apart,
      );

  static bool _been(CountryMark? m, bool memory) => m != null && m.been != 0 ? m.been > 0 : memory;

  bool iBeen(String code) => _been(mine[code], memoryMine.contains(code));
  bool partnerBeen(String code) => _been(partner[code], memoryPartner.contains(code));

  CountryKind kindOf(String code) {
    if (together.containsKey(code)) return CountryKind.together;
    final a = iBeen(code), b = partnerBeen(code);
    if (a && b) return CountryKind.apart;
    if (a) return CountryKind.me;
    if (b) return CountryKind.partner;
    final x = mine[code]?.want ?? false, y = partner[code]?.want ?? false;
    if (x && y) return CountryKind.wantBoth;
    return x || y ? CountryKind.want : CountryKind.none;
  }

  Set<String> get _codes =>
      {...together.keys, ...mine.keys, ...partner.keys, ...memoryMine, ...memoryPartner};

  /// Все страны с цветом или пунктиром.
  Map<String, CountryKind> get kinds => {
        for (final c in _codes)
          if (kindOf(c) != CountryKind.none) c: kindOf(c),
      };

  List<String> where(bool Function(CountryKind k) test) => [
        for (final e in kinds.entries)
          if (test(e.value)) e.key,
      ];

  int count(CountryFilter f) => where(f.shows).length;

  /// Хотим сюда: сперва те, куда хотят оба.
  List<String> get wants {
    final k = kinds;
    return where((k) => k.wanted)..sort((a, b) => (k[b]!.index).compareTo(k[a]!.index));
  }

  /// Год поездки для карточки: общий, иначе свой.
  int? yearOf(String code) => together.containsKey(code) ? together[code]!.year : mine[code]?.year;

  /// О какой стране спросить «Были там вместе?»: есть воспоминание, она ещё
  /// не общая и «Нет» не отвечали. Первой — где воспоминания у обоих.
  String? get ask => askAmong((_) => true);

  /// То же, но только о странах, для которых [test] согласен.
  String? askAmong(bool Function(String code) test) {
    final list = [
      for (final c in {...memoryMine, ...memoryPartner})
        if (!together.containsKey(c) && !apart.contains(c) && kindOf(c).visited && test(c)) c,
    ]..sort((a, b) {
        int both(String c) => memoryMine.contains(c) && memoryPartner.contains(c) ? 0 : 1;
        final n = both(a).compareTo(both(b));
        return n != 0 ? n : a.compareTo(b);
      });
    return list.isEmpty ? null : list.first;
  }

  // ── Правки: то же, что решит сервер (hotpath/countries.py) ───────────────

  PairCountries markBeen(String code, bool on, {int? year}) => copyWith(mine: {
        ...mine,
        code: CountryMark(been: on ? 1 : -1, year: on ? year : null, want: on ? false : (mine[code]?.want ?? false)),
      });

  PairCountries markWant(String code, bool on) => copyWith(mine: {
        ...mine,
        code: CountryMark(been: mine[code]?.been ?? 0, year: mine[code]?.year, want: on),
      });

  PairCountries markTogether(String code, bool on, {int? year, String by = '', int at = 0}) {
    final next = {...together};
    if (on) {
      final was = together[code];
      next[code] = CountryTogether(
        year: year,
        by: was?.by ?? by,
        dream: was?.dream ?? kindOf(code) == CountryKind.wantBoth,
        at: was?.at ?? at,
      );
    } else {
      next.remove(code);
    }
    return copyWith(together: next);
  }

  /// Событие канала пары: партнёр отметил страну (или я — с другого телефона).
  PairCountries applyRecord(Map<String, dynamic> r, {required String me}) {
    final code = r['code'] as String? ?? '';
    if (code.length != 3) return this;
    if (r['what'] == 'together') {
      final next = {...together};
      if (r['on'] == true) {
        next[code] = CountryTogether.fromJson(r);
      } else {
        next.remove(code);
      }
      return copyWith(together: next);
    }
    final m = CountryMark.fromJson(r);
    return r['by'] == me ? copyWith(mine: {...mine, code: m}) : copyWith(partner: {...partner, code: m});
  }
}
