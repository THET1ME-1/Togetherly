import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/avatar_catalog.dart';
import '../models/avatar_frame.dart';
import '../models/gift.dart';
import '../models/gift_art.dart';
import '../models/giant_tree.dart';
import '../models/level.dart';
import '../models/mascot.dart';
import '../models/mascot_anim.dart';
import '../models/mood_entry.dart';
import '../models/mood_pack.dart';
import '../models/profile_icon.dart';
import '../models/launch_splash.dart';
import '../models/season_backdrop.dart';
import '../models/tu_wear.dart';
import '../models/xmas_tree.dart';
import '../models/rank_art.dart';
import '../debug/perf_ablate.dart';
import 'catalog_json.dart';
import 'launch_splash_service.dart';
import 'pb_data_service.dart';
import 'pocketbase_service.dart';
import 'season_preview.dart';

/// Порядок фоновой загрузки каталога при запуске.
///
/// Полный каталог [full] и ответ предпросмотра сезона [preview] идут
/// параллельно, а спрятанные наборы предпросмотра [loadSets] догружаются
/// после обоих — каждый раз, когда наборы есть ([sets]), а не только когда
/// ответ поменялся. Иначе со второго запуска набор не догружался, а в первый
/// полный каталог приходил позже и затирал догруженное: в таблице шансов
/// зимнего сундука рамки и значки шли кодовыми именами (владелец, 27.11.2026).
/// Срыв полного каталога догрузку не отменяет.
@visibleForTesting
Future<void> catalogStartup({
  required Future<void> Function() full,
  required Future<bool> Function() preview,
  required List<String> Function() sets,
  required Future<void> Function(List<String>) loadSets,
}) async {
  Future<void> quiet(Future<Object?> Function() run) async {
    try {
      await run();
    } catch (_) {}
  }

  if (PerfAblate.off('catalog')) return;
  await Future.wait([quiet(full), quiet(preview)]);
  final hidden = sets();
  if (hidden.isNotEmpty) await quiet(() => loadSets(hidden));
}

/// Удалённый КАТАЛОГ контента (паки настроений + маскоты-награды за уровень).
///
/// Позволяет добавлять новые паки/эмоции/маскотов БЕЗ релиза приложения: список
/// лежит в PocketBase-коллекции `catalog_items` (публичное чтение), картинки —
/// публичные file-URL PB. При старте:
///   1. мгновенно поднимаем последний КЭШ с диска (офлайн-safe),
///   2. фоном тянем свежий каталог из PocketBase, кэшируем, обновляем UI.
///
/// Встроенные паки (classic/pink) всегда доступны как офлайн-дефолт; каталог
/// лишь ДОБАВЛЯЕТ к ним. Элементы с `min_app` выше текущей версии пропускаются
/// (старые сборки не видят то, что не умеют рендерить).
class CatalogService extends ChangeNotifier {
  CatalogService._();
  static final CatalogService _instance = CatalogService._();
  static CatalogService get instance => _instance;

  static const String _cacheKey = 'content_catalog_cache_v1';

  List<MoodPack> _remotePacks = const [];
  List<Mascot> _mascots = const [];
  Set<String> _pairOwned = const {};
  Map<String, MascotAnim> _anims = const {};
  List<ProfileIcon> _badges = const [];
  List<AvatarFrame> _frames = const [];
  Map<String, GiftArt> _giftArt = const {};
  Map<String, GiftArt> _ailmentArt = const {};
  Map<String, GiftArt> _reactionArt = const {};
  List<SeasonBackdrop> _backdrops = const [];
  List<LaunchSplash> _splashes = const [];
  List<TuWear> _wear = const [];
  Map<int, RankArt> _ranks = const {};
  bool _initialized = false;

  /// Строки, из которых собран каталог сейчас, и версия сборки при разборе:
  /// [ensureGifts] дописывает к ним запись, не перекачивая остальное.
  List _rows = const [];
  String? _rowsVersion;

  /// Эмблема звания по номеру (kind='rank'); null — каталог ещё не пришёл.
  RankArt? rankArt(int index) => _ranks[index];

