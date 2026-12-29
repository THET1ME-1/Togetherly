import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../debug/perf_ablate.dart';
import '../dict_strings.dart' show ruEn, trKey;
import '../l10n/xmas_text.dart';
import '../services/xmas_tree_service.dart';
import '../models/xmas_tree.dart' show xtNow;
import '../models/chest.dart';
import '../models/chest_pending.dart';
import '../models/fair.dart';
import '../models/gift.dart';
import '../models/user_data.dart';
import '../services/catalog_service.dart';
import '../services/chest_pending_store.dart';
import '../services/chest_service.dart';
import '../services/chest_telemetry.dart';
import '../services/fair_service.dart';
import '../services/fortune_service.dart';
import '../services/locale_service.dart';
import '../services/offline/media_view_cache.dart';
import '../services/offline/pb_id.dart';
import '../services/plus_service.dart';
import '../services/chest_sound.dart';
import '../services/pair_jar_service.dart';
import '../services/pocketbase_service.dart';
import '../services/rewarded_ad_service.dart';
import '../services/season_music.dart';
import '../theme/app_theme.dart';
import '../theme/profile_theme.dart';
import '../utils/readable_text.dart';
import '../widgets/common/staged_column.dart';
import '../widgets/chest/anim_curtain.dart';
import '../widgets/chest/chest_frames.dart';
import '../widgets/chest/chest_keep_confirm.dart';
import '../widgets/chest/chest_prize_image.dart';
import '../widgets/chest/jar_drops.dart';
import '../widgets/common/ad_result.dart';
import '../widgets/common/badge_image.dart';
import '../widgets/common/gift_image.dart';
import '../widgets/gifts/gift_note_sheet.dart';
import '../widgets/chest/chest_rays.dart';
import '../widgets/chest/chest_stash_sheet.dart';
import '../widgets/app_sheet.dart';
import '../widgets/chest/season_glitch.dart';
import '../widgets/fair/fair_stage.dart';
import '../widgets/fortune/fortune_layer.dart';
import '../widgets/fortune/fortune_tabs.dart';
import '../widgets/fortune/fortune_waiting.dart';
import '../widgets/unfold/unfold_route.dart';
import 'chest_prize_screen.dart';
import 'plus_screen.dart';
import '../services/tu_wear_service.dart';
import 'chest_share_screen.dart';

/// Экран сундука по макету «Сундук на Хэллоуин», вариант Б (08.10.2026):
/// сундуки листаются вбок, как галерея, карточка во всю ширину, соседа не
/// видно. Первым стоит обычный сундук недели, за ним сезонные — их описание,
/// файлы и даты приходят с сервера (`ChestState.seasons`), приложение под
/// сезон своего кода не держит.
///
/// Переход на сезонный сундук закрывает экран занавесом тьмы (потёки, глаза,
/// стая мышей), под ним страница мгновенно меняет цвета на ночные, занавес
/// уходит, на карточке бьёт молния. Обратно — дневной облачный занавес,
/// окрашенный в цвет страницы темы. На странице сезона играет музыка сезона.
///
/// Открытие: ролик → сервер разыгрывает приз → приложение ждёт, пока реклама
/// закроется и экран снова рисуется, → сундук играет открытие один раз, приз
/// поднимается по дорожке своего сундука, на 2,0 с появляется название
/// выигрыша. Сундук остаётся открытым с призом до следующего открытия.
///
/// Выпал подарок — на месте кнопки открытия встают «Подарить» и «Оставить
/// себе», под ними «Позже». Отложенный подарок, как и оставленный без выбора,
/// ждёт в запасе: строка «В запасе: N» под кнопкой открытия открывает лист,
/// где его разбирают, и он же лежит в ленте «Из сундука» магазина подарков.
///
/// Выбором вместо кнопки открытия запас не встаёт никогда. С 21.10.2026
/// (TOG-10) он вставал так при каждом заходе, и открыть сундук было нельзя,
/// пока не разберёшь его весь (TOG-38, обращение 480).
///
/// Ярмарка (29.12.2026): кому её открыл сервер ([FairService]), вместо ленты
/// сундуков стоит один прилавок ([FairStage]). Ролик, недосмотренное открытие,
/// запас и копилка у них общие, свой только показ.
class ChestScreen extends StatefulWidget {
  const ChestScreen({
    super.key,
    required this.theme,
    required this.groupId,
    this.partnerName,
    this.onCoins,
    this.userData,
    this.debugChoice,
    this.debugStash,
    this.debugSeasons,
    this.debugPage = 0,
    this.initialSeason,
    this.initialSeasonState,
    this.openFortune = false,
    this.openDayCard = false,
    this.debugFortune,
  });

  /// Сразу за стол гадания: уведомление «партнёр гадает на вас двоих».
  final bool openFortune;

  /// Пришли с виджета «Карта дня»: стол открывается сразу на ней.
  final bool openDayCard;

  /// Экран этой пары уже открыт (нажали виджет или уведомление, не уходя от
  /// стола): второй поверх не класть — стол у приложения один, и карта в нём
  /// не открылась бы. Закрывает то, что лежит над экраном, и ведёт к столу.
  /// false — такого экрана нет, открывать новый.
  static bool again(String groupId, {required bool table, required bool card}) {
    final s = _ChestScreenState._last;
    if (s == null || !s.mounted || s._leaving || s.widget.groupId != groupId) return false;
    final route = ModalRoute.of(s.context);
    if (route == null || !route.isActive) return false;
    if (!route.isCurrent) Navigator.of(s.context).popUntil((r) => identical(r, route));
    if (table) s._backToTable(card: card);
    return true;
  }

  /// Превью и тесты: гадание без сервера и браузера.
  @visibleForTesting
  final FortuneController? debugFortune;

  /// Сезонный сундук, на котором открыться: главная показывает его вместо
  /// обычного (`home` у сезона). Обычный остаётся в ленте слева.
  ///
  /// Сезон приходит целиком, а не ключом: экран встаёт на его страницу с
  /// первого кадра, и сундук с главной перелетает прямо на своё место. Пока
  /// сюда ходил один ключ, экран открывался на обычном сундуке, ждал ответа
  /// сервера и уходил на сезонный занавесом — лететь было некуда.
  final SeasonChest? initialSeason;

  /// Что главная уже знает про этот сундук: остаток открытий виден сразу.
  final ChestState? initialSeasonState;

  final AppTheme theme;
  final String groupId;

  /// Имя партнёра для подсказки под кнопкой «Подарить».
  final String? partnerName;

  /// Новый баланс после монетного приза — доводится до профиля.
  final ValueChanged<int>? onCoins;

  /// Профиль: выпавшая рамка ложится во владение и надевается отсюда.
  final UserData? userData;

  /// Превью: экран сразу в состоянии «выпал подарок, ждёт выбора».
  @visibleForTesting
  final ChestStashItem? debugChoice;

  /// Превью: запас без сервера.
  @visibleForTesting
  final List<ChestStashItem>? debugStash;

  /// Превью и тесты: сезонные сундуки без сервера.
  @visibleForTesting
  final List<SeasonChest>? debugSeasons;

  /// Превью: с какой страницы ленты открыть экран.
  @visibleForTesting
  final int debugPage;

  @override
  State<ChestScreen> createState() => _ChestScreenState();
}

/// Всё, что экран помнит про один сундук ленты.
class _Slot {
  _Slot(this.season, {this.fair = false});

  /// Прилавок ярмарки вместо сундуков.
  final bool fair;

  /// Что разыграть на прилавке и каким он станет, когда приз заберут.
  FairPlay? fairPlay;
  FairState? fairNext;

  /// null — обычный сундук недели.
  final SeasonChest? season;

  ChestState? state;

  /// Открытие, за которое ролик уже досмотрен, но сервер не ответил. Повтор
  /// идёт с тем же id и без нового ролика: сервер выдаст приз один раз.
  String? pendingOpenId;
  bool pendingFromJar = false;

  /// Приз в открытом сундуке; кадр — для дорожки приза.
  ChestPrize? opening;
  bool animating = false;

  /// Кадр открытия для дорожки приза. Его слушает только приз над сундуком:
  /// весь экран на каждом кадре не перестраивается (TOG-70).
  final ValueNotifier<int> frameTick = ValueNotifier(-1);
  int get frame => frameTick.value;
  set frame(int i) => frameTick.value = i;
  int openRun = 0;

  /// Название выигрыша под сундуком.
  String? won;
  String? lastOpenId;
  ChestStashItem? choice;
  ChestPrize? wearWon;
  bool soundStarted = false;

  /// Сбой кнопки «Открыть 3/3», если сезон его просит.
  SeasonGlitch? glitch;

  bool get isMain => season == null;
  String? get chest => fair ? FairService.key : season?.key;

  /// Ключ недосмотренного открытия на диске: у каждого сундука свой.
  String pendingKey(String groupId) => chest == null ? groupId : '$groupId|$chest';

  /// Плавное открытие главного сундука (кадр 30 мс) лежит в каталоге рядом с
  /// прежним. Нет его — играет прежнее, и дорожка с ним своя.
  bool get smooth => !fair && season == null && CatalogService.instance.giftArt('chest_open2')?.lgUrl != null;

  String? get idleUrl {
    if (fair) return null;
    if (season != null) return season!.file('idle');
    final art = CatalogService.instance;
    return art.giftArt('chest_idle2')?.lgUrl ?? art.giftArt('chest_idle')?.lgUrl;
  }

  String? get openUrl {
    if (fair) return null;
    if (season != null) return season!.file('open');
    return CatalogService.instance.giftArt(smooth ? 'chest_open2' : 'chest_open')?.lgUrl;
  }

  /// Петля открытого сундука после открытия: обводка живёт, а не застывает.
  String? get holdUrl => smooth ? CatalogService.instance.giftArt('chest_hold2')?.lgUrl : null;

  /// Дорожка приза в кадрах открытия: у сезонного своя, с сервера.
  List<List<double>?> get track {
    final t = season?.track;
    if (t != null && t.isNotEmpty) return t;
    return smooth ? kChestPrizeTrack2 : kChestPrizeTrack;
  }

  double? get trackPeak => season == null || season!.track.isEmpty ? null : ChestPrizeFlight.trackPeak(track);
  int get frameMs => season?.trackFrameMs ?? (smooth ? kChestFrameMs2 : kChestFrameMs);
  int get wonFrame => season == null ? ChestSound.wonMs ~/ frameMs : season!.wonAtMs ~/ frameMs;

  /// Время показанного кадра петли [holdUrl] от начала открытия.
  final ValueNotifier<Duration?> holdTick = ValueNotifier(null);
  int get lockFrame => season == null ? ChestSound.lockFrame : season!.lockAtMs ~/ frameMs;
  int? get flashFrame => season?.flashColor == null ? null : season!.flashAtMs ~/ frameMs;

  int get left => state?.left ?? season?.perDay ?? 3;
  int get perDay => state?.perDay ?? season?.perDay ?? 3;
}

class _ChestScreenState extends State<ChestScreen> with TickerProviderStateMixin, WidgetsBindingObserver {
  final RewardedAdService _ad = RewardedAdService(chest: true);

  /// Ролик гадания: свой блок в РСЯ, доход считается отдельно от сундука.
  final RewardedAdService _tellAd = RewardedAdService(fortune: true);

  /// Решается один раз, при входе: посреди экрана сундук прилавком не станет.
  final bool _fair = FairService.instance.state.value != null;

  late final List<_Slot> _slots = [_Slot(null, fair: _fair)];
  late final PageController _pager;

