import 'chest.dart';
import 'pair_jar.dart';

/// Что лежит на одном из девяти мест прилавка. Выбитая вещь сменяется
/// монетами, выбитые монеты — свёртком, который откроется утром.
enum FairSpot { item, coins, parcel }

class FairCell {
  const FairCell(this.spot, {this.prize, this.fresh = false});

  final FairSpot spot;

  /// null у свёртка (что внутри, сервер не говорит) и у подарка, которого
  /// эта сборка ещё не узнала из каталога.
  final ChestPrize? prize;

  /// Вещь развернулась из свёртка сегодня утром.
  final bool fresh;

  static FairCell fromJson(Map<String, dynamic> j) {
    final s = (j['s'] as num?)?.toInt() ?? 0;
    if (s == 2) return const FairCell(FairSpot.parcel);
    if (s == 1) {
      final n = (j['amount'] as num?)?.toInt() ?? 5;
      return FairCell(
        FairSpot.coins,
        prize: ChestPrize(key: 'coins$n', kind: ChestPrizeKind.coins, amount: n, weight: 0, tier: ChestTier.common),
      );
    }
    return FairCell(FairSpot.item, prize: ChestPrize.fromJson({'weight': 0, ...j}), fresh: j['n'] == 1);
  }
}

/// Ярмарка вместо двух сундуков (`fair.pb.js`): прилавок, остаток и шансы.
class FairState {
  const FairState({
    required this.cells,
    required this.left,
    this.perDay = 6,
    this.free = false,
    this.noAd = false,
    this.odds = const [],
    this.day = '',
    this.jar,
  });

  final List<FairCell> cells;
  final int left;
  final int perDay;

  /// Следующее открытие без ролика: первое за день.
  final bool free;

  /// Рекламы в этой стране нет, открываем без неё.
  final bool noAd;
  final List<ChestPrize> odds;
  final String day;
  final PairJar? jar;

  /// null — ярмарка этому человеку не открыта или ответ не разобрать.
  static FairState? fromJson(Map<String, dynamic>? j) {
    if (j == null || j['ok'] != true || j['on'] == false) return null;
    final raw = j['shelf'];
    if (raw is! List || raw.length != 9) return null;
    return FairState(
      cells: [for (final c in raw) FairCell.fromJson(Map<String, dynamic>.from(c as Map))],
      left: (j['left'] as num?)?.toInt() ?? 0,
      perDay: (j['perDay'] as num?)?.toInt() ?? 6,
      free: j['free'] == true,
      noAd: j['noAd'] == true,
      day: '${j['day'] ?? ''}',
      jar: PairJar.fromJson(j['jar']),
      odds: [
        if (j['odds'] case final List rows)
          for (final r in rows)
            if (r is Map) ?ChestPrize.fromJson(Map<String, dynamic>.from(r)),
      ],
    );
  }

  /// Прилавок после открытия: страна и число попыток в ответе не приходят.
  FairState after(FairState next) => FairState(
    cells: next.cells,
    left: next.left,
    perDay: perDay,
    free: next.free,
    noAd: noAd,
    odds: next.odds.isEmpty ? odds : next.odds,
    day: day,
    jar: jar,
  );

  /// Для общего кода экрана: остаток, шансы, реклама.
  ChestState get chest => ChestState(left: left, perDay: perDay, odds: odds, noAd: noAd, jar: jar);

  /// Подарки, которых эта сборка ещё не знает: дотянуть из каталога.
  static Set<String> unknownGifts(Map<String, dynamic>? j) => {
    if (j?['shelf'] case final List rows)
      for (final r in rows)
        if (r is Map && r['kind'] == 'gift' && ChestPrize.fromJson({'weight': 0, ...Map<String, dynamic>.from(r)}) == null)
          '${r['key']}',
  };
}