  /// Подставить эмблемы званий без сети — только для тестов.
  @visibleForTesting
  void debugSetRanks(List<RankArt> ranks) {
    _ranks = Map.unmodifiable({for (final r in ranks) r.index: r});
    notifyListeners();
  }

  /// Вещи гардероба Ту (kind='wear'), по полю `sort`.
  List<TuWear> get wearItems => _wear;

  /// Ёлочные игрушки и стили ёлки (kind='toy'), по полю `sort`.
  List<XtToy> get xmasToys => _toys;
  List<XtToy> _toys = const [];

  @visibleForTesting
  void debugSetToys(List<XtToy> toys) {
    _toys = List.unmodifiable(toys);
    notifyListeners();
  }

  XtToy? xmasToy(String key) {
    for (final t in _toys) {
      if (t.key == key) return t;
    }
    return null;
  }

  /// Картинки ёлки пары: слои двух стилей, комнаты и стили для листа. Каталог
  /// целиком доходит не у всех (обращение 653), поэтому экран ёлки дотягивает
  /// своё по записи, не дожидаясь следующего старта.
  Future<void> ensureXmasArt() async {
    try {
      await _ensureXmasArt();
    } catch (e) {
      // без сети ёлка рисуется тем, что уже есть в каталоге; дотянется в следующий раз
      debugPrint('xmas art: $e');
    }
  }

  Future<void> _ensureXmasArt() async {
    // Записи игрушек первой зимы: новые придут с полным каталогом.
    const first = ['red', 'blue', 'gold', 'mint', 'disco', 'tu', 'tupair', 'window', 'cane', 'flake', 'icicle', 'cone',
      'mandarin', 'tv', 'clock', 'bird', 'valenok', 'matryoshka', 'cucumber', 'corn', 'samovar', 'snowman', 'sled',
      'house', 'style_snowy'];
    await _ensureIds([for (final k in first) if (xmasToy(k) == null) 'toy_$k']);
    // сама ёлка рисуется кодом (tree_draw.dart), её слоёв качать не нужно
    final keys = <String>[
      'xt_room_night', 'xt_pick_style_fir',
      for (final t in _toys) ...[t.pickArt, t.treeArt],
    ];
    await _ensureIds([for (final k in keys) if (k.isNotEmpty && _giftArt[k]?.lgUrl == null) 'art_$k']);
  }

  /// Вещь Ту по ключу (`scarf`) или по id записи (`wear_scarf`).
  TuWear? wearItem(String key) {
    final k = key.startsWith('wear_') ? key.substring(5) : key;
    for (final w in _wear) {
      if (w.key == k) return w;
    }
    return null;
  }

  /// Сезонные фоны главной (kind='backdrop'): призрак за стеклом и будущие.
  List<SeasonBackdrop> get backdrops => _backdrops;

  /// Заставки при запуске (kind='splash'), что идут сегодня, по `sort`.
  /// [marks] — отметки сезонов из профиля (`UserData.seasonMarks`).
  List<LaunchSplash> splashesOn([DateTime? now, Set<String>? marks]) {
    final day = now ?? DateTime.now();
    return [for (final s in _splashes) if (s.isOn(day, marks: marks)) s];
  }

  /// Фон, который идёт сегодня по часам человека; null — обычная главная.
  SeasonBackdrop? activeBackdrop([DateTime? now]) => SeasonBackdrop.activeOf(_backdrops, now ?? DateTime.now());

  /// Значки профиля из каталога (kind='badge'), по полю `sort`. Зашитых в
  /// сборку значков нет: пока каталог не загружен ни разу, список пуст.
  List<ProfileIcon> get badges => _badges;

  /// Рамки аватарки из каталога (kind='frame'), по полю `sort`. Пока каталог
  /// не загружен ни разу, список пуст, а надетая рамка рисуется заглушкой из
  /// сборки.
  List<AvatarFrame> get frames => _frames;

  /// Живые картинки подарков по ключу подарка. Пусто, пока каталог не пришёл:
  /// тогда подарок рисуется неподвижным кадром из сборки.
  GiftArt? giftArt(String key) => _giftArt[key];

  /// Подарки набора сезонного сундука (`data.set`) — лента «Что внутри».
  List<GiftArt> giftArtsOfSet(String set) => [
    for (final a in _giftArt.values)
      if (a.set == set) a,
  ];