  /// Страница ленты под пальцем и сундук, чьи цвета и данные сейчас на
  /// экране. Они расходятся, пока идёт занавес: страница меняется под ним.
  int _page = 0;
  int _shown = 0;

  bool _busy = false;

  /// Открытие идёт из копилки. Занятость у кнопки за рекламу и у кнопки
  /// копилки общая, и «Открываем…» писали обе: на экране стояли две
  /// одинаковые кнопки (снимок владельца 20.10.2026). Пишет только нажатая.
  bool _jarRun = false;
  bool _choosing = false;

  /// Подарки из сундука, которые ждут решения, старые первыми.
  List<ChestStashItem> _stash = const [];

  /// Номер последнего запроса запаса: ответ постарше не затирает свежий.
  int _stashRun = 0;

  /// Занавес смены страницы: к какой странице идём и закрыт ли уже экран.
  _Curtain? _curtain;

  /// Вспышка молнии на карточке сезона.
  late final AnimationController _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  int _flashSlot = -1;

  _Slot get _s => _slots[_shown];

  /// Гадание за тем же экраном: страница с сервера под сундуком (24.12.2026).
  late final FortuneController _fortune = widget.debugFortune ?? FortuneController.take(_fortuneHost());
  final GlobalKey _shot = GlobalKey();
  Future<Uint8List?>? _shotReady;
  bool _telling = false;

  /// Открыли сразу гадание: пока страница готовится, на экране комната с
  /// шаром, а не сундук. Не вышло за срок — остаётся сундук.
  late bool _direct = widget.openFortune;
  /// Просили карту дня: откроется, как только стол встанет.
  late bool _wantCard = widget.openDayCard;

  static _ChestScreenState? _last;

  void _backToTable({required bool card}) {
    _wantCard = card;
    if (_telling) {
      _showCard();
    } else if (_fortune.open) {
      unawaited(_toFortune());
    }
  }

  void _showCard() {
    if (!_wantCard) return;
    _wantCard = false;
    unawaited(_fortune.openCard());
  }

  /// Сам сундук собран. Идущему прямо к столу он пока не виден: собирается,
  /// когда стол уже на экране, а не вместе с его открытием.
  late bool _chestUp = !(widget.openFortune && FortuneController.native);

  void _raiseChest() {
    if (_chestUp || !mounted) return;
    setState(() => _chestUp = true);
    _wakeChest();
  }

  /// Звуки, анимации и состояние сундука.
  void _wakeChest() {
    if (!_free) _ad.load();
    if (_fair) {
      _load();
      return;
    }
    unawaited(ChestSound.instance.load());
    ChestFrames.prefetch(_slots.first.openUrl);
    ChestFrames.prefetch(_slots.first.holdUrl);
    _load();
  }

  bool get _free => PlusService.instance.active;

  /// Сервер видит человека там, где рекламы нет (Украина): открываем без
  /// ролика, Плюс в таком открытии сервер не разыгрывает.
  bool get _noAd => !_free && (_s.state?.noAd ?? false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Декабрь — январь: в таблице призов есть ёлочные игрушки, их записи и
    // картинки нужны строкам таблицы.
    final month = xtNow().month;
    if (month == 12 || month == 1) unawaited(CatalogService.instance.ensureXmasArt());
    final debugSeasons = _fair ? const <SeasonChest>[] : widget.debugSeasons;
    final entry = _fair ? null : widget.initialSeason;
    if (debugSeasons != null) {
      _applySeasons(debugSeasons);
    } else if (entry != null) {
      // Сезон с главной встаёт в ленту сразу, не дожидаясь сервера.
      _applySeasons([entry]);
    }
    if (widget.debugPage < _slots.length) _page = _shown = widget.debugPage;
    if (entry != null) {
      final i = _slots.indexWhere((s) => s.chest == entry.key);
      if (i > 0) {
        _page = _shown = i;
        _slots[i].state ??= widget.initialSeasonState;
        _greet(i);
      }
    }
    _pager = PageController(initialPage: _page);
    _syncGlitch();
    final main = _slots.first;
    // Каталог целиком не дошёл — сундук без анимации стоит закрытым.
    // Его картинки дотягиваются тремя записями (обращение 653).
    if (_fair) {
      main.state = _stall.chest;
      FairService.instance.state.addListener(_onFairState);
    } else if (debugSeasons == null && main.openUrl == null) {
      _learnChestArt();
    }
    main.choice = widget.debugChoice;
    if (main.choice != null) {
      main.won = trKey('chestGiftTitle').replaceAll('{name}', GiftCatalog.byKey(main.choice!.giftKey)?.title ?? '');
    }
    PairJarService.instance.addListener(_onJar);
    // Анимации сундука приходят каталогом и могут доехать после открытия экрана.
    CatalogService.instance.addListener(_onJar);
    ChestSound.instance.addListener(_onJar);
    if (_chestUp) _wakeChest();
    _restorePending(main);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    if (!_s.isMain && _chestUp) _startMusic(_s);
    FortuneController.screenOpened();
    _last = this;
    _fortune
      ..onClose = _closeScreen
      ..onLeaving = _leaveFortune
      ..addListener(_onFortune);
    if (widget.debugFortune == null &&
        widget.debugSeasons == null &&
        widget.groupId.isNotEmpty) {
      unawaited(_fortune.start().then((_) {
        // Гадание этому человеку не открыто — показываем сундук.
        if (mounted && _direct && !_fortune.open) {
          setState(() => _direct = false);
          _raiseChest();
        }
      }));
    } else {
      _direct = false;
      if (!_chestUp) {
        _chestUp = true;
        _wakeChest();
      }
    }
    // Зашли к сундуку и ушли, стол не открывая, — место тоже сундук.
    if (!widget.openFortune && widget.groupId.isNotEmpty && widget.debugFortune == null && widget.debugSeasons == null) {
      unawaited(FortuneService.instance.leftFrom(widget.groupId, table: false));
    }
  }

