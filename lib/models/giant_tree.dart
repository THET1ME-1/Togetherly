import 'mood_pack.dart';

/// «Одна ёлка на всех» (розыгрыш 19.12.2026 на сайте игр): что из него видно
/// в приложении — конверт победителю, выбор эмоции Ту и сами эмоции.
///
/// Место, приз и выбор хранит сервис игр (`games.togetherly.day/api/tree/*`),
/// приложение спрашивает его тем же токеном, что сайт. Эмоции лежат паком
/// настроений каталога `giant`, а владение — ключом `emo:<id>` в покупках
/// человека (сервер кладёт выбранную эмоцию обоим в паре).

/// Розыгрыш: 19.12.2026 16:00 по Москве.
final DateTime kGiantDrawAt = DateTime.utc(2026, 12, 19, 13);

/// До какого дня приложение спрашивает сервис: письмо победителю, открывшему
/// приложение после праздников, тоже должно дойти.
final DateTime kGiantChecksUntil = DateTime.utc(2027, 2, 1);

/// Пак настроений с выигранными эмоциями.
const String kGiantMoodPackId = 'giant';

/// Семь эмоций розыгрыша — порядок листа выбора и пака.
const List<String> kGiantEmotions = ['wish', 'flake', 'sparkler', 'grr', 'awk', 'cute', 'squirrel'];

/// Призовые места: эмоцию выбирают все тридцать.
const int kGiantPrizePlaces = 30;

String giantEmotionFeature(String id) => 'emo:$id';

/// Паки так, как их видит человек: из «С главной ёлки» только свои эмоции,
/// без своих — пака нет вовсе. Остальные паки — те же объекты.
List<MoodPack> packsWithOwnedGiant(List<MoodPack> packs, Set<String> owned) {
  final out = <MoodPack>[];
  for (final pack in packs) {
    if (pack.id != kGiantMoodPackId) {
      out.add(pack);
      continue;
    }
    final mine = [for (final m in pack.moods) if (owned.contains(giantEmotionFeature(m.id))) m];
    if (mine.isEmpty) continue;
    out.add(MoodPack(
      id: pack.id,
      isFree: true,
      moods: mine,
      nameRu: pack.nameRuRaw,
      nameEn: pack.nameEnRaw,
      tileGradient: pack.tileGradient,
      author: pack.author,
      sort: pack.sort,
    ));
  }
  return out;
}

/// Ответ `GET /api/tree/me` сервиса игр.
class GiantTreeMe {
  final String uid;

  /// Место в розыгрыше, null — не участвовали или розыгрыша ещё не было.
  final int? place;

  /// `forever` (1–3), `month` (4–10), `week` (11–30).
  final String tier;

  /// Выбранные эмоции пары: uid → ключ.
  final Map<String, String> picks;

  /// До какого момента можно выбрать эмоцию (мс), 0 — нельзя.
  final int pickUntilMs;

  /// Имена пары, как подписана игрушка («Аня и Саша»), может быть пусто.
  final String names;

  const GiantTreeMe({
    required this.uid,
    this.place,
    this.tier = '',
    this.picks = const {},
    this.pickUntilMs = 0,
    this.names = '',
  });

  factory GiantTreeMe.fromJson(Map<String, dynamic> j) {
    final rawPicks = j['picks'];
    final entry = j['entry'];
    return GiantTreeMe(
      uid: j['uid'] is String ? j['uid'] as String : '',
      place: j['place'] is num ? (j['place'] as num).toInt() : null,
      tier: j['tier'] is String ? j['tier'] as String : '',
      picks: rawPicks is Map
          ? {
              for (final e in rawPicks.entries)
                if (e.key is String && e.value is String) e.key as String: e.value as String,
            }
          : const {},
      pickUntilMs: j['pick_until'] is num ? (j['pick_until'] as num).toInt() : 0,
      names: entry is Map && entry['sign'] == 'names' && j['names'] is String ? j['names'] as String : '',
    );
  }

  bool get won => place != null && place! >= 1 && place! <= kGiantPrizePlaces;

  String? get myPick => uid.isEmpty ? null : picks[uid];

  String? get partnerPick {
    for (final e in picks.entries) {
      if (e.key != uid) return e.value;
    }
    return null;
  }

  bool canPick(DateTime now) => won && myPick == null && now.millisecondsSinceEpoch < pickUntilMs;
}

enum GiantPrompt { none, letter, emotions }

/// Что показать при входе в приложение после розыгрыша.
///
/// Конверт — один раз (видел — больше не показываем). Выбор эмоции — пока
/// она не выбрана и не вышла неделя, но не чаще раза в сутки: человек, который
/// закрыл лист, не хочет видеть его на каждом возврате в приложение.
GiantPrompt giantPromptFor(GiantTreeMe me, {required bool letterSeen, required DateTime now, DateTime? emotionsShownAt}) {
  if (!me.won) return GiantPrompt.none;
  if (!letterSeen) return GiantPrompt.letter;
  if (!me.canPick(now)) return GiantPrompt.none;
  if (emotionsShownAt != null && now.difference(emotionsShownAt) < const Duration(hours: 24)) return GiantPrompt.none;
  return GiantPrompt.emotions;
}

/// Ответ окончательный — больше спрашивать незачем: не победитель, или письмо
/// показано и выбор закончен у обоих (выбрали оба или неделя вышла). Пока
/// партнёр не выбрал, спрашиваем дальше: его эмоция тоже приходит нам, и
/// профиль надо перечитать. Зовётся только по ответу после розыгрыша.
bool giantAnswerFinal(GiantTreeMe me, {required bool letterSeen, required DateTime now}) =>
    !me.won || (letterSeen && (me.picks.length >= 2 || now.millisecondsSinceEpoch >= me.pickUntilMs));

/// Выбранные в паре эмоции, которых ещё нет в покупках: значит, профиль
/// надо перечитать (выдача уже прошла или пройдёт через минуты).
bool giantPicksMissing(GiantTreeMe me, Set<String> owned) =>
    me.picks.values.any((k) => !owned.contains(giantEmotionFeature(k)));

/// Спрашивать ли сервис игр: только между розыгрышем и февралём.
bool giantChecksActive(DateTime now) => !now.isBefore(kGiantDrawAt) && now.isBefore(kGiantChecksUntil);

enum GiantTile { free, mine, partner, closed }

/// Плитка эмоции в листе выбора: своя, партнёра (её уже не взять), закрытая
/// (своя выбрана другая) или свободная.
GiantTile giantTileFor(String key, GiantTreeMe me) {
  if (me.myPick == key) return GiantTile.mine;
  if (me.partnerPick == key) return GiantTile.partner;
  if (me.myPick != null) return GiantTile.closed;
  return GiantTile.free;
}

/// Сколько плиток в каждом ряду: рядов поменьше, плитки поровну, без ряда
/// из одной в конце. 7 при 4 в ряд → [4, 3]; при 3 → [3, 2, 2].
List<int> giantTileRows(int n, {required int maxPerRow}) {
  if (n <= 0) return const [];
  final rows = (n / maxPerRow).ceil();
  final base = n ~/ rows, extra = n % rows;
  return [for (var r = 0; r < rows; r++) base + (r < extra ? 1 : 0)];
}