  /// Анимированный значок самочувствия по id (`catalog_items`, вид `ailment`).
  GiftArt? ailmentArt(String id) => _ailmentArt[id];

  /// Анимированная реакция чата по id (`catalog_items`, вид `reaction`).
  GiftArt? reactionArt(String id) => _reactionArt[id];

  /// Подставить значки без сети — только для тестов.
  @visibleForTesting
  void debugSetBadges(List<ProfileIcon> badges) {
    _badges = List.unmodifiable(badges);
    notifyListeners();
  }

  /// Подставить рамки без сети — только для тестов.
  @visibleForTesting
  void debugSetFrames(List<AvatarFrame> frames) {
    _frames = List.unmodifiable(frames);
    notifyListeners();
  }

  /// Разобрать строки каталога, как их отдаёт сервер, — только для тестов.
  @visibleForTesting
  void debugApply(List rows, {String appVersion = '9.9.9'}) => _apply(rows, appVersion);

  /// Подставить живые картинки подарков и сундука без сети — только для тестов.
  @visibleForTesting
  void debugSetGiftArt(List<GiftArt> art) {
    _giftArt = Map.unmodifiable({for (final a in art) a.key: a});
    notifyListeners();
  }

  /// Встроенные и каталожные паки одним рядом, в порядке поля `sort`.
  ///
  /// Раньше каталожные просто дописывались в хвост, и пак с сервера не мог
  /// встать между классическими и розовыми — только четвёртым. Сортировка идёт
  /// по паре (sort, исходный номер): `List.sort` в Dart не обещает
  /// устойчивости, а паки с одинаковым sort не должны меняться местами от
  /// запуска к запуску.
  ///
  /// Пак «С главной ёлки» показывает только выигранные эмоции человека
  /// ([updateOwnFeatures]), без них его нет.
  List<MoodPack> get allPacks =>
      packsWithOwnedGiant(orderedPacks([...MoodPack.all, ..._remotePacks]), _ownFeatures);

  Set<String> _ownFeatures = const {};

  /// Пак каталога целиком, без отбора по владению: лист выбора эмоций «Одной
  /// ёлки» показывает все семь, ещё не выигранные тоже.
  MoodPack? rawPack(String id) {
    for (final p in _remotePacks) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Свои покупки человека (`users.owned_features`): по ним видны
  /// выигранные в «Одной ёлке» эмоции. Кладёт главная при каждой смене.
  void updateOwnFeatures(Set<String> keys) {
    if (_ownFeatures.length == keys.length && _ownFeatures.containsAll(keys)) return;
    _ownFeatures = Set.unmodifiable(keys);
    notifyListeners();
  }

  /// Маскоты из удалённого каталога (рендер-онли, поверх галереи группы).
  List<Mascot> get mascots => _mascots;

  /// Что куплено ПАРОЙ — ключи `owned_features` группы.
  ///
  /// Живут здесь, а не только параметром виджета: выбор настроения открывается
  /// с четырёх экранов, и там, где ключи забывали передать, купленный
  /// партнёром пак выглядел закрытым, а на iPhone исчезал совсем (платного за
  /// деньги там не показываем). Снимок обновляет тот экран, который слушает
  /// состояние группы.
  Set<String> get pairOwned => _pairOwned;

  void updatePairOwned(Set<String> keys) {
    if (_pairOwned.length == keys.length && _pairOwned.containsAll(keys)) return;
    _pairOwned = Set.unmodifiable(keys);
    notifyListeners();
  }

  /// Анимированные пиксельные маскоты каталога по id.
  ///
  /// Живут отдельной картой, а не полем [Mascot]: галерея, плавающий маскот и
  /// превью работают с обычной моделью, а анимацию спрашивают по id. Нет
  /// анимации — рисуется прежняя картинка, и старые персонажи не ломаются.
  MascotAnim? animById(String? id) => id == null ? null : _anims[id];

  /// Есть ли в каталоге хоть один анимированный маскот.
  bool get hasAnimated => _anims.isNotEmpty;

  /// Все анимированные персонажи каталога.
  List<MascotAnim> get animated => List.unmodifiable(_anims.values);

  /// Пак по id среди всех (бандл+каталог); неизвестный → классический.
  MoodPack packById(String? id) {
    for (final p in allPacks) {
      if (p.id == id) return p;
    }
    return MoodPack.classic;
  }

  /// Поднять кэш с диска и (если возможно) обновить из PocketBase. Идемпотентно.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    // 1) Мгновенный кэш с диска — каталог доступен сразу и офлайн. Разбор
    //    2,5 МБ — в фоновом изоляте: в основном он держал главный поток
    //    Android и сигнал кадра при каждом запуске (`catalog_json.dart`).
    try {
      final cached = await _readCache();
      if (cached != null) {
        _apply(await decodeCatalog(cached), await _appVersion());
      }
    } catch (_) {}

    // 2) Свежий каталог из PocketBase — В ФОНЕ, не блокируем старт приложения.
    //    Ошибки/офлайн — тихо остаёмся на кэше/бандле.
    // 3) Предпросмотр сезона (только аккаунты из списка на сервере): узнали
    //    свой день и спрятанные наборы — догружаем только их записи (весь
    //    каталог — 7 тысяч записей, на телефоне это долго).
    unawaited(catalogStartup(
      full: refresh,
      preview: SeasonPreview.refresh,
      sets: () => SeasonPreview.sets,
      loadSets: ensureSets,
    ));
  }