  FortuneHost _fortuneHost() => FortuneHost(
        groupId: widget.groupId,
        partnerName: widget.partnerName ?? '',
        plus: () => _free,
        noAd: () => !_free && (_slots.first.state?.noAd ?? false),
        showAd: _fortuneAd,
        openPlus: () async {
          await _fortune.step(aside: true);
          if (!mounted) return _free;
          _usualBars();
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/plus'),
              builder: (_) => PlusScreen(scheme: ProfileTheme.themeFor(widget.theme).colorScheme),
            ),
          );
          if (mounted && _telling) {
            _tellBars();
            await _fortune.step(aside: false);
          }
          return _free;
        },
      );

  /// Ролик за вопрос или камень. Награда — сам ход, её даёт страница.
  Future<FortuneAd> _fortuneAd() async {
    if (_free) return const FortuneAd(ok: true, plus: true);
    // Сборка для замеров: рекламу без человека не показываем.
    if (PerfAblate.off('ads')) return const FortuneAd(ok: true);
    if (!await ensureAdReady(_tellAd)) return FortuneAd(text: LocaleService.current.streakRestoreNoAd);
    final earned = await _tellAd.show(uid: PocketBaseService().userId ?? '');
    _tellAd.load();
    final coins = _tellAd.lastServerCoins;
    if (coins != null) widget.onCoins?.call(coins);
    await untilAppVisible();
    if (mounted && _telling) _tellBars();
    return earned ? const FortuneAd(ok: true) : FortuneAd(text: trKey('adNotEarned'));
  }

  /// Кнопки навигации Android поверх стола закрывали бы нарисованные кнопки.
  void _tellBars() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: const [SystemUiOverlay.top]));
    }
  }

  void _usualBars() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
  }

  bool _openedFromPush = false;

  /// Окно страницы заводится, когда экран уже вырос и встал.
  Timer? _fortunePrep;

  void _onFortune() {
    if (!mounted) return;
    if (_fortune.open && _fortunePrep == null) {
      _fortunePrep = Timer(Duration(milliseconds: FortuneController.native ? 0 : (_direct ? 380 : 900)), () => unawaited(_fortune.prepare()));
    }
    final tell = _fortune.shown;
    if (tell != _telling) {
      // Запоминаем место: блок на главной покажет его же.
      if (tell || !_leaving) unawaited(FortuneService.instance.leftFrom(widget.groupId, table: tell));
      if (tell) {
        // Комната под столом остаётся, пока он проявляется.
        if (_direct) {
          Timer(const Duration(milliseconds: 340), () {
            if (mounted) setState(() => _direct = false);
          });
        }
        _tellBars();
        Timer(const Duration(milliseconds: 1500), () {
          _raiseChest();
          // Ролик понадобится не раньше третьего камня: успеет без спешки.
          if (mounted && !_free && !_noAd) unawaited(_tellAd.load(calm: true));
        });
        unawaited(SeasonMusic.instance.stop());
        unawaited(ChestSound.instance.stop());
      } else {
        _usualBars();
        if (!_leaving) _raiseChest();
        // Ушли прямо со стола — экран закрывается, песне начинаться незачем.
        if (!_s.isMain && !_leaving) _startMusic(_s);
      }
      _telling = tell;
    }
    setState(() {});
    if (widget.openFortune && !_openedFromPush && _fortune.open) {
      _openedFromPush = true;
      // На Android браузер в своём процессе и росту экрана не мешает.
      final wait = FortuneController.native ? 0 : (_fortune.ready ? 260 : 400);
      Timer(Duration(milliseconds: wait), () => unawaited(_toFortune()));
    }
  }

  /// Метель закрыла экран: кнопки навигации возвращаются под ней.
  void _leaveFortune() {
    _raiseChest();
    _barsBack();
  }

  void _barsBack() => Future<void>.delayed(const Duration(milliseconds: 800), () {
        if (mounted) _usualBars();
      });

  /// Со стола — сразу с экрана, одним нажатием, без захода на сундук.
  bool _leaving = false;

  void _closeScreen() {
    if (!mounted) return;
    _leaving = true;
    _fortune.leave();
    Navigator.of(context).pop();
  }

  /// Экран сундука картинкой: страница закрутит его в шар.
  Future<Uint8List?> _snapshot() async {
    try {
      final box = _shot.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary) return null;
      final img = await box.toImage(pixelRatio: math.min(2, View.of(context).devicePixelRatio));
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      return bytes?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  bool get _chestBusy => _busy || _anyAnimating || _curtain != null;

  Future<void> _toFortune() async {
    if (_chestBusy || _fortune.waiting || !mounted) return;
    final ready = _shotReady;
    _shotReady = null;
    final ok = await _fortune.enter(() => ready ?? _snapshot(), now: _direct);
    if (ok) _showCard();
    if (!ok && mounted && _direct) setState(() => _direct = false);
    if (!ok) _raiseChest();
    if (!ok && mounted && _fortune.open) _snack(trKey('ft.failed'));
  }

  void _onJar() {
    if (mounted) setState(() {});
  }

  /// Прилавок на экране. Сервер закрыл ярмарку, пока экран открыт, — стоит
  /// прежний, сундуки вернутся при следующем входе.
  late FairState _stall = FairService.instance.state.value!;

  void _onFairState() {
    final st = FairService.instance.state.value;
    if (st == null || !mounted) return;
    setState(() {
      _stall = st;
      _slots.first.state = st.chest;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PairJarService.instance.removeListener(_onJar);
    CatalogService.instance.removeListener(_onJar);
    ChestSound.instance.removeListener(_onJar);
    if (_fair) {
      FairService.instance.state.removeListener(_onFairState);
      // Ушли, не забрав приз с карточки: он уже выдан, прилавок — новый.
      final next = _slots.first.fairNext;
      if (next != null) WidgetsBinding.instance.addPostFrameCallback((_) => FairService.instance.show(next));
    }
    if (_telling) _usualBars();
    if (identical(_last, this)) _last = null;
    _fortunePrep?.cancel();
    _fortune.removeListener(_onFortune);
    FortuneController.screenClosed();
    if (widget.debugFortune == null) _fortune.release();
    unawaited(ChestSound.instance.stop());
    unawaited(SeasonMusic.instance.release());
    for (final s in _slots) {
      s.glitch?.dispose();
      s.frameTick.dispose();
      s.holdTick.dispose();
    }
    _clock?.cancel();
    _ad.dispose();
    _tellAd.dispose();
    _pager.dispose();
    _flash.dispose();
    _curtainRun.dispose();
    _calm.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Свёрнутое приложение не играет музыку сезона, а вернувшееся — снова.
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (!_s.isMain && !_telling && !_direct) _startMusic(_s);
      if (_telling) _tellBars();
      unawaited(_fortune.refresh());
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _foreground = false;
      unawaited(SeasonMusic.instance.stop());
    }
    _syncGlitch();
  }

  /// Часы отсчёта на кнопке, когда открытия на сегодня кончились. Дневной
  /// лимит сервер считает по местному времени, поэтому отсчёт идёт до полуночи
  /// телефона; в полночь остаток перечитывается.
  Timer? _clock;

  void _tick() {
    if (!mounted || _fair || _s.left > 0 || _s.pendingOpenId != null) return;
    if (_untilMidnight() <= Duration.zero) {
      _load();
    } else {
      setState(() {});
    }
  }

  Duration _untilMidnight() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1).difference(now);
  }

  String _countdown() {
    final d = _untilMidnight();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  /// Ролик досмотрен в прошлый раз, а сундук так и не открылся: кнопка
  /// открывает его без рекламы.
  Future<void> _restorePending(_Slot slot) async {
    final item = await ChestPendingStore.read(slot.pendingKey(widget.groupId));
    if (item == null || !mounted || slot.pendingOpenId != null || _busy) return;
    ChestTelemetry.step(
      item.openId,
      'pending:restored',
      data: {'jar': item.fromJar, 'age_s': DateTime.now().difference(item.at).inSeconds, 'chest': ?slot.chest},
    );
    setState(() {
      slot.pendingOpenId = item.openId;
      slot.pendingFromJar = item.fromJar;
    });
  }

  Future<void> _load() async {
    if (_fair) {
      if (widget.debugSeasons == null) await FairService.instance.load(groupId: widget.groupId);
      if (mounted) unawaited(_loadStash());
      return;
    }
    final st = await ChestService.instance.state(groupId: widget.groupId);
    // Запас спрашиваем и тогда, когда состояния нет: подарок уже выпал, и
    // показать его можно без шансов и остатка.
    if (mounted && st != null) {
      setState(() {
        _slots.first.state = st;
        if (widget.debugSeasons == null) _applySeasons(st.seasons);
      });
      unawaited(_ensureOddsArt(st.odds));
      for (final slot in _slots.skip(1)) {
        unawaited(_loadSeason(slot));
      }
    }
    if (mounted) unawaited(_loadStash());
  }

  /// Запас для строки «В запасе» под кнопкой открытия. Подарок, оставленный
  /// без выбора, обязан быть виден на экране сундука (TOG-10, 21.10.2026), но
  /// выбором вместо кнопки он не встаёт: так открыть сундук было нельзя, пока
  /// не разберёшь весь запас, а решённый подарок ставил на своё место
  /// следующий (TOG-38, обращение 480).
  Future<void> _loadStash() async {
    final run = ++_stashRun;
    final items = widget.debugStash ?? await ChestService.instance.stash();
    if (mounted && run == _stashRun) setState(() => _stash = items);
  }

  /// Запас без подарков, которые прямо сейчас стоят выбором под сундуком:
  /// свежий подарок с самого открытия лежит в запасе на сервере, и без этого
  /// он считался бы дважды.
  List<ChestStashItem> get _waiting {
    final shown = {for (final s in _slots) ?s.choice?.openId};
    return [for (final i in _stash) if (!shown.contains(i.openId)) i];
  }

  /// «Позже»: свежий подарок уходит в запас, под сундуком снова кнопка
  /// открытия. На сервере решать нечего: подарок лежит в запасе с открытия.
  void _later() {
    final slot = _s;
    final choice = slot.choice;
    if (choice == null || _choosing) return;
    setState(() {
      slot.choice = null;
      if (slot.opening == null) slot.won = null;
      if (!_stash.any((i) => i.openId == choice.openId)) _stash = [..._stash, choice];
    });
    unawaited(_loadStash());
  }

  /// Лист запаса в цветах страницы: на сезонном сундуке он ночной.
  Future<void> _openStash(ColorScheme cs) async {
    final waiting = _waiting;
    if (waiting.isEmpty || _busy || _anyAnimating || _curtain != null) return;
    await showChestStashSheet(context, cs: cs, groupId: widget.groupId, items: waiting);
    if (mounted) unawaited(_loadStash());
  }

  /// Вход с главной сразу на сезонный сундук. Занавеса тут нет — экран уже
  /// вырос из карточки в ночных цветах; молния бьёт, когда сундук долетел.
  void _greet(int slotIndex) {
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted && _shown == slotIndex && _curtain == null) _bolt(slotIndex);
    });
  }

  Future<void> _loadSeason(_Slot slot) async {
    final st = await ChestService.instance.state(groupId: widget.groupId, chest: slot.chest);
    if (mounted && st != null) setState(() => slot.state = st);
    if (st != null) unawaited(_ensureOddsArt(st.odds));
  }

  /// Записи рамок, значков и вещей из таблицы шансов, которых нет в каталоге
  /// телефона: без них строка выходила кодовым именем без картинки (зимний
  /// сундук в предпросмотре, неполный каталог на плохой сети).
  Future<void> _ensureOddsArt(List<ChestPrize> odds) async {
    final ids = [
      for (final p in odds)
        if (p.kind == ChestPrizeKind.frame || p.kind == ChestPrizeKind.badge || p.kind == ChestPrizeKind.wear) p.key,
    ];
    await CatalogService.instance.ensureCatalogIds(ids);
    if (mounted) setState(() {});
  }

  /// Сезонные сундуки с сервера: новые встают в ленту, кончившиеся уходят.
  /// Сундук, который сейчас на экране, не выдёргиваем из-под пальца — он
  /// уйдёт при следующем заходе.
  void _applySeasons(List<SeasonChest> seasons) {
    final keep = <_Slot>[];
    for (final s in seasons) {
      final old = _slots.skip(1).where((x) => x.chest == s.key).firstOrNull;
      final slot = old ?? _Slot(s);
      keep.add(slot);
      if (old == null) {
        _restorePending(slot);
        // Занавес, карточка и открытие качаются заранее: переход и открытие
        // должны начаться сразу, без ожидания сети.
        // Листы занавеса — первыми и с разжатием заранее: занавес должен
        // поехать в тот же кадр, что и нажатие.
        for (final c in [s.curtainNight, s.curtainDay]) {
          if (c == null) continue;
          unawaited(
            ChestFrames.prefetch(c.sheetUrl).then((_) {
              final bytes = ChestFrames.bytesOf(c.sheetUrl);
              // метель разжимается по кадру сама (AnimCurtain), лист — заранее целиком
              if (bytes != null && mounted && !c.isAnim) unawaited(precacheImage(MemoryImage(bytes), context));
            }),
          );
        }
        // Открытие — первым и одно: пока оно качалось наравне с покоем
        // (4,9 МБ), стендом и метелью, на слабой сети нажатие ждало все 12 МБ
        // (обращение 714, «Открываем…» по полминуты). Покой и стенд — после:
        // до них на экране стоит неподвижный кадр.
        unawaited(ChestFrames.prefetch(s.file('open')).then((_) {
          for (final name in const ['idle', 'card_back', 'card_front']) {
            ChestFrames.prefetch(s.file(name));
          }
        }));
        unawaited(SeasonMusic.instance.prepareThunder(s.file('thunder')));
        final spec = s.glitch;
        if (spec != null) {
          unawaited(SeasonMusic.instance.prepareCrackle(s.file('static')));
          final glitch = SeasonGlitch(spec);
          // Срывается только кнопка, которую сейчас можно нажать.
          glitch.canRun = () =>
              mounted &&
              identical(_s, slot) &&
              !_busy &&
              !slot.animating &&
              _curtain == null &&
              slot.left > 0 &&
              slot.choice == null &&
              slot.wearWon == null;
          glitch.onPeak = () {
            HapticFeedback.heavyImpact();
            unawaited(SeasonMusic.instance.crackle(s.file('static')));
          };
          slot.glitch = glitch;
        }
      }
    }
    final current = _s;
    if (!current.isMain && !keep.contains(current)) keep.insert(math.min(_shown - 1, keep.length), current);
    for (final gone in _slots.skip(1)) {
      if (!keep.contains(gone)) {
        gone.glitch?.dispose();
        gone.frameTick.dispose();
        gone.holdTick.dispose();
      }
    }
    _slots
      ..removeRange(1, _slots.length)
      ..addAll(keep);
    _shown = _slots.indexOf(current);
    _page = _page.clamp(0, _slots.length - 1);
    _syncGlitch();
  }

  bool _foreground = true;

  Future<void> _learnChestArt() async {
    try {
      await CatalogService.instance.ensureChestArt().timeout(const Duration(seconds: 15));
    } catch (_) {
      return;
    }
    if (mounted) setState(() {});
  }

  /// Сбой кнопки живёт только у сундука на экране и пока приложение видно.
  void _syncGlitch() {
    for (var i = 0; i < _slots.length; i++) {
      final g = _slots[i].glitch;
      if (g == null) continue;
      if (i == _shown && _foreground) {
        g.start();
      } else if (g.scheduled || g.phase != GlitchPhase.calm) {
        g.stop();
      }
    }
  }

  List<ChestPrize> get _odds {
    final st = _s.state;
    if (st != null) return st.odds;
    if (!_s.isMain) return const [];
    return fallbackChestOdds(withPlus: PlusService.instance.visible && !PlusService.instance.active);
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Открытия из копилки пары, что ждут меня.
  int get _jarBonus => PairJarService.instance.jar?.bonus ?? 0;

  bool get _anyAnimating => _slots.any((s) => s.animating);

  Future<void> _open({bool fromJar = false}) async {
    final slot = _s;
    if (_busy || slot.animating || _curtain != null) return;
    if (slot.pendingOpenId != null) fromJar = slot.pendingFromJar;
    if (fromJar && _jarBonus <= 0 && slot.pendingOpenId == null) return;
    if (!fromJar && slot.left <= 0 && slot.pendingOpenId == null) {
      _snack(trKey('chestLimit'));
      return;
    }
    final openId = slot.pendingOpenId ?? newPbId();
    final storeKey = slot.pendingKey(widget.groupId);
    _jarRun = fromJar;
    final total = Stopwatch()..start();
    ChestTelemetry.step(
      openId,
      'tap',
      data: {'pending': slot.pendingOpenId != null, 'jar': fromJar, 'free': _free, 'chest': ?slot.chest},
    );
    // Плеер звука готовится, пока идут реклама и розыгрыш.
    if (slot.isMain && !_fair) ChestSound.instance.prepare();
    var adShown = false;
    // Первое открытие на ярмарке за день — без ролика у всех.
    final noAd = (_noAd || (_fair && _stall.free)) && !fromJar;
    if (slot.pendingOpenId == null && !_free && !fromJar && !noAd) {
      if (!_ad.isReady) {
        _ad.load();
        _snack(LocaleService.current.streakRestoreNoAd);
        return;
      }
      setState(() => _busy = true);
      // Реклама глушит музыку сезона сама, но плеер оставался бы «играющим»
      // под ней — останавливаем честно и включаем после.
      if (!slot.isMain) unawaited(SeasonMusic.instance.stop());
      final earned = await _ad.show(
        uid: PocketBaseService().userId ?? '',
        chestOpenId: openId,
        // Открытие ложится на диск, как только награда положена, а не после
        // закрытия ролика: на iPhone закрытие бывало не видно по полчаса, и
        // выгруженное за это время приложение теряло оплаченное открытие
        // (TOG-37, 592 ролика из 3230 за трое суток). Уйдёт человек с экрана
        // или приложение выгрузят — открытие дойдёт без новой рекламы.
        onEarned: () => unawaited(
          ChestPendingStore.write(storeKey, ChestPending(openId: openId, fromJar: false, at: DateTime.now())),
        ),
      );
      _ad.load();
      ChestTelemetry.step(
        openId,
        'ad:closed',
        data: {
          'earned': earned,
          'away_s': _ad.lastSecondsAway,
          'granted': _ad.lastRewardGranted,
          'grant_timed_out': _ad.lastGrantTimedOut,
          'closed_by': _ad.lastCloseSignal,
        },
      );
      // Повторно на диск не пишем: экран, который ушёл и вернулся, мог уже
      // открыть сундук этим номером, и запоздалая запись предложила бы
      // открыть его ещё раз.
      if (!mounted) return;
      if (!slot.isMain && identical(_s, slot)) _startMusic(slot);
      // Ролик и сам начисляет монеты — доводим баланс до профиля.
      final adCoins = _ad.lastServerCoins;
      if (adCoins != null) widget.onCoins?.call(adCoins);
      if (!earned) {
        setState(() => _busy = false);
        await showAdNotEarned(context);
        return;
      }
      adShown = true;
      // «Долго» считаем от закрытия рекламы: ролик сам идёт 30–90 секунд.
      total.reset();
    }
    if (slot.pendingOpenId == null && fromJar) {
      unawaited(ChestPendingStore.write(storeKey, ChestPending(openId: openId, fromJar: true, at: DateTime.now())));
    }
    slot.pendingOpenId = openId;
    slot.pendingFromJar = fromJar;
    setState(() => _busy = true);
    // Приз разыгрывается, пока закрывается реклама и докачивается открытие.
    final request = ChestService.instance.open(
      openId: openId,
      groupId: widget.groupId,
      fromJar: fromJar,
      chest: slot.chest,
      noAd: noAd,
    );
    if (adShown) await untilAppVisible();
    // Без анимаций открытие сразу встаёт открытым кадром, и ждать файл
    // открытия незачем: на слабой сети это ожидание (до 8 с) и было почти всем
    // «Открываем…» у человека с выключенными анимациями (обращение 714).
    final still = _fair || mounted && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (!still) await ChestFrames.prefetch(slot.openUrl);
    if (!still && !ChestFrames.isReady(slot.openUrl)) ChestTelemetry.step(openId, 'anim:skip');
    final res = await request;
    // Итог на диске фиксируется и тогда, когда экран уже закрыт: иначе
    // следующий заход предложил бы открыть то, что уже открылось.
    final settled =
        res.ok ||
        res.error == 'no_bonus' ||
        res.error == 'chest_limit' ||
        res.error == 'conflict' ||
        res.error == 'season_over' ||
        const {'ad_required', 'fair_closed', 'fair_empty'}.contains(res.error);
    if (settled) unawaited(ChestPendingStore.clear(storeKey));
    if (!res.ok && res.error != 'chest_limit' && res.error != 'no_bonus') {
      ChestTelemetry.failure(
        openId,
        'open',
        res.error ?? 'unknown',
        data: {
          'ms': total.elapsedMilliseconds,
          'ad': adShown,
          'jar': fromJar,
          'grant_timed_out': adShown && _ad.lastGrantTimedOut,
          'away_s': adShown ? _ad.lastSecondsAway : 0,
          'chest': ?slot.chest,
        },
      );
    } else if (res.ok && total.elapsed > const Duration(seconds: 20)) {
      // Открылось, но так долго, что человек мог решить «не работает».
      ChestTelemetry.failure(openId, 'open', 'slow', data: {'ms': total.elapsedMilliseconds, 'ad': adShown});
    }
    if (!mounted) return;
    if (!res.ok) {
      setState(() {
        _busy = false;
        if (res.error == 'no_bonus') {
          slot.pendingOpenId = null;
          PairJarService.instance.setBonus(0);
        }
        if (res.error == 'chest_limit') {
          slot.pendingOpenId = null;
          slot.state = slot.state?.afterOpen(left: 0, jar: slot.state!.jar);
        }
        if (settled) slot.pendingOpenId = null;
      });
      _snack(
        trKey(switch (res.error) {
          'chest_limit' => _fair ? 'fr.limit' : 'chestLimit',
          'season_over' => 'chestSeasonOver',
          'fair_empty' => 'fr.empty',
          _ => _fair ? 'fr.failed' : 'chestFailed',
        }),
      );
      if (res.error == 'season_over' || (_fair && settled)) _load();
      return;
    }
    slot.pendingOpenId = null;
    slot.pendingFromJar = false;
    slot.lastOpenId = openId;
    if (res.coins != null) widget.onCoins?.call(res.coins!);
    if (res.prize?.kind == ChestPrizeKind.plus) PlusService.instance.refresh();
    // Выпавшая рамка уже во владении на сервере — кладём её и в профиль,
    // иначе «Надеть» упрётся в «не твоя» до следующей синхронизации.
    if (res.ownedFeatures != null) widget.userData?.applyOwnedFeatures(res.ownedFeatures!);
    if (res.ownedIcons != null) widget.userData?.applyOwnedIcons(res.ownedIcons!);
    if (res.ownedWear != null) TuWearService.instance.setOwned(res.ownedWear!);
    if (res.prize?.kind == ChestPrizeKind.wear && res.prize?.wearKey != null) TuWearService.instance.setOwned([res.prize!.wearKey!]);
    // ёлочная игрушка легла в коробку на сервере — ёлка перечитает коробку
    // Каталог доходит не у всех (обращение 653): запись игрушки дотягивается,
    // иначе приз вышел бы сырым ключом «toy_red».
    if (res.prize?.kind == ChestPrizeKind.toy) {
      unawaited(XmasTreeService.instance.refresh());
      unawaited(CatalogService.instance.ensureXmasArt());
    }
    if (res.plusTrialUntil != null) PlusService.instance.setTrialUntil(res.plusTrialUntil!);
    setState(() {
      slot.opening = res.prize;
      slot.animating = true;
      slot.soundStarted = false;
      slot.frame = -1;
      slot.holdTick.value = null;
      slot.openRun++;
      if (_fair) {
        slot.fairPlay = FairPlay(slot.openRun, res.cell ?? -2, res.prize!);
        slot.fairNext = res.fair;
      }
      slot.won = null;
      slot.choice = null;
      slot.wearWon = null;
      if (!_fair && slot.state != null && res.left != null) {
        slot.state = slot.state!.afterOpen(
          left: res.left!,
          untilRare: res.untilRare,
          jar: PairJarService.instance.jar,
          prize: res.prize,
        );
      }
    });
  }

  void _onOpenFrame(_Slot slot, int i) {
    if (!mounted) return;
    final from = slot.frame;
    if (slot.isMain) {
      if (!slot.soundStarted) {
        slot.soundStarted = true;
        ChestSound.instance.start(i, frameMs: slot.frameMs);
      }
      ChestSound.instance.haptic(from, i, frameMs: slot.frameMs);
    } else {
      // У сезонного сундука вместо фанфары гром на щелчке замка, музыка
      // страницы играет дальше.
      if (from < slot.lockFrame && i >= slot.lockFrame) {
        HapticFeedback.lightImpact();
        unawaited(SeasonMusic.instance.thunder(slot.season!.file('thunder')));
      }
      final flashAt = slot.flashFrame;
      if (flashAt != null && from < flashAt && i >= flashAt) _bolt(_slots.indexOf(slot));
      if (from < slot.wonFrame && i >= slot.wonFrame) HapticFeedback.mediumImpact();
    }
    slot.frame = i;
    if (i >= slot.wonFrame && slot.won == null && slot.opening != null) {
      setState(() => slot.won = _wonText(slot.opening!));
    }
  }

  void _onOpenDone(_Slot slot) {
    if (!mounted) return;
    setState(() {
      final prize = slot.opening;
      slot.won ??= prize == null ? null : _wonText(prize);
      if (prize != null && prize.kind == ChestPrizeKind.gift && slot.lastOpenId != null) {
        slot.choice = ChestStashItem(openId: slot.lastOpenId!, giftKey: prize.key);
      }
      if (prize != null &&
          (prize.kind == ChestPrizeKind.frame || prize.kind == ChestPrizeKind.badge || prize.kind == ChestPrizeKind.wear) &&
          widget.userData != null) {
        slot.wearWon = prize;
      }
      slot.animating = false;
      _busy = false;
    });
  }

  Future<void> _decide({required bool give}) async {
    final slot = _s;
    final choice = slot.choice;
    if (choice == null || _choosing) return;
    var note = '';
    if (give) {
      final asked = await showGiftNoteSheet(
        context,
        cs: Theme.of(context).colorScheme,
        giftKey: choice.giftKey,
        title: GiftCatalog.byKey(choice.giftKey)?.title ?? choice.giftKey,
      );
      if (asked == null || !mounted) return;
      note = asked;
    } else if (!await confirmChestKeep(context, choice.giftKey) || !mounted) {
      return;
    }
    setState(() => _choosing = true);
    final ok = give
        ? await ChestService.instance.give(choice.openId, widget.groupId, note: note)
        : await ChestService.instance.keep(choice.openId);
    if (!mounted) return;
    setState(() {
      _choosing = false;
      if (ok) {
        slot.choice = null;
        // Подарок из запаса сундук не открывал — его название уходит вместе
        // с выбором, а у свежего приза остаётся над открытым сундуком.
        if (slot.opening == null) slot.won = null;
      }
    });
    // Следующий подарок из запаса на место решённого не встаёт: строка
    // запаса под кнопкой просто покажет, сколько ещё ждёт.
    if (ok) unawaited(_loadStash());
    _snack(
      trKey(
        !ok
            ? 'chestChoiceFailed'
            : give
            ? 'chestGiven'
            : 'chestKept',
      ),
    );
  }

  // ── смена страницы ──────────────────────────────────────────────────────

  void _onPage(int i) {
    _page = i;
    _swap(i);
  }

  /// Занавес закрывает экран, под ним страница мгновенно меняет цвета и
  /// данные, занавес уходит и открывает уже ночной (или дневной) экран.
  ///
  /// [jump] — переход кнопкой: лента не едет на глазах, а перескакивает на
  /// нужный сундук, когда экран уже закрыт (на 1.35.0+245 новая страница
  /// успевала показаться до занавеса).
  void _swap(int to, {bool jump = false}) {
    if (_curtain != null || to == _shown || to >= _slots.length) return;
    final from = _slots[_shown], target = _slots[to];
    final toNight = !target.isMain;
    // Ночь идёт занавесом сезона, куда идём; день — того, откуда уходим.
    final source = toNight ? target.season! : from.season!;
    final curtain = toNight ? source.curtainNight : source.curtainDay;
    if (toNight) {
      _startMusic(target);
    } else {
      unawaited(SeasonMusic.instance.stop());
    }
    if (MediaQuery.of(context).disableAnimations || curtain == null || !ChestFrames.isReady(curtain.sheetUrl)) {
      // Без анимаций или без листа — страница меняется сразу.
      setState(() => _shown = to);
      if (jump) _pager.jumpToPage(to);
      _syncGlitch();
      if (toNight) _bolt(to);
      return;
    }
    setState(() => _curtain = _Curtain(to: to, spec: curtain, night: toNight, jump: jump));
    // Метель ведёт себя сама: страницу меняет кадр, закрывший экран
    // (`AnimCurtain`), иначе на медленном телефоне сундук сменился бы раньше,
    // чем метель успела разжаться и закрыть его.
    if (curtain.isAnim) return;
    _curtainRun
      ..duration = Duration(milliseconds: curtain.totalMs)
      ..forward(from: 0);
  }

  late final AnimationController _curtainRun = AnimationController(vsync: this)
    ..addListener(_curtainTick)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _curtainDone();
    });

  void _curtainTick() {
    final c = _curtain;
    if (c == null || c.covered) return;
    if (_curtainRun.value * c.spec.totalMs < c.spec.coverMs) return;
    _curtainCover();
  }

  /// Экран закрыт занавесом: страница под ним меняется.
  void _curtainCover() {
    final c = _curtain;
    if (c == null || c.covered || !mounted) return;
    c.covered = true;
    setState(() => _shown = c.to);
    if (c.jump && _pager.hasClients) _pager.jumpToPage(c.to);
    _syncGlitch();
  }

  void _curtainDone() {
    final c = _curtain;
    if (c == null || !mounted) return;
    setState(() {
      _curtain = null;
      _shown = c.to;
    });
    _syncGlitch();
    if (c.night) _bolt(c.to);
    // Пока шёл занавес, человек мог долистать дальше.
    if (_page != _shown) _swap(_page);
  }

  void _startMusic(_Slot slot) {
    // Мелодии сезона сменяют друг друга плавным переходом, первая — по умолчанию.
    final s = slot.season;
    unawaited(SeasonMusic.instance.play(s?.musicUrls ?? const [], fadeMs: s?.musicFadeMs ?? 3500));
  }

  /// Молния на карточке сезона: вспышка и гром.
  void _bolt(int slotIndex) {
    if (slotIndex <= 0 || slotIndex >= _slots.length) return;
    final season = _slots[slotIndex].season!;
    if (season.flashColor == null) return;
    setState(() => _flashSlot = slotIndex);
    _flash.forward(from: 0);
    unawaited(SeasonMusic.instance.thunder(season.file('thunder')));
  }

  // ── тексты ──────────────────────────────────────────────────────────────

  String _frameName(ChestPrize p) => p.frame?.name ?? p.frameKey ?? p.key;
  String _badgeName(ChestPrize p) => p.badge?.name ?? p.key;
  String _wearTitle(ChestPrize p) {
    final w = CatalogService.instance.wearItem(p.key);
    final name = w == null ? (p.wearKey ?? p.key) : ruEn(w.nameRu, w.nameEn);
    // Имя ставится после перевода: по образцу находится только строка с меткой.
    return ruEn('Вещь Ту «$name»', 'Tu’s item “{0}”').replaceAll('{0}', name);
  }

  String _toyTitle(ChestPrize p) {
    final k = p.toyKey ?? p.key;
    final name = CatalogService.instance.xmasToy(k)?.name(LocaleService.instance.language.code) ?? k;
    return xt('xt.prizeTitle', {'name': name});
  }

  String _wonText(ChestPrize p) => switch (p.kind) {
    ChestPrizeKind.coins => trKey('chestWonCoins').replaceAll('{n}', '${p.amount}'),
    ChestPrizeKind.gift => trKey('chestGiftTitle').replaceAll('{name}', p.gift?.title ?? p.key),
    ChestPrizeKind.plus => trKey('chestWonPlus'),
    ChestPrizeKind.frame => trKey('chestFrameTitle').replaceAll('{name}', _frameName(p)),
    ChestPrizeKind.badge => trKey('chestBadgeTitle').replaceAll('{name}', _badgeName(p)),
    ChestPrizeKind.plusTrial => trKey('chestPlusTrialTitle'),
    ChestPrizeKind.wear => _wearTitle(p),
    ChestPrizeKind.toy => _toyTitle(p),
  };

  String _title(ChestPrize p) => switch (p.kind) {
    ChestPrizeKind.coins => trKey('chestCoins').replaceAll('{n}', '${p.amount}'),
    ChestPrizeKind.gift => trKey('chestGiftTitle').replaceAll('{name}', p.gift?.title ?? p.key),
    ChestPrizeKind.plus => 'Togetherly+',
    ChestPrizeKind.frame => trKey('chestFrameTitle').replaceAll('{name}', _frameName(p)),
    ChestPrizeKind.badge => trKey('chestBadgeTitle').replaceAll('{name}', _badgeName(p)),
    ChestPrizeKind.plusTrial => trKey('chestPlusTrialTitle'),
    ChestPrizeKind.wear => _wearTitle(p),
    ChestPrizeKind.toy => _toyTitle(p),
  };

  String _subtitle(ChestPrize p) => switch (p.kind) {
    ChestPrizeKind.coins => trKey('chestCoinsSub'),
    ChestPrizeKind.gift => trKey('chestGiftSub'),
    ChestPrizeKind.plus => trKey('chestPlusSub'),
    ChestPrizeKind.frame => trKey('chestFrameSub'),
    ChestPrizeKind.badge => trKey('chestBadgeSub'),
    ChestPrizeKind.plusTrial => trKey('chestPlusTrialSub'),
    ChestPrizeKind.wear => ruEn('Только для Ту, надевается в гардеробе', 'For Tu only, wear it in the wardrobe'),
    ChestPrizeKind.toy => xt('xt.prizeSub'),
  };

  String _tierName(ChestTier t) => switch (t) {
    ChestTier.common => trKey('chestTierCommon'),
    ChestTier.rare => trKey('chestTierRare'),
    ChestTier.legendary => trKey('chestTierLegendary'),
  };

  String get _lang => LocaleService.instance.language.code;

  /// «Хэллоуин · до 1 ноября»: день, с которого сундука уже нет, как на макете.
  String _seasonTag(SeasonChest s) {
    final until = DateTime.tryParse(s.until);
    return s.tagIn(_lang, until == null ? '' : LocaleService.current.dayLogDate(until));
  }

  // ── вёрстка ─────────────────────────────────────────────────────────────

  /// Цвета страницы: ночные у сезонного сундука, темы пары у обычного.
  ColorScheme _schemeFor(_Slot slot, ColorScheme base) {
    final p = slot.season?.palette;
    if (p == null) return base;
    final dark = ThemeData.estimateBrightnessForColor(p.page) == Brightness.dark;
    return base.copyWith(
      brightness: dark ? Brightness.dark : Brightness.light,
      surface: p.page,
      onSurface: p.ink,
      onSurfaceVariant: p.ink2,
      primary: p.fill,
      onPrimary: p.onFill,
      primaryContainer: p.surface,
      onPrimaryContainer: p.ink,
      secondaryContainer: p.surface,
      onSecondaryContainer: p.ink,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.surface,
      surfaceContainerHighest: p.surface,
      outline: p.line,
      outlineVariant: p.line,
      inverseSurface: p.ink,
      onInverseSurface: p.page,
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = ProfileTheme.schemeFor(widget.theme);
    final cs = _schemeFor(_s, base);
    final slot = _s;
    final curtain = _curtain;
    final size = MediaQuery.sizeOf(context);
    _fortune.still = MediaQuery.disableAnimationsOf(context);
    final pad = MediaQuery.viewPaddingOf(context);
    if (pad != _fortune.padding) _fortune.insets(pad);
    final Widget chest = _fair ? _fairView(base) : Stack(
      children: [
        Theme(
          data: ProfileTheme.data(cs),
          child: Scaffold(
            backgroundColor: cs.surface,
            appBar: AppBar(
              backgroundColor: cs.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              iconTheme: IconThemeData(color: cs.onSurface),
              systemOverlayStyle: cs.brightness == Brightness.dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
              actions: [
                IconButton(
                  tooltip: trKey(ChestSound.instance.enabled ? 'chestSoundOff' : 'chestSoundOn'),
                  icon: Icon(ChestSound.instance.enabled ? Icons.volume_up_rounded : Icons.volume_off_rounded),
                  onPressed: () => ChestSound.instance.setEnabled(!ChestSound.instance.enabled),
                ),
                const SizedBox(width: 4),
              ],
              centerTitle: _fortune.open ? true : null,
              titleSpacing: _fortune.open ? 0 : null,
              title: _fortune.open
                  ? FortuneTabs(
                      chest: trKey('chestTitle'),
                      fortune: trKey('ft.title'),
                      telling: _fortune.waiting,
                      dot: _fortune.dot,
                      onFortuneDown: () {
                        if (!FortuneController.native && !_chestBusy && _fortune.ready) _shotReady = _snapshot();
                      },
                      onFortune: () => unawaited(_toFortune()),
                    )
                  : Text(
                      trKey('chestTitle'),
                      style: TextStyle(
                        fontFamily: ProfileTheme.displayFont,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: cs.onSurface,
                      ),
                    ),
            ),
            // SingleChildScrollView, а не ListView: ListView выгружает то, что
            // ушло за край, и долистав до призов, человек терял ленту — она
            // пересоздавалась с первого, обычного сундука (жалоба с 1.35.0+245:
            // «меняется на обычный при просмотре наград»).
            body: _shake(
              slot,
              SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(0, 4, 0, MediaQuery.of(context).padding.bottom + 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _pagerView(base),
                    if (_slots.length > 1) _dots(cs),
                    // Кнопка и призы проявляются следом, пока экран растёт из
                    // карточки главной. Ленту сундуков не оборачиваем: она
                    // хрупкая, и на неё садится летящий сундук.
                    UnfoldStagger(
                      index: 1,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        // Таблица призов ниже экрана собирается следом, а не вместе с
                        // открытием: разом она держала кадр до 0,08 с.
                        child: StagedColumn(first: 12, delay: const Duration(milliseconds: 320), children: _content(cs, slot)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (curtain != null) Positioned.fill(child: IgnorePointer(child: _curtainLayer(curtain, base, size))),
      ],
    );
    // Страница гадания грузится под сундуком и открывается, когда сама
    // нарисовала его у себя: подмена не видна.
    return PopScope(
      canPop: !_telling,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_fortune.back());
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Stack(
          children: [
            // Место слоя постоянное: иначе с его приходом сундук пересоздался бы.
            // На Android страница в родном окне, здесь только цвет комнаты.
            Positioned.fill(
              child: !_fortune.open
                  ? const SizedBox.shrink()
                  : FortuneController.native
                      ? const ColoredBox(color: Color(0xFF1B0712))
                      : FortuneLayer(controller: _fortune),
            ),
            Positioned.fill(
              child: Offstage(
                offstage: _telling || _direct,
                child: TickerMode(
                  enabled: !_telling && !_direct,
                  child: RepaintBoundary(key: _shot, child: _chestUp ? chest : const SizedBox.expand()),
                ),
              ),
            ),
            if (_direct) Positioned.fill(child: FortuneWaiting(ballUrl: FortuneService.ballUrl(_fortune.state))),
          ],
        ),
      ),
    );
  }

  /// Лист занавеса едет по экрану: одна картинка и сдвиг, никакого
  /// декодирования кадров по ходу.
  Widget _curtainLayer(_Curtain c, ColorScheme base, Size size) {
    final bytes = ChestFrames.bytesOf(c.spec.sheetUrl);
    if (bytes == null) return const SizedBox.shrink();
    // Метель зимнего сундука: анимация поверх всего экрана, один раз, каждый
    // запуск с первого кадра (свой ключ картинки у каждого перехода).
    if (c.spec.isAnim) {
      return AnimCurtain(
        key: ValueKey(c.run),
        bytes: bytes,
        coverMs: c.spec.coverMs,
        onCover: _curtainCover,
        onDone: _curtainDone,
      );
    }
    final w = size.width * 1.04, h = size.height * 1.35;
    Widget sheet = Image.memory(bytes, width: w, height: h, fit: BoxFit.fill, gaplessPlayback: true);
    // Дневной занавес нарисован белым: красим его в цвет страницы темы.
    if (!c.night) {
      sheet = ColorFiltered(colorFilter: ColorFilter.mode(base.surface, BlendMode.srcIn), child: sheet);
    }
    return AnimatedBuilder(
      animation: _curtainRun,
      child: sheet,
      builder: (context, child) => Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            left: -size.width * 0.02,
            top: c.spec.offsetAt(_curtainRun.value * c.spec.totalMs) * h,
            width: w,
            height: h,
            child: child!,
          ),
        ],
      ),
    );
  }

  /// Лента сундуков: карточка во всю ширину, соседа не видно, между ними
  /// зазор 40.
  Widget _pagerView(ColorScheme base) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth - 32;
        final aspect = _slots.length > 1 ? (_slots[1].season?.cardAspect ?? 600 / 516) : 600 / 516;
        final h = w / aspect;
        final locked = _busy || _anyAnimating || _curtain != null;
        // Новые касания глушим, а правила прокрутки не трогаем: смена physics
        // посреди перелистывания обрывала его, и лента возвращалась на первый
        // сундук уже в ночных цветах (жалоба 08.10.2026). Начатый свайп и
        // «Хэллоуин →» доезжают до конца.
        return SizedBox(
          height: h,
          child: AbsorbPointer(
            absorbing: locked,
            child: PageView.builder(
              controller: _pager,
              itemCount: _slots.length,
              onPageChanged: _onPage,
              itemBuilder: (context, i) =>
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _card(i, w, h, base)),
            ),
          ),
        );
      },
    );
  }

  /// Кнопка на карточке: сперва занавес, лента перескакивает под ним. Нет
  /// занавеса — лента едет сама.
  void _goTo(int i) {
    if (_busy || _anyAnimating || _curtain != null) return;
    _swap(i, jump: true);
    if (_curtain == null && _pager.hasClients && (_pager.page ?? 0).round() != i) {
      _pager.animateToPage(i, duration: const Duration(milliseconds: 420), curve: Curves.easeInOutCubic);
    }
  }

  Widget _card(int i, double w, double h, ColorScheme base) {
    final slot = _slots[i];
    final season = slot.season;
    final multi = _slots.length > 1;
    final next = i + 1 < _slots.length ? i + 1 : 0;
    final nextLabel = next == 0 ? '← ${trKey('chestTagMain')}' : '${_slots[next].season!.nameIn(_lang)} →';
    final tagBg = season == null ? base.surfaceContainerLowest : season.palette?.fill ?? base.primary;
    final tagFg = season == null ? base.onSurfaceVariant : season.palette?.onFill ?? base.onPrimary;
    final nextBg = season == null ? base.inverseSurface : season.palette?.ink ?? base.inverseSurface;
    final nextFg = season == null ? base.onInverseSurface : season.palette?.page ?? base.onInverseSurface;
    return _bloodTint(
      slot,
      ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: season == null
                    ? ChestRays(scheme: base, focus: const Alignment(0, 0.24))
                    : ChestFrames(url: season.file('card_back'), still: null, side: w, height: h, fit: BoxFit.fill),
              ),
              // Сундук квадратом в высоту карточки, центр на 52% высоты, как на
              // макете: рисунок целиком, с полем по бокам.
              Positioned(left: (w - h) / 2, top: h * 0.02, width: h, height: h, child: _chestArt(slot, h)),
              if (season != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ChestFrames(
                      url: season.file('card_front'),
                      still: null,
                      side: w,
                      height: h,
                      fit: BoxFit.fill,
                    ),
                  ),
                ),
              if (season?.flashColor != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _flash,
                      builder: (context, _) => ColoredBox(
                        color: season!.flashColor!.withValues(alpha: _flashSlot == i ? _boltOpacity(_flash.value) : 0),
                      ),
                    ),
                  ),
                ),
              if (multi)
                Positioned(
                  left: 14,
                  top: 14,
                  child: _pill(season == null ? trKey('chestTagMain') : _seasonTag(season), tagBg, tagFg),
                ),
              if (multi)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Material(
                    color: nextBg,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _goTo(next),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 34),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
                          child: Text(
                            nextLabel,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: nextFg),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// На пике сбоя кнопки карточка темнеет и краснеет: луна становится
  /// кровавой, сундук — бурым.
  ///
  /// Обёртки сбоя стоят ВСЕГДА, у любого сундука, и в покое просто ничего не
  /// делают. Появись или исчезни виджет над лентой — Flutter пересоздал бы её
  /// вместе с прокруткой, и лента прыгала бы на первый сундук: так и было на
  /// первой тестовой сборке (08.10.2026), когда тьма закрывала экран.
  Widget _bloodTint(_Slot slot, Widget child) {
    final g = slot.glitch;
    return AnimatedBuilder(
      animation: g ?? _calm,
      child: child,
      builder: (context, c) =>
          ColorFiltered(colorFilter: ColorFilter.matrix(g?.phase == GlitchPhase.peak ? _blood : _identity), child: c),
    );
  }

  static const List<double> _identity = [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
  static const List<double> _blood = [
    0.55, 0.35, 0.1, 0, 10, //
    0.08, 0.14, 0.04, 0, 0,
    0.08, 0.08, 0.16, 0, 0,
    0, 0, 0, 1, 0,
  ];

  /// Пустой слушатель для сундуков без сбоя: обёртки не меняют форму дерева.
  final ChangeNotifier _calm = ChangeNotifier();

  /// Пока кнопка рвётся, страница мелко дрожит, на пиксель туда-сюда.
  Widget _shake(_Slot slot, Widget child) {
    final g = slot.glitch;
    return AnimatedBuilder(
      animation: g ?? _calm,
      child: child,
      builder: (context, c) {
        final s = g != null && g.shaking && !g.reduced ? (g.frame.isEven ? 1.0 : -1.0) : 0.0;
        return Transform.translate(offset: Offset(s, -s), child: c);
      },
    );
  }

  /// Вспышка молнии: как `@keyframes bolt` макета — два удара и затухание.
  static double _boltOpacity(double t) {
    if (t <= 0 || t >= 1) return 0;
    const keys = [(0.0, 0.0), (0.08, 0.85), (0.16, 0.1), (0.26, 0.7), (1.0, 0.0)];
    for (var k = 1; k < keys.length; k++) {
      final (t1, v1) = keys[k];
      if (t <= t1) {
        final (t0, v0) = keys[k - 1];
        return v0 + (v1 - v0) * (t - t0) / (t1 - t0);
      }
    }
    return 0;
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      constraints: const BoxConstraints(minHeight: 30),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(15)),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  Widget _chestArt(_Slot slot, double side) {
    final opening = slot.opening;
    final track = slot.track;
    final still = slot.isMain ? kChestStill : null;
    final stillUrl = slot.season?.file('still');
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Сундук общий с карточкой главной: при входе он перелетает оттуда на
        // это место, при выходе — обратно. Приз над ним в полёт не входит.
        UnfoldShared(
          tag: chestUnfoldTag(slot.chest),
          child: opening == null
              ? ChestFrames(
                  key: ValueKey('idle${slot.chest}'),
                  url: slot.idleUrl,
                  still: still,
                  stillUrl: stillUrl,
                  side: side,
                )
              : ChestFrames(
                  key: ValueKey('open${slot.chest}${slot.openRun}'),
                  url: slot.openUrl,
                  still: still,
                  stillUrl: stillUrl,
                  side: side,
                  loop: false,
                  afterUrl: slot.holdUrl,
                  onFrame: (i) => _onOpenFrame(slot, i),
                  onDone: () {
                    // Без анимаций открытие не проигрывается: приз встаёт
                    // сразу туда, где он оказался бы в конце.
                    if (MediaQuery.disableAnimationsOf(context) && slot.frame < track.length - 1) {
                      slot.frame = track.length - 1;
                    }
                    _onOpenDone(slot);
                  },
                  onAfter: (t) => slot.holdTick.value = t,
                ),
        ),
        if (opening != null)
          Positioned.fill(
            child: ListenableBuilder(
              listenable: Listenable.merge([slot.frameTick, slot.holdTick]),
              builder: (context, _) {
                final i = slot.frameTick.value;
                var spot = i >= 0 && i < track.length ? track[i] : null;
                final hold = slot.holdTick.value;
                // В петле открытого сундука приз покачивается дальше, как на макете.
                if (spot != null && hold != null && i == track.length - 1) {
                  final end = i * slot.frameMs / 1000;
                  final seconds = end + slot.frameMs / 1000 + hold.inMicroseconds / 1e6;
                  spot = chestHoldSpot(spot, endSeconds: end, seconds: seconds);
                }
                if (spot == null) return const SizedBox.shrink();
                return Stack(
                  clipBehavior: Clip.none,
                  children: [ChestPrizeFlight(prize: opening, spot: spot, stage: side, peak: slot.trackPeak)],
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _dots(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _slots.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: i == _shown ? 22 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == _shown ? cs.primary : cs.outlineVariant,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 20),
            child: Text(
              _s.isMain
                  ? trKey('chestSwipeHint').replaceAll('{name}', _slots[1].season!.nameIn(_lang))
                  : _s.season!.hintIn(_lang),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(ColorScheme cs, _Slot slot) {
    final waiting = _waiting;
    return [
      const SizedBox(height: 12),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 24),
        child: Text(
          slot.won ?? '',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: ProfileTheme.displayFont,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
      ),
      if (slot.opening != null && !slot.animating && slot.won != null) ...[
        const SizedBox(height: 4),
        Center(child: _shareButton(cs, slot)),
      ],
      const SizedBox(height: 12),
      if (slot.choice != null)
        _pick(cs)
      else if (slot.wearWon != null)
        _wear(cs, slot)
      else ...[
        if (_jarBonus > 0 || slot.pendingFromJar) ...[_jarButton(cs, slot), const SizedBox(height: 8)],
        _button(cs, slot),
      ],
      if (slot.choice == null && slot.state?.untilRare != null) ...[
        const SizedBox(height: 8),
        _pity(cs, slot.state!.untilRare!),
      ],
      // Пока идёт анимация, последний приз ещё «тайна» — строка ждёт её конца.
      if (!slot.animating && (slot.state?.today.isNotEmpty ?? false)) ...[
        const SizedBox(height: 8),
        _today(cs, slot.state!.today),
      ],
      const SizedBox(height: 8),
      Text(
        slot.choice != null
            ? trKey('chestChoiceNote').replaceAll('{name}', _partnerName)
            : trKey(_free || _noAd ? 'chestNoteFree' : 'chestNote'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, height: 1.4, color: cs.onSurfaceVariant),
      ),
      if (waiting.isNotEmpty) ...[const SizedBox(height: 12), _stashBar(cs, waiting)],
      if (PairJarService.instance.jar != null) ...[const SizedBox(height: 10), _jarRow(cs, slot)],
      if (slot.season != null) ..._inside(cs, slot.season!),
      const SizedBox(height: 8),
      for (final (tier, prizes) in chestSections(_odds)) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
          child: Text(
            tier == null ? trKey('chestTierTop') : _tierName(tier),
            style: TextStyle(
              fontFamily: ProfileTheme.displayFont,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
        ),
        for (final p in prizes) ...[const SizedBox(height: 6), _row(cs, p)],
      ],
    ];
  }

  /// «Что внутри»: три ленты набора — рамки, значки-жильцы, подарки.
  List<Widget> _inside(ColorScheme cs, SeasonChest season) {
    final frames = [
      for (final f in CatalogService.instance.frames)
        if (f.set == season.set) f,
    ];
    final badges = [
      for (final b in CatalogService.instance.badges)
        if (b.set == season.set) b,
    ];
    final gifts = CatalogService.instance.giftArtsOfSet(season.set);
    if (frames.isEmpty && badges.isEmpty && gifts.isEmpty) return const [];
    Widget label(String key, int n) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Text(
        trKey(key).replaceAll('{n}', '$n').toUpperCase(),
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.4, color: cs.onSurfaceVariant),
      ),
    );
    Widget strip(List<Widget> tiles) => SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tiles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(18)),
          alignment: Alignment.center,
          child: tiles[i],
        ),
      ),
    );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 0),
        child: Text(
          trKey('chestInside'),
          style: TextStyle(
            fontFamily: ProfileTheme.displayFont,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
      ),
      if (frames.isNotEmpty) ...[
        label('chestInsideFrames', frames.length),
        strip([for (final f in frames) _frameThumb(f.key)]),
      ],
      if (badges.isNotEmpty) ...[
        label('chestInsideBadges', badges.length),
        strip([for (final b in badges) BadgeImage(b.id, side: 56)]),
      ],
      if (gifts.isNotEmpty) ...[
        label('chestInsideGifts', gifts.length),
        strip([for (final g in gifts) GiftImage(g.key, side: 56)]),
      ],
    ];
  }

  /// Рамка на неподвижном круге: в ленте важна сама рамка, а не чьё фото.
  Widget _frameThumb(String key) {
    return ChestPrizeImage(
      ChestPrize(kind: ChestPrizeKind.frame, key: 'frame_$key', tier: ChestTier.common, weight: 0),
      side: 56,
    );
  }

  /// «Поделиться» выпавшим призом: карточка с подписью Togetherly вместо
  /// скриншота экрана (просьба владельца, 07.10.2026).
  Widget _shareButton(ColorScheme cs, _Slot slot) {
    // Шанс и редкость — из таблицы этого сундука, как в списке шансов.
    final prize = chestPrizeInTable(slot.opening!, _odds);
    return FilledButton.tonalIcon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(
          settings: const RouteSettings(name: '/chest/share'),
          builder: (_) => ChestShareScreen(
            prize: prize,
            title: slot.won ?? _wonText(prize),
            chance: trKey('chestChance').replaceAll('{p}', chestPercent(prize, _odds, decimal: _decimal)),
            scheme: cs,
            fill: slot.isMain ? widget.theme.fillColor : cs.primary,
            openUrl: slot.openUrl,
            track: slot.isMain ? null : slot.track,
          ),
        ),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: cs.secondaryContainer,
        foregroundColor: cs.onSecondaryContainer,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: const StadiumBorder(),
      ),
      icon: const Icon(Icons.ios_share_rounded, size: 18),
      label: Text(LocaleService.current.share),
    );
  }

  // Цифры одной ширины: иначе надпись с отсчётом дёргается каждую секунду.
  static const TextStyle _buttonText = TextStyle(
    fontFamily: ProfileTheme.displayFont,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  Widget _button(ColorScheme cs, _Slot slot) {
    final String label;
    final out = slot.left <= 0 && slot.pendingOpenId == null;
    final busy = _busy || slot.animating;
    // Счётчик в самой кнопке: «Открыть за рекламу 2/3».
    final prefix = trKey(_free || _noAd || slot.pendingOpenId != null ? 'chestOpenFree' : 'chestOpenAd');
    final count = '${slot.left}/${slot.perDay}';
    if (busy && !_jarRun) {
      label = trKey('chestOpening');
    } else if (out) {
      // Открытия кончились — вместо кнопки отсчёт до полуночи.
      label = trKey('chestCountdown').replaceAll('{t}', _countdown());
    } else {
      label = '$prefix $count';
    }
    final glitch = slot.glitch;
    if (glitch != null && !busy && !out) {
      glitch.reduced = MediaQuery.of(context).disableAnimations;
      return AnimatedBuilder(
        animation: glitch,
        builder: (context, _) => _glitchButton(cs, glitch, prefix, count, label),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: busy || out || _curtain != null ? null : _open,
        style: FilledButton.styleFrom(
          backgroundColor: cs.primary,
          foregroundColor: cs.onPrimary,
          disabledBackgroundColor: cs.primary.withValues(alpha: 0.6),
          disabledForegroundColor: cs.onPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: const StadiumBorder(),
          textStyle: _buttonText,
        ),
        // Одной строкой: на 320 точках «Открыть за рекламу 3/3» ломалась на две.
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
      ),
    );
  }

  /// Кнопка сезонного сундука со сбоем (макет «Кнопка 666», вариант А).
  /// Подменяется только надпись: нажатие открывает сундук, читалка экрана
  /// слышит настоящее число.
  Widget _glitchButton(ColorScheme cs, SeasonGlitch g, String prefix, String count, String label) {
    final (Color bg, Color fg) = switch (g.phase) {
      GlitchPhase.dim => (Color.lerp(cs.primary, Colors.black, 0.4)!, cs.onPrimary),
      GlitchPhase.neg => (const Color(0xFFF6F0FF), Colors.black),
      GlitchPhase.peak => (g.spec.peakColor ?? const Color(0xFFA3101C), g.spec.onPeak ?? const Color(0xFFFFE9E4)),
      _ => (cs.primary, cs.onPrimary),
    };
    final torn = g.phase == GlitchPhase.split || g.phase == GlitchPhase.peak;
    final style = _buttonText.copyWith(color: fg, letterSpacing: g.phase == GlitchPhase.peak ? 2.2 : null);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        width: double.infinity,
        child: Stack(
          children: [
            FilledButton(
              onPressed: _curtain != null ? null : _open,
              style: FilledButton.styleFrom(
                backgroundColor: bg,
                foregroundColor: fg,
                minimumSize: const Size(double.infinity, 0),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                shape: const StadiumBorder(),
                animationDuration: Duration.zero,
                textStyle: _buttonText,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: GlitchLabel(glitch: g, prefix: prefix, real: count, style: style),
              ),
            ),
            if (torn)
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(100),
                    child: const CustomPaint(painter: GlitchScanlines()),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Открыть из копилки пары: без ролика и сверх трёх в день.
  Widget _jarButton(ColorScheme cs, _Slot slot) {
    final busy = _busy || slot.animating;
    final bg = slot.isMain ? cs.primaryContainer : cs.surfaceContainerHigh;
    final fg = slot.isMain ? readableTextOn(cs.primaryContainer) : cs.onSurface;
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: busy || _curtain != null ? null : () => _open(fromJar: true),
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          disabledBackgroundColor: bg.withValues(alpha: 0.6),
          disabledForegroundColor: fg,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            busy && _jarRun
                ? trKey('chestOpening')
                : trKey('jarOpen').replaceAll('{n}', '${_jarBonus > 0 ? _jarBonus : 1}'),
            maxLines: 1,
          ),
        ),
      ),
    );
  }

  /// Копилка пары под кнопкой: капли и как она работает. У сезонного сундука
  /// капли — его рисунки с сервера.
  Widget _jarRow(ColorScheme cs, _Slot slot) {
    final jar = PairJarService.instance.jar!;
    final on = slot.season?.file('drop_on'), off = slot.season?.file('drop_off');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            trKey('jarTitle'),
            style: TextStyle(
              fontFamily: ProfileTheme.displayFont,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            jar.capped ? trKey('jarCapped') : trKey('jarHint'),
            style: TextStyle(fontSize: 12.5, height: 1.35, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          if (on != null && off != null)
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 0; i < jar.size; i++)
                  Image(
                    image: CachedNetworkImageProvider(
                      i < jar.count ? on : off,
                      cacheManager: OfflineImageCacheManager.instance,
                    ),
                    width: 22,
                    height: 27,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const SizedBox(width: 22, height: 27),
                  ),
              ],
            )
          else
            JarDrops(jar: jar, mine: cs.primary, partner: cs.primaryContainer, dropHeight: 26, gap: 2),
        ],
      ),
    );
  }

  String get _partnerName {
    final n = widget.partnerName?.trim() ?? '';
    return n.isEmpty ? trKey('chestPartner') : n;
  }

  /// Строка запаса под кнопкой открытия: что ждёт решения и сколько. Касание
  /// открывает лист, где подарки разбирают по одному и когда угодно.
  Widget _stashBar(ColorScheme cs, List<ChestStashItem> waiting, {VoidCallback? onTap}) {
    final keys = <String>[];
    for (final i in waiting) {
      if (!keys.contains(i.giftKey)) keys.add(i.giftKey);
      if (keys.length == 3) break;
    }
    return Material(
      key: const ValueKey('chest-stash-bar'),
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => _openStash(cs),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          child: Row(
            children: [
              _stashFaces(cs, keys),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trKey('chestStashBar').replaceAll('{n}', '${waiting.length}'),
                      style: TextStyle(
                        fontFamily: ProfileTheme.displayFont,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      trKey('chestStashBarHint'),
                      style: TextStyle(fontSize: 12.5, height: 1.35, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  /// Рисунки подарков из запаса стопкой, как лица в общем чате: видно, что
  /// именно ждёт, без чтения.
  Widget _stashFaces(ColorScheme cs, List<String> keys) {
    const d = 44.0, step = 26.0;
    return SizedBox(
      width: d + step * (keys.length - 1),
      height: d,
      child: Stack(
        children: [
          for (var i = keys.length - 1; i >= 0; i--)
            Positioned(
              left: step * i,
              child: Container(
                width: d,
                height: d,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  shape: BoxShape.circle,
                  // Зазор цветом строки отделяет соседние кружки.
                  border: Border.all(color: cs.surfaceContainerLow, width: 2),
                ),
                child: GiftImage(keys[i], side: 32, animated: false),
              ),
            ),
        ],
      ),
    );
  }

  /// «Подарить» и «Оставить себе» на месте кнопки открытия, под ними тихое
  /// «Позже»: подарок уходит в запас, и кнопка открытия возвращается (макет
  /// «Звук, запас и фото из виджета», вариант А).
  Widget _pick(ColorScheme cs) {
    ButtonStyle style(Color bg, Color fg) => FilledButton.styleFrom(
      backgroundColor: bg,
      foregroundColor: fg,
      disabledBackgroundColor: bg.withValues(alpha: 0.6),
      disabledForegroundColor: fg,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 15, fontWeight: FontWeight.w700),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: _choosing ? null : () => _decide(give: true),
                style: style(cs.primary, cs.onPrimary),
                // На узком экране надпись ужимается, а не режется многоточием.
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(trKey('chestGive'), maxLines: 1)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: _choosing ? null : () => _decide(give: false),
                style: style(cs.primaryContainer, cs.onPrimaryContainer),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(trKey('chestKeep'), maxLines: 1)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _choosing ? null : _later,
          style: FilledButton.styleFrom(
            backgroundColor: cs.surfaceContainerHigh,
            foregroundColor: cs.onSurface,
            disabledBackgroundColor: cs.surfaceContainerHigh.withValues(alpha: 0.6),
            disabledForegroundColor: cs.onSurface,
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: const StadiumBorder(),
            // Шрифт явно: свой стиль кнопки заменяет стиль темы целиком, и без
            // него надпись уходила в системный шрифт.
            textStyle: const TextStyle(fontFamily: 'Onest', fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule_rounded, size: 20, color: cs.primary),
              const SizedBox(width: 8),
              Flexible(child: Text(trKey('chestLater'), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      ],
    );
  }

  /// Что уже выпало сегодня. Приз разыгрывается, как только ролик засчитан;
  /// ушёл с экрана посреди открытия (нажал уведомление) — приз твой, а видно
  /// его только здесь. Без строки это читалось как «попытка сгорела».
  Widget _today(ColorScheme cs, List<ChestPrize> won) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.redeem_rounded, size: 16, color: cs.primary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            trKey('chestToday').replaceAll('{list}', won.map(_title).join(', ')),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cs.onSurface),
          ),
        ),
      ],
    );
  }

  /// Гарантия редкого приза: сколько открытий подряд уже прошло без него.
  Widget _pity(ColorScheme cs, int untilRare) {
    final next = untilRare <= 1;
    final text = next
        ? trKey('chestPityNext')
        : trKey('chestPity').replaceAll('{n}', '${kChestPity - untilRare}').replaceAll('{m}', '$kChestPity');
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(next ? Icons.auto_awesome_rounded : Icons.shield_moon_rounded, size: 16, color: cs.primary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cs.onSurface),
          ),
        ),
      ],
    );
  }

  /// Надеть выпавшее: рамку, значок или вещь Ту.
  Future<bool> _putOn(_Slot slot) async {
    final ud = widget.userData, prize = slot.wearWon;
    if (ud == null || prize == null) return false;
    final wearItem = prize.kind == ChestPrizeKind.wear ? CatalogService.instance.wearItem(prize.key) : null;
    if (prize.kind == ChestPrizeKind.badge) {
      await ud.setBadgeIcon(prize.badge?.id);
    } else if (prize.kind == ChestPrizeKind.wear) {
      if (wearItem != null) await TuWearService.instance.wear(wearItem);
    } else {
      await ud.setFrame(prize.frameKey);
    }
    if (!mounted) return true;
    setState(() => slot.wearWon = null);
    _snack(prize.kind == ChestPrizeKind.wear
        ? ruEn('Ту уже в обновке', 'Tu is wearing it now')
        : trKey(prize.kind == ChestPrizeKind.badge ? 'chestBadgeWorn' : 'chestFrameWorn'));
    return true;
  }

  // ── ярмарка ─────────────────────────────────────────────────────────────

  /// Вид, название и пояснение приза для бумажной карточки.
  (String, String, String) _fairText(ChestPrize p) {
    final wear = CatalogService.instance.wearItem(p.key);
    return switch (p.kind) {
      ChestPrizeKind.coins => (trKey('fr.coins'), trKey('fr.coinsN').replaceAll('{n}', '${p.amount}'), trKey('chestCoinsSub')),
      ChestPrizeKind.gift => (trKey('fr.gift'), p.gift?.title ?? p.key, trKey('chestGiftSub')),
      ChestPrizeKind.frame => (trKey('fr.frame'), _frameName(p), trKey('chestFrameSub')),
      ChestPrizeKind.badge => (trKey('fr.badge'), _badgeName(p), trKey('chestBadgeSub')),
      ChestPrizeKind.wear => (trKey('fr.wear'), wear == null ? (p.wearKey ?? p.key) : ruEn(wear.nameRu, wear.nameEn), _subtitle(p)),
      ChestPrizeKind.toy => (
        trKey('fr.toy'),
        CatalogService.instance.xmasToy(p.toyKey ?? p.key)?.name(_lang) ?? p.toyKey ?? p.key,
        _subtitle(p),
      ),
      ChestPrizeKind.plus => (trKey('chestTierTop'), trKey('fr.ever'), trKey('fr.everText')),
      ChestPrizeKind.plusTrial => (trKey('chestTierTop'), trKey('fr.week'), trKey('fr.weekText')),
    };
  }

  Widget _fairView(ColorScheme base) {
    final slot = _s, st = _stall;
    final pending = slot.pendingOpenId != null;
    final jar = !pending && !st.free && _jarBonus > 0;
    final ever = fairPlusChance(st.odds, ChestPrizeKind.plus, _decimal), week = fairPlusChance(st.odds, ChestPrizeKind.plusTrial, _decimal);
    final plusText = _free
        ? trKey('fr.have')
        : ever == null
        ? null
        : week == null
        ? trKey('chestChance').replaceAll('{p}', ever)
        : trKey('fr.plusOdds').replaceAll('{a}', ever).replaceAll('{b}', week);
    return Scaffold(
      backgroundColor: const Color(0xFF17070E),
      body: FairStage(
        state: st,
        busy: _busy,
        play: slot.fairPlay,
        canOpen: pending || st.left > 0 || jar,
        hint: pending || (!st.free && !jar && (_free || _noAd)) ? null : trKey(st.free ? 'fr.free' : (jar ? 'fr.jar' : 'fr.ad')),
        onOpen: () => unawaited(_open(fromJar: jar)),
        onBack: () => Navigator.of(context).maybePop(),
        onMore: _fairMore,
        moreDot: _waiting.isNotEmpty,
        describe: _fairText,
        plusText: plusText,
        tabs: !_fortune.open
            ? null
            : Theme(
                data: ThemeData(
                  colorScheme: base.copyWith(
                    surfaceContainerHighest: const Color(0xE62A0C18),
                    onSurface: const Color(0xFFFFECCB),
                    inverseSurface: const Color(0xFFF0BF62),
                    onInverseSurface: const Color(0xFF3D1420),
                  ),
                ),
                child: Center(
                  child: FortuneTabs(
                    chest: trKey('fr.title'),
                    fortune: trKey('ft.title'),
                    telling: _fortune.waiting,
                    dot: _fortune.dot,
                    onFortuneDown: () {
                      if (!FortuneController.native && !_chestBusy && _fortune.ready) _shotReady = _snapshot();
                    },
                    onFortune: () => unawaited(_toFortune()),
                  ),
                ),
              ),
        extra: slot.choice != null ? trKey('chestGive') : (slot.wearWon != null ? trKey('shopWear') : null),
        onExtra: () async {
          if (slot.wearWon != null) return _putOn(slot);
          await _decide(give: true);
          return slot.choice == null;
        },
        onShown: () => _onOpenDone(slot),
        onSettled: () {
          final next = slot.fairNext;
          // Не подаренный подарок остаётся в запасе.
          setState(() {
            slot.fairNext = slot.opening = slot.choice = slot.wearWon = null;
            slot.won = null;
          });
          next == null ? unawaited(_load()) : FairService.instance.show(next);
          unawaited(_loadStash());
        },
        onMorning: _load,
      ),
    );
  }

  /// Шансы, запас подарков и копилка: то, чему на прилавке места нет.
  Future<void> _fairMore() async {
    if (_busy || _s.animating) return;
    final cs = ProfileTheme.schemeFor(widget.theme), waiting = _waiting;
    final stash = await showAppSheet<bool>(
      context,
      background: cs.surface,
      builder: (sheet) => Theme(
        data: ProfileTheme.data(cs),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .82),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.fromLTRB(16, 20, 16, MediaQuery.viewPaddingOf(sheet).bottom + 20),
            children: [
              Text(
                trKey('fr.odds'),
                style: TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 20, fontWeight: FontWeight.w800, color: cs.onSurface),
              ),
              if (waiting.isNotEmpty) ...[
                const SizedBox(height: 12),
                _stashBar(cs, waiting, onTap: () => Navigator.of(sheet).pop(true)),
              ],
              if (PairJarService.instance.jar != null) ...[const SizedBox(height: 10), _jarRow(cs, _s)],
              for (final (tier, prizes) in chestSections(_odds)) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
                  child: Text(
                    tier == null ? trKey('chestTierTop') : _tierName(tier),
                    style: TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 14, fontWeight: FontWeight.w700, color: cs.onSurface),
                  ),
                ),
                for (final p in prizes) ...[const SizedBox(height: 6), _row(cs, p)],
              ],
            ],
          ),
        ),
      ),
    );
    if (stash == true && mounted) await _openStash(cs);
  }

  /// «Надеть» и «Позже» под выпавшей рамкой или значком. «Позже» возвращает
  /// кнопку открытия: приз уже твой и ждёт в магазине.
  Widget _wear(ColorScheme cs, _Slot slot) {
    ButtonStyle style(Color bg, Color fg) => FilledButton.styleFrom(
      backgroundColor: bg,
      foregroundColor: fg,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 15, fontWeight: FontWeight.w700),
    );
    return Row(
      children: [
        Expanded(
          child: FilledButton(
            onPressed: () => unawaited(_putOn(slot)),
            style: style(cs.primary, cs.onPrimary),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(trKey('shopWear'), maxLines: 1)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            onPressed: () => setState(() => slot.wearWon = null),
            style: style(cs.primaryContainer, cs.onPrimaryContainer),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(trKey('chestLater'), maxLines: 1)),
          ),
        ),
      ],
    );
  }

  String get _decimal => _lang == 'en' ? '.' : ',';

  /// Приз во весь экран: крупно и живым, с названием и шансом.
  void _preview(ChestPrize p) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        settings: const RouteSettings(name: '/chest/prize'),
        builder: (_) => ChestPrizeScreen(
          theme: widget.theme,
          prize: p,
          title: _title(p),
          subtitle: _subtitle(p),
          tier: _tierName(p.tier),
          chance: chestPercent(p, _odds, decimal: _decimal),
        ),
      ),
    );
  }

  Widget _row(ColorScheme cs, ChestPrize p) {
    final decimal = _decimal;
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _preview(p),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          child: Row(
            children: [
              ChestPrizeImage(p, side: 52),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _title(p),
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: cs.onSurface),
                    ),
                    Text(_subtitle(p), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                chestPercent(p, _odds, decimal: decimal),
                style: TextStyle(
                  fontFamily: ProfileTheme.displayFont,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Занавес смены страницы, пока он идёт.
class _Curtain {
  _Curtain({required this.to, required this.spec, required this.night, required this.jump}) : run = ++_runs;

  static int _runs = 0;

  /// Номер перехода: метель каждого перехода — свой виджет, с первого кадра.
  final int run;

  final int to;
  final SeasonCurtain spec;
  final bool night;

  /// Ленту перескакивают на нужный сундук под закрытым экраном.
  final bool jump;

  /// Экран уже закрыт: страница под занавесом сменилась.
  bool covered = false;
}