  /// Дописать записи сезонных наборов [sets], включая спрятанные до сезона.
  Future<void> ensureSets(List<String> sets) async {
    if (sets.isEmpty) return;
    try {
      final recs = await PbDataService.instance.loadCatalogBySets(sets);
      await _merge([for (final r in recs) {...r.data, 'id': r.id}]);
    } catch (e) {
      debugPrint('CatalogService.ensureSets failed: $e');
    }
  }

  /// Дотянуть записи каталога по id, которых телефон ещё не знает (таблица
  /// шансов сундука показывает вещи, которых нет в неполном каталоге:
  /// без записи строка выходила кодовым именем без картинки).
  Future<void> ensureCatalogIds(Iterable<String> ids) async {
    final known = {for (final r in _rows) if (r is Map) r['id']};
    await _ensureIds([for (final id in ids) if (!known.contains(id)) id]);
  }

  /// Подтянуть свежий каталог из PocketBase и закэшировать. Безопасно при офлайне.
  Future<void> refresh() async {
    try {
      // Страницы приходят байтами; разбор в строки (запись целиком с `id`,
      // как `RecordModel.data`) и запись кэша — в фоновом изоляте.
      final pages = await PbDataService.instance.loadCatalogPagesRaw();
      final path = (await _cachePath()).path;
      final list = await _cacheSerial(() => parseCatalogPages(pages, writeTo: path));
      _apply(list, await _appVersion());
    } catch (e) {
      debugPrint('CatalogService.refresh failed (using cache/bundled): $e');
    }
  }

  /// Дотянуть подарки, которых нет в каталоге на телефоне, — только их записи.
  ///
  /// Весь каталог — 5,6 тысячи записей и 2,5 МБ, на плохой сети он не
  /// приходит и за десятки секунд. А подарок осеннего сундука, которого
  /// телефон не знает, превращал выданный приз в «Сундук не открылся» и
  /// прятал его из запаса («вещи из сундука просто пропадают», отзыв в App
  /// Store 26.10.2026). У подарков каталога id всегда `gift_<ключ>`.
  Future<void> ensureGifts(Iterable<String> keys) async {
    final missing = {for (final k in keys) if (GiftCatalog.byKey(k) == null) k};
    await _ensureIds([for (final k in missing) 'gift_$k']);
  }

  /// Дотянуть рамки, которых нет в каталоге на телефоне. Без записи рамка
  /// из сундука выходила круглой фотографией с подписью «Рамка au_books»
  /// (обращение 653, 17.11.2026: Россия, каталог целиком не доходил).
  Future<void> ensureFrames(Iterable<String> keys) async {
    final known = {for (final f in _frames) f.key};
    await _ensureIds([for (final k in keys) if (!known.contains(k)) 'frame_$k']);
  }

  /// Дотянуть картинки обычного сундука. Без них сундук стоял закрытым, а под
  /// кнопкой «Открыть» сразу появлялся список призов (обращение 653).
  Future<void> ensureChestArt() async {
    const keys = ['chest_idle2', 'chest_open2', 'chest_hold2'];
    await _ensureIds([for (final k in keys) if (_giftArt[k]?.lgUrl == null) 'art_$k']);
  }

  /// Дописать в каталог записи по id, не перекачивая остальное.
  Future<void> _ensureIds(List<String> ids) async {
    if (ids.isEmpty) return;
    final recs = await PbDataService.instance.loadCatalogByIds(ids);
    await _merge([for (final r in recs) {...r.data, 'id': r.id}]);
  }

  /// Положить строки [added] в каталог поверх прежних с тем же id и в кэш.
  Future<void> _merge(List<Map<String, dynamic>> added) async {
    if (added.isEmpty) return;
    final got = {for (final a in added) a['id']};
    final rows = [
      for (final r in _rows)
        if (r is! Map || !got.contains(r['id'])) r,
      ...added,
    ];
    _apply(rows, _rowsVersion ?? await _appVersion());
    _scheduleCacheWrite(added);
  }

  /// Догрузки ложатся в кэш одной записью, через 2 с после последней, в
  /// фоновом изоляте и только своими строками (`mergeCatalogCache`): при
  /// запуске догрузок несколько (набор предпросмотра, рамки, картинки
  /// сундука, ёлки), и каждая прежде заново кодировала весь каталог в
  /// основном изоляте.
  Timer? _cacheWrite;
  final List<Map<String, dynamic>> _cacheAdded = [];
  void _scheduleCacheWrite(List<Map<String, dynamic>> added) {
    _cacheAdded.addAll(added);
    _cacheWrite?.cancel();
    _cacheWrite = Timer(const Duration(seconds: 2), () async {
      _cacheWrite = null;
      final batch = List<Map<String, dynamic>>.of(_cacheAdded);
      _cacheAdded.clear();
      try {
        final path = (await _cachePath()).path;
        await _cacheSerial(() => mergeCatalogCache(path, batch));
      } catch (_) {}
    });
  }

  /// Записи кэш-файла по одной: обновление каталога и догрузка пишут его из
  /// разных изолятов, и догрузка читает файл, на который ложится. Без
  /// очереди догрузка, прочитавшая файл до обновления, записала бы прежний
  /// каталог поверх свежего. Замок — `Completer`, а не цепочка `Future`:
  /// служба одна на процесс, и завершённый `Future` чужой зоны (другого
  /// теста) продолжение не запускает.
  Completer<void>? _cacheBusy;
  Future<T> _cacheSerial<T>(Future<T> Function() write) async {
    while (_cacheBusy != null) {
      await _cacheBusy!.future;
    }
    final mine = _cacheBusy = Completer<void>();
    try {
      return await write();
    } finally {
      _cacheBusy = null;
      mine.complete();
    }
  }

  /// Каталог кэшируется файлом, а не в SharedPreferences.
  ///
  /// Обращение 605 (08.11.2026, iPhone 17): «каждый раз, когда закрываю
  /// приложение, вылетает аккаунт и сбрасываются настройки оформления». Кэш
  /// весил 4,5 МБ, а iOS не хранит в UserDefaults больше 4 МБ и отказывался
  /// записывать настройки целиком: вход, тему и метку «уже установлено». На
  /// следующем запуске приложение не находило метку, считало себя новым и
  /// стирало всё (`main.dart`, `app_installed_v1`). На iPhone с 1.41 так за
  /// двое суток 271 человек. Тест подменяет каталог файла.
  @visibleForTesting
  static Future<Directory> Function() cacheDir = getApplicationSupportDirectory;

  static const String _cacheFile = 'content_catalog_cache_v1.json';

  Future<File> _cachePath() async => File('${(await cacheDir()).path}/$_cacheFile');

  /// Кэш из файла. Старый кэш из настроек переносится в файл и из настроек
  /// убирается: только так настройки на iPhone снова влезают в 4 МБ.
  Future<String?> _readCache() async {
    final file = await _cachePath();
    String? raw = await file.exists() ? await file.readAsString() : null;
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(_cacheKey);
    if (legacy != null) {
      if (raw == null) {
        raw = legacy;
        await _writeCache(legacy);
      }
      await prefs.remove(_cacheKey);
    }
    return raw;
  }

  /// Пишет через временный файл: оборванная запись не оставит битый кэш.
  Future<void> _writeCache(String json) async {
    final file = await _cachePath();
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(file.path);
  }

  @visibleForTesting
  Future<String?> debugReadCache() => _readCache();

  @visibleForTesting
  Future<void> debugWriteCache(String json) => _writeCache(json);

  /// Ссылка на оплату элемента каталога, который продаётся за деньги.
  ///
  /// Счёт заводит сервер (`/api/lava/checkout`) на почту аккаунта: покупка по
  /// витринной ссылке lava.top уведомлений НЕ порождает, и выдавать её пришлось
  /// бы руками. Вернул null — оплату не открываем, кнопка честно скажет об
  /// ошибке, а не уведёт человека в никуда.
  ///
  /// `already == true` означает, что элемент уже куплен (например партнёром) —
  /// платить второй раз не за что.
  Future<({String? url, bool already})> purchaseUrl(
    String featureKey, {
    String currency = 'USD',
  }) async {
    try {
      final res = await PocketBaseService().pb.send(
        '/api/lava/checkout',
        method: 'POST',
        body: {'feature': featureKey, 'currency': currency},
      );
      if (res is Map && res['ok'] == true) {
        if (res['already'] == true) return (url: null, already: true);
        final url = res['url'];
        if (url is String && url.isNotEmpty) return (url: url, already: false);
      }
    } catch (e) {
      debugPrint('CatalogService.purchaseUrl failed: $e');
    }
    return (url: null, already: false);
  }

  // ── Парсинг манифеста ───────────────────────────────────────────────────────

  void _apply(List rows, String appVersion) {
    _rows = rows;
    _rowsVersion = appVersion;
    final packs = <MoodPack>[];
    final remoteMoods = <MoodOption>[];
    final mascots = <Mascot>[];
    final anims = <String, MascotAnim>{};
    final badgeRows = <Map<String, dynamic>>[];
    final frameRows = <Map<String, dynamic>>[];
    final giftArt = <String, GiftArt>{};
    final ailmentArt = <String, GiftArt>{};
    final reactionArt = <String, GiftArt>{};
    final backdrops = <SeasonBackdrop>[];
    final splashes = <LaunchSplash>[];
    final wear = <TuWear>[];
    final toys = <XtToy>[];
    final ranks = <int, RankArt>{};
    final avatarItems = <AvatarCatalogItem>[];

    for (final raw in rows) {
      if (raw is! Map) continue;
      // Тестеру сезона спрятанный набор виден, остальным — нет.
      final row = previewUnhide(raw.cast<String, dynamic>(), SeasonPreview.sets);
      if (!_appAtLeast(appVersion, row['min_app'] as String?)) continue;

      if (row['kind'] == 'rank') {
        final r = RankArt.fromCatalog(row);
        if (r != null) ranks[r.index] = r;
        continue;
      }

      if (row['kind'] == 'wear') {
        final w = TuWear.fromCatalog(row);
        if (w != null) wear.add(w);
        continue;
      }
      if (row['kind'] == 'toy') {
        final t = XtToy.fromCatalog(row);
        if (t != null) toys.add(t);
        continue;
      }
      // Вещи аватара виджета «Дни вместе» (lib/models/avatar_catalog.dart).
      if (row['kind'] == 'ava_item') {
        final a = AvatarCatalogItem.fromCatalog(row);
        if (a != null) avatarItems.add(a);
        continue;
      }

      if (row['kind'] == 'backdrop') {
        final b = SeasonBackdrop.fromCatalog(row);
        if (b != null) backdrops.add(b);
        continue;
      }
      if (row['kind'] == 'splash') {
        final s = LaunchSplash.fromCatalog(row);
        if (s != null) splashes.add(s);
        continue;
      }

      if (row['kind'] == 'badge') {
        badgeRows.add(row);
        continue;
      }
      if (row['kind'] == 'frame') {
        frameRows.add(row);
        continue;
      }
      if (row['kind'] == 'ailment') {
        final art = GiftArt.fromCatalog(row);
        if (art != null) ailmentArt[art.key] = art;
        continue;
      }
      if (row['kind'] == 'reaction') {
        final art = GiftArt.fromCatalog(row);
        if (art != null) reactionArt[art.key] = art;
        continue;
      }
      if (row['kind'] == 'gift' || row['kind'] == 'art') {
        final art = GiftArt.fromCatalog(row);
        if (art != null) giftArt[art.key] = art;
        continue;
      }

      if (row['kind'] == 'mascot') {
        final mascot = _parseMascot(row);
        if (mascot != null) mascots.add(mascot);
        continue;
      }
      // Анимированный: в галерее это обычный маскот, а кадры берутся из
      // атласа по манифесту.
      if (row['kind'] == 'mascot_anim') {
        final data = (row['data'] as Map?)?.cast<String, dynamic>() ?? const {};
        final unlock = _parseUnlock(row, data);
        final anim = MascotAnim.fromCatalog(row, unlock: unlock);
        if (anim != null) {
          anims[anim.id] = anim;
          mascots.add(Mascot.fromCatalog(
            id: anim.id,
            nameRu: anim.nameRu,
            nameEn: anim.nameEn,
            url: anim.sheetUrl,
            unlock: unlock,
          ));
        }
        continue;
      }
      if (row['kind'] != 'mood_pack') continue;

      final data = (row['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      final moods = <MoodOption>[];
      for (final m in (data['moods'] as List? ?? const [])) {
        if (m is! Map) continue;
        final mo = _parseMood(m.cast<String, dynamic>());
        if (mo != null) {
          moods.add(mo);
          remoteMoods.add(mo);
        }
      }
      if (moods.isEmpty) continue;

      packs.add(MoodPack(
        id: row['id'] as String? ?? '',
        isFree: row['is_free'] as bool? ?? true,
        nameRu: row['name_ru'] as String? ?? '',
        nameEn: row['name_en'] as String? ?? '',
        moods: moods,
        tileGradient: _parseGradient(data['tileGradient']),
        unlock: _parseUnlock(row, data),
        author: (data['author'] as String? ?? '').trim(),
        sort: (row['sort'] as num?)?.toInt() ?? 500,
      ));
    }

    _remotePacks = List.unmodifiable(packs);
    _mascots = List.unmodifiable(mascots);
    _anims = Map.unmodifiable(anims);
    _badges = List.unmodifiable(ProfileIcon.parseCatalog(badgeRows));
    _frames = List.unmodifiable(AvatarFrame.parseCatalog(frameRows));
    _giftArt = Map.unmodifiable(giftArt);
    GiftCatalog.registerSeasonal({
      for (final a in giftArt.values)
        if (a.set.isNotEmpty && GiftCatalog.all.every((g) => g.key != a.key) && GiftCatalog.chest.every((g) => g.key != a.key))
          a.key: Gift(
            key: a.key,
            price: 0,
            engine: GiftEngine.response,
            titleRu: a.titleRu.isEmpty ? a.key : a.titleRu,
            titleEn: a.titleEn.isEmpty ? a.key : a.titleEn,
          ),
    });
    _ailmentArt = Map.unmodifiable(ailmentArt);
    _reactionArt = Map.unmodifiable(reactionArt);
    _backdrops = List.unmodifiable(backdrops);
    wear.sort((a, b) => a.sort.compareTo(b.sort));
    _wear = List.unmodifiable(wear);
    toys.sort((a, b) => a.sort.compareTo(b.sort));
    _toys = List.unmodifiable(toys);
    AvatarCatalog.instance.setRemote(avatarItems);
    _ranks = Map.unmodifiable(ranks);
    splashes.sort((a, b) => a.sort.compareTo(b.sort));
    _splashes = List.unmodifiable(splashes);
    // Выбранная заставка: снятая с сервера перестаёт играть, новая выкладка
    // докачивается в фоне. Следом — сезонная, что встаёт сама один раз.
    final shown = _splashes;
    unawaited(LaunchSplashService.instance
        .syncWithCatalog(shown)
        .then((_) => LaunchSplashService.instance.autoSelect(shown, xtNow())));
    MoodOption.registerRemoteMoods(remoteMoods);
    notifyListeners();
  }

  /// Маскот из строки каталога (kind='mascot', data={url}).
  Mascot? _parseMascot(Map<String, dynamic> row) {
    final id = row['id'] as String?;
    final data = (row['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final url = data['url'] as String?;
    if (id == null || id.isEmpty || url == null || url.isEmpty) return null;
    return Mascot.fromCatalog(
      id: id,
      nameRu: row['name_ru'] as String? ?? id,
      nameEn: row['name_en'] as String? ?? id,
      url: url,
      unlock: _parseUnlock(row, data),
    );
  }

  /// Требование разблокировки: поле `unlock` в data, иначе по `is_free`.
  ///
  /// Цена лежит там же, в каталоге, и в коде её нет вовсе: новый платный
  /// персонаж появляется у людей записью в `catalog_items`, без новой сборки.
  /// Цена из `price` в самой записи имеет старшинство над манифестом — так её
  /// правят одним запросом, не перезаливая атлас.
  Unlock _parseUnlock(Map<String, dynamic> row, Map<String, dynamic> data) {
    final rowPrice = (row['price'] as num?)?.toInt() ?? 0;
    final u = data['unlock'];
    if (u is Map) {
      final parsed = u.cast<String, dynamic>();
      if (rowPrice > 0) parsed['price'] = rowPrice;
      return Unlock.fromJson(parsed);
    }
    final free = row['is_free'] as bool? ?? true;
    if (free) return const Unlock.free();
    return Unlock.premium(
      price: rowPrice,
      plusIncluded: row['plus_included'] as bool? ?? false,
    );
  }

  /// Одно настроение из манифеста. Для известных id цвет/метку берём из сборки,
  /// для НОВЫХ — из манифеста (нужны color/labelRu/labelEn/score).
  MoodOption? _parseMood(Map<String, dynamic> m) {
    final id = m['id'] as String?;
    final url = m['url'] as String?;
    if (id == null || id.isEmpty || url == null || url.isEmpty) return null;

    final known = MoodOption.byId(id); // встроенный канон, если есть
    return MoodOption(
      id: id,
      imagePath: url,
      label: m['labelRu'] as String? ?? known?.label ?? id,
      labelEn: m['labelEn'] as String?,
      color: _parseColor(m['color']) ?? known?.color ?? const Color(0xFF9CA3AF),
      scoreOverride: (m['score'] as num?)?.toInt(),
    );
  }

  List<Color>? _parseGradient(dynamic v) {
    if (v is! List) return null;
    final colors = <Color>[];
    for (final c in v) {
      final parsed = _parseColor(c);
      if (parsed != null) colors.add(parsed);
    }
    return colors.length >= 2 ? colors : null;
  }

  /// '#RRGGBB' или '#AARRGGBB' → Color.
  Color? _parseColor(dynamic v) {
    if (v is! String) return null;
    var hex = v.replaceAll('#', '').trim();
    if (hex.length == 6) hex = 'FF$hex';
    if (hex.length != 8) return null;
    final value = int.tryParse(hex, radix: 16);
    return value == null ? null : Color(value);
  }

  // ── Версия приложения / semver-гейт ─────────────────────────────────────────

  String? _cachedVersion;
  Future<String> _appVersion() async {
    if (_cachedVersion != null) return _cachedVersion!;
    try {
      _cachedVersion = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      _cachedVersion = '0.0.0';
    }
    return _cachedVersion!;
  }

  /// true, если текущая версия приложения ≥ [minApp] (null/мусор → допускаем).
  bool _appAtLeast(String current, String? minApp) {
    if (minApp == null || minApp.isEmpty) return true;
    final cur = _semver(current);
    final min = _semver(minApp);
    for (var i = 0; i < 3; i++) {
      if (cur[i] != min[i]) return cur[i] > min[i];
    }
    return true;
  }

  List<int> _semver(String v) {
    final parts = v.split('+').first.split('.');
    return [
      for (var i = 0; i < 3; i++)
        (i < parts.length ? int.tryParse(parts[i]) : 0) ?? 0,
    ];
  }
}
