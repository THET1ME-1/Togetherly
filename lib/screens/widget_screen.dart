import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../widgets/common/late_build.dart';
import '../widgets/note_editor_sheet.dart';
import '../widgets/doing/doing_rooms.dart';
import '../widgets/doing/doing_sheet.dart';
import '../models/counter_pause.dart';
import '../models/doing.dart';
import '../models/day_card_widget.dart';
import '../services/day_card_widget_service.dart';
import '../services/doing_service.dart';
import '../services/fortune_service.dart';
import '../widgets/fortune/day_card_view.dart';
import '../widgets/mood_image.dart';
import '../widgets/storage_image.dart';
import 'package:characters/characters.dart';
import 'package:flutter/material.dart';
import '../widgets/common/ad_result.dart';
import '../theme/fonts.dart';
import 'package:home_widget/home_widget.dart';
import 'package:image_picker/image_picker.dart';
import '../services/pb_media_service.dart';
import '../services/widget_anim_service.dart';
import '../services/plus_service.dart';
import '../services/ui_prefs.dart';
import '../dict_strings.dart' show ruEn, trKey, trEnglish;
import '../models/countdown_widget.dart';
import '../models/couple_start.dart';
import '../models/note_preview.dart';
import '../models/together_milestones.dart';
import '../models/widget_panels.dart';
import '../models/widget_catalog_query.dart';
import '../widgets/widget_catalog/catalog_toolbar.dart';
import '../widgets/widget_preview/live_sheet_player.dart';
import '../widgets/miss_widget_card.dart';
import '../widgets/together_track_card.dart';
import '../services/widget_color.dart';
import '../services/widget_theme_sync.dart';
import '../widgets/widget_color_picker.dart';
import '../services/widget_pin_watch.dart';
import '../widgets/widget_pin_help_sheet.dart';
import '../models/pair_map_widget_view.dart';
import '../models/year_ring_spec.dart';
import '../services/map/pair_map_widget_service.dart';
import '../widgets/map/pair_map_widget_preview.dart';
import '../widgets/year_ring_card.dart';
import 'plus_screen.dart';
import '../utils/couple_days.dart';
import '../utils/widget_dates.dart';
import '../widgets/avatar_widget.dart';
import '../utils/safe_pick.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../logic/photo_day_widget_logic.dart';
import '../models/pair_data.dart';
import '../models/symbol_catalog.dart';
import '../models/together_caption.dart';
import '../models/timer_item.dart';
import '../models/widget_data.dart';
import '../models/year_progress.dart';
import '../models/ad_grants.dart';
import '../models/user_data.dart';
import '../models/mood_entry.dart';
import '../models/memory.dart';
import '../services/media_service.dart';
import '../services/pocketbase_service.dart';
import '../services/rewarded_ad_service.dart';
import '../services/pb_auth_service.dart';
import '../services/pb_data_service.dart';
import '../services/memory_repository.dart';
import '../services/miss_you_repository.dart';
import '../services/home_widget_service.dart';
import '../services/level_service.dart';
import '../services/locale_service.dart';
import '../services/music_meta_service.dart';
import '../utils/photo_crop.dart';
import '../services/mood_notification_service.dart';
import '../services/mood_service.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../models/canvas_meta.dart';
import '../models/avatar_look.dart';
import '../services/avatar_service.dart';
import '../widgets/avatar/days_rooms_view.dart';
import '../widgets/avatar/avatar_widget_card.dart';
import '../models/mascot.dart';
import '../models/mascot_anim.dart';
import '../models/mascot_widget_data.dart';
import '../services/catalog_service.dart';
import '../services/offline/media_view_cache.dart';
import '../services/canvas/canvas_widget_service.dart';
import '../services/canvas_repository.dart';
import '../services/canvas_storage_service.dart';
import '../services/mascot/mascot_art_source.dart';
import '../services/mascot/mascot_widget_service.dart';
import '../services/mascot_service.dart';
import '../widgets/draw/canvas_preview.dart';
import '../widgets/mascot/pixel_mascot_view.dart';
import '../widgets/active_mascot_widget.dart' show buildMascotAssetImage;
import '../services/timer_service.dart';
import '../services/widget_rotation.dart';
import '../services/widget_service.dart';
import '../theme/app_palettes.dart';
import '../theme/app_theme.dart';
import '../theme/profile_theme.dart';
import '../widgets/common/ad_banner.dart';
import '../widgets/common/m3_loading.dart';
import '../widgets/petal_timer_dial.dart';
import '../widgets/mood_hearts_preview.dart';
import '../widgets/pair_preview_divider.dart';
import '../models/mood_widget_payload.dart';
import 'home/widgets/mood_picker_dialog.dart';
import 'home/widgets/photo_day_carousel_editor.dart';
import 'home/widgets/memory_photo_picker.dart';
import 'postcard/postcard_editor_screen.dart';
import '../widgets/common/app_dialog.dart';
import '../widgets/app_sheet.dart';
import '../widgets/widget_content_view.dart';
import '../models/ios_widget_gaps.dart';
import '../models/cloud_mascot.dart' show kCloudMascotId;
import '../widgets/mascot/cloud_mascot_view.dart' show CloudMascotView;

/// Экран виджетов — два тайла (мой / партнёра) + настройки автоотправки.
class WidgetScreen extends StatefulWidget {
  final UserData userData;
  final PairData pairData;
  final WidgetService widgetService;
  final MoodService moodService;
  final TimerService timerService;
  final MascotService mascotService;
  final AppTheme theme;

  /// Открыт по тапу на парный виджет рабочего стола — сразу разворачиваем
  /// карточку «Парный виджет» и прокручиваем к ней (правка фото/музыки и т.д.).
  final bool openPairEditorOnStart;

  const WidgetScreen({
    super.key,
    required this.userData,
    required this.pairData,
    required this.widgetService,
    required this.moodService,
    required this.timerService,
    required this.mascotService,
    required this.theme,
    this.openPairEditorOnStart = false,
  });

  @override
  State<WidgetScreen> createState() => _WidgetScreenState();
}

class _WidgetScreenState extends State<WidgetScreen>
    with WidgetsBindingObserver {
  /// Реклама за пробу «наших фото»: один экземпляр на экран.
  final RewardedAdService _rewardedAd = RewardedAdService();

  AppTheme get _t => _previewing ? _previewTheme : widget.theme;
  // В превью схема — ровно та, что уйдёт виджетам (`WidgetColor.apply`).
  ColorScheme get _cs => _previewing
      ? WidgetColor.instance.apply(ProfileTheme.themeFor(widget.theme).colorScheme)
      : ProfileTheme.themeFor(_t).colorScheme;
  WidgetService get _ws => widget.widgetService;

  // ── Цвет виджетов (12.12.2026) ─────────────────────────────────────────────
  // Превью в каталоге строятся в выбранном цвете виджетов (`WidgetColor`), как
  // встанут на рабочий стол. Пока строится превью (`_inPreview`), тема экрана
  // подменяется темой выбранного цвета; остальной экран — в теме приложения.
  bool _previewing = false;
  AppTheme? _colorTheme;
  Color? _colorThemeOf;

  AppTheme get _previewTheme {
    final c = WidgetColor.instance.color.value;
    if (c == null) return widget.theme;
    if (_colorThemeOf != c || _colorTheme == null) {
      _colorTheme = buildAppTheme(customPalette(c, slot: 0), widget.theme.brightness);
      _colorThemeOf = c;
    }
    return _colorTheme!;
  }

  T _inPreview<T>(T Function() build) {
    final was = _previewing;
    _previewing = true;
    try {
      return build();
    } finally {
      _previewing = was;
    }
  }

  /// Выбрали цвет виджетов: палитра в хранилище виджетов, виджеты на столе
  /// перерисовываются, превью — следом.
  Future<void> _setWidgetColor(Color? c) async {
    await WidgetColor.instance.set(c);
    if (mounted) setState(() {});
    await WidgetThemeSync.save(ProfileTheme.themeFor(widget.theme).colorScheme);
    await HomeWidgetService.instance.updateAllProviders();
  }

  /// Текст заметки на двоих — тот самый, что лежит на рабочем столе.
  ///
  /// В превью каталога был зашит образец про молоко, и человек, написавший
  /// «Спасибо», видел в приложении прежнюю рыбу: «текст на заметке не
  /// меняется» (жалоба 20.09.2026).
  DoingRoom? _doingMine;
  DoingRoom? _doingPartner;
  String _noteText = '';
  String _noteAuthor = '';
  String _noteAt = '';
  MoodService get _moodService => widget.moodService;
  TimerService get _timerService => widget.timerService;
  MascotService get _mascotService => widget.mascotService;
  PairData get _pair => widget.pairData;
  AppStrings get _s => LocaleService.current;

  /// Что раскрыто на экране: разделы и карточки. Живёт в prefs
  /// (`WidgetPanels`), поэтому переживает уход с экрана и перезапуск — до
  /// 12.09.2026 набор сбрасывался к умолчаниям при каждом заходе.
  Set<String> _expandedPanels = {...WidgetPanels.byDefault};

  bool get _pairWidgetExpanded =>
      _expandedPanels.contains(WidgetPanels.pairWidget);
  bool get _petalTimerWidgetExpanded =>
      _expandedPanels.contains(WidgetPanels.petalTimer);
  bool get _daysCounterExpanded =>
      _expandedPanels.contains(WidgetPanels.daysCounter);
  bool get _photoDayExpanded => _expandedPanels.contains(WidgetPanels.photoDay);
  bool get _partnerPhotoExpanded =>
      _expandedPanels.contains(WidgetPanels.partnerPhoto);
  bool get _photoGridExpanded =>
      _expandedPanels.contains(WidgetPanels.photoGrid);

  /// Человек уже сворачивал что-то в этот заход. Нужен против гонки: чтение
  /// prefs асинхронное, и ответ, пришедший после первого нажатия, затёр бы
  /// свежее решение прежним набором.
  bool _panelsTouched = false;

  /// Свернуть или раскрыть и тут же запомнить решение.
  void _togglePanel(String key) {
    setState(() {
      _panelsTouched = true;
      if (!_expandedPanels.remove(key)) _expandedPanels.add(key);
    });
    unawaited(_savePanels());
  }

  Future<void> _savePanels() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        WidgetPanels.prefsKey, WidgetPanels.store(_expandedPanels));
  }

  Future<void> _saveSizeChoice() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        WidgetSizeChoice.prefsKey, WidgetSizeChoice.store(_sizeChoice));
  }

  Future<void> _loadPanels() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = WidgetPanels.restore(
        prefs.getStringList(WidgetPanels.prefsKey));
    final sizes =
        WidgetSizeChoice.restore(prefs.getStringList(WidgetSizeChoice.prefsKey));
    if (!mounted || _panelsTouched) return;
    setState(() {
      // Выбранный размер — то же самое решение человека, что и раскрытие:
      // выбрал «4×4», ушёл на главную, вернулся — размер обязан остаться.
      // `putIfAbsent`, а не `addAll`: чтение асинхронное, и тот, кто успел
      // ткнуть размер до ответа prefs, не должен получить прежний обратно.
      sizes.forEach((k, v) => _sizeChoice.putIfAbsent(k, () => v));
      // Карточку, раскрытую тапом по виджету рабочего стола, не закрываем:
      // человек пришёл сюда именно ради неё.
      _expandedPanels = {..._expandedPanels.intersection({WidgetPanels.pairWidget}), ...saved};
    });
  }

  /// Выбранный размер в карточке нового каталога, ключ — `widgetType`.
  /// По умолчанию 4×2: он есть у каждого виджета и лучше всех читается.
  final Map<String, int> _sizeChoice = {};

  // Скролл галереи + ключ карточки «Парный виджет» — чтобы прокрутить к ней
  // при открытии по тапу на виджет рабочего стола.
  final ScrollController _galleryScrollController = ScrollController();
  final GlobalKey _pairWidgetKey = GlobalKey();

  bool _canPinWidgets = false;
  // Счётчик дней: персонализация «наши фото» (фича за коины)
  // Цена — зеркало FEATURE_PRICES['days_widget_photos'] на сервере.
  static const int _daysPhotosPrice = 20;
  bool _daysPhotosEnabled = false;
  bool _daysPhotosBusy = false;
  String? _widgetTimerId;

  /// Живое фото, если стоит: превью парного виджета играет его кадры на моей
  /// половине. На iPhone это единственное место, где оно двигается.
  ({String path, WidgetAnimManifest manifest})? _liveSheet;

  Future<void> _loadLiveSheet() async {
    final sheet = await WidgetAnimService.instance.current();
    if (!mounted) return;
    setState(() => _liveSheet = sheet);
  }

  int? _memoriesCount;
  int? _drawingsCount;
  int? _missYouCount;
  /// uid → сколько раз скучал. Виджету «Скучаю» нужны оба числа по отдельности.
  Map<String, int> _missCounts = const {};
  StreamSubscription? _missYouSub;
  Timer? _loadPhotoDayDebounce;

  // Экран блокировки: настроение
  bool _lockScreenMoodEnabled = false;

  // Фото-сетка
  int _photoGridCount = 1; // МОЁ количество (для настройки)
  List<String> _photoGridPaths = []; // локальные пути МОИХ фото (для выбора)
  bool _isLoadingPhotoGrid = false;

  // Фото-виджет (личный) и Фото партнёра — две независимые карточки
  bool _savePhotoAsMemory = true;

  /// Подмешивать в «Фото партнёра» его снимки из заданий дня.
  bool _partnerTaskPhotos = false;

  List<int> _personalWidgetIds = [];
  List<int> _partnerWidgetIds = [];
  Map<int, String> _photoDayWidgetNames = const {};
  Map<int, String?> _photoDayWidgetOwnPhotoPaths = const {};
  // Per-widget кеш URL-ов (длина → счётчик в превью)
  Map<int, List<String>> _photoDayWidgetUrls = const {};
  // Per-widget настройки ротации (для подсказок в превью)
  Map<int, String> _photoDayWidgetRotationType = const {};
  Map<int, int> _photoDayWidgetRotationInterval = const {};

  int? _selectedPersonalWidgetId;
  int? _selectedPartnerWidgetId;

  String get _widgetTimerKey => 'widget_timer_id_${_pair.pairId}';

  /// Холсты пары для карточки «Рисунок на столе». Подгружаются один раз:
  /// каталог открывают, чтобы поставить виджет, а не смотреть галерею.
  List<CanvasMeta> _canvases = [];

  static const String _heartSvg =
      '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor"><path d="m11.645 20.91-.007-.003-.022-.012a15.247 15.247 0 0 1-.383-.218 25.18 25.18 0 0 1-4.244-3.17C4.688 15.36 2.25 12.174 2.25 8.25 2.25 5.322 4.714 3 7.688 3A5.5 5.5 0 0 1 12 5.052 5.5 5.5 0 0 1 16.313 3c2.973 0 5.437 2.322 5.437 5.25 0 3.925-2.438 7.111-4.739 9.256a25.175 25.175 0 0 1-4.244 3.17 15.247 15.247 0 0 1-.383.219l-.022.012-.007.004-.003.001a.752.752 0 0 1-.704 0l-.003-.001Z" /></svg>''';
  static const String _calendarSvg =
      '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor"><path fill-rule="evenodd" d="M6.75 2.25A.75.75 0 0 1 7.5 3v1.5h9V3A.75.75 0 0 1 18 3v1.5h.75a3 3 0 0 1 3 3v11.25a3 3 0 0 1-3 3H5.25a3 3 0 0 1-3-3V7.5a3 3 0 0 1 3-3H6V3a.75.75 0 0 1 .75-.75Zm13.5 9a1.5 1.5 0 0 0-1.5-1.5H5.25a1.5 1.5 0 0 0-1.5 1.5v7.5a1.5 1.5 0 0 0 1.5 1.5h13.5a1.5 1.5 0 0 0 1.5-1.5v-7.5Z" clip-rule="evenodd" /></svg>''';
  static const String _timerSvg =
      '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor"><path fill-rule="evenodd" d="M12 2.25c-5.385 0-9.75 4.365-9.75 9.75s4.365 9.75 9.75 9.75 9.75-4.365 9.75-9.75S17.385 2.25 12 2.25ZM12.75 6a.75.75 0 0 0-1.5 0v6c0 .414.336.75.75.75h4.5a.75.75 0 0 0 0-1.5h-3.75V6Z" clip-rule="evenodd" /></svg>''';
  static const String _photoSvg =
      '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor"><path fill-rule="evenodd" d="M1.5 6a2.25 2.25 0 0 1 2.25-2.25h16.5A2.25 2.25 0 0 1 22.5 6v12a2.25 2.25 0 0 1-2.25 2.25H3.75A2.25 2.25 0 0 1 1.5 18V6ZM3 16.06V18c0 .414.336.75.75.75h16.5A.75.75 0 0 0 21 18v-1.94l-2.69-2.689a1.5 1.5 0 0 0-2.12 0l-.88.879.97.97a.75.75 0 1 1-1.06 1.06l-5.16-5.159a1.5 1.5 0 0 0-2.12 0L3 16.061Zm10.125-7.81a1.125 1.125 0 1 1 2.25 0 1.125 1.125 0 0 1-2.25 0Z" clip-rule="evenodd" /></svg>''';
  static const String _moodSvg =
      '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor"><path fill-rule="evenodd" d="M12 2.25c-5.385 0-9.75 4.365-9.75 9.75s4.365 9.75 9.75 9.75 9.75-4.365 9.75-9.75S17.385 2.25 12 2.25Zm-2.625 6c-.54 0-.828.419-.936.634a1.96 1.96 0 0 0-.189.866c0 .298.059.605.189.866.108.215.395.634.936.634.54 0 .828-.419.936-.634.13-.26.189-.568.189-.866 0-.298-.059-.605-.189-.866-.108-.215-.395-.634-.936-.634Zm4.314.634c.108-.215.395-.634.936-.634.54 0 .828.419.936.634.13.26.189.568.189.866 0 .298-.059.605-.189.866-.108.215-.395.634-.936.634-.54 0-.828-.419-.936-.634a1.96 1.96 0 0 1-.189-.866c0-.298.059-.605.189-.866Zm-4.34 7.964a.75.75 0 0 1-1.061-1.06 5.236 5.236 0 0 1 3.73-1.538 5.236 5.236 0 0 1 3.695 1.538.75.75 0 1 1-1.061 1.06 3.736 3.736 0 0 0-2.639-1.098 3.736 3.736 0 0 0-2.664 1.098Z" clip-rule="evenodd" /></svg>''';
  static const String _statsSvg =
      '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor"><path fill-rule="evenodd" d="M3 6a3 3 0 0 1 3-3h12a3 3 0 0 1 3 3v12a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V6Zm4.5 7.5a.75.75 0 0 1 .75.75v2.25a.75.75 0 0 1-1.5 0v-2.25a.75.75 0 0 1 .75-.75Zm3.75-1.5a.75.75 0 0 0-1.5 0v4.5a.75.75 0 0 0 1.5 0V12Zm2.25-3a.75.75 0 0 1 .75.75v6.75a.75.75 0 0 1-1.5 0V9.75A.75.75 0 0 1 13.5 9Zm3.75-1.5a.75.75 0 0 0-1.5 0v9a.75.75 0 0 0 1.5 0v-9Z" clip-rule="evenodd" /></svg>''';

  // Геттер: выбранный таймер для виджета (любой, включая системный)
  TimerItem? get _widgetTimer {
    final timers = _timerService.timers;
    if (timers.isEmpty) return null;
    if (_widgetTimerId != null) {
      try {
        return timers.firstWhere((t) => t.id == _widgetTimerId);
      } catch (_) {}
    }
    // Приоритет: дефолтный таймер (в т.ч. системный — дата начала отношений)
    return _timerService.defaultTimer ?? timers.first;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pair.addListener(_onDataChanged);
    _ws.addListener(_onDataChanged);
    unawaited(_loadNote());
    unawaited(_loadDoing());
    unawaited(_loadDayCard());
    DayCardWidgetService.instance.changed.addListener(_loadDayCard);
    unawaited(_loadLiveSheet());
    // Холсты для карточки «Рисунок на столе»: заодно готовятся картинки для
    // виджета, чтобы он не встал пустым сразу после установки.
    unawaited(_loadCanvases());
    _timerService.addListener(_onDataChanged);
    _moodService.addListener(_onDataChanged);
    _mascotService.addListener(_onDataChanged);
    for (final p in _pair.partners) {
      _moodService.listenToPartner(p.uid);
    }
    // Превью «Огонёк пары» показывает реальную серию. Заодно форсим
    // пере-синхронизацию нативного виджета, чтобы на рабочем столе не висело
    // устаревшее значение.
    _mascotService.resyncStreakWidget();
    _loadAllInitialPrefs();
    _loadPanels();
    unawaited(_loadOnScreen());

    // Открыты по тапу на парный виджет → сразу разворачиваем его настройки.
    if (widget.openPairEditorOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPairEditor());
    }
  }

  /// Разворачивает карточку «Парный виджет» и прокручивает к ней.
  void _openPairEditor() {
    if (!mounted) return;
    setState(() => _expandedPanels.add(WidgetPanels.pairWidget));
    // Прокрутить можно только к собранной карточке: ждущие части — сразу.
    _landed = true;
    LateBuild.revealAll();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _pairWidgetKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
          alignment: 0.0,
        );
      }
    });
  }

  Future<void> _loadAllInitialPrefs() async {
    final hws = HomeWidgetService.instance;

    final pinSupportedFuture = _checkPinSupportSilent();
    final timerIdFuture = _loadWidgetTimerIdSilent();
    final lockScreenFuture = hws.getLockScreenMoodEnabled();
    final photoGridCount = _ws.myData?.photoGridCount ?? 1;
    final photoDaySaveFuture = hws.getPhotoDaySaveMemory(_pair.pairId);
    final photoDayWidgetsFuture = _loadPhotoDayWidgetsSilent();
    final statsFuture = _loadStatsSilent();
    final daysPhotosFuture = hws.isDaysCounterPhotosEnabled(groupId: _pair.pairId);
    final taskPhotosFuture = hws.getPartnerTaskPhotos();

    final results = await Future.wait([
      pinSupportedFuture,
      timerIdFuture,
      lockScreenFuture,
      photoDaySaveFuture,
      photoDayWidgetsFuture,
      statsFuture,
      daysPhotosFuture,
    ]);

    if (!mounted) return;

    final canPin = results[0] as bool;
    final timerId = results[1] as String?;
    final lockEnabled = results[2] as bool;
    final photoDaySave = results[3] as bool;
    final photoDayState = results[4] as Map<String, dynamic>;
    final statsState = results[5] as Map<String, dynamic>;
    final daysPhotos = results[6] as bool;
    final taskPhotos = await taskPhotosFuture;

    setState(() {
      _canPinWidgets = canPin;
      _widgetTimerId = timerId;
      _lockScreenMoodEnabled = lockEnabled;
      _savePhotoAsMemory = photoDaySave;
      _daysPhotosEnabled = daysPhotos;
      _partnerTaskPhotos = taskPhotos;
      _photoGridCount = photoGridCount;
      _personalWidgetIds = List<int>.from(photoDayState['personalIds'] ?? []);
      _partnerWidgetIds = List<int>.from(photoDayState['partnerIds'] ?? []);
      _photoDayWidgetNames = Map<int, String>.from(photoDayState['names'] ?? {});
      _photoDayWidgetOwnPhotoPaths = Map<int, String?>.from(photoDayState['ownPhotoPaths'] ?? {});
      _photoDayWidgetUrls = Map<int, List<String>>.from(photoDayState['urls'] ?? {});
      _photoDayWidgetRotationType = Map<int, String>.from(photoDayState['rotationType'] ?? {});
      _photoDayWidgetRotationInterval = Map<int, int>.from(photoDayState['rotationInterval'] ?? {});
      _selectedPersonalWidgetId = photoDayState['selectedPersonal'] as int?;
      _selectedPartnerWidgetId = photoDayState['selectedPartner'] as int?;
      _memoriesCount = statsState['memoriesCount'] as int?;
      _drawingsCount = statsState['drawingsCount'] as int?;
      _missYouCount = statsState['missYouCount'] as int?;
    });

    _startMissYouListener();

    // Post-setState async operations
    await MoodNotificationService.instance.init();
    if (lockEnabled) await _syncLockScreenMoodWidget(true);
  }

  void _startMissYouListener() {
    _missYouSub?.cancel();
    final groupId = _pair.pairId;
    if (groupId.isEmpty) return;
    // Live-счётчик «Я скучаю» (сумма по паре) из PB — чтения бесплатны.
    _missYouSub = MissYouRepository().watchCounts(groupId).listen((counts) {
      if (mounted) {
        setState(() {
          _missCounts = counts;
          _missYouCount = counts.values.fold<int>(0, (s, v) => s + v);
        });
        unawaited(_syncMissWidget());
      }
    });
  }

  Future<bool> _checkPinSupportSilent() async {
    // На iPhone программного «закрепить» не существует: виджеты добавляет сама
    // система с рабочего стола. Кнопка «Добавить на рабочий стол» там только
    // вводила в заблуждение — «через приложение не работает, только через
    // рабочий стол». Вместо неё карточка показывает, как добавить вручную
    // (ветка `Platform.isIOS` ниже), но `|| true` перекрывал ответ системы и
    // не давал этой подсказке появиться.
    if (!Platform.isAndroid) return false;
    try {
      final supported = await HomeWidget.isRequestPinWidgetSupported();
      // Часть лончеров Android отвечает false, хотя закрепление умеет, поэтому
      // здесь ответ системы не считаем окончательным.
      return (supported ?? false) || true;
    } catch (_) {
      return true;
    }
  }

  Future<String?> _loadWidgetTimerIdSilent() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_widgetTimerKey);
  }

  Future<Map<String, dynamic>> _loadStatsSilent() async {
    final groupId = _pair.pairId;
    if (groupId.isEmpty) {
      return {'memoriesCount': 0, 'drawingsCount': 0, 'missYouCount': 0};
    }

    final rec = await PbDataService().loadGroupById(groupId);
    final memoriesCount = (rec?.data['memories_count'] as num?)?.toInt() ?? 0;
    final drawingsCount = (rec?.data['drawings_count'] as num?)?.toInt() ?? 0;

    return {
      'memoriesCount': memoriesCount,
      'drawingsCount': drawingsCount,
      'missYouCount': null,
    };
  }

  Future<Map<String, dynamic>> _loadPhotoDayWidgetsSilent() async {
    final hws = HomeWidgetService.instance;
    final allIds = await hws.getPhotoDayWidgetIds();
    final rawPersonalIds = await hws.getSelfPhotoWidgetIds();
    final rawPartnerIds = await hws.getPartnerPhotoWidgetIds();
    final personalIds = <int>[];
    final partnerIds = <int>[];

    for (final id in rawPersonalIds) {
      final widgetGroupId = await hws.getPhotoDayWidgetGroupId(id);
      final isCurrentGroup = _pair.pairId.isEmpty
          ? (widgetGroupId == null || widgetGroupId.isEmpty || widgetGroupId == 'solo')
          : (widgetGroupId == _pair.pairId || widgetGroupId == null);
      if (isCurrentGroup) personalIds.add(id);
    }

    for (final id in rawPartnerIds) {
      final widgetGroupId = await hws.getPhotoDayWidgetGroupId(id);
      final isCurrentGroup = _pair.pairId.isEmpty
          ? (widgetGroupId == null || widgetGroupId.isEmpty || widgetGroupId == 'solo')
          : (widgetGroupId == _pair.pairId || widgetGroupId == null);
      if (isCurrentGroup) partnerIds.add(id);
    }

    final selectedPersonal = PhotoDayWidgetLogic.resolveSelectedWidgetId(
      personalIds,
      _selectedPersonalWidgetId,
    );
    final selectedPartner = PhotoDayWidgetLogic.resolveSelectedWidgetId(
      partnerIds,
      _selectedPartnerWidgetId,
    );

    final widgetNames = <int, String>{};
    final widgetOwnPhotoPaths = <int, String?>{};
    final widgetUrls = <int, List<String>>{};
    final widgetRotationType = <int, String>{};
    final widgetRotationInterval = <int, int>{};

    for (final widgetId in allIds) {
      widgetNames[widgetId] = (await hws.getPhotoDayWidgetName(widgetId)) ?? '';
      final widgetDisplay = await hws.getPhotoDayWidgetDisplay(widgetId);
      final widgetMode = await hws.getPhotoDayWidgetMode(
        widgetId,
        fallbackGroupId: _pair.pairId,
      );
      final preview = await hws.getPhotoDayWidgetPreview(widgetId);
      var customPath = await hws.getPhotoDayWidgetCustomPath(widgetId);
      if (customPath != null &&
          customPath.isNotEmpty &&
          !File(customPath).existsSync()) {
        customPath = null;
      }
      final urls = await hws.getPhotoDayWidgetUrls(widgetId);
      widgetUrls[widgetId] = urls;
      widgetRotationType[widgetId] = await hws.getPhotoDayWidgetRotationType(
        widgetId,
      );
      widgetRotationInterval[widgetId] = await hws
          .getPhotoDayWidgetRotationInterval(widgetId);

      final preferredOwnPath = _resolveWidgetPreviewPath(
        isPartner: widgetDisplay == 'partner',
        widgetUrls: urls,
        widgetPreviewPath: preview['path'],
      );

      final widgetState = PhotoDayWidgetLogic.resolveState(
        selectedWidgetId: widgetId,
        mode: widgetMode,
        display: widgetDisplay,
        widgetPreviewPath: preview['path'],
        widgetCustomPath: customPath,
        fallbackPartnerPhotoPath: _partnerSharedPreviewPath,
      );
      widgetOwnPhotoPaths[widgetId] =
           preferredOwnPath ?? widgetState.ownPhotoPath;
    }

    return {
      'personalIds': personalIds,
      'partnerIds': partnerIds,
      'names': widgetNames,
      'ownPhotoPaths': widgetOwnPhotoPaths,
      'urls': widgetUrls,
      'rotationType': widgetRotationType,
      'rotationInterval': widgetRotationInterval,
      'selectedPersonal': selectedPersonal,
      'selectedPartner': selectedPartner,
    };
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Пользователь вернулся из лончера (после добавления виджета на рабочий
    // стол) — обновляем список виджетов, чтобы новый виджет появился сразу.
    if (state == AppLifecycleState.resumed) {
      _loadPhotoDayWidgets();
      unawaited(_loadOnScreen());
    }
  }

  /// Поиск, фильтры и порядок над каталогом. Живут, пока открыт экран.
  CatalogQuery _catalogQuery = const CatalogQuery();

  /// Классы наших виджетов, что стоят на рабочем столе (только Android: на
  /// iPhone система отдаёт пустой список и при стоящем виджете).
  Set<String> _onScreen = const {};

  Future<void> _loadOnScreen() async {
    if (!Platform.isAndroid) return;
    try {
      final installed = await HomeWidget.getInstalledWidgets();
      final names = {
        for (final w in installed)
          if ((w.androidClassName ?? '').isNotEmpty) w.androidClassName!,
      };
      if (!mounted || setEquals(names, _onScreen)) return;
      setState(() => _onScreen = names);
    } catch (e) {
      debugPrint('WidgetScreen: не узнали, какие виджеты на столе — $e');
    }
  }

  void _loadStats() {
    _missYouSub?.cancel();
    final groupId = _pair.pairId;
    if (groupId.isEmpty) {
      if (mounted) {
        setState(() {
          _memoriesCount = 0;
          _drawingsCount = 0;
          _missYouCount = 0;
        });
      }
      return;
    }

    // Денормализованные счётчики из group-дока PB.
    PbDataService().loadGroupById(groupId).then((rec) {
      if (rec == null || !mounted) return;
      setState(() {
        _memoriesCount = (rec.data['memories_count'] as num?)?.toInt() ?? 0;
        _drawingsCount = (rec.data['drawings_count'] as num?)?.toInt() ?? 0;
      });
    });

    // Live-счётчик «Я скучаю» (сумма по паре) из PB.
    _missYouSub = MissYouRepository().watchCounts(groupId).listen((counts) {
      if (mounted) {
        setState(
          () => _missYouCount = counts.values.fold<int>(0, (s, v) => s + v),
        );
      }
    });
  }

  Future<void> _loadWidgetTimerId() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_widgetTimerKey);
    if (mounted) setState(() => _widgetTimerId = id);
  }

  Future<void> _loadPhotoDayPrefs() async {
    final hws = HomeWidgetService.instance;
    final save = await hws.getPhotoDaySaveMemory(_pair.pairId);
    final tasks = await hws.getPartnerTaskPhotos();

    if (mounted) {
      setState(() {
        _savePhotoAsMemory = save;
        _partnerTaskPhotos = tasks;
      });
    }
  }

  /// Включает снимки из заданий дня в «Фото партнёра» и сразу перерисовывает
  /// виджеты: иначе человек увидел бы их только через 15 минут.
  Future<void> _togglePartnerTaskPhotos(bool value) async {
    setState(() => _partnerTaskPhotos = value);
    final hws = HomeWidgetService.instance;
    await hws.setPartnerTaskPhotos(value);
    if (_pair.pairId.isEmpty) return;
    await hws.refreshPhotoOfDay(_pair.pairId);
    await _ws.syncNow();
  }

  Future<void> _loadPhotoDayWidgets() async {
    final hws = HomeWidgetService.instance;
    final allIds = await hws.getPhotoDayWidgetIds();
    final rawPersonalIds = await hws.getSelfPhotoWidgetIds();
    final rawPartnerIds = await hws.getPartnerPhotoWidgetIds();
    final personalIds = <int>[];
    final partnerIds = <int>[];

    for (final id in rawPersonalIds) {
      final widgetGroupId = await hws.getPhotoDayWidgetGroupId(id);
      final isCurrentGroup = _pair.pairId.isEmpty
          ? (widgetGroupId == null || widgetGroupId.isEmpty || widgetGroupId == 'solo')
          : (widgetGroupId == _pair.pairId || widgetGroupId == null);
      if (isCurrentGroup) personalIds.add(id);
    }

    for (final id in rawPartnerIds) {
      final widgetGroupId = await hws.getPhotoDayWidgetGroupId(id);
      final isCurrentGroup = _pair.pairId.isEmpty
          ? (widgetGroupId == null || widgetGroupId.isEmpty || widgetGroupId == 'solo')
          : (widgetGroupId == _pair.pairId || widgetGroupId == null);
      if (isCurrentGroup) partnerIds.add(id);
    }

    final selectedPersonal = PhotoDayWidgetLogic.resolveSelectedWidgetId(
      personalIds,
      _selectedPersonalWidgetId,
    );
    final selectedPartner = PhotoDayWidgetLogic.resolveSelectedWidgetId(
      partnerIds,
      _selectedPartnerWidgetId,
    );

    final widgetNames = <int, String>{};
    final widgetOwnPhotoPaths = <int, String?>{};
    final widgetUrls = <int, List<String>>{};
    final widgetRotationType = <int, String>{};
    final widgetRotationInterval = <int, int>{};

    for (final widgetId in allIds) {
      widgetNames[widgetId] = (await hws.getPhotoDayWidgetName(widgetId)) ?? '';
      final widgetDisplay = await hws.getPhotoDayWidgetDisplay(widgetId);
      final widgetMode = await hws.getPhotoDayWidgetMode(
        widgetId,
        fallbackGroupId: _pair.pairId,
      );
      final preview = await hws.getPhotoDayWidgetPreview(widgetId);
      var customPath = await hws.getPhotoDayWidgetCustomPath(widgetId);
      if (customPath != null &&
          customPath.isNotEmpty &&
          !File(customPath).existsSync()) {
        customPath = null;
      }
      final urls = await hws.getPhotoDayWidgetUrls(widgetId);
      widgetUrls[widgetId] = urls;
      widgetRotationType[widgetId] = await hws.getPhotoDayWidgetRotationType(
        widgetId,
      );
      widgetRotationInterval[widgetId] = await hws
          .getPhotoDayWidgetRotationInterval(widgetId);

      // Превью: для личного виджета сначала свои URL, для партнёрского —
      // фото партнёра из Firestore, чтобы карточка сразу показывала именно его.
      final preferredOwnPath = _resolveWidgetPreviewPath(
        isPartner: widgetDisplay == 'partner',
        widgetUrls: urls,
        widgetPreviewPath: preview['path'],
      );

      // myPhotoUrl (Firestore) используется только если у виджета есть
      // собственные URL — иначе новый виджет копировал бы превью уже
      // настроенного виджета.
      final widgetState = PhotoDayWidgetLogic.resolveState(
        selectedWidgetId: widgetId,
        mode: widgetMode,
        display: widgetDisplay,
        widgetPreviewPath: preview['path'],
        widgetCustomPath: customPath,
        fallbackPartnerPhotoPath: _partnerSharedPreviewPath,
      );
      widgetOwnPhotoPaths[widgetId] =
           preferredOwnPath ?? widgetState.ownPhotoPath;
    }

    if (!mounted) return;
    setState(() {
      _personalWidgetIds = personalIds;
      _partnerWidgetIds = partnerIds;
      _photoDayWidgetNames = widgetNames;
      _photoDayWidgetOwnPhotoPaths = widgetOwnPhotoPaths;
      _photoDayWidgetUrls = widgetUrls;
      _photoDayWidgetRotationType = widgetRotationType;
      _photoDayWidgetRotationInterval = widgetRotationInterval;
      _selectedPersonalWidgetId = selectedPersonal;
      _selectedPartnerWidgetId = selectedPartner;
    });
  }

  Future<void> _selectPhotoDayWidget(int widgetId) async {
    final hws = HomeWidgetService.instance;
    final kind = await hws.getPhotoDayWidgetKind(widgetId);
    if (!mounted) return;
    setState(() {
      if (kind == 'partner') {
        _selectedPartnerWidgetId = widgetId;
      } else {
        _selectedPersonalWidgetId = widgetId;
      }
    });
  }

  Future<void> _toggleSavePhotoAsMemory(bool value) async {
    final hws = HomeWidgetService.instance;
    await hws.setPhotoDaySaveMemory(_pair.pairId, value);
    if (mounted) setState(() => _savePhotoAsMemory = value);
  }

  String? get _partnerSharedPreviewPath {
    final partnerUrls =
        _ws.firstPartnerData?.photoForPartnerUrls ?? const <String>[];
    if (partnerUrls.isNotEmpty) return partnerUrls.first;

    final singleUrl = _ws.firstPartnerData?.photoForPartnerUrl;
    if (singleUrl != null && singleUrl.isNotEmpty) return singleUrl;

    return null;
  }

  String? _resolveWidgetPreviewPath({
    required bool isPartner,
    required List<String> widgetUrls,
    required String? widgetPreviewPath,
  }) {
    if (isPartner) {
      return _partnerSharedPreviewPath ?? widgetPreviewPath;
    }

    if (widgetUrls.isNotEmpty) return widgetUrls.first;
    return widgetPreviewPath;
  }


  Future<void> _toggleLockScreenMood(bool value) async {
    final hws = HomeWidgetService.instance;
    await hws.setLockScreenMoodEnabled(value);
    if (mounted) setState(() => _lockScreenMoodEnabled = value);
    await _syncLockScreenMoodWidget(value);
  }

  Future<void> _syncLockScreenMoodWidget(bool enabled) async {
    final hws = HomeWidgetService.instance;
    final mns = MoodNotificationService.instance;

    if (!_pair.isPaired) {
      await mns.hide();
      return;
    }

    final today = DateTime.now();
    final myEntries = _moodService.myEntriesForDay(today);
    final myEntry = myEntries.isNotEmpty ? myEntries.first : null;
    final partnerUid = _pair.partners.isNotEmpty
        ? _pair.partners.first.uid
        : '';
    final partnerEntries = partnerUid.isNotEmpty
        ? _moodService.partnerEntriesForDay(partnerUid, today)
        : <MoodEntry>[];
    final partnerEntry = partnerEntries.isNotEmpty
        ? partnerEntries.first
        : null;
    final myName = _ws.myData?.displayName ?? '';
    final partnerName = _pair.partnerDisplayName;

    // iOS: HomeWidget (LockScreenMoodWidgetProvider)
    await hws.syncLockScreenMood(
      enabled: enabled,
      moodEmojiAssetPath: myEntry?.imagePath ?? '',
      moodLabel: myEntry?.labelFor(MoodGenders.mine) ?? '',
      userName: myName,
      partnerMoodEmojiAssetPath: partnerEntry?.imagePath ?? '',
      partnerMoodLabel: partnerEntry?.labelFor(_partnerGender) ?? '',
      partnerUserName: partnerName,
    );

    // Android: постоянное уведомление на шторке / экране блокировки
    if (enabled) {
      await mns.show(
        myMood: myEntry?.labelFor(MoodGenders.mine) ?? '',
        myName: myName,
        partnerMood: partnerEntry?.labelFor(_partnerGender) ?? '',
        partnerName: partnerName,
      );
    } else {
      await mns.hide();
    }
  }

  Future<void> _showPhotoDayPhotoSourcePicker(int widgetId) async {
    await _selectPhotoDayWidget(widgetId);
    if (!mounted) return;

    final hws = HomeWidgetService.instance;

    // Каждый виджет редактирует ТОЛЬКО свои фото (per-widgetId).
    // Новый виджет открывается с пустым редактором — фото Firestore других
    // виджетов сюда не подставляются, чтобы каждый экземпляр был уникальным.
    final List<String> initialPaths = await hws.getPhotoDayWidgetUrls(widgetId);

    final initialRotationType = await hws.getPhotoDayWidgetRotationType(
      widgetId,
    );
    final initialRotationInterval = await hws.getPhotoDayWidgetRotationInterval(
      widgetId,
    );

    if (!mounted) return;
    showModalSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // Высоту редактор держит сам перетаскиванием.
      topGap: 0,
      builder: (ctx) => PhotoDayCarouselEditor(
        theme: _t,
        initialPaths: initialPaths,
        initialRotationType: initialRotationType,
        initialRotationInterval: initialRotationInterval,
        onPickFromMemories: _pair.pairId.isNotEmpty
            ? (maxCount) => MemoryPhotoPicker.show(
                  ctx,
                  groupId: _pair.pairId,
                  theme: _t,
                  maxCount: maxCount,
                  alreadySelected: initialPaths,
                )
            : null,
        onSave:
            ({
              required paths,
              required rotationType,
              required rotationInterval,
            }) async {
              await _saveCarouselForWidget(
                widgetId: widgetId,
                paths: paths,
                rotationType: rotationType,
                rotationInterval: rotationInterval,
              );
            },
      ),
    );
  }

  Future<void> _showPhotoForPartnerSourcePicker() async {
    if (_pair.pairId.isEmpty) return;

    final initialPaths =
        _ws.myData?.photoForPartnerUrls ?? const <String>[];

    if (!mounted) return;
    showModalSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      topGap: 0,
      builder: (ctx) => PhotoDayCarouselEditor(
        theme: _t,
        initialPaths: initialPaths,
        initialRotationType: 'none',
        initialRotationInterval: 60,
        onPickFromMemories: (maxCount) => MemoryPhotoPicker.show(
          ctx,
          groupId: _pair.pairId,
          theme: _t,
          maxCount: maxCount,
          alreadySelected: initialPaths,
        ),
        onSave:
            ({
              required paths,
              required rotationType,
              required rotationInterval,
            }) async {
              await _savePhotosForPartner(paths);
            },
      ),
    );
  }

  Future<void> _saveCarouselForWidget({
    required int widgetId,
    required List<String> paths,
    required String rotationType,
    required int rotationInterval,
  }) async {
    final hws = HomeWidgetService.instance;
    final fb = MediaService();

    List<String> uploadedUrls = [];

    // Upload local files, keep remote urls (http/https, gs:// or sb://)
    for (int i = 0; i < paths.length; i++) {
      final path = paths[i];
      if (path.startsWith('http') ||
          path.startsWith('gs://') ||
          path.startsWith('sb://') ||
          path.startsWith('pb://')) {
        // Уже загруженный URL (в т.ч. pb:// — фото «из ленты») — переиспользуем,
        // НЕ пытаемся грузить как локальный файл (File(pb://) не существует).
        uploadedUrls.add(path);
      } else {
        try {
          final uid = PocketBaseService().userId ?? '';
          final ts = DateTime.now().millisecondsSinceEpoch;
          // Когда pairId пустой (соло-режим), используем uid как папку.
          // Путь с пустым сегментом (widget//uid.jpg) сервер не принимает.
          final folder = _pair.pairId.isNotEmpty ? _pair.pairId : uid;

          if (_savePhotoAsMemory && _pair.pairId.isNotEmpty) {
            final destination = 'memories/$folder/photo_day_$ts.jpg';
            final uploadedUrl = await fb.uploadFile(path, destination);
            if (uploadedUrl != null) {
              final me = PbAuthService().currentProfile();
              await MemoryRepository().add(
                groupId: _pair.pairId,
                authorName: (me?['displayName'] as String?) ?? '',
                authorAvatar: (me?['avatarUrl'] as String?) ?? '',
                type: MemoryType.photo,
                imageUrl: uploadedUrl,
                caption: LocaleService.current.setAsPhotoOfDay,
              );
              uploadedUrls.add(uploadedUrl);
            }
          } else {
            final uploadedUrl = await fb.uploadFile(
              path,
              'widget/$folder/${uid}_$ts.jpg',
            );
            if (uploadedUrl != null) uploadedUrls.add(uploadedUrl);
          }
        } catch (e) {
          debugPrint('Failed to upload photo for carousel: $e');
        }
      }
    }

    // Per-widget URL-набор: каждый экземпляр виджета держит СВОИ фото.
    await hws.setPhotoDayWidgetUrls(widgetId, uploadedUrls);

    // Личный фото-виджет — всегда custom (без режима «случайное из воспоминаний»).
    await hws.setPhotoDayWidgetMode(widgetId, 'custom');
    await hws.setPhotoDayWidgetRotationType(widgetId, rotationType);
    await hws.setPhotoDayWidgetRotationInterval(widgetId, rotationInterval);

    // Provide the first local path for backward compatibility preview logic
    if (paths.isNotEmpty) {
      await hws.setPhotoDayWidgetCustomPath(widgetId, paths.first);
    }

    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();

    // Набор уже сохранён — дальше идёт наполнение самого виджета: скачать
    // каждый снимок, ужать, положить в контейнер. Восемь фото по мобильной
    // сети — это минуты, и всё это время лист держал человека спиннером
    // («после добавления фото бесконечная загрузка», 04.09.2026). Ждём
    // недолго и отпускаем: обновление доделает себя само, а следующий заход
    // на экран покажет результат.
    try {
      await hws
          .refreshPhotoOfDay(_pair.pairId, widgetId: widgetId)
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      debugPrint('_saveCarouselForWidget: виджет наполнится в фоне');
    }
    await _loadPhotoDayWidgets();
  }

  Future<void> _savePhotosForPartner(List<String> paths) async {
    final fb = MediaService();
    final uid = PocketBaseService().userId ?? '';
    final groupId = _pair.pairId;
    if (uid.isEmpty || groupId.isEmpty) return;

    final uploadedUrls = <String>[];

    for (final path in paths) {
      if (path.startsWith('http') ||
          path.startsWith('gs://') ||
          path.startsWith('sb://') ||
          path.startsWith('pb://')) {
        uploadedUrls.add(path);
        continue;
      }

      try {
        final ts = DateTime.now().millisecondsSinceEpoch;
        final uploadedUrl = await fb.uploadFile(
          path,
          'widget/$groupId/${uid}_partner_$ts.jpg',
        );
        if (uploadedUrl != null) {
          uploadedUrls.add(uploadedUrl);
        }
      } catch (e) {
        debugPrint('Failed to upload photo for partner widget: $e');
      }
    }

    await _ws.updatePhotoForPartnerCarousel(uploadedUrls);
    // Не вызываем refreshPhotoOfDay здесь: виджет «Фото партнёра» на ЭТОМ устройстве
    // показывает фото ПАРТНЁРА, а не мои. Устройство партнёра обновится само через
    // Firestore-листенер, когда получит изменение моего документа.
    await _loadPhotoDayWidgets();
  }

  Future<void> _clearPhotosForPartner() async {
    await _ws.clearPhotoForPartner();
    await _loadPhotoDayWidgets();
    if (!mounted) return;
    _liveSnack(LocaleService.current.photosForPartnerRemoved);
  }

  Future<void> _renamePhotoDayWidget(int widgetId, String nextName) async {
    final trimmedName = nextName.trim();
    await HomeWidgetService.instance.setPhotoDayWidgetName(
      widgetId,
      trimmedName,
    );
    if (!mounted) return;
    setState(() {
      _photoDayWidgetNames = Map<int, String>.from(_photoDayWidgetNames)
        ..[widgetId] = trimmedName;
    });
  }

  void _showPhotoDayWidgetNameEditor(int widgetId, int index) {
    _showTextEditor(
      title: _s.edit,
      hint: _s.name,
      initial: _photoDayWidgetNames[widgetId]?.trim().isNotEmpty == true
          ? _photoDayWidgetNames[widgetId]!
          : _s.widgetSlotTitle(index),
      maxLength: 40,
      onSave: (value) => _renamePhotoDayWidget(widgetId, value),
    );
  }

  Future<void> _selectWidgetTimer(TimerItem timer) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_widgetTimerKey, timer.id);
    if (mounted) setState(() => _widgetTimerId = timer.id);
    await HomeWidgetService.instance.syncTimer(timer, groupId: _pair.pairId);
  }

  Future<void> _pinWidget(String qualifiedName, {String? widgetType}) async {
    debugPrint(
      '_pinWidget called: qualifiedName=$qualifiedName, widgetType=$widgetType',
    );
    try {
      final className = qualifiedName.split('.').last;
      debugPrint('_pinWidget: requesting pin for className=$className');

      // Палитру пишем до установки: виджет должен встать на стол уже в цветах
      // активной темы, а не в запасных из хендофа.
      await WidgetThemeSync.save(_cs);

      // Photo day self: works for both solo and paired modes
      if (widgetType == 'photo_day_self') {
        await HomeWidgetService.instance.enqueuePhotoDayWidgetConfig(
          groupId: _pair.pairId,
          // Личный фото-виджет всегда работает с собственными фото пользователя.
          mode: 'custom',
          kind: 'self',
        );
      } else if (widgetType == 'photo_day_partner' && _pair.pairId.isNotEmpty) {
        // Partner photo widget requires a group (partner)
        await HomeWidgetService.instance.enqueuePhotoDayWidgetConfig(
          groupId: _pair.pairId,
          mode: 'random',
          kind: 'partner',
        );
      }

      // Save next_bind_group so Kotlin picks it up on first onUpdate.
      // 'streak' uses global keys (not per-group binding) — skip it, otherwise
      // the default switch branch would wrongly hijack the timer binding.
      if (widgetType != null &&
          !widgetType.startsWith('photo_day') &&
          widgetType != 'streak') {
        final realType = widgetType;
        final bindTypeKey = switch (realType) {
          // Оба оформления заметки — один и тот же виджет, отличается только
          // стиль: он и уходит отдельным ключом.
          'note' || 'note_paper' => 'note',
          'petal_timer' => 'petal_timer',
          'days_counter' => 'days_counter',
          'mood' => 'mood',
          'stats' || 'relationship_stats' => 'stats',
          // Новый каталог: Kotlin ждёт together_/miss_. Без этих веток
          // привязка уходила в timer_next_bind_group и перехватывала группу
          // у виджета «Таймер», а сами новые виджеты оставались без группы.
          'together' => 'together',
          'miss' => 'miss',
          'year_ring' => 'year_ring',
          'mascot' => 'mascot',
          'canvas' => 'canvas',
          'year_grid' => 'year_grid',
          'map' => 'map',
          'doing' => 'doing',
          'daycard' => 'daycard',
          // Парный виджет тоже помнит свою связь: до 04.09.2026 он один на все
          // пары показывал ту, что открыта в приложении последней. Ключ зовётся
          // по ТИПУ виджета (`pair_next_bind_group`) — его и ищет
          // WidgetGroupHelper, — а сами данные лежат под `love_<пара>_<поле>`.
          'pair' => 'pair',
          _ => 'timer', // 'timer' and others
        };
        await HomeWidget.saveWidgetData<String>(
          '${bindTypeKey}_next_bind_group',
          _pair.pairId,
        );
        if (bindTypeKey == 'note') {
          await HomeWidget.saveWidgetData<String>(
            'note_next_style',
            realType == 'note_paper' ? 'paper' : 'm3',
          );
        }
      }

      // Сколько таких виджетов на столе до просьбы: ответ лончера ничего не
      // значит, итог видно только по самому столу (watchWidgetPin).
      final before = await installedWidgetCount(className);
      // Слушать начинаем ДО просьбы: окно системы открывается сразу, и
      // начатое позже наблюдение приняло бы раздумья человека за молчание.
      final watch = watchWidgetPin(
        count: () => installedWidgetCount(className),
        before: before,
      );
      await HomeWidget.requestPinWidget(
        name: className,
        androidName: className,
      );
      debugPrint('_pinWidget: requestPinWidget completed successfully');
      // Привязываем виджет к текущей группе и СРАЗУ синхронизируем данные
      // For solo mode, we still sync with empty groupId
      if (widgetType != null) {
        final realType = widgetType.startsWith('photo_day')
            ? 'photo_day'
            : widgetType;
        await HomeWidgetService.instance.bindWidgetToGroup(
          realType,
          _pair.pairId,
        );
        // Немедленно записать актуальные данные в виджет
        await _syncWidgetDataAfterPin(widgetType);
        if (widgetType.startsWith('photo_day')) {
          await _loadPhotoDayWidgets();
        }
      }
      final outcome = await watch;
      if (outcome == WidgetPinOutcome.placed) {
        unawaited(LevelService.instance.award(XpAction.setWidget));
        // Шаг «поставить виджет» в списке первых действий закрывается отсюда:
        // записи widget_data заводятся при любой синхронизации и о рабочем
        // столе ничего не говорят.
        unawaited(UiPrefs.markWidgetPinned());
        if (widgetType != null && widgetType.startsWith('photo_day')) {
          await _loadPhotoDayWidgets();
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(LocaleService.current.widgetAddedToHome),
              backgroundColor: Colors.green.shade400,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } else if (outcome == WidgetPinOutcome.silent && mounted) {
        // Лончер промолчал (чаще всего Xiaomi без разрешения «Ярлыки на
        // рабочем столе»): говорим, как поставить виджет руками.
        await showWidgetPinHelp(context);
      }
    } catch (e, stack) {
      debugPrint('Pin widget failed: $e');
      debugPrint('Pin widget stack: $stack');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(LocaleService.current.failedAddWidget('$e')),
            backgroundColor: Colors.red.shade400,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  /// Сразу после пина записывает данные текущей группы в виджет.
  Future<void> _syncWidgetDataAfterPin(String widgetType) async {
    final hws = HomeWidgetService.instance;
    switch (widgetType) {
      case 'daycard':
        await DayCardWidgetService.instance.sync(_pair.pairId, force: true);
      case 'doing':
        // Обе половины и кадры занятий — сразу, иначе свежий виджет стоит
        // пустыми комнатками до следующей общей синхронизации.
        await DoingService.instance.sync(_pair.pairId);
      case 'days_counter':
        // Используем тот же алгоритм выбора таймера, что и Timer-виджет,
        // чтобы Days Counter всегда показывал дни того же таймера.
        final activeTimer = await hws.resolveActiveTimerPublic(
          _timerService.timers,
          _pair.pairId,
        );
        final timer = activeTimer ??
            _timerService.systemTimer ??
            _timerService.defaultTimer;
        final counter = counterStart(
          chosen: timer,
          systemTimer: _timerService.systemTimer,
          groupStart: _pair.startDate,
          anniversary: _pair.anniversaryDate,
        );
        final start = counter.start;
        final emoji = timer?.emoji ?? _pair.relationshipEmoji;
        final days = counter.days;
        final startLabel = start != null
            ? '${start.day.toString().padLeft(2, '0')}.${start.month.toString().padLeft(2, '0')}.${start.year}'
            : '';
        final names = _pair.partnerName.isNotEmpty ? _pair.partnerName : '';
        await hws.syncDaysCounter(
          groupId: _pair.pairId,
          daysCount: days,
          coupleNames: names,
          emoji: emoji,
          startDate: startLabel,
          start: start,
          pauses: counter.pauses,
          myGender: widget.userData.gender?.name ?? '',
          partnerGender: _ws.firstPartnerData?.gender ?? '',
        );
        break;
      case 'miss':
        await _syncMissWidget();
        break;
      case 'together':
        // Дни — из активного таймера, как и у остальных счётчиков.
        final counter = counterStart(
          chosen: _timerService.defaultTimer ?? _timerService.systemTimer,
          systemTimer: _timerService.systemTimer,
          groupStart: _pair.startDate,
          anniversary: _pair.anniversaryDate,
        );
        final start = counter.start;
        final days = counter.days;
        final startLabel = start == null ? '' : widgetSinceLong(start);
        final myName = widget.userData.displayName.trim();
        final partnerName = _pair.partnerDisplayName.trim();
        final anniversary = start == null ? '' : widgetDateShort(start);
        await hws.syncTogether(
          groupId: _pair.pairId,
          days: days,
          startDate: startLabel,
          start: start,
          pauses: counter.pauses,
          myInitial: myName.isEmpty ? '' : myName.characters.first.toUpperCase(),
          partnerInitial:
              partnerName.isEmpty ? '' : partnerName.characters.first.toUpperCase(),
          names: [myName, partnerName].where((n) => n.isNotEmpty).join(' + '),
          anniversary: anniversary,
          myAvatarUrl: widget.userData.avatarUrl,
          partnerAvatarUrl: _pair.partnerAvatarUrl,
        );
        break;
      case 'timer':
      case 'petal_timer':
        final timer = _widgetTimer;
        if (timer != null) await hws.syncTimer(timer, groupId: _pair.pairId);
        break;
      case 'photo_day_self':
      case 'photo_day_partner':
      case 'photo_day':
        // Ждём, пока система зарегистрирует новый виджет (requestPinWidget возвращает
        // управление сразу, а ID появляется только когда пользователь бросает виджет
        // на рабочий стол). Без задержки новый виджет ещё не виден в getPhotoDayWidgetIds.
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        final ids = await hws.getPhotoDayWidgetIds();
        // Передаём kind явно, чтобы не было race condition когда Kotlin ещё
        // не записал kind='partner' в SharedPreferences через assignConfig().
        final partnerIds = (await hws.getPartnerPhotoWidgetIds()).toSet();
        for (final widgetId in ids) {
          final widgetGroupId = await hws.getPhotoDayWidgetGroupId(widgetId);
          // For solo mode, sync widgets without group or with empty group
          final shouldSync = _pair.pairId.isEmpty
              ? (widgetGroupId == null || widgetGroupId.isEmpty)
              : (widgetGroupId == _pair.pairId || widgetGroupId == null);
          if (shouldSync) {
            await hws.refreshPhotoOfDay(
              _pair.pairId,
              widgetId: widgetId,
              overrideKind: partnerIds.contains(widgetId) ? 'partner' : null,
            );
          }
        }
        if (ids.isEmpty) {
          await hws.refreshPhotoOfDay(_pair.pairId);
        }
        break;
      case 'photo_grid':
        // Photo grid requires a group (partner), skip for solo mode
        if (_pair.pairId.isNotEmpty) {
          await hws.refreshPhotoGrid(_pair.pairId);
        }
        break;
      case 'mood_tiles':
        await _syncMoodTilesWidget();
        break;
      case 'countdown':
        await _syncCountdownWidget();
        break;
      case 'pair':
        // Парный виджет синхронизируется WidgetService
        break;
      case 'mood':
        // Ждём, пока система зарегистрирует новый виджет перед синхронизацией.
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        // Синхронизируем из Mood Calendar за сегодня
        {
          final today = DateTime.now();
          final myEntries = _moodService.myEntriesForDay(today);
          final myEntry = myEntries.isNotEmpty ? myEntries.first : null;
          final partnerUid = _pair.partners.isNotEmpty
              ? _pair.partners.first.uid
              : '';
          final partnerEntries = partnerUid.isNotEmpty
              ? _moodService.partnerEntriesForDay(partnerUid, today)
              : <MoodEntry>[];
          final partnerEntry = partnerEntries.isNotEmpty
              ? partnerEntries.first
              : null;
          // Записи за сегодня главнее, иначе последнее известное настроение из
          // widget_data — то же правило, что на главном экране; см.
          // moodHalfPayload.
          final mine = moodHalfPayload(
            entry: myEntry,
            widgetMoodEmoji: _ws.myData?.moodEmoji ?? '',
            widgetMoodLabel: _ws.myData?.moodLabel ?? '',
            gender: widget.userData.gender?.name ?? '',
          );
          final theirs = moodHalfPayload(
            entry: partnerEntry,
            widgetMoodEmoji: _ws.firstPartnerData?.moodEmoji ?? '',
            widgetMoodLabel: _ws.firstPartnerData?.moodLabel ?? '',
            gender: _ws.firstPartnerData?.gender ?? '',
          );
          await hws.syncMood(
            groupId: _pair.pairId,
            moodEmojiAssetPath: mine.imagePath,
            moodLabel: mine.label,
            moodScore: mine.score,
            moodColor: mine.colorHex,
            userName: _ws.myData?.displayName ?? '',
            partnerMoodEmojiAssetPath: theirs.imagePath,
            partnerMoodLabel: theirs.label,
            partnerMoodColor: theirs.colorHex,
            partnerMoodScore: theirs.score,
            partnerUserName: _pair.partnerName,
            noMoodText: _s.noMoodRecorded,
            nameFallbackMe: _s.me,
            nameFallbackPartner: _s.partner,
            ratingPrefix: _s.moodScorePrefix,
          );
        }
        break;
      case 'relationship_stats':
        // «Дни вместе» — как Days Counter: свой основной таймер как есть,
        // иначе начало отношений общим правилом (не день коннекта).
        await hws.syncRelationshipStats(
          groupId: _pair.pairId,
          daysTogether: _relationshipStatsDays(),
          memoriesCount: _memoriesCount ?? 0,
          drawingsCount: _drawingsCount ?? 0,
          missYouCount: _missYouCount ?? 0,
          daysLabel: LocaleService.current.daysTogetherStat,
          memoriesLabel: LocaleService.current.memoriesStat,
          drawingsLabel: LocaleService.current.drawingsStat,
          missYouLabel: LocaleService.current.missYousStat,
        );
        break;
      case 'map':
        // Картинка нарисуется, когда виджет встанет на стол: лончер разбудит
        // Dart. Здесь — имена, аватарки и тема для фоновой отрисовки.
        await PairMapWidgetService.instance.refreshFromApp(
          groupId: _pair.pairId,
          myUid: widget.userData.uid,
          partnerUid: _pair.partnerUid,
          myName: widget.userData.displayName,
          partnerName: _pair.partnerDisplayName,
          myAvatarUrl: widget.userData.avatarUrl,
          partnerAvatarUrl: _pair.partnerAvatarUrl,
          theme: _t,
        );
        break;
      case 'year_ring':
      case 'year_grid':
        await _syncYearWidgets();
        break;
      case 'mascot':
        // Кадры режет сервис маскота: у него и персонаж, и серия, и окно сна.
        widget.mascotService.resyncStreakWidget();
        break;
      case 'canvas':
        await _syncCanvasWidget();
        break;
    }
  }

  /// Данные «Кольца года» и «Календаря лет».
  ///
  /// Дата начала — от основного таймера, как у остальных счётчиков: системный
  /// таймер держит дату регистрации пары и дал бы почти нулевой стаж.
  Future<void> _syncYearWidgets() async {
    final start = _togetherStart();
    await HomeWidgetService.instance.syncYearWidgets(
      groupId: _pair.pairId,
      start: start,
      pauses: _togetherPauses(),
      memoriesCount: _memoriesCount ?? 0,
      startDateLabel: start == null ? '' : _s.tgYearSince(_formatDate(start)),
    );
  }

  @override
  void didUpdateWidget(WidgetScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pairData.pairId != widget.pairData.pairId) {
      // Сменилась группа — загружаем выбор таймера для новой группы
      _loadWidgetTimerId();
      _loadStats();
      _loadPhotoDayPrefs();
      _loadPhotoDayWidgets();
    }
    // Тап по парному виджету, когда вкладка «Виджеты» уже открыта (initState
    // не пересоздаётся) — ловим переход флага false→true.
    if (!oldWidget.openPairEditorOnStart && widget.openPairEditorOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPairEditor());
    }
  }

  @override
  void dispose() {
    DayCardWidgetService.instance.changed.removeListener(_loadDayCard);
    _rewardedAd.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _missYouSub?.cancel();
    _loadPhotoDayDebounce?.cancel();
    _pair.removeListener(_onDataChanged);
    _ws.removeListener(_onDataChanged);
    _timerService.removeListener(_onDataChanged);
    _moodService.removeListener(_onDataChanged);
    _mascotService.removeListener(_onDataChanged);
    _galleryScrollController.dispose();
    super.dispose();
  }

  void _onDataChanged() {
    if (mounted) setState(() {});
    // Обновляем уведомление при изменении настроения
    if (_lockScreenMoodEnabled) {
      _syncLockScreenMoodWidget(true);
    }
    // Если изменились фото-сетки партнёра — обновляем нативный виджет
    final partnerGridUrls = _ws.firstPartnerData?.photoGridUrls ?? [];
    if (partnerGridUrls.isNotEmpty && _pair.pairId.isNotEmpty) {
      HomeWidgetService.instance.refreshPhotoGrid(_pair.pairId);
    }
    if (_pair.pairId.isNotEmpty) {
      _loadPhotoDayDebounce?.cancel();
      _loadPhotoDayDebounce = Timer(
        const Duration(milliseconds: 500),
        _loadPhotoDayWidgets,
      );
    }
  }

  // ════════════════════════════════════════════════════════════════════════════
  // BUILD
  // ════════════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _t.bgImageUrl != null
            ? StorageImage(
                imageUrl: _t.bgImageUrl!,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                placeholder: (_, __) => DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: _t.bgGradient,
                    ),
                  ),
                ),
                errorWidget: (_, __, ___) => DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: _t.bgGradient,
                    ),
                  ),
                ),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: _t.bgGradient,
                  ),
                ),
              ),
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: SingleChildScrollView(
                  controller: _galleryScrollController,
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                      20, 8, 20, 120 + MediaQuery.of(context).padding.bottom),
                  child: Column(
                    children: [
                      // ── Виджетов нет у системы, а не у нас ──
                      _buildIosWidgetsUnavailable(),
                      // ── Открытки ──
                      _buildPostcardBanner(),
                      const SizedBox(height: 16),
                      // ── Цвет всех виджетов ──
                      LateBuild(builder: (_) => WidgetColorPicker(scheme: _cs, onChanged: _setWidgetColor)),
                      const SizedBox(height: 16),
                      // ── Галерея виджетов рабочего стола ──
                      LateBuild(builder: (_) => _buildWidgetGallery()),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Полоса для iPhone на iOS 15 и 16: у них расширения виджетов нет вовсе.
  ///
  /// Оно собрано с минимальной версией 17 — ветку `if #available` внутри
  /// `WidgetBundle` держать нельзя, она роняет расширение целиком и уносит из
  /// галереи ВСЕ виджеты (разбор 17.08.2026). На старых системах человек
  /// открывает каталог, ставит виджет по инструкции и не находит Togetherly в
  /// системном списке: «с обновлением виджет пропал» (iPhone 7 Plus,
  /// 19.08.2026). Пусть каталог скажет это сам, а не оставляет искать поломку
  /// в своём телефоне.
  Widget _buildIosWidgetsUnavailable() {
    if (!Platform.isIOS ||
        iosWidgetsSupported(Platform.operatingSystemVersion)) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cs.secondaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded,
              size: 20, color: _cs.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _s.iosWidgetsNeedIos17,
              style: AppFonts.onest(
                size: 13,
                height: 1.35,
                color: _cs.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // HEADER
  // ════════════════════════════════════════════════════════════════════════════

  /// Шапка каталога.
  ///
  /// Раньше это была строка ростом с четверть экрана: квадрат-иконка,
  /// «Виджеты» кеглем 30 и рядом текстовая кнопка «Сбросить» такого же веса,
  /// как заголовок. Сброс стирает всё содержимое виджета — действие редкое и
  /// необратимое, кричать ему незачем, поэтому оно ушло в иконку с подсказкой.
  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 12, 4),
      child: Row(
        children: [
          Text(
            _s.widgetsTitle,
            style: TextStyle(
              fontFamily: 'Unbounded',
              fontSize: 24,
              fontWeight: FontWeight.w800,
              fontVariations: const [FontVariation('wght', 800)],
              letterSpacing: -0.8,
              color: _cs.onSurface,
            ),
          ),
          const Spacer(),
          if (_ws.myData != null && !_ws.myData!.isEmpty)
            IconButton(
              onPressed: _confirmClearAll,
              tooltip: _s.resetWidget,
              icon: Icon(Icons.restart_alt_rounded,
                  size: 22, color: _cs.onSurfaceVariant),
            ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // WIDGET PREVIEW (как выглядит на рабочем столе)
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildWidgetPreview() {
    final my = _ws.myData ?? WidgetData(uid: '');
    final partner = _ws.firstPartnerData ?? WidgetData(uid: '');

    // Те же источники фото, что и в нативном виджете (_syncToNativeWidget).
    final myPhoto = WidgetService.pairPhotoOfMine(my);
    final partnerPhoto = WidgetService.pairPhotoOfPartner(partner);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Row(
            children: [
              Icon(
                Icons.phone_android_rounded,
                size: 14,
                color: _t.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                _s.desktopPreview,
                style: AppFonts.onest(size: 12, weight: 600, color: _t.textMuted),
              ),
            ],
          ),
        ),
        // 1:1 с нативным LoveWidget: две половины (фото или цветная панель),
        // по центру круглый эмодзи, аватар в углу, белый разделитель с сердцем.
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 2.0,
              child: Row(
                children: [
                  Expanded(
                    child: _buildPreviewHalf(
                      data: my,
                      photoUrl: myPhoto,
                      panelColor: const Color(0xFFFFCDD9),
                      isLeft: true,
                    ),
                  ),
                  // Разделитель с сердцем — те же числа, что в нативной
                  // разметке; см. PairPreviewDivider.
                  const PairPreviewDivider(),
                  Expanded(
                    child: _buildPreviewHalf(
                      data: partner,
                      photoUrl: partnerPhoto,
                      panelColor: const Color(0xFFE8DAFF),
                      isLeft: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewHalf({
    required WidgetData data,
    required String photoUrl,
    required Color panelColor,
    required bool isLeft,
  }) {
    final hasPhoto = photoUrl.isNotEmpty || (isLeft && _liveSheet != null);
    final textColor = hasPhoto ? Colors.white : const Color(0xCC000000);
    final subColor = hasPhoto
        ? Colors.white.withOpacity(0.85)
        : const Color(0x99000000);

    Widget panel() => ColoredBox(color: panelColor);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Фон: живое фото на моей половине, иначе фото (cover) или цветная панель
        if (isLeft && _liveSheet != null)
          LiveSheetPlayer(path: _liveSheet!.path, manifest: _liveSheet!.manifest)
        else if (hasPhoto)
          StorageImage(
            imageUrl: photoUrl,
            fit: BoxFit.cover,
            placeholder: (_, __) => panel(),
            errorWidget: (_, __, ___) => panel(),
          )
        else
          panel(),
        // Лёгкое затемнение поверх фото
        if (hasPhoto) const ColoredBox(color: Color(0x1A000000)),
        // Центральный контент
        Padding(
          padding: const EdgeInsets.all(6),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (data.hasMood)
                  ClipOval(
                    child: MoodImage(
                      data.moodEmoji,
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                    ),
                  ),
                if (data.hasStatus) ...[
                  const SizedBox(height: 4),
                  Text(
                    data.status,
                    textAlign: TextAlign.center,
                    style: AppFonts.onest(size: 10, weight: 600, color: textColor),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (data.hasMessage) ...[
                  const SizedBox(height: 2),
                  Text(
                    data.message,
                    textAlign: TextAlign.center,
                    style: AppFonts.onest(size: 9, color: subColor),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (data.hasMusic) ...[
                  const SizedBox(height: 3),
                  Text(
                    '♪ ${data.musicTitle}',
                    textAlign: TextAlign.center,
                    style: AppFonts.onest(size: 8, color: subColor),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
        // Аватар в нижнем углу (как в нативном виджете)
        if (data.avatarUrl.isNotEmpty)
          Positioned(
            bottom: 4,
            left: isLeft ? 4 : null,
            right: isLeft ? null : 4,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: ClipOval(
                child: StorageImage(
                  imageUrl: data.avatarUrl,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) =>
                      ColoredBox(color: Colors.white.withOpacity(0.4)),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // WIDGET GALLERY — все виджеты с превью и кнопкой «Добавить»
  // ════════════════════════════════════════════════════════════════════════════

  /// Разделы каталога подряд, с рекламой между ними.
  ///
  /// Пустой раздел не оставляет после себя дырку: у человека без пары пусты
  /// почти все, и стопка пустых отступов читалась бы как оборванный экран.
  List<Widget> _sections(List<_CatalogCard> cards, bool isPaired) {
    final out = <Widget>[];
    void gap() {
      if (out.isNotEmpty) out.add(const SizedBox(height: 14));
    }

    void section(String key) {
      if (!cards.any((c) => c.section == key)) return;
      gap();
      out.add(LateBuild(key: ValueKey('late-$key'), when: _opening, builder: (_) => _sectionBlock(key, cards)));
    }

    void banner(String slot) {
      if (!isPaired || out.isEmpty) return;
      gap();
      out.add(_buildAdBanner(slot));
    }

    section(WidgetPanels.sectionPair);
    banner('ad_banner_1');
    section(WidgetPanels.sectionTime);
    section(WidgetPanels.sectionPhotos);
    section(WidgetPanels.sectionMood);
    banner('ad_banner_2');
    section(WidgetPanels.sectionNotes);
    return out;
  }

  /// Что показываем в каталоге и в каком разделе.
  ///
  /// Разделов было два — «Что уже есть» и «Новые виджеты», — и делили они
  /// список по возрасту кода: человеку это ничего не говорит, а «Где мы»
  /// вовсе лежал сбоку от обоих. Теперь виджеты разложены по смыслу, а
  /// платные помечены замком внутри своего раздела.
  List<_CatalogCard> _catalogCards(bool isPaired) {
    // Togetherly+ продаётся и на Android, и на iPhone (на iPhone через StoreKit
    // с 19.08.2026), поэтому платные карточки видны везде, у некупившего —
    // под замком. `visible` остаётся на случай платформы, где Плюса нет.
    final plusShown = PlusService.instance.visible;
    final locked = !PlusService.instance.active;
    final photoOwner = isPaired || _pair.isSolo;
    final s = _s;

    // Карточка и всё, что о ней знает поиск. [added] — день, когда виджет
    // появился в приложении (по истории кода): для «Сначала новые».
    _CatalogCard card(
      String id,
      String section,
      String title,
      String subtitle,
      List<String> providers,
      String added,
      Widget Function() build, {
      bool plus = false,
      bool half = false,
    }) =>
        _CatalogCard(
          CatalogEntry(
            id: id,
            section: section,
            title: title,
            subtitle: subtitle,
            plus: plus,
            providers: providers,
            added: DateTime.parse(added),
          ),
          build,
          half: half,
        );

    const pair = WidgetPanels.sectionPair;
    const time = WidgetPanels.sectionTime;
    const photos = WidgetPanels.sectionPhotos;
    const mood = WidgetPanels.sectionMood;
    const notes = WidgetPanels.sectionNotes;
    // Имена провайдеров выписаны целиком: сторож сверяет каждое с манифестом
    // (test/screens/widget_catalog_search_test.dart).
    const noteProviders = ['NoteWidget2x2Provider', 'NoteWidget4x2Provider', 'NoteWidget4x4Provider'];

    return [
      // ── Вы вдвоём ──
      if (isPaired)
        card('pair', pair, s.pairWidgetTitle, s.pairWidgetSubtitle,
            ['LoveWidgetProvider'], '2026-07-19', _cardPair),
      if (isPaired && plusShown)
        card('together', pair, s.tgTogetherTitle, s.tgTogetherSubtitle,
            const ['TogetherWidget2x2Provider', 'TogetherWidget4x2Provider', 'TogetherWidget4x4Provider'],
            '2026-07-25',
            () => _cardTogether(locked), plus: true),
      if (isPaired && plusShown)
        card('miss', pair, s.tgMissTitle, s.tgMissSubtitle,
            const ['MissWidget2x2Provider', 'MissWidget4x2Provider', 'MissWidget4x1Provider'],
            '2026-07-25',
            () => _cardMiss(locked), plus: true),
      if (isPaired)
        card('map', pair, s.liveMapTitle, s.mapWidgetCatalogSub,
            PairMapWidgetService.androidProviders.values.toList(), '2026-09-19', _cardMap),
      if (isPaired)
        card('relationship_stats', pair, s.relationshipStats, s.relationshipStatsSubtitle,
            ['RelationshipStatsWidgetProvider'], '2026-07-19', _cardStats),
      if (isPaired)
        card('mascot', pair, s.mascotWidgetTitle, s.mascotWidgetSubtitle,
            const [
              'MascotWidget4x1Provider',
              'MascotWidget2x2Provider',
              'MascotWidget4x2Provider',
              'MascotWidget4x4Provider',
            ],
            '2026-09-20', _cardMascot),
      // «Чем заняты» открыт всем: виджет парный, и под замком он был бы
      // наполовину пустым у пары, где Togetherly+ только у одного.
      if (isPaired)
        card('doing', pair, trKey('doing.title'), trKey('doing.subtitle'),
            ['DoingWidgetProvider'], '2026-11-11', _cardDoing),
      // Только тем, кому сервер открыл гадание с картой дня.
      if (isPaired && _dayCardOpen)
        card('daycard', pair, trKey('wlDcTitle'), trKey('wlDcAbout'),
            DayCardWidgetService.androidProviders.values.toList(), '2026-12-27', _cardDayCard),
      if (isPaired)
        card('canvas', photos, s.canvasWidgetTitle, s.canvasWidgetSubtitle,
            const ['CanvasWidget2x2Provider', 'CanvasWidget2x3Provider', 'CanvasWidget4x4Provider'],
            '2026-09-21', _cardCanvas),

      // ── Дни и таймеры ──
      if (isPaired)
        card('days_counter', time, s.daysTogetherStat, s.daysCounterSubtitle,
            ['DaysCounterWidgetProvider'], '2026-07-19', _cardDaysCounter),
      // Простые виджеты — компактными плитками по два в ряд (бенто).
      if (isPaired)
        card('streak', time, s.widgetStreakTitle, '', ['StreakWidgetProvider'],
            '2026-07-19', _halfStreak, half: true),
      card('timer', time, s.timerWidgetTitle, '', ['TimerWidgetProvider'],
          '2026-07-19', _halfTimer, half: true),
      card('petal_timer', time, s.widgetPetalTimerTitle, s.widgetPetalTimerSubtitle,
          ['PetalTimerWidgetProvider'], '2026-07-19', _cardPetalTimer),
      if (isPaired && plusShown)
        card('countdown', time, s.tgCountdownTitle, s.tgCountdownSubtitle,
            const ['CountdownWidget2x2Provider', 'CountdownWidget4x2Provider'], '2026-07-25',
            () => _cardCountdown(locked), plus: true),
      if (isPaired && plusShown)
        card('year_ring', time, s.tgRingTitle, s.tgRingSubtitle,
            const ['YearRingWidget2x2Provider', 'YearRingWidget4x2Provider'], '2026-07-27',
            () => _cardYearRing(locked), plus: true),
      if (isPaired && plusShown)
        card('year_grid', time, s.tgGridTitle, s.tgGridSubtitle,
            const ['YearGridWidget2x2Provider', 'YearGridWidget4x2Provider'], '2026-07-27',
            () => _cardYearGrid(locked), plus: true),

      // ── Фотографии ──
      if (photoOwner)
        card('photo_day_self', photos, s.widgetPhotoTitle, s.widgetPhotoSubtitle,
            ['SelfPhotoWidgetProvider'], '2026-07-19', _cardSelfPhoto),
      if (isPaired)
        card('photo_day_partner', photos, s.widgetModePartner, s.photoDayPartnerSubtitle,
            ['PartnerPhotoWidgetProvider'], '2026-07-19', _cardPartnerPhoto),
      if (isPaired)
        card('photo_grid', photos, s.photoGridWidget, s.photoGridWidgetSubtitle,
            ['PhotoGridWidgetProvider'], '2026-07-19', _cardPhotoGrid),

      // ── Настроение ──
      if (isPaired)
        card('mood', mood, s.mood, s.moodWidgetSubtitle, ['MoodWidgetProvider'],
            '2026-07-19', _cardMood),
      if (isPaired && plusShown)
        card('mood_tiles', mood, s.tgMoodTitle, s.tgMoodSubtitle,
            const ['MoodTilesWidget2x2Provider', 'MoodTilesWidget4x2Provider'], '2026-07-25',
            () => _cardMoodTiles(locked), plus: true),
      if (isPaired)
        card('lock_mood', mood, s.lockScreenMood, '', const [], '2026-07-19',
            _buildLockScreenMoodCard),

      // ── Заметки ──
      if (isPaired && plusShown)
        card('note', notes, s.tgNoteTitle, s.tgNoteSubtitle, noteProviders,
            '2026-07-26', () => _cardNote(locked), plus: true),
      // Листок и бумажка — один и тот же виджет на столе, разный только вид:
      // «На столе» показывает оба.
      if (isPaired && plusShown)
        card('note_paper', notes, s.tgNotePaperTitle, s.tgNotePaperSubtitle,
            noteProviders, '2026-07-26', () => _cardNotePaper(locked), plus: true),
    ];
  }

  /// Порядок разделов в каталоге.
  static const List<String> _sectionOrder = [
    WidgetPanels.sectionPair,
    WidgetPanels.sectionTime,
    WidgetPanels.sectionPhotos,
    WidgetPanels.sectionMood,
    WidgetPanels.sectionNotes,
  ];

  /// Карточки подряд; соседние маленькие плитки — по две в ряд.
  List<Widget> _cardColumn(List<_CatalogCard> cards) {
    final out = <Widget>[];
    var i = 0;
    while (i < cards.length) {
      if (out.isNotEmpty) out.add(const SizedBox(height: 16));
      if (cards[i].half) {
        final tiles = <Widget>[];
        while (i < cards.length && cards[i].half) {
          tiles.add(cards[i].build());
          i++;
        }
        out.add(_halfGrid(tiles));
      } else {
        // Превью раскрытого раздела на входе — тоже по одному за кадр.
        final build = cards[i].build;
        out.add(LateBuild(key: ValueKey('late-${cards[i].entry.id}'), when: _opening, builder: (_) => build()));
        i++;
      }
    }
    return out;
  }

  /// Выдача по поиску и фильтрам: число найденного, карточки, а при порядке
  /// «по разделам» — короткие заголовки разделов между ними. Разделы здесь
  /// не сворачиваются: человек уже сузил список сам.
  List<Widget> _catalogResults(List<_CatalogCard> cards) {
    final byId = {for (final c in cards) c.entry.id: c};
    final found = [
      for (final e in applyCatalogQuery(
        [for (final c in cards) c.entry],
        _catalogQuery,
        onScreen: _onScreen,
        sectionOrder: _sectionOrder,
        sectionTitles: {for (final key in _sectionOrder) key: _sectionHead(key).$1},
      ))
        byId[e.id]!,
    ];
    if (found.isEmpty) return [_catalogNothingFound()];

    final out = <Widget>[
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 12),
        child: Text(
          trKey('catalog.found').replaceAll('{n}', '${found.length}'),
          key: const ValueKey('catalog-found'),
          style: AppFonts.onest(size: 13, weight: 600, color: _cs.onSurfaceVariant),
        ),
      ),
    ];
    if (_catalogQuery.sort != CatalogSort.sections) {
      out.addAll(_cardColumn(found));
      return out;
    }
    for (final key in _sectionOrder) {
      final here = [for (final c in found) if (c.section == key) c];
      if (here.isEmpty) continue;
      final (title, _, icon) = _sectionHead(key);
      out.add(Padding(
        padding: EdgeInsets.only(left: 4, bottom: 10, top: out.length > 1 ? 20 : 0),
        child: Row(
          children: [
            Icon(icon, size: 18, color: _cs.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: 'Unbounded',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontVariations: const [FontVariation('wght', 700)],
                  letterSpacing: -0.3,
                  color: _cs.onSurface,
                ),
              ),
            ),
          ],
        ),
      ));
      out.addAll(_cardColumn(here));
    }
    return out;
  }

  /// Пусто по запросу: что случилось и кнопка вернуть весь каталог.
  Widget _catalogNothingFound() {
    return Padding(
      key: const ValueKey('catalog-nothing'),
      padding: const EdgeInsets.fromLTRB(16, 36, 16, 24),
      child: Column(
        children: [
          Icon(Icons.search_off_rounded, size: 48, color: _cs.onSurfaceVariant.withOpacity(0.6)),
          const SizedBox(height: 12),
          Text(
            trKey('catalog.nothing'),
            textAlign: TextAlign.center,
            style: AppFonts.onest(size: 17, weight: 700, color: _cs.onSurface),
          ),
          const SizedBox(height: 6),
          Text(
            trKey('catalog.nothingHint'),
            textAlign: TextAlign.center,
            style: AppFonts.onest(size: 14, color: _cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: () => setState(() => _catalogQuery = _catalogQuery.reset()),
            child: Text(trKey('catalog.reset')),
          ),
        ],
      ),
    );
  }

  /// Заголовок, подпись и значок раздела.
  (String, String, IconData) _sectionHead(String key) {
    final s = LocaleService.current;
    switch (key) {
      case WidgetPanels.sectionTime:
        return (s.widgetSectionTime, s.widgetSectionTimeSub,
            Icons.schedule_rounded);
      case WidgetPanels.sectionPhotos:
        return (s.widgetSectionPhotos, s.widgetSectionPhotosSub,
            Icons.photo_library_rounded);
      case WidgetPanels.sectionMood:
        return (s.widgetSectionMood, s.widgetSectionMoodSub,
            Icons.mood_rounded);
      case WidgetPanels.sectionNotes:
        return (s.widgetSectionNotes, s.widgetSectionNotesSub,
            Icons.sticky_note_2_rounded);
      default:
        return (s.widgetSectionPair, s.widgetSectionPairSub,
            Icons.favorite_rounded);
    }
  }

  /// Раздел каталога: карточки с отступом между ними.
  Widget _sectionBlock(String key, List<_CatalogCard> cards) {
    final here = [for (final c in cards) if (c.section == key) c];
    if (here.isEmpty) return const SizedBox.shrink();
    final (title, subtitle, icon) = _sectionHead(key);
    return _CollapsibleWidgetSection(
      cs: _cs,
      title: title,
      subtitle: subtitle,
      icon: icon,
      expanded: _expandedPanels.contains(key),
      onToggle: () => setState(() => _togglePanel(key)),
      count: here.length,
      itemsBuilder: () => _cardColumn(here),
    );
  }

  /// Парный виджет: обе половины на одном полотне.
  Widget _cardPair() =>
      KeyedSubtree(
        key: _pairWidgetKey,
        child: _buildGalleryItem(
          title: LocaleService.current.pairWidgetTitle,
          subtitle: LocaleService.current.pairWidgetSubtitle,
          svgString: _heartSvg,
          qualifiedName: 'com.togetherly.love.LoveWidgetProvider',
          preview: _inPreview(() => _buildWidgetPreview()),
          widgetType: 'pair',
          expandedContent: _buildPairWidgetExpandedContent(),
          isExpanded: _pairWidgetExpanded,
          onToggleExpand: () =>
              _togglePanel(WidgetPanels.pairWidget),
        ),
      );

  /// Дни вместе: главный счётчик пары.
  Widget _cardDaysCounter() =>
      _buildGalleryItem(
        title: LocaleService.current.daysTogetherStat,
        subtitle: LocaleService.current.daysCounterSubtitle,
        svgString: _calendarSvg,
        qualifiedName: 'com.togetherly.love.DaysCounterWidgetProvider',
        preview: _inPreview(() => _buildDaysCounterPreview()),
        widgetType: 'days_counter',
        // Аватары вместо рисунка пары (13.12.2026) — над прежней настройкой фото.
        expandedContent: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AvatarWidgetCard(
              userData: widget.userData,
              myGender: widget.userData.gender?.name ?? '',
              partnerGender: _ws.firstPartnerData?.gender ?? '',
              groupId: _pair.pairId,
              myWall: _doingMine?.wall,
              themeWall: _cs.primaryContainer,
              partnerWall: _doingPartner?.wall ?? _cs.tertiaryContainer,
              // цвет комнатки общий с «Чем заняты»: сохраняется тем же путём
              onWall: (wall) async {
                await DoingService.instance.saveRoomColor(_pair.pairId, wall);
                await _loadDoing();
              },
            ),
            const SizedBox(height: 12),
            _buildDaysPhotosCard(),
          ],
        ),
        isExpanded: _daysCounterExpanded,
        onToggleExpand: () =>
            _togglePanel(WidgetPanels.daysCounter),
      );

  /// Лепестковый таймер: срок кругом из лепестков.
  Widget _cardPetalTimer() =>
      _buildGalleryItem(
        title: LocaleService.current.widgetPetalTimerTitle,
        subtitle: LocaleService.current.widgetPetalTimerSubtitle,
        svgString: _timerSvg,
        qualifiedName: 'com.togetherly.love.PetalTimerWidgetProvider',
        preview: _inPreview(() => _buildPetalTimerPreview()),
        widgetType: 'petal_timer',
        expandedContent: _buildTimerSelector(),
        isExpanded: _petalTimerWidgetExpanded,
        onToggleExpand: () => setState(
          () => _togglePanel(WidgetPanels.petalTimer),
        ),
      );

  /// Настроение обоих.
  Widget _cardMood() =>
      _buildGalleryItem(
        title: LocaleService.current.mood,
        subtitle: LocaleService.current.moodWidgetSubtitle,
        svgString: _moodSvg,
        qualifiedName: 'com.togetherly.love.MoodWidgetProvider',
        preview: _inPreview(() => _buildMoodPreview()),
        widgetType: 'mood',
      );

  /// Статистика отношений: числа о паре.
  Widget _cardStats() =>
      _buildGalleryItem(
        title: LocaleService.current.relationshipStats,
        subtitle: LocaleService.current.relationshipStatsSubtitle,
        svgString: _statsSvg,
        qualifiedName:
            'com.togetherly.love.RelationshipStatsWidgetProvider',
        preview: _inPreview(() => _buildRelationshipStatsPreview()),
        widgetType: 'relationship_stats',
      );

  /// Своё фото на рабочем столе.
  Widget _cardSelfPhoto() =>
      _buildGalleryItem(
        title: LocaleService.current.widgetPhotoTitle,
        subtitle: LocaleService.current.widgetPhotoSubtitle,
        svgString: _photoSvg,
        qualifiedName: 'com.togetherly.love.SelfPhotoWidgetProvider',
        widgetType: 'photo_day_self',
        expandedContent: _buildPhotoDayExpandedContent(),
        isExpanded: _photoDayExpanded,
        onToggleExpand: () =>
            _togglePanel(WidgetPanels.photoDay),
      );

  /// Фото, которое поставил партнёр.
  Widget _cardPartnerPhoto() =>
      _buildGalleryItem(
        title: LocaleService.current.widgetModePartner,
        subtitle: LocaleService.current.photoDayPartnerSubtitle,
        svgString: _photoSvg,
        qualifiedName: 'com.togetherly.love.PartnerPhotoWidgetProvider',
        widgetType: 'photo_day_partner',
        expandedContent: _buildPartnerPhotoExpandedContent(),
        isExpanded: _partnerPhotoExpanded,
        onToggleExpand: () => setState(
          () => _togglePanel(WidgetPanels.partnerPhoto),
        ),
      );

  /// Сетка снимков.
  Widget _cardPhotoGrid() =>
      _buildGalleryItem(
        title: LocaleService.current.photoGridWidget,
        subtitle: LocaleService.current.photoGridWidgetSubtitle,
        svgString: _photoSvg,
        qualifiedName: 'com.togetherly.love.PhotoGridWidgetProvider',
        preview: _inPreview(() => _buildPhotoGridPreview()),
        widgetType: 'photo_grid',
        expandedContent: _buildPhotoGridExpandedContent(),
        isExpanded: _photoGridExpanded,
        onToggleExpand: () =>
            _togglePanel(WidgetPanels.photoGrid),
      );

  /// Карта на двоих: где каждый и сколько между вами.
  Widget _cardMap() =>
      _buildGalleryItem(
        title: LocaleService.current.liveMapTitle,
        subtitle: LocaleService.current.mapWidgetCatalogSub,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.${PairMapWidgetService.androidProviders[MapWidgetSize.m]}',
        widgetType: 'map',
        sizes: [
          for (final (label, hint, kind) in [
            ('2×2', _s.tgSizeHintCompact, MapWidgetSize.s),
            ('4×2', _s.tgSizeHintWide, MapWidgetSize.m),
            ('4×4', _s.tgSizeHintLarge, MapWidgetSize.l),
          ])
            _WidgetSizeOption(
              label: label,
              hint: hint,
              qualifiedName: 'com.togetherly.love.${PairMapWidgetService.androidProviders[kind]}',
              previewBuilder: () => PairMapWidgetPreview(
                key: ValueKey('map-preview-${kind.id}'),
                size: kind,
                theme: _t,
                groupId: _pair.pairId,
                myName: widget.userData.displayName,
                partnerName: _pair.partnerDisplayName,
              ),
            ),
        ],
      );

  /// Виджет «Вместе»: имена, статус и общий срок.
  Widget _cardTogether(bool locked) =>
      _buildGalleryItem(
        title: LocaleService.current.tgTogetherTitle,
        subtitle: LocaleService.current.tgTogetherSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.TogetherWidget4x2Provider',
        widgetType: 'together',
        locked: locked,
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.TogetherWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _togetherPreview(TogetherCardSize.small)),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.TogetherWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _togetherPreview(TogetherCardSize.medium)),
          ),
          _WidgetSizeOption(
            label: '4×4',
            hint: _s.tgSizeHintLarge,
            qualifiedName: 'com.togetherly.love.TogetherWidget4x4Provider',
            previewBuilder: () => _inPreview(() => _togetherPreview(TogetherCardSize.large)),
          ),
        ],
      );

  /// Превью «Вместе» для каталога: тот же растр и та же дорожка, что рисует
  /// натив, и те же вехи — считает их общая модель, а не экран.
  Widget _togetherPreview(TogetherCardSize size) {
    final start = _togetherStart();
    final days = _togetherDays();
    final now = DateTime.now();
    final track = start == null
        ? null
        : milestoneTrack(
            start: _togetherPauses().countFrom(start, now),
            today: now,
            anniversary: _pair.anniversaryDate ?? start,
          );
    final labels = track == null
        ? null
        : trackLabels(track, LocaleService.current, LocaleService.current.dayLogDate);

    Widget face(String uid, String url, String name, Color bg, Color fg) =>
        Container(
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: Border.all(
              color: size == TogetherCardSize.large
                  ? _wr('surface')
                  : _wr('primary'),
              width: 2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: url.isNotEmpty
              ? AvatarWidget(uid: uid, liveUrl: url, name: name, size: 30, primary: bg)
              : Text(
                  _initialOf(name),
                  style: TextStyle(
                    fontFamily: 'Onest',
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
        );

    return AspectRatio(
      aspectRatio: switch (size) {
        TogetherCardSize.small => 1,
        TogetherCardSize.medium => 338 / 158,
        TogetherCardSize.large => 1,
      },
      child: TogetherTrackCard(
        size: size,
        days: days,
        daysLabel: LocaleService.current.tgDaysTogetherCaption(days),
        percent: track?.percent ?? 0,
        roles: WidgetThemeSync.rolesOf(_cs),
        startDate: start == null ? '' : widgetSinceLong(start),
        names: [
          widget.userData.displayName.trim(),
          _pair.partnerDisplayName.trim(),
        ].where((n) => n.isNotEmpty).join(' + '),
        previousTitle: labels?.previousTitle ?? '',
        previousSub: labels?.previousSub ?? '',
        todayTitle: labels?.todayTitle ?? '',
        todaySub: labels?.todaySub ?? '',
        nextTitle: labels?.nextTitle ?? '',
        nextSub: labels?.nextSub ?? '',
        anniversaryTitle: labels?.anniversaryTitle ?? '',
        anniversarySub: labels?.anniversarySub ?? '',
        myAvatar: face(widget.userData.uid, widget.userData.avatarUrl,
            widget.userData.displayName, _wr('avatarMine'),
            _wr('onPrimaryContainer')),
        partnerAvatar: face(_pair.partnerUid, _pair.partnerAvatarUrl,
            _pair.partnerDisplayName, _wr('avatarPartner'),
            _wr('onTertiaryContainer')),
      ),
    );
  }

  /// Превью «Скучаю» для каталога: тот же вид, что на рабочем столе.
  Widget _missPreview(MissCardSize size) {
    final myCount = _missCounts[widget.userData.uid] ?? 0;
    final partnerCount = _missCounts[_pair.partnerUid] ?? 0;
    final s = LocaleService.current;

    Widget face(String uid, String url, String name, Color bg, Color fg) =>
        Container(
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: url.isNotEmpty
              ? AvatarWidget(uid: uid, liveUrl: url, name: name, size: 26, primary: bg)
              : Text(
                  _initialOf(name),
                  style: TextStyle(
                    fontFamily: 'Onest',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
        );

    return AspectRatio(
      aspectRatio: switch (size) {
        MissCardSize.small => 1,
        MissCardSize.medium => 338 / 158,
        MissCardSize.strip => 338 / 74,
      },
      child: MissWidgetCard(
        size: size,
        myCount: myCount,
        partnerCount: partnerCount,
        roles: WidgetThemeSync.rolesOf(_cs),
        meLabel: s.tgMissMe,
        partnerName: _pair.partnerDisplayName.trim(),
        sendLabel: s.tgMissTitle,
        whenLabel: s.tgMissToday,
        myFace: face(widget.userData.uid, widget.userData.avatarUrl,
            widget.userData.displayName, _wr('avatarMine'),
            _wr('onPrimaryContainer')),
        partnerFace: face(_pair.partnerUid, _pair.partnerAvatarUrl,
            _pair.partnerDisplayName, _wr('avatarPartner'),
            _wr('onTertiaryContainer')),
      ),
    );
  }

  /// Перечитать заметку: её правят и отсюда, и прямо с рабочего стола.
  Future<void> _loadNote() async {
    // Пара на первом кадре ещё может не приехать, поэтому есть запасной путь:
    // указатель, который пишет сам сервис виджетов.
    var g = _pair.pairId;
    if (g.isEmpty) {
      g = await HomeWidget.getWidgetData<String>('note_latest_group') ?? '';
    }
    if (g.isEmpty) g = 'solo';
    final text = await HomeWidget.getWidgetData<String>('note_${g}_text') ?? '';
    final author =
        await HomeWidget.getWidgetData<String>('note_${g}_author') ?? '';
    final at = await HomeWidget.getWidgetData<String>('note_${g}_time') ?? '';
    if (!mounted) return;
    setState(() {
      _noteText = text;
      _noteAuthor = author;
      _noteAt = at;
    });
  }

  // ── Карта дня ──

  bool _dayCardOpen = false;
  ({DayCardTable table, String backPath, DayCard? card, String cardPath})? _dayCard;
  String _dayCardWow = '', _dayCardLook = '';

  Future<void> _loadDayCard() async {
    final service = DayCardWidgetService.instance, group = _pair.pairId;
    final open = DayCardWidgetService.available(await FortuneService.instance.cached(group));
    if (open && _dayCard == null) await service.sync(group);
    final now = open ? await service.now(group) : null;
    final wow = await HomeWidget.getWidgetData<String>('daycard_tu_wow') ?? '';
    final look = await HomeWidget.getWidgetData<String>('daycard_tu_look') ?? '';
    if (!mounted) return;
    setState(() {
      _dayCardOpen = open;
      _dayCard = now;
      _dayCardWow = wow;
      _dayCardLook = look;
    });
  }

  Widget _dayCardPreview(double aspect) => AspectRatio(
        aspectRatio: aspect,
        child: DayCardView(
          table: _dayCard?.table ?? DayCardAssets.builtin.tableOf(null),
          back: DayCardView.file(_dayCard?.backPath ?? ''),
          face: DayCardView.file(_dayCard?.cardPath ?? ''),
          card: _dayCard?.card,
          tuWow: DayCardView.file(_dayCardWow),
          tuLook: DayCardView.file(_dayCardLook),
        ),
      );

  /// «Карта дня»: рубашка и стол пары, а после открытия — сама карта.
  Widget _cardDayCard() => _buildGalleryItem(
        title: trKey('wlDcTitle'),
        subtitle: trKey('wlDcAbout'),
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.DayCardWidget4x2Provider',
        widgetType: 'daycard',
        sizes: [
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.DayCardWidget4x2Provider',
            previewBuilder: () => _dayCardPreview(338 / 158),
          ),
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.DayCardWidget2x2Provider',
            previewBuilder: () => _dayCardPreview(1),
          ),
        ],
      );

  // ── Чем заняты ──

  /// Занятие и цвет комнатки обоих — для превью и листа выбора.
  Future<void> _loadDoing() async {
    final rooms = await DoingService.instance.load(_pair.pairId);
    if (!mounted) return;
    setState(() {
      _doingMine = rooms.my;
      _doingPartner = rooms.partner;
    });
  }

  /// «Чем заняты»: две комнатки, в каждой Ту показывает занятие человека.
  /// Превью здесь живое, на рабочем столе виджет неподвижен.
  Widget _cardDoing() => _buildGalleryItem(
        title: trKey('doing.title'),
        subtitle: trKey('doing.subtitle'),
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.DoingWidgetProvider',
        widgetType: 'doing',
        preview: DoingRooms(
          my: DoingRoomLook(
            wall: _doingMine?.wall ?? _cs.primaryContainer,
            doing: _doingMine?.doing ?? const Doing.none(),
            avatarUrl: _doingMine?.avatarUrl ?? '',
          ),
          partner: DoingRoomLook(
            wall: _doingPartner?.wall ?? _cs.tertiaryContainer,
            doing: _doingPartner?.doing ?? const Doing.none(),
            avatarUrl: _doingPartner?.avatarUrl ?? '',
          ),
        ),
        extraAction: (
          label: trKey('doing.pick'),
          icon: Icons.emoji_people_rounded,
          onTap: () async {
            await showDoingSheet(
              context,
              groupId: _pair.pairId,
              scheme: _cs,
              current: _doingMine?.doing ?? const Doing.none(),
              wall: _doingMine?.wall,
            );
            await _loadDoing();
          },
        ),
      );

  /// Заметка на двоих, карточкой M3.
  Widget _cardNote(bool locked) =>
      _buildGalleryItem(
        title: _s.tgNoteTitle,
        subtitle: _s.tgNoteSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.NoteWidget4x2Provider',
        widgetType: 'note',
        locked: locked,
        // Вход в саму заметку. До 21.08.2026 её правили ТОЛЬКО тапом по
        // виджету на рабочем столе, и человек, не поставивший виджет (или
        // поставивший его на iPhone, где тап уводит в приложение), спрашивал:
        // «куда написать, чтобы у партнёра было видно запись? никак не могу
        // найти».
        extraAction: _pair.isPaired
            ? (
                label: _s.tgNoteWrite,
                icon: Icons.edit_note_rounded,
                onTap: () async {
                  await showNoteEditorSheet(context, groupId: _pair.pairId);
                  await _loadNote();
                },
              )
            : null,
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.NoteWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _buildNotePreview(compact: true)),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.NoteWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _buildNotePreview()),
          ),
          _WidgetSizeOption(
            label: '4×4',
            hint: _s.tgSizeHintLarge,
            qualifiedName: 'com.togetherly.love.NoteWidget4x4Provider',
            previewBuilder: () => _inPreview(() => _buildNotePreview(big: true)),
          ),
        ],
      );

  /// Заметка на двоих, бумажным стикером.
  Widget _cardNotePaper(bool locked) =>
      _buildGalleryItem(
        title: _s.tgNotePaperTitle,
        subtitle: _s.tgNotePaperSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.NoteWidget4x2Provider',
        widgetType: 'note_paper',
        locked: locked,
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.NoteWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _buildNotePreview(compact: true, paper: true)),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.NoteWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _buildNotePreview(paper: true)),
          ),
          _WidgetSizeOption(
            label: '4×4',
            hint: _s.tgSizeHintLarge,
            qualifiedName: 'com.togetherly.love.NoteWidget4x4Provider',
            previewBuilder: () => _inPreview(() => _buildNotePreview(big: true, paper: true)),
          ),
        ],
      );

  /// Виджет «Скучаю»: нажатие уходит партнёру импульсом.
  Widget _cardMiss(bool locked) =>
      _buildGalleryItem(
        title: LocaleService.current.tgMissTitle,
        subtitle: LocaleService.current.tgMissSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.MissWidget4x2Provider',
        widgetType: 'miss',
        locked: locked,
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.MissWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _missPreview(MissCardSize.small)),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.MissWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _missPreview(MissCardSize.medium)),
          ),
          _WidgetSizeOption(
            label: '4×1',
            hint: _s.tgSizeHintStrip,
            qualifiedName: 'com.togetherly.love.MissWidget4x1Provider',
            previewBuilder: () => _inPreview(() => _missPreview(MissCardSize.strip)),
          ),
        ],
      );

  /// Настроение плитками.
  Widget _cardMoodTiles(bool locked) =>
      _buildGalleryItem(
        title: _s.tgMoodTitle,
        subtitle: _s.tgMoodSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.MoodTilesWidget2x2Provider',
        widgetType: 'mood_tiles',
        locked: locked,
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintToday,
            qualifiedName: 'com.togetherly.love.MoodTilesWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _buildMoodTiles2x2Preview()),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWeek,
            qualifiedName: 'com.togetherly.love.MoodTilesWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _buildMoodTiles4x2Preview()),
          ),
        ],
      );

  /// Обратный отсчёт до даты.
  Widget _cardCountdown(bool locked) =>
      _buildGalleryItem(
        title: _s.tgCountdownTitle,
        subtitle: _s.tgCountdownSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.CountdownWidget2x2Provider',
        widgetType: 'countdown',
        locked: locked,
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.CountdownWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _buildCountdown2x2Preview()),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.CountdownWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _buildCountdown4x2Preview()),
          ),
        ],
      );

  /// Кольцо года: сколько года прожито вместе.
  Widget _cardYearRing(bool locked) =>
      _buildGalleryItem(
        title: _s.tgRingTitle,
        subtitle: _s.tgRingSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.YearRingWidget4x2Provider',
        widgetType: 'year_ring',
        locked: locked,
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.YearRingWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _buildYearRing2x2Preview()),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.YearRingWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _buildYearRing4x2Preview()),
          ),
        ],
      );

  /// Рисунок на столе: общий холст пары, только картинка.
  Widget _cardCanvas() => _buildGalleryItem(
        title: _s.canvasWidgetTitle,
        subtitle: _s.canvasWidgetSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.CanvasWidget2x3Provider',
        widgetType: 'canvas',
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.CanvasWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _buildCanvasPreview(1)),
          ),
          _WidgetSizeOption(
            label: '2×3',
            hint: _s.canvasWidgetSizeTall,
            qualifiedName: 'com.togetherly.love.CanvasWidget2x3Provider',
            previewBuilder: () => _inPreview(() => _buildCanvasPreview(2 / 3)),
          ),
          _WidgetSizeOption(
            label: '4×4',
            hint: _s.tgSizeHintLarge,
            qualifiedName: 'com.togetherly.love.CanvasWidget4x4Provider',
            previewBuilder: () => _inPreview(() => _buildCanvasPreview(1)),
          ),
        ],
      );

  /// Превью: настоящий холст пары, тот же, что встанет на стол.
  Widget _buildCanvasPreview(double aspect) {
    final meta = _canvases.isEmpty ? null : _canvases.first;
    if (meta == null) {
      return AspectRatio(
        aspectRatio: aspect,
        child: Container(
          decoration: BoxDecoration(
            color: _wr('surfaceContainer'),
            borderRadius: BorderRadius.circular(22),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            _s.canvasWidgetEmpty,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Onest',
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: _wr('onSurfaceVariant'),
            ),
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: aspect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: CanvasPreview(
          meta: meta,
          uid: widget.userData.uid,
          groupId: _pair.pairId,
          background: Colors.white,
          placeholder: Container(color: _wr('surfaceContainer')),
        ),
      ),
    );
  }

  /// Подтягивает холсты и сразу готовит картинки для виджета.
  Future<void> _loadCanvases() async {
    try {
      final list = await CanvasStorageService.instance
          .getCanvases(widget.userData.uid, groupId: _pair.pairId);
      if (!mounted) return;
      setState(() => _canvases = list);
      await _syncCanvasWidget();
    } catch (e) {
      debugPrint('widget_screen: холсты не загрузились — $e');
    }
  }

  Future<void> _syncCanvasWidget() async {
    if (_canvases.isEmpty) return;
    await CanvasWidgetService.instance.publish(
      groupId: _pair.pairId,
      canvases: _canvases,
      activeId: _canvases.first.id,
      strokesOf: (meta) => _pair.pairId.isEmpty
          ? CanvasStorageService.instance
              .loadLocalStrokes(widget.userData.uid, meta.id)
          : CanvasRepository.instance
              .previewStrokes(_pair.pairId, meta.id, limit: kPreviewStrokeLimit),
    );
  }

  /// Маскот на столе: пиксельный персонаж пары в четырёх размерах.
  Widget _cardMascot() => _buildGalleryItem(
        title: _s.mascotWidgetTitle,
        subtitle: _s.mascotWidgetSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.MascotWidget2x2Provider',
        widgetType: 'mascot',
        sizes: [
          _WidgetSizeOption(
            label: '4×1',
            hint: _s.tgSizeHintStrip,
            qualifiedName: 'com.togetherly.love.MascotWidget4x1Provider',
            previewBuilder: () => _inPreview(() => _buildMascotPreview(_MascotPreviewSize.strip)),
          ),
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.MascotWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _buildMascotPreview(_MascotPreviewSize.small)),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.MascotWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _buildMascotPreview(_MascotPreviewSize.wide)),
          ),
          _WidgetSizeOption(
            label: '4×4',
            hint: _s.tgSizeHintLarge,
            qualifiedName: 'com.togetherly.love.MascotWidget4x4Provider',
            previewBuilder: () => _inPreview(() => _buildMascotPreview(_MascotPreviewSize.large)),
          ),
        ],
      );

  /// Календарь лет: месяцы точками.
  Widget _cardYearGrid(bool locked) =>
      _buildGalleryItem(
        title: _s.tgGridTitle,
        subtitle: _s.tgGridSubtitle,
        svgString: _heartSvg,
        qualifiedName: 'com.togetherly.love.YearGridWidget4x2Provider',
        widgetType: 'year_grid',
        locked: locked,
        sizes: [
          _WidgetSizeOption(
            label: '2×2',
            hint: _s.tgSizeHintCompact,
            qualifiedName: 'com.togetherly.love.YearGridWidget2x2Provider',
            previewBuilder: () => _inPreview(() => _buildYearGrid2x2Preview()),
          ),
          _WidgetSizeOption(
            label: '4×2',
            hint: _s.tgSizeHintWide,
            qualifiedName: 'com.togetherly.love.YearGridWidget4x2Provider',
            previewBuilder: () => _inPreview(() => _buildYearGrid4x2Preview()),
          ),
        ],
      );

  /// Плитка «Огонёк пары» для бенто.
  Widget _halfStreak() => _buildHalfItem(
        title: LocaleService.current.widgetStreakTitle,
        qualifiedName: 'com.togetherly.love.StreakWidgetProvider',
        widgetType: 'streak',
        preview: _inPreview(() => _streakCompact()),
      );

  /// Плитка «Таймер» для бенто.
  Widget _halfTimer() => _buildHalfItem(
        title: LocaleService.current.timerWidgetTitle,
        qualifiedName: 'com.togetherly.love.TimerWidgetProvider',
        widgetType: 'timer',
        preview: _inPreview(() => _timerCompact()),
        onPreviewTap: _openTimerSelectorSheet,
      );

  /// Первые мгновения экрана: части встают по одной за кадр ([LateBuild]).
  final Stopwatch _born = Stopwatch()..start();
  bool _landed = false;
  bool get _opening => !_landed && _born.elapsedMilliseconds < 700;

  Widget _buildWidgetGallery() {
    final isPaired = _pair.isPaired;
    final cards = _catalogCards(isPaired);
    final filtering = !_catalogQuery.isDefault;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, top: 6, bottom: 14),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: _cs.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.dashboard_customize_rounded,
                    size: 18, color: _cs.onSecondaryContainer),
              ),
              const SizedBox(width: 11),
              // Заголовок обязан ужиматься: Unbounded 20 плюс системный шрифт
              // 1.3 на экране 320 точек вылезал вправо на 88 пикселей
              // (эмулятор, `wm size 720x1600` + `wm density 360`).
              Expanded(
                child: Text(
                  LocaleService.current.homeScreenWidgets,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Unbounded',
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontVariations: const [FontVariation('wght', 800)],
                    letterSpacing: -0.5,
                    color: _cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),

        if (!isPaired) ...[
          _buildNotPairedBanner(),
          const SizedBox(height: 16),
        ],

        // Искать и делить есть что, только когда виджетов больше горстки:
        // у человека без пары их два-три.
        if (cards.length > 4) ...[
          LateBuild(when: _opening, builder: (_) => CatalogToolbar(
            theme: _t,
            query: _catalogQuery,
            onChanged: (next) => setState(() => _catalogQuery = next),
            showPlus: cards.any((c) => c.entry.plus),
            onScreenCount: countOnScreen([for (final c in cards) c.entry], _onScreen),
          )),
          const SizedBox(height: 16),
        ],

        if (filtering) ..._catalogResults(cards) else ..._sections(cards, isPaired),
      ],
    );
  }

  // ── Бенто: сетка простых виджетов по два в ряд ──
  Widget _halfGrid(List<Widget> tiles) {
    if (tiles.isEmpty) return const SizedBox.shrink();
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      if (i + 1 < tiles.length) {
        rows.add(IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tiles[i]),
              const SizedBox(width: 12),
              Expanded(child: tiles[i + 1]),
            ],
          ),
        ));
      } else {
        rows.add(tiles[i]); // нечётный последний — во всю ширину
      }
      if (i + 2 < tiles.length) rows.add(const SizedBox(height: 12));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  /// Компактная плитка простого виджета: квадратное превью + имя + круглая
  /// кнопка «добавить на рабочий стол».
  Widget _buildHalfItem({
    required String title,
    required String qualifiedName,
    required String widgetType,
    required Widget preview,
    VoidCallback? onPreviewTap,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: onPreviewTap,
            behavior: HitTestBehavior.opaque,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(height: 128, child: preview),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Onest',
              fontSize: 14,
              fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
              height: 1.15,
              color: _cs.onSurface,
            ),
          ),
          if (_canPinWidgets) ...[
            const SizedBox(height: 9),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: FilledButton.icon(
                onPressed: () =>
                    _pinWidget(qualifiedName, widgetType: widgetType),
                icon: const Icon(Icons.add_to_home_screen_rounded, size: 17),
                label: Text(
                  ruEn('Добавить', 'Add'),
                  style: const TextStyle(
                    fontFamily: 'Onest',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
                  ),
                ),
                // Форму и цвет берёт тема: залитая кнопка в приложении —
                // пилюля. Свой прямоугольник с радиусом 14 выбивался из
                // единственного канона на весь проект.
                style: FilledButton.styleFrom(padding: EdgeInsets.zero),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openTimerSelectorSheet() {
    showModalSheet<void>(
      context: context,
      backgroundColor: _cs.surface,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          MediaQuery.of(ctx).viewInsets.bottom +
              MediaQuery.of(ctx).padding.bottom +
              24,
        ),
        child: SingleChildScrollView(child: _buildTimerSelector()),
      ),
    );
  }

  Widget _halfTileBg(List<Color> colors, Widget child) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
        ),
        child: Center(child: child),
      );

  Widget _streakCompact() => _halfTileBg(
        const [Color(0xFFFFB23E), Color(0xFFFF6A3D)],
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.local_fire_department_rounded,
                color: Colors.white, size: 40),
            Text(
              '${_mascotService.activeStreak}',
              style: const TextStyle(
                fontFamily: 'Unbounded',
                fontSize: 24,
                fontWeight: FontWeight.w800,
        fontVariations: const [FontVariation('wght', 800)],
                color: Colors.white,
                height: 1.05,
              ),
            ),
            Text(
              LocaleService.current.daysInARow,
              style: TextStyle(
                fontFamily: 'Onest',
        fontVariations: const [FontVariation('wght', 400)],
                fontSize: 10,
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
          ],
        ),
      );

  Widget _timerCompact() => _halfTileBg(
        const [Color(0xFF7A5AD0), Color(0xFF9D6FF0)],
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.favorite_rounded, color: Colors.white, size: 34),
            const SizedBox(height: 6),
            Text(
              ruEn('вместе', 'together'),
              style: const TextStyle(
                fontFamily: 'Onest',
                fontSize: 12,
                fontWeight: FontWeight.w600,
        fontVariations: const [FontVariation('wght', 600)],
                color: Colors.white,
              ),
            ),
          ],
        ),
      );

  Widget _buildAdBanner(String slot) {
    // Стабильный ключ: без него при каждом setState (раскрытие/сворачивание
    // карточек выше) Flutter может пересоздать элемент баннера и дёрнуть
    // новый запрос рекламы — лишние запросы и спам в сеть.
    return AdBanner(
      key: ValueKey(slot),
      slot: 'widgets',
    );
  }


  /// Экран покупки — с карточки виджета, который закрыт замком.
  /// Пол партнёра для подписей его настроения; пусто — общая подпись.
  String get _partnerGender => _ws.firstPartnerData?.gender ?? '';

  void _openPlusScreen() => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => PlusScreen(scheme: _cs)),
      );




  /// Начало отношений для превью — через общий `couple_days.dart`: более
  /// ранняя из даты таймера и даты коннекта. Иначе превью показывает одно
  /// число, а сам виджет другое.
  DateTime? _togetherStart() => coupleStartDate(
        timerStart:
            (_timerService.defaultTimer ?? _timerService.systemTimer)?.startDate,
        groupStart: _pair.startDate,
        anniversary: _pair.anniversaryDate,
      );

  /// Паузы того же таймера, от которого [_togetherStart].
  CounterPauses _togetherPauses() =>
      (_timerService.defaultTimer ?? _timerService.systemTimer)?.activePauses ??
      CounterPauses.none;

  int _togetherDays() => coupleDaysTogether(
        pauses: _togetherPauses(),
        timerStart:
            (_timerService.defaultTimer ?? _timerService.systemTimer)?.startDate,
        groupStart: _pair.startDate,
        anniversary: _pair.anniversaryDate,
      ) ??
      0;

  /// «1 ноября», «Nov 1», «1. Nov.» — день и месяц на языке приложения.
  /// До 23.11.2026 своя развилка знала только ru, zh и uk, а немец, француз,
  /// испанец и итальянец видели английский месяц.
  String _formatDayMonth(DateTime d) => widgetDateShort(d);

  /// Цвет виджета по роли активной темы.
  ///
  /// Тот же справочник ролей, что уходит в нативные виджеты
  /// (`WidgetThemeSync.rolesOf`), поэтому превью в каталоге и карточка на
  /// рабочем столе не расходятся ни в одной из двадцати тем.
  Color _wr(String role) =>
      WidgetThemeSync.rolesOf(_cs)[role] ?? _cs.primary;

  /// Инициал для кружка-аватара: пусто заменяем сердечком, а не пустотой.
  String _initialOf(String name) {
    final n = name.trim();
    return n.isEmpty ? '' : n.characters.first.toUpperCase();
  }

  /// Превью «Вместе» 2×2: фон primary #6750A4, стек аватаров и число 54/800.
  /// Превью листика в каталоге. [paper] — бумажный стикер, иначе карточка M3.
  Widget _buildNotePreview({
    bool compact = false,
    bool big = false,
    bool paper = false,
  }) {
    final cs = _cs;
    const paperBg = Color(0xFFFFF3C4);
    const paperInk = Color(0xFF4A3D13);
    final bg = paper ? paperBg : cs.surfaceContainer;
    final ink = paper ? paperInk : cs.onSurface;
    final faded = paper ? const Color(0xFF8A7A45) : cs.onSurfaceVariant;

    // Настоящая заметка пары; пока её нет — образец, потому что пустой
    // листик в каталоге читается как сломанный виджет.
    final text = notePreviewText(_noteText, demo: _s.tgNoteDemo);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!paper) ...[
            Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.sticky_note_2_rounded,
                      size: 14, color: cs.onPrimaryContainer),
                ),
                const SizedBox(width: 10),
                Text(
                  _s.tgNoteTitle.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                    color: faded,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ] else ...[
            Center(
              child: Container(
                width: 46,
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.14),
                  borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(8)),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Text(
            text,
            maxLines: big ? 5 : 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 13 : 14,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: paper
                      ? Colors.black.withValues(alpha: 0.18)
                      : cs.tertiaryContainer,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  [
                    _noteAuthor.isEmpty
                        ? widget.userData.displayName
                        : _noteAuthor,
                    if (_noteAt.isNotEmpty) _noteAt,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: faded,
                  ),
                ),
              ),
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: paper ? paperInk : cs.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.edit_rounded,
                    size: 14, color: paper ? paperBg : cs.onPrimary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Какую долю ширины карточки занимает превью размера [label] («2×2»,
  /// «4×2», «4×4»). Ряд на рабочем столе — четыре ячейки, от этого и считаем.
  /// Ширина карточки каталога на экране 360 dp: под неё подобраны кегли и
  /// отступы внутри превью. На узком экране превью ужимается целиком, а не
  /// ломается — см. сборку превью в `_buildGalleryItem`.
  static const double kPreviewDesignWidth = 296;

  double _previewWidthFactor(String? label) {
    final width = int.tryParse((label ?? '').split('×').first) ?? 4;
    return (width / 4).clamp(0.25, 1.0);
  }





  /// Превью «Настроение» 2×2: отметки обоих и три кнопки выбора.
  Widget _buildMoodTiles2x2Preview() {
    final today = DateTime.now();
    final partnerUid = _pair.partnerUid;
    final myEntry = _moodService.myEntriesForDay(today).firstOrNull;
    final partnerEntry = partnerUid.isEmpty
        ? null
        : _moodService.partnerEntriesForDay(partnerUid, today).firstOrNull;
    final partnerName = _pair.partnerDisplayName.trim();

    Widget line(String text, Color dot, bool filled) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: filled ? dot : _wr('outline'),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _wr('onSurface'),
                  ),
                ),
              ),
            ],
          ),
        );

    Widget pick(IconData icon, bool active) => Expanded(
          child: Container(
            height: 32,
            decoration: BoxDecoration(
              color: active ? _wr('primaryContainer') : _wr('surfaceContainer'),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              icon,
              size: 17,
              color: active ? _wr('onPrimaryContainer') : _wr('onSurfaceVariant'),
            ),
          ),
        );

    final myId = myEntry?.moodId ?? '';
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: _wr('surface'),
          borderRadius: BorderRadius.circular(32),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _s.tgMoodToday,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: _wr('onSurfaceVariant'),
              ),
            ),
            const SizedBox(height: 4),
            line(
              myEntry == null
                  ? '${_s.tgMoodMe} · ${_s.tgMoodNotSet}'
                  : '${_s.tgMoodMe} · ${myEntry.labelFor(MoodGenders.mine)}',
              _wr('primary'),
              myEntry != null,
            ),
            line(
              partnerEntry == null
                  ? '${partnerName.isEmpty ? _s.tgMoodPartner : partnerName} · ${_s.tgMoodNotSet}'
                  : '${partnerName.isEmpty ? _s.tgMoodPartner : partnerName} · ${partnerEntry.labelFor(_partnerGender)}',
              _wr('tertiary'),
              partnerEntry != null,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                pick(Icons.sentiment_very_satisfied_rounded, myId == 'happy'),
                const SizedBox(width: 6),
                pick(Icons.sentiment_neutral_rounded, myId == 'no_emotion'),
                const SizedBox(width: 6),
                pick(Icons.sentiment_dissatisfied_rounded, myId == 'sad'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Превью «Настроение» 4×2: неделя двумя рядами столбиков.
  Widget _buildMoodTiles4x2Preview() {
    final today = DateTime.now();
    final partnerUid = _pair.partnerUid;
    final monday = today.subtract(Duration(days: today.weekday - 1));

    double heightOf(MoodEntry? e) => e == null ? -1 : ((e.score - 1) / 4) * 0.8 + 0.2;

    final bars = <List<double>>[];
    var matched = 0;
    for (var i = 0; i < 7; i++) {
      final day = DateTime(monday.year, monday.month, monday.day + i);
      final mine = _moodService.myEntriesForDay(day).firstOrNull;
      final theirs = partnerUid.isEmpty
          ? null
          : _moodService.partnerEntriesForDay(partnerUid, day).firstOrNull;
      bars.add([heightOf(mine), heightOf(theirs)]);
      if (mine != null && theirs != null && mine.score == theirs.score) matched++;
    }

    final labels = _s.cycleWeekdayShorts;

    Widget bar(double value, Color color) => Expanded(
          child: FractionallySizedBox(
            alignment: Alignment.bottomCenter,
            // Отрицательное значение — день без отметки: рисуем подложку.
            heightFactor: value < 0 ? 0.12 : value,
            child: Container(
              decoration: BoxDecoration(
                color: value < 0 ? _wr('surfaceContainer') : color,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        );

    return AspectRatio(
      aspectRatio: 424 / 200,
      child: Container(
        padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
        decoration: BoxDecoration(
          color: _wr('surface'),
          borderRadius: BorderRadius.circular(32),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _s.tgMoodWeekTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      color: _wr('onSurfaceVariant'),
                    ),
                  ),
                ),
                if (matched > 0)
                  Text(
                    _s.tgMoodMatched(matched),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _wr('outline'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 7; i++) ...[
                    if (i > 0) const SizedBox(width: 9),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          bar(bars[i].first, _wr('primary')),
                          const SizedBox(width: 3),
                          bar(bars[i].last, _wr('tertiary')),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                for (var i = 0; i < 7; i++) ...[
                  if (i > 0) const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      labels[i],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: _wr('outline'),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Ближайший обратный отсчёт для превью «До встречи».
  TimerItem? _nextCountdown() {
    final now = DateTime.now();
    final upcoming = _timerService.timers
        .where((t) => t.isCountdown && t.startDate.isAfter(now))
        .toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    return upcoming.isEmpty ? null : upcoming.first;
  }

  /// Превью «До встречи» 2×2.
  Widget _buildCountdown2x2Preview() {
    final event = _nextCountdown();
    final left = event == null
        ? Duration.zero
        : event.startDate.difference(DateTime.now());

    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: _wr('tertiaryContainer'),
          borderRadius: BorderRadius.circular(32),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              event == null
                  ? _s.tgCountdownEmpty
                  : '${event.title} · ${_formatDayMonth(event.startDate)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: _wr('tertiary'),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              event == null ? '—' : '${left.inDays}',
              style: TextStyle(
                fontSize: 40,
                height: 1.05,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.6,
                color: _wr('onTertiaryContainer'),
              ),
            ),
            Text(
              _s.tgCountdownDaysLeft(left.inDays),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: _wr('onTertiaryContainer'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Превью «До встречи» 4×2: дни, часы, минуты и прогресс.
  Widget _buildCountdown4x2Preview() {
    final event = _nextCountdown();
    final now = DateTime.now();
    final left =
        event == null ? Duration.zero : event.startDate.difference(now);

    final from = _togetherStart() ?? now.subtract(const Duration(days: 30));
    final total = event == null ? 0 : event.startDate.difference(from).inMinutes;
    final passed = now.difference(from).inMinutes;
    final percent =
        (event == null || total <= 0) ? 0.0 : (passed / total).clamp(0.0, 1.0);

    Widget tile(String value, String label, Color bg, Color fg, Color sub) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 24,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: sub,
                  ),
                ),
              ],
            ),
          ),
        );

    return AspectRatio(
      aspectRatio: 424 / 200,
      child: Container(
        padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
        decoration: BoxDecoration(
          color: _wr('surface'),
          borderRadius: BorderRadius.circular(32),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    event?.title ?? _s.tgCountdownEmpty,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: _wr('onSurface'),
                    ),
                  ),
                ),
                if (event != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: _wr('tertiaryContainer'),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Text(
                      _formatDayMonth(event.startDate).toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: _wr('onTertiaryContainer'),
                      ),
                    ),
                  ),
              ],
            ),
            const Spacer(),
            Row(
              children: [
                tile('${left.inDays}', _s.tgCountdownDays,
                    _wr('primaryContainer'), _wr('onPrimaryContainer'),
                    _wr('onContainerSoft')),
                const SizedBox(width: 8),
                tile('${left.inHours % 24}', _s.tgCountdownHours,
                    _wr('surfaceContainer'), _wr('onSurface'),
                    _wr('onSurfaceVariant')),
                const SizedBox(width: 8),
                tile('${left.inMinutes % 60}', _s.tgCountdownMinutes,
                    _wr('surfaceContainer'), _wr('onSurface'),
                    _wr('onSurfaceVariant')),
              ],
            ),
            const SizedBox(height: 9),
            ClipRRect(
              borderRadius: BorderRadius.circular(100),
              child: LinearProgressIndicator(
                value: percent,
                minHeight: 8,
                backgroundColor: _wr('trackOnSurface'),
                valueColor: AlwaysStoppedAnimation<Color>(_wr('primary')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Разметка совместного времени для превью «Кольца года» и «Календаря лет».
  /// Тот же расчёт, что уходит в нативные виджеты, поэтому карточка в каталоге
  /// и виджет на столе показывают одно число.
  YearProgress? _yearProgress() {
    final start = _togetherStart();
    return start == null
        ? null
        : YearProgress.between(start, DateTime.now(), pauses: _togetherPauses());
  }

  /// Превью «Кольцо года»: та же раскладка, что у виджетов на рабочем столе
  /// (`YearRingCard` рисует её в точках среднего виджета iPhone и вписывает в
  /// карточку). До 14.09.2026 превью было своей вёрсткой, и плитки вылезали
  /// за низ карточки, а подписи обрезались многоточием.
  Widget _buildYearRing2x2Preview() => _buildYearRingPreview(small: true);

  Widget _buildYearRing4x2Preview() => _buildYearRingPreview(small: false);

  Widget _buildYearRingPreview({required bool small}) {
    final p = _yearProgress();
    if (p == null) {
      return AspectRatio(
        aspectRatio: small
            ? 1
            : YearRingSpec.mediumWidth / YearRingSpec.mediumHeight,
        child: Container(
          decoration: BoxDecoration(
            color: _wr('primary'),
            borderRadius: BorderRadius.circular(22),
          ),
          child: _widgetEmptyLabel(_wr('onPrimarySoft')),
        ),
      );
    }
    final memories = _memoriesCount ?? 0;
    return YearRingCard(
      small: small,
      colors: YearRingColors(
        primary: _wr('primary'),
        onPrimary: _wr('onPrimary'),
        tertiaryContainer: _wr('tertiaryContainer'),
      ),
      texts: YearRingTexts(
        daysCaption: small
            ? _s.tgYearDaysWord(p.daysTotal)
            : _s.tgYearDaysTogether(p.daysTotal),
        untilAnniversary: _s.tgYearUntilAnniversary,
        daysLeftUnit: _s.tgYearDaysUnit(p.daysToNextAnniversary),
        anniversaryLine: _s.tgYearAnniversaryOn
            .replaceAll('{date}', _formatDayMonth(p.nextAnniversary)),
        monthsShort: _s.tgYearMonthsShort,
        memoriesUnit: _s.memoriesUnit(memories),
        smallLine: _s.tgYearDaysLeft(p.daysToNextAnniversary),
      ),
      daysTotal: p.daysTotal,
      daysLeft: p.daysToNextAnniversary,
      months: p.monthsCompleted,
      memories: memories,
      progress: p.ringProgress,
    );
  }

  /// Превью виджета маскота: НАСТОЯЩИЙ персонаж пары, а не образец.
  ///
  /// Так же устроена заметка — в каталоге она показывает свой текст. Человек
  /// выбирает размер по тому, что реально встанет на стол.
  Widget _buildMascotPreview(_MascotPreviewSize size) {
    final aspect = switch (size) {
      _MascotPreviewSize.strip => 424 / 92,
      _MascotPreviewSize.small => 1.0,
      _MascotPreviewSize.wide => 424 / 200,
      _MascotPreviewSize.large => 1.0,
    };

    final mascotState = widget.mascotService.state;
    final id = mascotState.activeMascotId ?? '';
    final mascot = widget.mascotService.activeMascot;
    // Атлас есть только у пиксельных из каталога; у встроенных, каталожных
    // рисунков и нарисованных вручную его нет, и превью берёт их картинку.
    final anim = id.isEmpty ? null : CatalogService.instance.animById(id);

    // У Ту своей картинки нет, его рисуют сцены каталога (`CloudMascotView`).
    final isCloud = mascot?.id == kCloudMascotId;
    if (mascot == null || (!mascot.hasImage && anim == null && !isCloud)) {
      return AspectRatio(
        aspectRatio: aspect,
        child: Container(
          decoration: BoxDecoration(
            color: _wr('surfaceContainer'),
            borderRadius: BorderRadius.circular(22),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            _s.mascotWidgetNoMascot,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Onest',
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: _wr('onSurfaceVariant'),
            ),
          ),
        ),
      );
    }

    final streak = widget.mascotService.activeStreak;
    final record = mascot.recordStreak;
    final sleep = widget.userData.sleepOf(id);
    final data = MascotWidgetData(
      mascotId: id,
      name: mascot.localizedName,
      streakDays: streak,
      recordStreak: record > streak ? record : streak,
      sad: streak == 0 && (mascotState.streakLastOpenedDate ?? '').isNotEmpty,
      sleep: mascotSleepsInWidget(anim)
          ? MascotSleepWindow(from: sleep.from, to: sleep.to)
          : MascotSleepWindow.none,
    );
    final labels = buildMascotWidgetLabels(data);

    Widget figure(double side) => SizedBox(
          width: side,
          height: side,
          child: anim != null
              ? PixelMascotView(
                  anim: anim,
                  state: MascotAnimState.live,
                  size: side,
                  level: data.level,
                  sleep: sleep,
                )
              : _mascotPicture(mascot),
        );

    Widget chip(String text, {required Color bg, required Color ink, double fontSize = 10}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Onest',
              fontWeight: FontWeight.w700,
              fontSize: fontSize,
              color: ink,
            ),
          ),
        );

    Widget label(String text, {double fontSize = 10, FontWeight weight = FontWeight.w600, Color? color}) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Onest',
            fontWeight: weight,
            fontSize: fontSize,
            color: color ?? _wr('onSurfaceVariant'),
          ),
        );

    // [onContainer] — полоса лежит на плитке primaryContainer: заливка тогда
    // её парой onPrimaryContainer. Заливка primary у рисованных тёмных тем
    // светлая, как и плитка, и полоса пропадала (обращение 709).
    Widget bar(double width, {bool onContainer = false}) => Container(
          height: 6,
          decoration: BoxDecoration(
            color: _wr('trackOnContainer'),
            borderRadius: BorderRadius.circular(99),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: data.percent / 100,
            child: Container(
              decoration: BoxDecoration(
                color: onContainer ? _wr('onPrimaryContainer') : _wr('primary'),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
        );

    final body = switch (size) {
      // Полоска лежит на primaryContainer (фон ниже): текст — его парой.
      // С onSurface у рисованных тёмных тем подписи были светлым на светлом.
      _MascotPreviewSize.strip => Row(
          children: [
            figure(40),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(data.name, fontSize: 13, weight: FontWeight.w800, color: _wr('onPrimaryContainer')),
                  label('${labels.stage} · ${labels.next}', color: _wr('onContainerSoft')),
                ],
              ),
            ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                label('${data.streakDays}',
                    fontSize: 20, weight: FontWeight.w800, color: _wr('onPrimaryContainer')),
                label(labels.streak, fontSize: 9, color: _wr('onContainerSoft')),
              ],
            ),
          ],
        ),
      _MascotPreviewSize.small => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: label(data.name,
                      fontSize: 12, weight: FontWeight.w800, color: _wr('onSurface')),
                ),
                chip(labels.stage,
                    bg: _wr('tertiaryContainer'), ink: _wr('onTertiaryContainer')),
              ],
            ),
            Expanded(child: Center(child: figure(64))),
            bar(double.infinity),
            const SizedBox(height: 4),
            label(labels.next, fontSize: 9),
          ],
        ),
      _MascotPreviewSize.wide => Row(
          children: [
            Container(
              width: 96,
              decoration: BoxDecoration(
                color: _wr('primaryContainer'),
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: figure(74),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(data.name, fontSize: 17, weight: FontWeight.w800, color: _wr('onSurface')),
                  const SizedBox(height: 2),
                  label('${labels.stage} · ${data.streakDays} ${labels.streak}', fontSize: 11),
                  const SizedBox(height: 10),
                  bar(double.infinity),
                  const SizedBox(height: 6),
                  label(labels.next, fontSize: 10),
                ],
              ),
            ),
          ],
        ),
      _MascotPreviewSize.large => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 59,
              child: Container(
                decoration: BoxDecoration(
                  color: _wr('primaryContainer'),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Stack(
                  children: [
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: 0.28,
                        child: Container(
                          decoration: BoxDecoration(
                            color: _wr('trackOnContainer'),
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: 0.72,
                        alignment: Alignment.topCenter,
                        child: Center(child: figure(92)),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: chip('${data.name} · ${labels.stage}',
                          bg: _wr('surface'), ink: _wr('onSurface')),
                    ),
                    Positioned(
                      right: 10,
                      top: 10,
                      child: chip(labels.sleepDay,
                          bg: _wr('tertiaryContainer'), ink: _wr('onTertiaryContainer'), fontSize: 9),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              flex: 26,
              child: Row(
                children: [
                  Expanded(
                    child: _mascotTile(
                      value: '${data.streakDays}',
                      caption: labels.streak,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _mascotTile(child: bar(double.infinity, onContainer: true), caption: labels.next),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _mascotTile(
                      value: '${data.recordStreak}',
                      caption: labels.record.split(' ').first,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
    };

    return AspectRatio(
      aspectRatio: aspect,
      child: Container(
        padding: EdgeInsets.all(size == _MascotPreviewSize.large ? 8 : 10),
        decoration: BoxDecoration(
          // Тот же фон, что у виджета на столе: карточка каталога сама
          // розоватая, и на surfaceContainer превью сливалось с ней.
          color: size == _MascotPreviewSize.strip
              ? _wr('primaryContainer')
              : _wr('surface'),
          borderRadius: BorderRadius.circular(22),
        ),
        child: body,
      ),
    );
  }

  /// Картинка непиксельного маскота: встроенного, каталожного или
  /// нарисованного человеком. Порядок тот же, что на главной.
  Widget _mascotPicture(Mascot mascot) {
    if (mascot.id == kCloudMascotId) {
      return LayoutBuilder(
        builder: (_, c) => CloudMascotView(size: c.biggest.shortestSide.isFinite ? c.biggest.shortestSide : 96),
      );
    }
    final asset = mascot.defaultAsset;
    if (asset != null && asset.isNotEmpty) {
      return buildMascotAssetImage(asset, fit: BoxFit.contain);
    }
    final catalogUrl = mascot.catalogUrl;
    if (catalogUrl != null && catalogUrl.isNotEmpty) {
      return CachedNetworkImage(
        cacheManager: OfflineImageCacheManager.instance,
        imageUrl: catalogUrl,
        fit: BoxFit.contain,
        placeholder: (_, __) => const SizedBox.shrink(),
        errorWidget: (_, __, ___) => const SizedBox.shrink(),
      );
    }
    final drawn = mascot.imageUrl;
    if (drawn != null && drawn.isNotEmpty) {
      return StorageImage(
        imageUrl: drawn,
        fit: BoxFit.contain,
        placeholder: (_, __) => const SizedBox.shrink(),
        errorWidget: (_, __, ___) => const SizedBox.shrink(),
      );
    }
    return const SizedBox.shrink();
  }

  /// Плитка нижнего ряда «Комнаты»: крупное число или полоса и подпись.
  Widget _mascotTile({String? value, Widget? child, required String caption}) => Container(
        decoration: BoxDecoration(
          color: _wr('primaryContainer'),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (value != null)
              FittedBox(
                child: Text(
                  value,
                  style: TextStyle(
                    fontFamily: 'Unbounded',
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    color: _wr('onPrimaryContainer'),
                  ),
                ),
              ),
            if (child != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: child),
            const SizedBox(height: 4),
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Onest',
                fontWeight: FontWeight.w600,
                fontSize: 8.5,
                // Плитка — primaryContainer, подпись — её пара (обращение 709).
                color: _wr('onContainerSoft'),
              ),
            ),
          ],
        ),
      );

  /// Превью «Календарь лет» 2×2: сетка сверху, число снизу.
  Widget _buildYearGrid2x2Preview() {
    final p = _yearProgress();
    // Как и у 4×2: рисуем в дизайнерском квадрате и ужимаем целиком, иначе
    // сетка месяцев с числом не влезают в узкую карточку каталога.
    return AspectRatio(
      aspectRatio: 1,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: 200,
          height: 200,
          child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: _wr('surface'),
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: _wr('trackOnSurface')),
        ),
        child: p == null
            ? _widgetEmptyLabel(_wr('onSurfaceVariant'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _monthsGrid(p, dot: 8, gap: 4),
                  // Число дней растёт вместе с парой, и в тесном квадрате 2×2
                  // подпись под ним налезала на строку ниже (скриншот тестера,
                  // 13 августа 2026). Блок ужимается целиком, а не обрезается.
                  Flexible(
                    child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomLeft,
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${p.daysTotal}',
                        style: TextStyle(
                          fontSize: 52,
                          height: 1.02,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -2.3,
                          color: _wr('onSurface'),
                        ),
                      ),
                      Text(
                        _s.tgYearDaysTogether(p.daysTotal),
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: _wr('primary'),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _s.tgYearCurrentYearShort(
                          p.yearsCompleted + 1,
                          p.daysToNextAnniversary,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _wr('onSurfaceVariant'),
                        ),
                      ),
                    ],
                    ),
                  ),
                  ),
                ],
              ),
          ),
        ),
      ),
    );
  }

  /// Превью «Календарь лет» 4×2: число и годы сверху, сетка и отсчёт снизу.
  Widget _buildYearGrid4x2Preview() {
    final p = _yearProgress();
    final start = _togetherStart();

    // Кегли, сетка месяцев и плашка «до года» подобраны под ширину макета
    // (424). В каталоге карточка уже, и содержимое не ужималось, а
    // переполнялось: плашка наезжала на точки (снимок 20.09.2026). Рисуем в
    // дизайнерском размере и ужимаем картинку целиком, как превью «Вместе».
    return AspectRatio(
      aspectRatio: 424 / 200,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: 424,
          height: 200,
          child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
        decoration: BoxDecoration(
          color: _wr('surface'),
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: _wr('trackOnSurface')),
        ),
        child: p == null
            ? _widgetEmptyLabel(_wr('onSurfaceVariant'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${p.daysTotal}',
                        style: TextStyle(
                          fontSize: 60,
                          height: 1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -2.8,
                          color: _wr('onSurface'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          _s.tgYearDaysWord(p.daysTotal),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: _wr('onSurfaceVariant'),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _s.tgYearsAndDays(
                              p.yearsCompleted,
                              p.daysIntoYear,
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: _wr('primary'),
                            ),
                          ),
                          if (start != null)
                            Text(
                              _s.tgYearSince(_formatDate(start)),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: _wr('onSurfaceVariant'),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _monthsGrid(p, dot: 9, gap: 5),
                      const SizedBox(width: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 15, vertical: 11),
                        decoration: BoxDecoration(
                          color: _wr('surfaceContainer'),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${p.daysToNextAnniversary}',
                              style: TextStyle(
                                fontSize: 22,
                                height: 1.05,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                color: _wr('primary'),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _s.tgYearToAnniversary(p.yearsCompleted + 1),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _wr('onSurfaceVariant'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ),
        ),
      ),
    );
  }

  /// Сетка месяцев для превью «Календаря лет».
  ///
  /// Колонок всегда двенадцать, рядов — шесть на каждое прожитое шестилетие,
  /// как в нативном виджете. Точка мельчает, число колонок не меняется.
  Widget _monthsGrid(YearProgress p, {required double dot, required double gap}) {
    final rows = (p.monthsCompleted ~/ 72 + 1) * 6;
    final shrink = 6 / rows;
    return CustomPaint(
      size: Size(
        (12 * dot + 11 * gap) * shrink,
        (rows * dot + (rows - 1) * gap) * shrink,
      ),
      painter: _MonthsGridPainter(
        filled: p.monthsCompleted,
        rows: rows,
        dot: dot * shrink,
        gap: gap * shrink,
        past: _wr('primary'),
        current: _wr('tertiary'),
        future: _wr('trackOnSurface'),
      ),
    );
  }

  /// Дата цифрами, как в подписи «с 30.09.2020».
  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.'
      '${d.month.toString().padLeft(2, '0')}.${d.year}';

  /// Подпись пустого состояния: дата начала не задана, считать нечего.
  Widget _widgetEmptyLabel(Color color) => Center(
        child: Text(
          _s.tgYearNoStartDate,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      );

  /// Отдаём виджету «Настроение» сегодняшние отметки обоих и неделю.
  ///
  /// Неделя — семь пар «моё/партнёра» в процентах высоты столбика. Балл
  /// настроения в приложении от 1 до 5, поэтому переводим его в проценты;
  /// день без отметки уезжает как -1 и рисуется пустой подложкой, а не нулём:
  /// «не отмечался» и «было плохо» — разные вещи.
  Future<void> _syncMoodTilesWidget() async {
    final today = DateTime.now();
    final partnerUid = _pair.partnerUid;

    MoodEntry? entryOf(List<MoodEntry> list) =>
        list.isNotEmpty ? list.first : null;

    int percentOf(MoodEntry? e) =>
        e == null ? -1 : (((e.score - 1) / 4) * 80 + 20).round().clamp(20, 100);

    final week = <List<int>>[];
    var matched = 0;
    // От понедельника этой недели к воскресенью.
    final monday = today.subtract(Duration(days: today.weekday - 1));
    for (var i = 0; i < 7; i++) {
      final day = DateTime(monday.year, monday.month, monday.day + i);
      final mine = entryOf(_moodService.myEntriesForDay(day));
      final theirs = partnerUid.isEmpty
          ? null
          : entryOf(_moodService.partnerEntriesForDay(partnerUid, day));
      week.add([percentOf(mine), percentOf(theirs)]);
      if (mine != null && theirs != null && mine.score == theirs.score) {
        matched++;
      }
    }

    final myToday = entryOf(_moodService.myEntriesForDay(today));
    final partnerToday = partnerUid.isEmpty
        ? null
        : entryOf(_moodService.partnerEntriesForDay(partnerUid, today));

    await HomeWidgetService.instance.syncMoodTiles(
      groupId: _pair.pairId,
      myLabel: myToday == null
          ? ''
          : myToday.labelFor(MoodGenders.mine),
      myMoodId: myToday?.moodId ?? '',
      partnerLabel: partnerToday == null
          ? ''
          : partnerToday.labelFor(_partnerGender),
      partnerName: _pair.partnerDisplayName.trim(),
      week: week,
      matchedDays: matched,
    );
  }

  /// Отдаём виджету «До встречи» ближайшие обратные отсчёты. Остаток виджет
  /// считает сам; полоса идёт от даты пары.
  Future<void> _syncCountdownWidget() async {
    await HomeWidgetService.instance.syncCountdownEvents(
      groupId: _pair.pairId,
      events: countdownEventsFor(
        _timerService.timers,
        now: DateTime.now(),
        dateLabel: _formatDayMonth,
      ),
      from: _togetherStart(),
    );
  }

  /// Отдаём виджету «Скучаю» свежие счётчики обоих.
  Future<void> _syncMissWidget() async {
    final partnerName = _pair.partnerDisplayName.trim();
    await HomeWidgetService.instance.syncMiss(
      groupId: _pair.pairId,
      myCount: _missCounts[widget.userData.uid] ?? 0,
      partnerCount: _missCounts[_pair.partnerUid] ?? 0,
      partnerName: partnerName,
      partnerInitial:
          partnerName.isEmpty ? '' : partnerName.characters.first.toUpperCase(),
      partnerAvatarUrl: _pair.partnerAvatarUrl,
    );
  }





  /// Сегменты выбора размера: «2×2 · 4×2 · 4×4». Каждый размер — отдельный
  /// провайдер, поэтому выбор меняет и превью, и то, что уйдёт на рабочий стол.
  Widget _sizePicker({
    required List<_WidgetSizeOption> options,
    required int selected,
    required ValueChanged<int> onSelect,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onSelect(i),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  // Высота минимальная, а не жёсткая: при системном шрифте
                  // 1.3 метка «4×2» с подписью не влезала в 36 точек, и
                  // каждая пилюля рисовала полосу «BOTTOM OVERFLOWED BY 3.0
                  // PIXELS» — а таких рядов в каталоге полтора десятка.
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected ? _cs.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        options[i].label,
                        style: TextStyle(
                          fontFamily: 'Onest',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          fontVariations: const [FontVariation('wght', 700)],
                          color: i == selected
                              ? _cs.onPrimary
                              : _cs.onSurfaceVariant,
                        ),
                      ),
                      if (options[i].hint != null)
                        Text(
                          options[i].hint!,
                          style: TextStyle(
                            fontFamily: 'Onest',
                            fontSize: 9.5,
                            height: 1.1,
                            color: (i == selected
                                    ? _cs.onPrimary
                                    : _cs.onSurfaceVariant)
                                .withValues(alpha: 0.75),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGalleryItem({
    required String title,
    required String subtitle,
    required String svgString,
    required String qualifiedName,
    Widget? preview,
    String? widgetType,
    Widget? expandedContent,
    bool isExpanded = false,
    VoidCallback? onToggleExpand,
    List<_WidgetSizeOption> sizes = const [],
    bool locked = false,
    ({String label, IconData icon, VoidCallback onTap})? extraAction,
  }) {
    // С выбором размера превью и кнопка работают с выбранным вариантом,
    // без него — со старыми параметрами карточки.
    final hasSizes = sizes.isNotEmpty;
    final choiceKey = widgetType ?? qualifiedName;
    final index = hasSizes
        ? (_sizeChoice[choiceKey] ?? 0).clamp(0, sizes.length - 1)
        : 0;
    final chosen = hasSizes ? sizes[index] : null;
    final effectivePreview = chosen != null ? chosen.previewBuilder() : preview;
    final effectiveName = chosen?.qualifiedName ?? qualifiedName;

    return _buildGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Заголовок ──
          GestureDetector(
            onTap: onToggleExpand,
            behavior: HitTestBehavior.opaque,
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _cs.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: SvgPicture.string(
                      svgString,
                      width: 22,
                      height: 22,
                      colorFilter: ColorFilter.mode(
                          _cs.onPrimaryContainer, BlendMode.srcIn),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontFamily: 'Unbounded',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
                          color: _cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontFamily: 'Onest',
        fontVariations: const [FontVariation('wght', 400)],
                          fontSize: 12.5,
                          color: _cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                // Чип замка — метка «это по Плюсу» у самой карточки. Стоит
                // рядом с названием, а не поверх превью: смысл витрины в том,
                // чтобы виджет было видно.
                if (locked)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
                    decoration: BoxDecoration(
                      color: _cs.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_rounded,
                            size: 13, color: _cs.onSecondaryContainer),
                        const SizedBox(width: 4),
                        Text(
                          'Togetherly+',
                          style: AppFonts.onest(
                            size: 11,
                            weight: 700,
                            color: _cs.onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (onToggleExpand != null)
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 250),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: _cs.onSurfaceVariant,
                      size: 24,
                    ),
                  ),
              ],
            ),
          ),
          // ── Выбор размера ──
          if (hasSizes) ...[
            const SizedBox(height: 14),
            _sizePicker(
              options: sizes,
              selected: index,
              onSelect: (i) {
                setState(() => _sizeChoice[choiceKey] = i);
                unawaited(_saveSizeChoice());
              },
            ),
          ],
          if (effectivePreview != null) ...[
            const SizedBox(height: 14),
            // Переключение размера меняет пропорции — плавно, а не рывком.
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              // Ширину превью держим в пропорции к реальному виджету. Раньше
              // любое превью растягивалось на всю карточку, и квадрат 2×2
              // рисовался шириной в четыре ячейки: огромное пустое поле,
              // аватары-крошки по углам и потерянный текст. Ячеек в ряду
              // четыре, поэтому 2×2 занимает половину, 1×1 — четверть.
              child: LayoutBuilder(builder: (context, box) {
                final factor = _previewWidthFactor(chosen?.label);
                final target = box.maxWidth * factor;
                // Ширина превью на экране 360 dp — та, под которую подобраны
                // кегли внутри. Уже — рисуем в этой ширине и ужимаем целиком,
                // шире — оставляем как есть, поэтому на привычных экранах
                // ничего не меняется.
                final base = kPreviewDesignWidth * factor;
                return Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: target,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: math.max(target, base),
                        // Превью — картинка виджета рабочего стола, а не текст
                        // интерфейса: его геометрия задана в точках и
                        // системному шрифту не подчиняется. На эмуляторе с
                        // `font_scale 1.3` подписи внутри распирали превью, и
                        // каталог шёл полосами переполнения — у «Дней вместе»
                        // на 59 пикселей, у настроений на 22, у обратного
                        // отсчёта на 14. Сам виджет на столе рисует
                        // RemoteViews со своими размерами, и крупный шрифт его
                        // не меняет: превью обязано показывать ровно это.
                        child: MediaQuery.withNoTextScaling(
                            child: effectivePreview),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
          // ── Кнопка: поставить или открыть покупку ──
          // Под замком кнопка ведёт на экран Плюса, а не в постановку виджета:
          // смотреть можно, ставить нельзя. Тональная заливка, потому что
          // восемь ярких кнопок подряд превращают каталог в рекламный щит.
          if (locked) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton.tonalIcon(
                onPressed: _openPlusScreen,
                icon: const Icon(Icons.lock_open_rounded, size: 18),
                label: Text(
                  _s.plusUnlock,
                  style: AppFonts.onest(size: 14, weight: 700),
                ),
                // Тональная заливка оставлена намеренно (восемь ярких кнопок
                // подряд превращают каталог в рекламный щит), форма — общая.
                style: FilledButton.styleFrom(
                  backgroundColor: _cs.secondaryContainer,
                  foregroundColor: _cs.onSecondaryContainer,
                ),
              ),
            ),
          ] else ...[
            if (extraAction != null) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton.tonalIcon(
                  onPressed: extraAction.onTap,
                  icon: Icon(extraAction.icon, size: 18),
                  label: Text(
                    extraAction.label,
                    style: const TextStyle(
                      fontFamily: 'Onest',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      fontVariations: [FontVariation('wght', 700)],
                    ),
                  ),
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                ),
              ),
            ],
          ],
          if (!locked && _canPinWidgets) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton.icon(
                onPressed: () =>
                    _pinWidget(effectiveName, widgetType: widgetType),
                icon: const Icon(Icons.add_to_home_screen_rounded, size: 18),
                label: Text(
                  LocaleService.current.addToHomeScreen,
                  style: const TextStyle(
                    fontFamily: 'Onest',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
                  ),
                ),
                style: FilledButton.styleFrom(padding: EdgeInsets.zero),
              ),
            ),
          ] else if (Platform.isIOS) ...[
            // На iPhone виджеты ставит система, программного «закрепить» нет.
            // Без этой строки карточка выглядит витриной без кнопки, и человек
            // не понимает, что делать дальше.
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 16, color: _cs.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    LocaleService.current.addWidgetFromHomeHint,
                    style: TextStyle(
                      fontFamily: 'Onest',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
          // ── Раскрываемое содержимое ──
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeInOut,
            child: expandedContent != null && isExpanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 20),
                      Divider(color: _cs.outlineVariant, height: 1),
                      const SizedBox(height: 16),
                      expandedContent,
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // ВИДЖЕТ-ПРЕВЬЮ: Счётчик дней
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildDaysCounterPreview() {
    final s = LocaleService.current;
    // Берём тот же активный таймер, что и виджет на рабочем столе
    final counter = counterStart(
      chosen: _widgetTimer ?? _timerService.systemTimer,
      systemTimer: _timerService.systemTimer,
      groupStart: _pair.startDate,
      anniversary: _pair.anniversaryDate,
    );
    final start = counter.start;
    final totalDays = counter.days;
    final startLabel = start != null
        ? '${start.day.toString().padLeft(2, '0')}.${start.month.toString().padLeft(2, '0')}.${start.year}'
        : '';

    final myGender = widget.userData.gender?.name ?? '';
    final partnerGender = _ws.firstPartnerData?.gender.isNotEmpty == true
        ? _ws.firstPartnerData!.gender
        : '';

    // Подпись считается тем же правилом, что и на самом виджете: годы
    // календарные, а до первой годовщины счёт идёт на месяцы.
    final yearsText = start != null
        ? togetherAlreadyCaption(
            YearProgress.between(
                counter.pauses.countFrom(start, DateTime.now()), DateTime.now()),
            s,
          )
        : '';

    final myAvatar = widget.userData.avatarUrl;
    final partnerAvatar = _pair.partnerAvatarUrl;
    final showPhotos =
        _daysPhotosEnabled && myAvatar.isNotEmpty && partnerAvatar.isNotEmpty;

    // Две комнатки, как на столе (13.12.2026): цвет стен — тот же, что в
    // «Чем заняты», кто свой аватар не собрал — образ по умолчанию по полу.
    return ListenableBuilder(
      listenable: AvatarService.instance,
      builder: (context, _) {
        final svc = AvatarService.instance;
        svc.ensureLoaded();
        return DaysRoomsView(
          me: svc.mine ?? AvatarLook.defaultFor(myGender == 'male' ? 'male' : 'female'),
          partner: svc.partner ??
              AvatarLook.defaultFor(partnerGender.isNotEmpty ? partnerGender : (myGender == 'female' ? 'male' : 'female')),
          myWall: _doingMine?.wall ?? _cs.primaryContainer,
          partnerWall: _doingPartner?.wall ?? _cs.tertiaryContainer,
          days: '$totalDays',
          unit: s.tgYearDaysUnit(totalDays),
          caption: yearsText,
          since: start == null ? startLabel : widgetSinceLong(start),
          myPhoto: showPhotos ? _daysPreviewPhoto(myAvatar) : null,
          partnerPhoto: showPhotos ? _daysPreviewPhoto(partnerAvatar) : null,
        );
      },
    );
  }

  /// Фото профиля для комнатки в режиме «Наши фото»: круг и бумажный ободок
  /// рисует [DaysRoomsView], здесь только снимок.
  Widget _daysPreviewPhoto(String url) => ColoredBox(
        color: _t.primary.withValues(alpha: 0.1),
        child: StorageImage(
          imageUrl: url,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => Icon(Icons.person_rounded, color: _t.primary.withValues(alpha: 0.5)),
        ),
      );

  /// Карточка настройки «Наши фото на виджете Дни вместе» (за коины).
  Widget _buildDaysPhotosCard() {
    final ud = widget.userData;
    final owned = ud.ownsFeature(UserData.featureDaysWidgetPhotos);
    final hasMyPhoto = ud.avatarUrl.isNotEmpty;
    final hasPartnerPhoto = _pair.partnerAvatarUrl.isNotEmpty;
    final bothPhotos = hasMyPhoto && hasPartnerPhoto;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _t.primary.withOpacity(0.05),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.face_retouching_natural_rounded, color: _t.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  LocaleService.current.ourPhotosInsteadOfDrawing,
                  style: AppFonts.onest(size: 14, weight: 700, color: _t.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            LocaleService.current.daysPhotosDescription,
            style: AppFonts.onest(size: 12, color: _t.textSecondary),
          ),
          const SizedBox(height: 14),
          if (!owned)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _daysPhotosBusy ? null : _buyDaysPhotos,
                icon: _daysPhotosBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.lock_open_rounded, size: 18),
                label: Text(
                  LocaleService.current.unlockForCoins(_daysPhotosPrice),
                ),
              ),
            ),
          if (!owned) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _daysPhotosBusy ? null : _tryDaysPhotosTrial,
                icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
                label: Text(LocaleService.current.adTrialPhotoSlot),
              ),
            ),
          ]
          else ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _daysPhotosEnabled,
              onChanged:
                  (_daysPhotosBusy || !bothPhotos) ? null : _setDaysPhotos,
              title: Text(
                LocaleService.current.showOurPhotos,
                style: AppFonts.onest(size: 13, weight: 600, color: _t.textPrimary),
              ),
            ),
            if (!bothPhotos)
              Text(
                hasMyPhoto
                    ? LocaleService.current.partnerNoProfilePhoto
                    : LocaleService.current.addYourProfilePhoto,
                style: AppFonts.onest(size: 11, color: Colors.red.shade400),
              ),
          ],
        ],
      ),
    );
  }

  /// Проба «наших фото» в виджете дней: неделя за один просмотр рекламы.
  Future<void> _tryDaysPhotosTrial() async {
    final ud = widget.userData;
    setState(() => _daysPhotosBusy = true);
    try {
      if (!await ensureAdReady(_rewardedAd)) {
        if (mounted) showAdNote(context, LocaleService.current.adNotReady);
        return;
      }
      final earned = await _rewardedAd.show(uid: PocketBaseService().userId ?? '');
      unawaited(_rewardedAd.load());
      if (!mounted) return;
      if (!earned) {
        await showAdNotEarned(context);
        return;
      }
      final res =
          await ud.takeAdGrant(AdGrantKind.widgetPhoto, 'days_widget_photos');
      await untilAppVisible();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(res.kind == AdGrantOutcome.ok
            ? LocaleService.current.adTrialTaken
            : LocaleService.current.adRewardLimitReached),
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      if (mounted) setState(() => _daysPhotosBusy = false);
    }
  }

  Future<void> _buyDaysPhotos() async {
    final ud = widget.userData;
    if (_daysPhotosBusy || ud.ownsFeature(UserData.featureDaysWidgetPhotos)) {
      return;
    }
    if (ud.coins < _daysPhotosPrice) {
      _showDaysPhotosSnack(
        LocaleService.current.notEnoughCoinsNeed(_daysPhotosPrice),
      );
      return;
    }
    setState(() => _daysPhotosBusy = true);
    final ok = await ud.purchaseFeature(UserData.featureDaysWidgetPhotos);
    if (!mounted) return;
    setState(() => _daysPhotosBusy = false);
    if (ok) {
      await _setDaysPhotos(true); // сразу включаем после покупки
      if (mounted) _showDaysPhotosSnack(LocaleService.current.daysPhotosDone);
    } else {
      _showDaysPhotosSnack(LocaleService.current.purchaseFailedTryLater);
    }
  }

  Future<void> _setDaysPhotos(bool enabled) async {
    setState(() {
      _daysPhotosEnabled = enabled;
      _daysPhotosBusy = true;
    });
    // Сервис отвечает тем, что вышло на самом деле: аватарки могут не
    // скачаться, и тогда на рабочем столе остаётся рисунок. Пока ответ никто не
    // смотрел, тумблер обещал фото, которых там нет.
    final applied = await HomeWidgetService.instance.setDaysCounterPhotos(
      groupId: _pair.pairId,
      enabled: enabled,
      myAvatarUrl: widget.userData.avatarUrl,
      partnerAvatarUrl: _pair.partnerAvatarUrl,
    );
    if (!mounted) return;
    setState(() {
      _daysPhotosEnabled = applied;
      _daysPhotosBusy = false;
    });
    if (enabled && !applied) {
      _showDaysPhotosSnack(LocaleService.current.daysPhotosFailed);
    }
  }

  void _showDaysPhotosSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // ВИДЖЕТ-ПРЕВЬЮ: Лепестковый таймер
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildPetalTimerPreview() {
    final timer = _widgetTimer;

    if (timer == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
        decoration: BoxDecoration(
          color: _t.primary.withOpacity(0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _t.primary.withOpacity(0.08)),
        ),
        child: Column(
          children: [
            Icon(
              Icons.timer_off_rounded,
              size: 36,
              color: _t.textMuted,
            ),
            const SizedBox(height: 8),
            Text(
              LocaleService.current.noTimersWidget,
              style: AppFonts.onest(size: 13, color: _t.textMuted),
            ),
          ],
        ),
      );
    }

    return Center(
      child: RepaintBoundary(
        child: SizedBox(
          width: 200,
          height: 200,
          child: PetalTimerDial(
            theme: _t,
            startDate: timer.dialStart(DateTime.now()),
            isCountdown: timer.isCountdown,
            pauses: timer.activePauses,
          ),
        ),
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // ВЫБОР ТАЙМЕРА ДЛЯ ВИДЖЕТА
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildTimerSelector() {
    final timers = _timerService.timers;

    if (timers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          LocaleService.current.noTimersAddHint,
          style: AppFonts.onest(size: 12, color: _t.textMuted),
        ),
      );
    }

    final defaultId = (_widgetTimer ?? timers.first).id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          LocaleService.current.selectTimerForWidget,
          style: AppFonts.onest(size: 12, weight: 600, color: _t.textSecondary),
        ),
        const SizedBox(height: 10),
        ...timers.map((timer) {
          final isSelected = timer.id == (_widgetTimerId ?? defaultId);
          return GestureDetector(
            onTap: () => _selectWidgetTimer(timer),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF8B5CF6).withOpacity(0.1)
                    : _t.surfaceMuted,
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF8B5CF6)
                      : _t.divider,
                  width: isSelected ? 1.5 : 1,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  SymbolIcon(
                    SymbolCatalog.nameFromStored(timer.emoji),
                    size: 20,
                    color: isSelected ? _t.primary : _t.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          timer.title,
                          style: AppFonts.onest(size: 13, weight: 600, color: isSelected
                                ? _t.primary
                                : _t.primary.withOpacity(0.8)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${timer.daysElapsed.abs()} '
                          '${timer.isCountdown ? LocaleService.current.daysShortLeft : LocaleService.current.daysShortElapsed} • ${timer.formattedStartDate}',
                          style: AppFonts.onest(size: 11, color: _t.textMuted),
                        ),
                      ],
                    ),
                  ),
                  if (isSelected)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: const Color(0xFF8B5CF6),
                    ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // ВИДЖЕТ-ПРЕВЬЮ: Фото дня
  // ════════════════════════════════════════════════════════════════════════════

  // ════════════════════════════════════════════════════════════════════════════
  // НАСТРОЙКИ ФОТО ДНЯ
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildPhotoDayExpandedContent() {
    final s = LocaleService.current;
    final hasWidgets = _personalWidgetIds.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _t.primary.withOpacity(0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _t.primary.withOpacity(0.18)),
          ),
          child: Row(
            children: [
              Icon(Icons.photo_library_rounded, size: 18, color: _t.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _pair.partnerName.isNotEmpty
                      ? LocaleService.current
                          .personalPhotosHelp(_pair.partnerName)
                      : LocaleService.current.personalPhotosHelpShort,
                  style: AppFonts.onest(size: 11, height: 1.35, color: _t.textSecondary),
                ),
              ),
            ],
          ),
        ),
        // Раздел строится по номерам виджетов Android; на iPhone их нет, и
        // он врал «Виджет ещё не добавлен» (обращение 284)
        if (!Platform.isIOS) ...[
          const SizedBox(height: 16),
          Text(
            s.widgetInstances,
            style: AppFonts.onest(size: 13, weight: 700, color: _t.primary.withOpacity(0.8)),
          ),
          const SizedBox(height: 10),
          _buildPhotoDayWidgetSelector(
            ids: _personalWidgetIds,
            selectedId: _selectedPersonalWidgetId,
            isPartner: false,
          ),
        ],
        if (hasWidgets) ...[
          const SizedBox(height: 12),
          _buildGlassCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.saveToMemoryLane,
                        style: AppFonts.onest(size: 12, weight: 600, color: _t.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        LocaleService.current.uploadedPhotosToMemoryLane,
                        style: AppFonts.onest(size: 11, color: _t.textMuted),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: _savePhotoAsMemory,
                  activeColor: _t.primary,
                  onChanged: _toggleSavePhotoAsMemory,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPartnerPhotoExpandedContent() {
    final partnerName = _pair.partnerName.isNotEmpty
        ? _pair.partnerName
        : LocaleService.current.partnerFallback;
    final partnerSharedCount = _ws.firstPartnerData?.sharedPhotoCount ?? 0;
    // Сколько фото показываю партнёру я. Одиночное поле считается за фото,
    // даже когда карусель пуста: у пар, отправлявших фото сразу по обоим
    // направлениям, живо именно оно — и именно его человек не мог убрать.
    final mySharedCount = _ws.myData?.sharedPhotoCount ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _t.primary.withOpacity(0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _t.primary.withOpacity(0.18)),
          ),
          child: Row(
            children: [
              Icon(Icons.favorite_rounded, size: 18, color: _t.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  partnerSharedCount > 0
                      ? LocaleService.current.partnerSharesPhotosHelp(
                          partnerName, partnerSharedCount)
                      : LocaleService.current
                          .partnerNotSharedHelp(partnerName),
                  style: AppFonts.onest(size: 11, height: 1.35, color: _t.textSecondary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_t.primary.withOpacity(0.92), _t.primary],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: ElevatedButton.icon(
              onPressed: _showPhotoForPartnerSourcePicker,
              icon: const Icon(Icons.favorite_rounded, size: 18),
              label: Text(
                LocaleService.current.selectPhotosForPartner,
                style: AppFonts.onest(size: 13, weight: 700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
            ),
          ),
        ),
        if (mySharedCount > 0) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              color: _t.primary.withOpacity(0.06),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    LocaleService.current.youSharePhotosWithPartner(
                      partnerName,
                      mySharedCount,
                    ),
                    style: AppFonts.onest(
                      size: 12,
                      height: 1.3,
                      color: _t.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _clearPhotosForPartner,
                  style: TextButton.styleFrom(foregroundColor: _t.primary),
                  child: Text(
                    LocaleService.current.stopSharingPhotos,
                    style: AppFonts.onest(size: 12, weight: 700),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        _buildGlassCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trKey('partnerTaskPhotosTitle'),
                      style: AppFonts.onest(size: 12, weight: 600, color: _t.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trKey('partnerTaskPhotosHint').replaceAll('{name}', partnerName),
                      style: AppFonts.onest(size: 11, color: _t.textMuted),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: _partnerTaskPhotos,
                activeColor: _t.primary,
                onChanged: _togglePartnerTaskPhotos,
              ),
            ],
          ),
        ),
        // На iPhone номеров виджетов нет, раздел только путал (обращение 284)
        if (!Platform.isIOS) ...[
          const SizedBox(height: 16),
          Text(
            LocaleService.current.widgetInstances,
            style: AppFonts.onest(size: 13, weight: 700, color: _t.primary.withOpacity(0.8)),
          ),
          const SizedBox(height: 10),
          _buildPhotoDayWidgetSelector(
            ids: _partnerWidgetIds,
            selectedId: _selectedPartnerWidgetId,
            isPartner: true,
          ),
        ],
      ],
    );
  }


  Widget _buildPhotoDayWidgetSelector({
    required List<int> ids,
    int? selectedId,
    required bool isPartner,
  }) {
    final s = LocaleService.current;
    if (ids.isEmpty) {
      return _buildGlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.widgetNotAddedYet,
              style: AppFonts.onest(size: 13, weight: 700, color: _t.textSecondary),
            ),
            const SizedBox(height: 6),
            Text(
              s.addedWidgetsWillAppearHere,
              style: AppFonts.onest(size: 12, color: _t.textMuted),
            ),
          ],
        ),
      );
    }

    return Column(
      children: ids.asMap().entries.map((entry) {
        final index = entry.key;
        final widgetId = entry.value;
        final isSelected = widgetId == selectedId;
        final widgetName = _photoDayWidgetNames[widgetId]?.trim();
        final ownPhotoPath = _photoDayWidgetOwnPhotoPaths[widgetId];

        // Счёт фото в виджете
        final int photoCount = isPartner
            ? (_ws.firstPartnerData?.sharedPhotoCount ?? 0)
            : (_photoDayWidgetUrls[widgetId]?.length ?? 0);

        final rotationType = _photoDayWidgetRotationType[widgetId] ?? 'unlock';
        final rotationInterval =
            _photoDayWidgetRotationInterval[widgetId] ?? 60;
        final hasCarousel = photoCount >= 2;
        final String summary = photoCount == 0
            ? (isPartner
                  ? LocaleService.current.noPhotosFromPartner
                  : LocaleService.current.noPhotosAdded)
            : !hasCarousel
            ? LocaleService.current.onePhotoNoCarousel
            : rotationType == 'unlock'
            ? LocaleService.current.photoCountOnUnlock(photoCount)
            : LocaleService.current.photoCountInterval(
                photoCount, _intervalLabel(rotationInterval));

        VoidCallback onTapThumb = isPartner
            ? () => _showPartnerWidgetRotationEditor(widgetId)
            : () => _showPhotoDayPhotoSourcePicker(widgetId);

        return GestureDetector(
          onTap: () => _selectPhotoDayWidget(widgetId),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: isSelected
                  ? _t.primary.withOpacity(0.08)
                  : _t.surfaceMuted,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? _t.primary : _t.divider,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                GestureDetector(
                  onTap: onTapThumb,
                  child: Stack(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: _t.surfaceMuted,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected
                                ? _t.primary.withOpacity(0.35)
                                : _t.divider,
                            width: isSelected ? 1.5 : 1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ownPhotoPath != null && ownPhotoPath.isNotEmpty
                            ? (ownPhotoPath.startsWith('http') || ownPhotoPath.startsWith('gs://') || ownPhotoPath.startsWith('sb://') || ownPhotoPath.startsWith('pb://')
                                  ? StorageImage(
                                      imageUrl: ownPhotoPath,
                                      fit: BoxFit.cover,
                                      memCacheWidth: 160,
                                      memCacheHeight: 160,
                                      errorWidget: (_, __, ___) => Icon(
                                        Icons.photo_camera_back_rounded,
                                        color: _t.textMuted,
                                        size: 20,
                                      ),
                                    )
                                  : Image.file(
                                      File(ownPhotoPath),
                                      fit: BoxFit.cover,
                                    ))
                            : Icon(
                                isPartner
                                    ? Icons.favorite_rounded
                                    : Icons.photo_camera_back_rounded,
                                color: _t.textMuted,
                                size: 20,
                              ),
                      ),
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: _t.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: Icon(
                            isPartner
                                ? Icons.access_time_rounded
                                : Icons.edit_rounded,
                            size: 10,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (photoCount > 1)
                        Positioned(
                          top: 2,
                          left: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '$photoCount',
                              style: AppFonts.onest(size: 9, weight: 700, color: Colors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widgetName?.isNotEmpty == true
                                  ? widgetName!
                                  : s.widgetSlotTitle(index),
                              style: AppFonts.onest(size: 13, weight: 700, color: isSelected
                                    ? _t.primary
                                    : _t.textPrimary),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () =>
                                _showPhotoDayWidgetNameEditor(widgetId, index),
                            child: Icon(
                              Icons.edit_rounded,
                              size: 16,
                              color: isSelected
                                  ? _t.primary
                                  : _t.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        summary,
                        style: AppFonts.onest(size: 11, color: _t.textMuted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Icon(Icons.check_circle_rounded, size: 20, color: _t.primary),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  String _intervalLabel(int minutes) =>
      LocaleService.current.intervalLabel(minutes);

  Future<void> _showPartnerWidgetRotationEditor(int widgetId) async {
    await _selectPhotoDayWidget(widgetId);
    if (!mounted) return;

    final hws = HomeWidgetService.instance;
    final partnerCount = _ws.firstPartnerData?.sharedPhotoCount ?? 0;
    // Сырое значение бывает `none` (пока снимок был один) — в редакторе это
    // выглядело как «режим не выбран». Показываем тот, который и так работает.
    String rotationType =
        rotationTypeForEditor(await hws.getPhotoDayWidgetRotationType(widgetId));
    int rotationInterval = await hws.getPhotoDayWidgetRotationInterval(
      widgetId,
    );

    if (!mounted) return;
    await showModalSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            void update(VoidCallback fn) => setSheetState(fn);
            final canRotate = partnerCount >= 2;
            return Container(
              decoration: BoxDecoration(
                color: _t.cardSurface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).padding.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: _t.divider,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    LocaleService.current.partnerPhotoTitle,
                    style: AppFonts.onest(size: 18, weight: 700, color: _t.primary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    canRotate
                        ? LocaleService.current
                            .partnerSharedCountHelp(partnerCount)
                        : partnerCount == 1
                        ? LocaleService.current.partnerSharedOnePhoto
                        : LocaleService.current.partnerNotSharedYet,
                    style: AppFonts.onest(size: 12, color: _t.textSecondary),
                  ),
                  if (canRotate) ...[
                    const SizedBox(height: 20),
                    Text(
                      LocaleService.current.changePhotosLabel,
                      style: AppFonts.onest(size: 14, weight: 700, color: _t.primary),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildRotationRadio(
                            title: LocaleService.current.onUnlockOption,
                            value: 'unlock',
                            groupValue: rotationType,
                            onChanged: (v) =>
                                update(() => rotationType = v ?? 'unlock'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildRotationRadio(
                            title: LocaleService.current.byTimeOption,
                            value: 'time',
                            groupValue: rotationType,
                            onChanged: (v) =>
                                update(() => rotationType = v ?? 'time'),
                          ),
                        ),
                      ],
                    ),
                    if (rotationType == 'time') ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: _t.surfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: rotationInterval,
                            isExpanded: true,
                            items: [
                              DropdownMenuItem(
                                value: 15,
                                child: Text(LocaleService.current.every15Minutes),
                              ),
                              DropdownMenuItem(
                                value: 30,
                                child: Text(LocaleService.current.every30Minutes),
                              ),
                              DropdownMenuItem(
                                value: 60,
                                child: Text(LocaleService.current.everyHourOption),
                              ),
                              DropdownMenuItem(
                                value: 180,
                                child: Text(LocaleService.current.every3HoursOption),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                update(() => rotationInterval = v);
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () async {
                        await hws.setPhotoDayWidgetRotationType(
                          widgetId,
                          canRotate ? rotationType : 'none',
                        );
                        await hws.setPhotoDayWidgetRotationInterval(
                          widgetId,
                          rotationInterval,
                        );
                        await hws.refreshPhotoOfDay(
                          _pair.pairId,
                          widgetId: widgetId,
                        );
                        if (mounted) {
                          await _loadPhotoDayWidgets();
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _t.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        LocaleService.current.save,
                        style: AppFonts.onest(size: 15, weight: 700),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildRotationRadio({
    required String title,
    required String value,
    required String groupValue,
    required ValueChanged<String?> onChanged,
  }) {
    final isSelected = value == groupValue;
    return GestureDetector(
      onTap: () => onChanged(value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected ? _t.primary.withOpacity(0.1) : Colors.transparent,
          border: Border.all(
            color: isSelected ? _t.primary : _t.divider,
            width: isSelected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: isSelected ? _t.primary : _t.textMuted,
              size: 18,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                title,
                style: AppFonts.onest(size: 12, color: isSelected ? _t.primary : _t.textSecondary).copyWith(fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // КАРТОЧКА: Настроение на экране блокировки
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildLockScreenMoodCard() {
    final s = LocaleService.current;
    final today = DateTime.now();
    final myEntries = _moodService.myEntriesForDay(today);
    final myEntry = myEntries.isNotEmpty ? myEntries.first : null;
    final partnerUid = _pair.partners.isNotEmpty
        ? _pair.partners.first.uid
        : '';
    final partnerEntries = partnerUid.isNotEmpty
        ? _moodService.partnerEntriesForDay(partnerUid, today)
        : <MoodEntry>[];
    final partnerEntry = partnerEntries.isNotEmpty
        ? partnerEntries.first
        : null;
    final myName = _ws.myData?.displayName.isNotEmpty == true
        ? _ws.myData!.displayName
        : s.me;
    final partnerName = _pair.partnerName.isNotEmpty
        ? _pair.partnerName
        : s.partner;

    return _buildGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Заголовок ──
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _t.primary.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.lock_clock_outlined,
                  size: 20,
                  color: _t.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.lockScreenMood,
                      style: AppFonts.onest(size: 15, weight: 700, color: _t.textPrimary),
                    ),
                    Text(
                      s.lockScreenMoodSubtitle,
                      style: AppFonts.onest(size: 11, color: _t.textMuted),
                    ),
                  ],
                ),
              ),
              // Тумблер вкл/выкл
              Switch(
                value: _lockScreenMoodEnabled,
                onChanged: _toggleLockScreenMood,
                activeColor: _t.primary,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Превью: моё и партнёра ──
          AnimatedOpacity(
            opacity: _lockScreenMoodEnabled ? 1.0 : 0.4,
            duration: const Duration(milliseconds: 250),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    _t.primary.withOpacity(0.05),
                    _t.primary.withOpacity(0.1),
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _t.primary.withOpacity(0.1)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _buildLockMoodHalf(
                      entry: myEntry,
                      name: myName,
                      isLeft: true,
                      noMoodLabel: s.lockScreenMoodNoMood,
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 80,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          _t.divider.withOpacity(0),
                          _t.divider,
                          _t.divider.withOpacity(0),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: _buildLockMoodHalf(
                      entry: partnerEntry,
                      name: partnerName,
                      isLeft: false,
                      noMoodLabel: s.lockScreenMoodNoMood,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Подсказка ──
          if (!_lockScreenMoodEnabled) ...[
            const SizedBox(height: 10),
            Text(
              s.lockScreenMoodToggleSub,
              style: AppFonts.onest(size: 11, color: _t.textMuted),
              textAlign: TextAlign.center,
            ),
          ] else if (myEntry == null) ...[
            const SizedBox(height: 10),
            Text(
              s.lockScreenMoodSetHint,
              style: AppFonts.onest(size: 11, color: _t.textMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLockMoodHalf({
    required MoodEntry? entry,
    required String name,
    required bool isLeft,
    required String noMoodLabel,
  }) {
    return Column(
      crossAxisAlignment: isLeft
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          name,
          style: AppFonts.onest(size: 11, weight: 700, letterSpacing: 0.3, color: _t.textMuted),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 6),
        if (entry != null) ...[
          ClipOval(
            child: MoodImage(
              entry.imagePath,
              width: 48,
              height: 48,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            entry.labelFor(isLeft ? MoodGenders.mine : _partnerGender),
            style: AppFonts.onest(size: 12, weight: 700, color: _t.primary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ] else ...[
          const Text('😶', style: TextStyle(fontSize: 36)),
          const SizedBox(height: 4),
          Text(
            noMoodLabel,
            style: AppFonts.onest(size: 12, color: _t.textMuted),
          ),
        ],
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // ВИДЖЕТ-ПРЕВЬЮ: Настроение
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildMoodPreview() {
    final s = LocaleService.current;
    final today = DateTime.now();

    final myEntries = _moodService.myEntriesForDay(today);
    final partnerUid = _pair.partners.isNotEmpty
        ? _pair.partners.first.uid
        : '';
    final partnerEntries = partnerUid.isNotEmpty
        ? _moodService.partnerEntriesForDay(partnerUid, today)
        : <MoodEntry>[];

    final myName = _ws.myData?.displayName.isNotEmpty == true
        ? _ws.myData!.displayName
        : s.me;
    final partnerName = _pair.partnerName.isNotEmpty
        ? _pair.partnerName
        : s.partner;

    return MoodHeartsPreview(
      myEntries: myEntries,
      partnerEntries: partnerEntries,
      myName: myName,
      partnerName: partnerName,
      partnerGender: _partnerGender,
      primaryColor: _t.primary,
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // ВИДЖЕТ-ПРЕВЬЮ: Статистика отношений
  // ════════════════════════════════════════════════════════════════════════════

  /// Дни виджета «Статистика отношений» — одни для превью и рабочего стола.
  int _relationshipStatsDays() => counterStart(
        chosen: _timerService.defaultTimer ?? _timerService.systemTimer,
        systemTimer: _timerService.systemTimer,
        groupStart: _pair.startDate,
        anniversary: _pair.anniversaryDate,
      ).days;

  Widget _buildRelationshipStatsPreview() {
    final s = LocaleService.current;
    final daysNum = _relationshipStatsDays();

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _t.cardSurface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _t.cardBorder),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _buildSmallStatBox(
                  icon: Icons.calendar_today_rounded,
                  color: _t.iconCalendar,
                  value: '$daysNum',
                  label: s.daysTogetherStat,
                  bg: _t.iconCalendar.withOpacity(0.08),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildSmallStatBox(
                  icon: Icons.photo_library_rounded,
                  color: _t.iconPost,
                  value: '${_memoriesCount ?? 0}',
                  label: s.memoriesStat,
                  bg: _t.iconPost.withOpacity(0.08),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildSmallStatBox(
                  icon: Icons.brush_rounded,
                  color: _t.iconDraw,
                  value: '${_drawingsCount ?? 0}',
                  label: s.drawingsStat,
                  bg: _t.iconDraw.withOpacity(0.08),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildSmallStatBox(
                  icon: Icons.favorite_rounded,
                  color: _t.primary,
                  value: '${_missYouCount ?? 0}',
                  label: s.missYousStat,
                  bg: _t.primary.withOpacity(0.08),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSmallStatBox({
    required IconData icon,
    required Color color,
    required String value,
    required String label,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: _t.cardSurface,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 16),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: AppFonts.onest(size: 18, weight: 800, color: _t.textPrimary),
          ),
          Text(
            label,
            style: AppFonts.onest(size: 9, weight: 600, color: _t.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // PAIR WIDGET — раскрытые настройки
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildPairWidgetExpandedContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildMyTile(),
        const SizedBox(height: 12),
        _buildPartnerTile(),
        const SizedBox(height: 12),
        _buildSettingsSection(),
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // MY TILE (editable)
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildMyTile() {
    final data = _ws.myData ?? WidgetData(uid: '');

    return _buildGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Title ──
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [_t.primary, _t.primary.withOpacity(0.7)],
                  ),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.person_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _s.myWidget,
                    style: AppFonts.onest(size: 16, weight: 800, color: _t.textPrimary),
                  ),
                  Text(
                    _s.tapToEdit,
                    style: AppFonts.onest(size: 11, color: _t.textMuted),
                  ),
                ],
              ),
              const Spacer(),
              _buildEditBadge(),
            ],
          ),
          const SizedBox(height: 16),

          // ── Слоты ──
          _buildSlotRow(
            icon: Icons.emoji_emotions_outlined,
            iconColor: _t.iconMood,
            label: _s.mood,
            value: data.hasMood ? data.localizedMoodLabel : null,
            valueColor: Colors.white,
            trailing: data.hasMood
                ? ClipOval(
                    child: MoodImage(data.moodEmoji,
                        width: 24, height: 24, fit: BoxFit.cover))
                : null,
            onTap: () => _showMoodPicker(),
            onClear: data.hasMood
                ? () async {
                    // Единая точка очистки — атомарно во всех источниках.
                    await _moodService.clearMoodForToday();
                  }
                : null,
          ),
          _buildSlotRow(
            icon: Icons.chat_bubble_outline_rounded,
            iconColor: _t.primary,
            label: _s.status,
            value: data.hasStatus ? data.status : null,
            onTap: () => _showTextEditor(
              title: _s.status,
              hint: _s.statusHint,
              initial: data.status,
              maxLength: 50,
              onSave: (v) => _ws.updateStatus(v),
            ),
            onClear: data.hasStatus ? () => _ws.clearStatus() : null,
          ),
          _buildSlotRow(
            icon: Icons.mail_outline_rounded,
            iconColor: _t.primary,
            label: _s.message,
            value: data.hasMessage ? '«${data.message}»' : null,
            onTap: () => _showTextEditor(
              title: _s.message,
              hint: _s.messageHint,
              initial: data.message,
              maxLength: 200,
              onSave: (v) => _ws.updateMessage(v),
            ),
            onClear: data.hasMessage ? () => _ws.clearMessage() : null,
          ),
          _buildSlotRow(
            icon: Icons.photo_camera_outlined,
            iconColor: _t.iconPost,
            label: _s.photo,
            value: data.hasPhoto ? _s.photoUploaded : null,
            // Строка ведёт в выбор нового снимка, а миниатюра — в просмотр
            // нынешнего: своё фото тоже негде было разглядеть.
            trailing: data.hasPhoto
                ? GestureDetector(
                    onTap: () => openWidgetPhotoView(
                      context,
                      imageUrl: data.photoUrl!,
                      authorName: data.displayName.isNotEmpty
                          ? data.displayName
                          : null,
                      updatedAt: data.updatedAt,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: StorageImage(
                        imageUrl: data.photoUrl!,
                        width: 46,
                        height: 46,
                        fit: BoxFit.cover,
                        progressIndicatorBuilder:
                            (context, url, downloadProgress) {
                              return Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: _t.surfaceMuted,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: _t.primary,
                                      value: downloadProgress.progress,
                                    ),
                                  ),
                                ),
                              );
                            },
                        errorWidget: (context, url, error) => Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: _t.surfaceMuted,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.broken_image_rounded,
                            size: 18,
                            color: _t.textMuted,
                          ),
                        ),
                      ),
                    ),
                  )
                : null,
            onTap: () => _pickPhoto(),
            onClear: data.hasPhoto ? () => _ws.clearPhoto() : null,
          ),
          _buildSlotRow(
            icon: Icons.music_note_rounded,
            iconColor: _t.iconCalendar,
            label: _s.music,
            value: data.hasMusic
                ? '${data.musicTitle} — ${data.musicArtist}'
                : null,
            onTap: () => _showMusicEditor(data),
            onClear: data.hasMusic ? () => _ws.clearMusic() : null,
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // PARTNER TILE (read-only)
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildPartnerTile() {
    final partner = _ws.firstPartnerData ?? WidgetData(uid: '');
    final partnerName = _pair.partnerName.isNotEmpty
        ? _pair.partnerName
        : _s.partner;
    // Тот же источник, что и у самого виджета на рабочем столе: голый photoUrl
    // пуст у 1877 записей, и строка показывала прочерк там, где на виджете
    // висел кадр из «Фото партнёра» — посмотреть его в приложении было негде.
    final partnerPhoto = WidgetService.pairPhotoOfPartner(partner);
    final hasPartnerPhoto = partnerPhoto.isNotEmpty;

    return _buildGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Title ──
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _t.surfaceMuted,
                  shape: BoxShape.circle,
                ),
                // pb://-аватар partner'а теперь protected → только через
                // StorageImage (резолвит file-токен). Сырой NetworkImage давал
                // 403 после миграции на PocketBase.
                child: _pair.partnerAvatarUrl.isNotEmpty
                    ? ClipOval(
                        child: StorageImage(
                          imageUrl: _pair.partnerAvatarUrl,
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Icon(
                            Icons.person_rounded,
                            color: _t.textMuted,
                            size: 22,
                          ),
                        ),
                      )
                    : Icon(
                        Icons.person_rounded,
                        color: _t.textMuted,
                        size: 22,
                      ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _s.widgetOfPartner(partnerName),
                    style: AppFonts.onest(size: 16, weight: 800, color: _t.textPrimary),
                  ),
                  Text(
                    partner.isEmpty ? _s.emptyYet : _s.updated,
                    style: AppFonts.onest(size: 11, color: _t.textMuted),
                  ),
                ],
              ),
              const Spacer(),
              if (!partner.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: Colors.green.shade400,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Live',
                        style: AppFonts.onest(size: 11, weight: 700, color: Colors.green.shade600),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),

          // ── Слоты (read-only) ──
          _buildReadonlySlot(
            icon: Icons.emoji_emotions_outlined,
            iconColor: _t.iconMood,
            label: _s.mood,
            value: partner.hasMood ? partner.localizedMoodLabel : null,
            valueColor: Colors.white,
            trailing: partner.hasMood
                ? ClipOval(
                    child: MoodImage(partner.moodEmoji,
                        width: 24, height: 24, fit: BoxFit.cover))
                : null,
          ),
          _buildReadonlySlot(
            icon: Icons.chat_bubble_outline_rounded,
            iconColor: _t.primary,
            label: _s.status,
            value: partner.hasStatus ? partner.status : null,
            onOpen: () => _openPartnerText(
              partner,
              partnerName,
              title: _s.status,
              text: partner.status,
            ),
          ),
          _buildReadonlySlot(
            icon: Icons.mail_outline_rounded,
            iconColor: _t.primary,
            label: _s.message,
            value: partner.hasMessage ? '«${partner.message}»' : null,
            onOpen: () => _openPartnerText(
              partner,
              partnerName,
              title: _s.message,
              text: partner.message,
              quoted: true,
            ),
          ),
          _buildReadonlySlot(
            icon: Icons.photo_camera_outlined,
            iconColor: _t.iconPost,
            label: _s.photo,
            value: hasPartnerPhoto ? _s.watchAction : null,
            onOpen: () => openWidgetPhotoView(
              context,
              imageUrl: partnerPhoto,
              authorName: partnerName,
              updatedAt: partner.updatedAt,
            ),
            trailing: hasPartnerPhoto
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: StorageImage(
                      imageUrl: partnerPhoto,
                      width: 46,
                      height: 46,
                      fit: BoxFit.cover,
                      progressIndicatorBuilder:
                          (context, url, downloadProgress) {
                            return Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: _t.surfaceMuted,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _t.primary,
                                    value: downloadProgress.progress,
                                  ),
                                ),
                              ),
                            );
                          },
                      errorWidget: (context, url, error) => Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: _t.surfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.broken_image_rounded,
                          size: 18,
                          color: _t.textMuted,
                        ),
                      ),
                    ),
                  )
                : null,
          ),
          _buildReadonlySlot(
            icon: Icons.music_note_rounded,
            iconColor: _t.iconCalendar,
            label: _s.music,
            value: partner.hasMusic
                ? '${partner.musicTitle} — ${partner.musicArtist}'
                : null,
            onOpen: () => showWidgetMusicSheet(
              context,
              theme: _t,
              title: partner.musicTitle ?? '',
              artist: partner.musicArtist,
              coverUrl: partner.musicCoverUrl,
              authorUid: partner.uid,
              authorName: partnerName,
              authorAvatarUrl: _pair.partnerAvatarUrl,
              updatedAt: partner.updatedAt,
            ),
          ),
        ],
      ),
    );
  }

  /// Письмо или статус партнёра целиком. Тексты приходят одним листом, разница
  /// только в заголовке.
  void _openPartnerText(
    WidgetData partner,
    String partnerName, {
    required String title,
    required String text,
    bool quoted = false,
  }) {
    showWidgetTextSheet(
      context,
      theme: _t,
      title: title,
      text: text,
      authorUid: partner.uid,
      authorName: partnerName,
      authorAvatarUrl: _pair.partnerAvatarUrl,
      updatedAt: partner.updatedAt,
      quoted: quoted,
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // SETTINGS SECTION
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildSettingsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Row(
            children: [
              Icon(Icons.tune_rounded, size: 16, color: _t.textMuted),
              const SizedBox(width: 6),
              Text(
                _s.widgetSettings,
                style: AppFonts.onest(size: 13, weight: 700, color: _t.textSecondary),
              ),
            ],
          ),
        ),
        _buildGlassCard(
          child: Column(
            children: [
              _buildSettingToggle(
                icon: Icons.photo_library_outlined,
                iconColor: _t.iconPost,
                title: _s.photoToMemoryLane,
                subtitle: _s.autoSavePhotoToMemories,
                value: _ws.autoSendPhotoToMemory,
                onChanged: (v) => _ws.setAutoSendPhotoToMemory(v),
              ),
              _settingDivider(),
              _buildSettingToggle(
                icon: Icons.chat_outlined,
                iconColor: _t.primary,
                title: _s.messagestoMemoryLane,
                subtitle: _s.autoSaveMessages,
                value: _ws.autoSendMessageToMemory,
                onChanged: (v) => _ws.setAutoSendMessageToMemory(v),
              ),
              _settingDivider(),
              _buildSettingToggle(
                icon: Icons.music_note_outlined,
                iconColor: _t.iconCalendar,
                title: _s.musicToMemoryLane,
                subtitle: _s.autoSaveTracks,
                value: _ws.autoSendMusicToMemory,
                onChanged: (v) => _ws.setAutoSendMusicToMemory(v),
              ),
              _settingDivider(),
              _buildSettingToggle(
                icon: Icons.calendar_month_outlined,
                iconColor: _t.iconMood,
                title: _s.moodToCalendar,
                subtitle: _s.autoMarkMoodCalendar,
                value: _ws.autoSendMoodToCalendar,
                onChanged: (v) => _ws.setAutoSendMoodToCalendar(v),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // SLOT ROWS
  // ════════════════════════════════════════════════════════════════════════════

  /// Слот содержимого виджета: настроение, статус, сообщение, фото, музыка.
  ///
  /// Заполненный — сплошная карточка со значением, пустой — та же карточка
  /// пунктиром: сразу видно, что место свободно. Раньше все слоты были
  /// одинаковыми строками с разделителями, и «пусто» отличалось только
  /// кнопкой «+ Добавить» разной ширины.
  Widget _buildSlotRow({
    required IconData icon,
    required Color iconColor,
    required String label,
    String? value,
    Color? valueColor,
    Widget? trailing,
    String? subtitle,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    final hasValue = value != null;
    final radius = BorderRadius.circular(22);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: hasValue ? _cs.surfaceContainerHigh : _cs.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        // Форму задаёт только shape: Material не принимает его вместе с
        // borderRadius и валит сборку экрана ассертом.
        shape: hasValue
            ? RoundedRectangleBorder(borderRadius: radius)
            : RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: _cs.outlineVariant),
              ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: hasValue
                        ? _cs.primaryContainer
                        : _cs.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon,
                      size: 22,
                      color: hasValue
                          ? _cs.onPrimaryContainer
                          : _cs.onSurfaceVariant),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: AppFonts.onest(
                            size: hasValue ? 11.5 : 14.5,
                            weight: hasValue ? 500 : 600,
                            color: hasValue
                                ? _cs.onSurfaceVariant
                                : _cs.onSurface),
                      ),
                      if (hasValue) ...[
                        const SizedBox(height: 1),
                        Text(
                          value,
                          style: AppFonts.onest(
                              size: 14.5,
                              weight: 600,
                              color: valueColor ?? _cs.onSurface),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: AppFonts.onest(
                              size: 11,
                              weight: 500,
                              height: 1.25,
                              color: _cs.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing],
                if (onClear != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: onClear,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close_rounded,
                        size: 18, color: _cs.onSurfaceVariant),
                  ),
                ],
                if (!hasValue) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.fromLTRB(10, 6, 12, 6),
                    decoration: BoxDecoration(
                      color: _cs.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded,
                            size: 16, color: _cs.onSecondaryContainer),
                        const SizedBox(width: 4),
                        Text(
                          _s.addBtn,
                          style: AppFonts.onest(
                              size: 12.5,
                              weight: 600,
                              color: _cs.onSecondaryContainer),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Слот половины партнёра — та же карточка, что и своя, но правку заменяет
  /// просмотр: чужое содержимое мы не меняем, а вот раскрыть его целиком нужно.
  ///
  /// [onOpen] задан там, где содержимое в строку не помещается: письмо, статус,
  /// снимок, песня. Пока его не было, строка молчала на нажатие, и длинное
  /// сообщение обрывалось многоточием навсегда.
  Widget _buildReadonlySlot({
    required IconData icon,
    required Color iconColor,
    required String label,
    String? value,
    Color? valueColor,
    Widget? trailing,
    VoidCallback? onOpen,
  }) {
    final hasValue = value != null;
    final canOpen = hasValue && onOpen != null;
    final radius = BorderRadius.circular(22);

    final row = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: hasValue
                  ? _cs.primaryContainer
                  : _cs.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: Icon(icon,
                size: 22,
                color: hasValue
                    ? _cs.onPrimaryContainer
                    : _cs.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppFonts.onest(
                      size: hasValue ? 11.5 : 14.5,
                      weight: hasValue ? 500 : 600,
                      color:
                          hasValue ? _cs.onSurfaceVariant : _cs.onSurface),
                ),
                if (hasValue) ...[
                  const SizedBox(height: 1),
                  Text(
                    value,
                    style: AppFonts.onest(
                        size: 14.5,
                        weight: 600,
                        color: valueColor ?? _cs.onSurface),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
          // Шеврон — единственный признак, что строку можно раскрыть.
          if (canOpen) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded,
                size: 22, color: _cs.onSurfaceVariant),
          ],
          if (!hasValue)
            Text(
              '—',
              style: TextStyle(fontSize: 14, color: _cs.onSurfaceVariant),
            ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: hasValue ? _cs.surfaceContainerHigh : _cs.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        // Форму задаёт только shape: Material не принимает его вместе с
        // borderRadius и валит сборку экрана ассертом.
        shape: hasValue
            ? RoundedRectangleBorder(borderRadius: radius)
            : RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: _cs.outlineVariant),
              ),
        child: canOpen ? InkWell(onTap: onOpen, child: row) : row,
      ),
    );
  }

  Widget _buildSettingToggle({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppFonts.onest(size: 13, weight: 600, color: _t.textPrimary),
                ),
                Text(
                  subtitle,
                  style: AppFonts.onest(size: 11, color: _t.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 28,
            child: Switch.adaptive(
              value: value,
              onChanged: onChanged,
              activeColor: _t.primary,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // ФОТО-СЕТКА
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildPhotoGridPreview() {
    return AspectRatio(
      aspectRatio: 1.0,
      child: Container(
        decoration: BoxDecoration(
          color: _t.primary.withOpacity(0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _t.primary.withOpacity(0.1)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: _buildPhotoGridMockup(),
        ),
      ),
    );
  }

  Widget _buildPhotoGridMockup() {
    // Превью показывает фото ПАРТНЁРА (то, что отображается на рабочем столе)
    final partnerUrls = _ws.firstPartnerData?.photoGridUrls ?? [];
    final partnerCount = _ws.firstPartnerData?.photoGridCount ?? 1;
    final slots = partnerUrls.isNotEmpty ? partnerCount : _photoGridCount;

    Widget cell(int index) {
      if (index < partnerUrls.length && partnerUrls[index].isNotEmpty) {
        return StorageImage(
          imageUrl: partnerUrls[index],
          fit: BoxFit.cover,
          placeholder: (_, __) => _photoGridPlaceholder('⏳'),
          errorWidget: (_, __, ___) => _photoGridPlaceholder('📷'),
        );
      }
      return _photoGridPlaceholder('📷');
    }

    if (slots == 1) return cell(0);
    if (slots == 2) {
      return Row(
        children: [
          Expanded(child: cell(0)),
          const SizedBox(width: 2),
          Expanded(child: cell(1)),
        ],
      );
    }
    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              Expanded(child: cell(0)),
              const SizedBox(width: 2),
              Expanded(child: cell(1)),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Expanded(
          child: Row(
            children: [
              Expanded(child: cell(2)),
              const SizedBox(width: 2),
              Expanded(child: cell(3)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _photoGridPlaceholder(String emoji) {
    return Container(
      color: _t.primary.withOpacity(0.07),
      child: Center(child: Text(emoji, style: const TextStyle(fontSize: 24))),
    );
  }

  Widget _buildPhotoGridExpandedContent() {
    final s = LocaleService.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Выбор количества фото
        Text(
          s.photoGridCount,
          style: AppFonts.onest(size: 13, weight: 700, color: _t.primary.withOpacity(0.8)),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [1, 2, 4].map((count) {
            final selected = _photoGridCount == count;
            final label = count == 1
                ? '1 ${s.photoGridCountLabel}'
                : count == 2
                ? '2 ${s.photoGridCountLabel}'
                : '4 ${s.photoGridCountLabel}';
            return GestureDetector(
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    _photoGridCount = count;
                    // Обрезаем список если нужно
                    if (_photoGridPaths.length > count) {
                      _photoGridPaths = _photoGridPaths.sublist(0, count);
                    }
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? _t.primary.withOpacity(0.12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected ? _t.primary : _t.cardBorder,
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Text(
                    label,
                    style: AppFonts.onest(size: 12, weight: 600, color: selected ? _t.primary : _t.textMuted),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),

        // Ячейки фото
        Text(
          s.photoGridSelectPhotos,
          style: AppFonts.onest(size: 13, weight: 700, color: _t.primary.withOpacity(0.8)),
        ),
        const SizedBox(height: 10),
        _buildPhotoGridSlots(),
        const SizedBox(height: 16),

        // Кнопка «Обновить виджет»
        if (_isLoadingPhotoGrid)
          Center(child: M3Loading(color: _t.primaryLight))
        else
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _photoGridPaths.isNotEmpty ? _syncPhotoGrid : null,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(LocaleService.current.photoGridSelectPhotos),
              style: ElevatedButton.styleFrom(
                backgroundColor: _t.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPhotoGridSlots() {
    final s = LocaleService.current;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _photoGridCount == 1 ? 1 : 2,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 1,
      ),
      itemCount: _photoGridCount,
      itemBuilder: (context, index) {
        final hasPhoto =
            index < _photoGridPaths.length && _photoGridPaths[index].isNotEmpty;
        return GestureDetector(
          onTap: () => _pickPhotoGridSlot(index),
          child: Container(
            decoration: BoxDecoration(
              color: _t.primary.withOpacity(0.05),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hasPhoto ? _t.primary.withOpacity(0.3) : _t.cardBorder,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: hasPhoto
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.file(
                          File(_photoGridPaths[index]),
                          fit: BoxFit.cover,
                        ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                final paths = List<String>.from(
                                  _photoGridPaths,
                                );
                                paths[index] = '';
                                _photoGridPaths = paths;
                              });
                            },
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: const BoxDecoration(
                                color: Colors.black54,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_photo_alternate_rounded,
                          size: 28,
                          color: _t.primary.withOpacity(0.4),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.photoGridAddPhoto,
                          style: AppFonts.onest(size: 10, color: _t.primary.withOpacity(0.4)),
                        ),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickPhotoGridSlot(int index) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PhotoSourceSheet(theme: _t),
    );
    if (source == null) return;

    final picker = ImagePicker();
    final picked = await safePick(
      () => picker.pickImage(source: source, imageQuality: 85),
    );
    if (picked == null || !mounted) return;

    // Клетка сетки квадратная, поэтому кадр без обрезки теряет края.
    final path =
        await cropPhoto(picked.path, accentColor: _t.primary) ?? picked.path;
    if (!mounted) return;

    setState(() {
      final paths = List<String>.from(_photoGridPaths);
      while (paths.length <= index) {
        paths.add('');
      }
      paths[index] = path;
      _photoGridPaths = paths;
    });
  }

  Future<void> _syncPhotoGrid() async {
    if (_isLoadingPhotoGrid) return;
    setState(() => _isLoadingPhotoGrid = true);
    try {
      final fb = MediaService();
      final uid = PocketBaseService().userId ?? '';
      final groupId = _pair.pairId;

      // 1. Заливаем каждое выбранное фото на сервер
      final List<String> uploadedUrls = [];
      for (int i = 0; i < _photoGridPaths.length; i++) {
        final path = _photoGridPaths[i];
        if (path.isEmpty) continue;
        final ts = DateTime.now().millisecondsSinceEpoch;
        final dest = 'widget/$groupId/${uid}_grid_${i}_$ts.jpg';
        final url = await fb.uploadFile(path, dest);
        if (url != null) uploadedUrls.add(url);
      }

      // 2. Сохраняем МОИ настройки в Firestore (партнёр увидит эти фото)
      await _ws.updatePhotoGrid(_photoGridCount, uploadedUrls);

      // 3. Обновляем виджет рабочего стола (показывает фото ПАРТНЁРА,
      //    т.е. для нас самих здесь ничего не изменится, но инициализируем)
      await HomeWidgetService.instance.refreshPhotoGrid(groupId);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(trKey('photoGridSaved')),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      debugPrint('_syncPhotoGrid failed: $e');
    } finally {
      if (mounted) setState(() => _isLoadingPhotoGrid = false);
    }
  }

  // ════════════════════════════════════════════════════════════════════════════
  // HELPERS / BUILDERS
  // ════════════════════════════════════════════════════════════════════════════

  // ════════════════════════════════════════════════════════════════════════════
  // POSTCARD BANNER
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildPostcardBanner() {
    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PostcardEditorScreen(
            userData: widget.userData,
            pairData: _pair,
            theme: _t,
            timerStartDate: _widgetTimer?.startDate,
            pauses: (_widgetTimer ?? _timerService.systemTimer)?.activePauses ??
                CounterPauses.none,
          ),
          settings: const RouteSettings(name: '/postcard_editor'),
        ),
      ),
      // Заливка темы, а НЕ `primaryContainer`. У тем, нарисованных руками,
      // контейнер берётся из `primaryLight` — «чуть тонированного фона», — и на
      // светлой теме баннер сливался со страницей: контраст 1,00 у Фиолетовой,
      // 1,04 у Вишнёвой. Замер по всем 25 палитрам в обеих яркостях: заливка
      // единственная роль, которую видно везде (худший случай 2,05), у
      // контейнера 1,00, у secondaryContainer 1,05, у surfaceContainerHigh 1,01.
      child: Builder(builder: (context) {
        final fill = _t.fillColor;
        final ink = AppThemes.onColor(fill, mode: _t.brightness);
        return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: ink.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(17),
              ),
              child: Center(
                child: Icon(Icons.mail_rounded, color: ink, size: 26),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    LocaleService.current.createPostcardTitle,
                    style: TextStyle(
                      fontFamily: 'Unbounded',
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
        fontVariations: const [FontVariation('wght', 800)],
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    LocaleService.current.createPostcardSubtitle,
                    style: TextStyle(
                      fontFamily: 'Onest',
        fontVariations: const [FontVariation('wght', 400)],
                      fontSize: 12.5,
                      color: ink.withValues(alpha: 0.82),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Кружок наоборот: чернила заливкой, стрелка цветом баннера. На
            // насыщенном фоне `primary` тонул — он и сам тёмный тон акцента.
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
              child: Icon(
                Icons.arrow_forward_ios_rounded,
                color: fill,
                size: 15,
              ),
            ),
          ],
        ),
      );
      }),
    );
  }

  Widget _buildGlassCard({required Widget child}) {
    // M3 Expressive как на Подключении: тональный контейнер, крупный радиус,
    // плоско (без рамки и тени) — глубина передаётся тоном.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: child,
    );
  }

  Widget _buildEditBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _t.primaryLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.edit_rounded, size: 12, color: _t.primary),
          const SizedBox(width: 4),
          Text(
            _s.editBtn,
            style: AppFonts.onest(size: 11, weight: 700, color: _t.primary),
          ),
        ],
      ),
    );
  }

  Widget _settingDivider() =>
      Divider(color: _t.divider, height: 8, thickness: 1);

  // ════════════════════════════════════════════════════════════════════════════
  // NOT PAIRED PLACEHOLDER
  // ════════════════════════════════════════════════════════════════════════════

  Widget _buildNotPairedBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _t.cardSurface.withOpacity(0.82),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _t.primary.withOpacity(0.12)),
      ),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: _t.primary.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.timer_rounded,
              size: 30,
              color: _t.primary.withOpacity(0.75),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            LocaleService.current.soloTimerBannerTitle,
            textAlign: TextAlign.center,
            style: AppFonts.onest(size: 16, weight: 700, color: _t.textPrimary),
          ),
          const SizedBox(height: 8),
          Text(
            LocaleService.current.soloTimerBannerSubtitle,
            textAlign: TextAlign.center,
            style: AppFonts.onest(size: 13, height: 1.5, color: _t.textMuted),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // DIALOGS / EDITORS
  // ════════════════════════════════════════════════════════════════════════════

  void _showMoodPicker() {
    // Единый общий пикер (с вкладкой «Самочувствие»). setMoodForToday внутри
    // него атомарно обновляет календарь, group memberMoods и widgetData.
    showMoodPicker(
      context: context,
      pairData: _pair,
      moodService: _moodService,
      widgetService: _ws,
      primary: _t.primary,
      navActiveIcon: _t.navActiveIcon,
      // Без этих двух платный пак считался открытым (нет user) и предлагался
      // к выбору там, где его никто не покупал.
      user: widget.userData,
      pairOwned: _mascotService.state.ownedFeatures,
    );
  }

  void _showTextEditor({
    required String title,
    required String hint,
    required String initial,
    required int maxLength,
    required ValueChanged<String> onSave,
  }) {
    showModalSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _TextEditorSheet(
        theme: _t,
        title: title,
        hint: hint,
        initial: initial,
        maxLength: maxLength,
        onSave: (value) {
          onSave(value);
          Navigator.pop(ctx);
        },
      ),
    );
  }

  /// Живое фото: короткое видео из галереи вместо снимка.
  ///
  /// Кадры из него делает сервер — телефон партнёра не должен разбирать видео
  /// (`MediaMetadataRetriever` тратит 100–200 мс на кадр, и на слабом аппарате
  /// пульс рвётся). Здесь только: взять файл, залить, дождаться раскадровки,
  /// сохранить её для нативной стороны.
  void _liveSnack(String text) {
    if (!mounted) return;
    // Сообщения живого фото написаны парой «русский / английский»; китайский и
    // украинский берут перевод английской половины.
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(trEnglish(text))));
  }

  Future<void> _pickLiveVideo() async {
    final ru = LocaleService.instance.isRussian;
    final picker = ImagePicker();
    // Берём `pickMedia`, а не `pickVideo`: гифка в галерее лежит среди
    // фотографий, и выбор видео её просто не показывает — в сборке preview.167
    // живое фото из гифки поставить было нельзя вовсе. Здесь же нельзя задать
    // `maxDuration`, поэтому длину ограничивает сервер (он берёт первые
    // полторы секунды), а вес — проверка ниже.
    final picked = await safePick(() => picker.pickMedia());
    if (picked == null || !mounted) return;

    if (!WidgetAnimService.isSupportedSource(picked.path)) {
      _liveSnack(ru
          ? 'Для живого фото нужно видео или гифка'
          : 'A live photo needs a video or a GIF');
      return;
    }

    final file = File(picked.path);
    final size = await file.length();
    if (size > WidgetAnimService.maxSourceBytes) {
      if (!mounted) return;
      final video = WidgetAnimService.isVideoSource(picked.path);
      _liveSnack(ru
          ? (video
              ? 'Видео слишком большое — выберите короче'
              : 'Гифка слишком большая — выберите полегче')
          : (video
              ? 'This video is too large — pick a shorter one'
              : 'This GIF is too large — pick a lighter one'));
      return;
    }

    _showPhotoLoader();
    try {
      // Прежняя раскадровка больше не нужна, а её файл занимает место.
      await WidgetAnimService.instance.clear();
      final uid = PocketBaseService().userId ?? '';
      final ref = await PbMediaService().uploadFile(
        picked.path,
        uid: uid,
        groupId: _pair.pairId,
        kind: 'widget_anim',
      );
      // Ссылка приходит как pb://media/<id>/<file> — нам нужен только id записи.
      final mediaId = (ref ?? '').split('/').length > 3 ? ref!.split('/')[3] : '';
      if (mediaId.isEmpty) throw Exception('upload failed');

      final ready = await WidgetAnimService.instance.fetch(mediaId);
      if (ready == null) throw Exception('prepare failed');

      if (!await WidgetAnimService.instance.install(ready, mediaId)) {
        throw Exception('install failed');
      }
      await _loadLiveSheet();
      if (mounted) {
        Navigator.of(context).pop();
        // Виджет iPhone двигаться не умеет: на столе первый кадр, движение —
        // в превью здесь. Обещать движение на столе там нельзя.
        _liveSnack(Platform.isIOS
            ? (ru
                ? 'Живое фото в виджете. На экране он показывает первый кадр, двигается здесь'
                : 'Live photo is in the widget. The home screen shows its first frame, it moves here')
            : (ru ? 'Живое фото в виджете' : 'Live photo is in the widget'));
      }
    } catch (e) {
      debugPrint('_pickLiveVideo failed: $e');
      if (mounted) {
        Navigator.of(context).pop();
        _liveSnack(
            ru ? 'Не получилось — попробуйте ещё раз' : 'Failed — please try again');
      }
    }
  }

  Future<void> _pickPhoto() async {
    final liveActive = await WidgetAnimService.instance.isActive();
    if (!mounted) return;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PhotoSourceSheet(theme: _t, liveActive: liveActive),
    );
    if (choice == null || !mounted) return;
    if (choice == _kPickLiveVideo) {
      await _pickLiveVideo();
      return;
    }
    if (choice == _kDropLiveVideo) {
      await WidgetAnimService.instance.clear();
      await _loadLiveSheet();
      if (!mounted) return;
      _liveSnack(ruEn('Живое фото убрано', 'Live photo removed'));
      return;
    }
    final source = choice as ImageSource;

    final picker = ImagePicker();
    final file = await safePick(
      () => picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1920,
        maxHeight: 1920,
      ),
    );
    if (file == null || !mounted) return;

    // Кадр на рабочем столе обрезается по ячейке, и решать, что останется в
    // кадре, должен человек, а не BoxFit.cover. Отказ от кроппера означает
    // «оставить как есть», а не отмену постановки фото.
    final photoPath =
        await cropPhoto(file.path, accentColor: _t.primary) ?? file.path;
    if (!mounted) return;

    // Соло-режим: партнёра/воспоминаний нет — старое поведение (только мой виджет).
    if (_pair.pairId.isEmpty) {
      _showPhotoLoader();
      await _ws.updatePhoto(photoPath);
      // Новый снимок снимает живое фото — превью должно это увидеть.
      await _loadLiveSheet();
      if (mounted) Navigator.of(context).pop(); // закрываем лоадер
      return;
    }

    // Куда отправить фото — три независимых тумблера (запоминаются).
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final dest = await showModalSheet<_PhotoDestinations>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PhotoDestinationSheet(
        theme: _t,
        partnerName: _pair.partnerName,
        initialToPairWidget:
            prefs.getBool('widget_sendPhotoToPairWidget') ?? true,
        initialToPartnerWidget:
            prefs.getBool('widget_sendPhotoToPartnerWidget') ?? true,
        initialToMemories: _ws.autoSendPhotoToMemory,
      ),
    );
    if (dest == null || !mounted) return;
    if (!dest.toPairWidget && !dest.toPartnerWidget && !dest.toMemories) return;

    // Запоминаем выбор для следующего раза.
    await prefs.setBool('widget_sendPhotoToPairWidget', dest.toPairWidget);
    await prefs.setBool(
      'widget_sendPhotoToPartnerWidget',
      dest.toPartnerWidget,
    );
    await _ws.setAutoSendPhotoToMemory(dest.toMemories);

    if (!mounted) return;
    _showPhotoLoader();

    // Один аплоад → раздаём по выбранным направлениям.
    final fb = MediaService();
    final uid = PocketBaseService().userId ?? '';
    final ts = DateTime.now().millisecondsSinceEpoch;
    final url = await fb.uploadFile(
      photoPath,
      'widget/${_pair.pairId}/${uid}_$ts.jpg',
    );

    var memoryFailed = false;
    if (url != null) {
      // 1. Парный виджет (моя половина + у партнёра как фолбэк).
      if (dest.toPairWidget) {
        await _ws.updatePhotoUrl(url);
        await _loadLiveSheet();
      }
      // 2. Виджет «Фото партнёра» — то, что осознанно показываем партнёру.
      if (dest.toPartnerWidget) {
        await _ws.updatePhotoForPartnerUrl(url);
        await HomeWidgetService.instance.refreshPhotoOfDay(_pair.pairId);
        await _loadPhotoDayWidgets();
      }
      // 3. Лента воспоминаний.
      if (dest.toMemories) {
        try {
          final me = PbAuthService().currentProfile();
          final created = await MemoryRepository().add(
            groupId: _pair.pairId,
            authorName: (me?['displayName'] as String?) ?? '',
            authorAvatar: (me?['avatarUrl'] as String?) ?? '',
            type: MemoryType.photo,
            imageUrl: url,
            caption: LocaleService.current.widgetPhotoCaption,
          );
          // add() == null → тихий дроп (нет сессии/пустой groupId): фото ушло в
          // виджет, но не в ленту. Раньше это молча терялось — теперь фиксируем и
          // сообщаем пользователю, а не делаем вид, что всё сохранилось.
          if (created == null && mounted) {
            unawaited(Sentry.captureMessage(
              'Widget photo: memory add returned null (не добавилось в ленту)',
              withScope: (s) {
                s.level = SentryLevel.error;
                s.setExtra('isLoggedIn', PocketBaseService().isLoggedIn);
                s.setExtra('userIdNull', PocketBaseService().userId == null);
                s.setExtra('pairIdEmpty', _pair.pairId.isEmpty);
              },
            ));
            memoryFailed = true;
          }
        } catch (e) {
          debugPrint('Widget → Memory (photo) failed: $e');
          memoryFailed = true;
        }
      }
    }

    if (mounted) Navigator.of(context).pop(); // закрываем лоадер
    if (mounted && url == null) {
      // Загрузка не удалась (сеть/сессия). Раньше лоадер просто исчезал без
      // объяснений — теперь честно сообщаем, как на главном экране.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(LocaleService.current.failedUploadPhoto),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    } else if (mounted && memoryFailed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(LocaleService.current.memoryNotSaved),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    }
  }

  void _showPhotoLoader() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: _t.cardSurface,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                M3Loading(color: _t.primaryLight),
                const SizedBox(height: 16),
                Text(_s.uploadingPhoto, style: AppFonts.onest(size: 14)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showMusicEditor(WidgetData data) {
    showModalSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _MusicEditorSheet(
        theme: _t,
        initialTitle: data.musicTitle ?? '',
        initialArtist: data.musicArtist ?? '',
        initialUrl: data.musicUrl ?? '',
        initialCoverUrl: data.musicCoverUrl ?? '',
        onSave: ({
          required String title,
          required String artist,
          String? url,
          String? coverUrl,
        }) {
          _ws.updateMusic(
            title: title,
            artist: artist,
            url: url,
            coverUrl: coverUrl,
          );
          Navigator.pop(ctx);
        },
      ),
    );
  }

  Future<void> _confirmClearAll() async {
    final confirmed = await AppDialog.confirm(
      context,
      title: _s.resetWidget,
      message: _s.resetWidgetConfirm,
      confirmLabel: _s.resetBtn,
      destructive: true,
      icon: Icons.restart_alt_rounded,
    );
    if (confirmed) {
      _ws.clearAll();
    }
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// MD3 PHOTO LOADER — анимация загрузки фото
// ══════════════════════════════════════════════════════════════════════════════

class _MD3PhotoLoader extends StatefulWidget {
  final Color color;
  const _MD3PhotoLoader({required this.color});

  @override
  State<_MD3PhotoLoader> createState() => _MD3PhotoLoaderState();
}

class _MD3PhotoLoaderState extends State<_MD3PhotoLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _pulse;
  late final Animation<double> _ring;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _pulse = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
    _ring = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutSine);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        return Stack(
          alignment: Alignment.center,
          children: [
            // Внешнее пульсирующее кольцо
            Transform.scale(
              scale: 1.0 + _pulse.value * 0.12,
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withOpacity(0.08 + _pulse.value * 0.07),
                ),
              ),
            ),
            // Среднее кольцо — чуть в противофазе
            Transform.scale(
              scale: 1.0 + (1 - _ring.value) * 0.08,
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withOpacity(0.06 + (1 - _ring.value) * 0.06),
                ),
              ),
            ),
            // MD3 индикатор загрузки
            SizedBox(
              width: 44,
              height: 44,
              child: CircularProgressIndicator(
                color: color,
                strokeWidth: 3.5,
                strokeCap: StrokeCap.round,
                backgroundColor: color.withOpacity(0.12),
              ),
            ),
            // Иконка фото в центре
            Opacity(
              opacity: 0.25 + _pulse.value * 0.35,
              child: Icon(Icons.image_rounded, size: 18, color: color),
            ),
          ],
        );
      },
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// TEXT EDITOR SHEET
// ══════════════════════════════════════════════════════════════════════════════

class _TextEditorSheet extends StatefulWidget {
  final AppTheme theme;
  final String title;
  final String hint;
  final String initial;
  final int maxLength;
  final ValueChanged<String> onSave;

  const _TextEditorSheet({
    required this.theme,
    required this.title,
    required this.hint,
    required this.initial,
    required this.maxLength,
    required this.onSave,
  });

  @override
  State<_TextEditorSheet> createState() => _TextEditorSheetState();
}

class _TextEditorSheetState extends State<_TextEditorSheet> {
  late TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: widget.theme.cardSurface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: widget.theme.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              widget.title,
              style: AppFonts.onest(size: 18, weight: 800, color: widget.theme.textPrimary),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _ctrl,
              autofocus: true,
              maxLength: widget.maxLength,
              maxLines: widget.maxLength > 100 ? 3 : 1,
              style: AppFonts.onest(size: 16),
              decoration: InputDecoration(
                hintText: widget.hint,
                hintStyle: TextStyle(fontFamily: AppFonts.body, color: widget.theme.textMuted),
                filled: true,
                fillColor: widget.theme.surfaceMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                    color: widget.theme.primary,
                    width: 1.5,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () => widget.onSave(_ctrl.text.trim()),
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.theme.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  LocaleService.current.save,
                  style: AppFonts.onest(size: 15, weight: 700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// PHOTO SOURCE SHEET
// ══════════════════════════════════════════════════════════════════════════════

/// Маркер листа выбора: человек нажал «Живое фото», а не выбрал источник снимка.
const String _kPickLiveVideo = 'live-video';

/// Маркер: человек хочет вернуть виджету обычную фотографию.
const String _kDropLiveVideo = 'live-video-off';

class _PhotoSourceSheet extends StatelessWidget {
  final AppTheme theme;

  /// Стоит ли сейчас живое фото — от этого зависит, показывать ли «убрать».
  final bool liveActive;

  const _PhotoSourceSheet({required this.theme, this.liveActive = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: theme.cardSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: theme.divider,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            LocaleService.current.chooseSource,
            style: AppFonts.onest(size: 18, weight: 800, color: theme.textPrimary),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _sourceButton(
                  context,
                  icon: Icons.camera_alt_rounded,
                  label: LocaleService.current.camera,
                  source: ImageSource.camera,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _sourceButton(
                  context,
                  icon: Icons.photo_library_rounded,
                  label: LocaleService.current.gallery,
                  source: ImageSource.gallery,
                ),
              ),
            ],
          ),
          // Живое фото: короткое видео или гифка вместо снимка. Кадры из файла
          // делает сервер, здесь человек просто выбирает его в галерее.
          // На iPhone виджет показывает первый кадр, а играют кадры в превью
          // приложения (обращение 649: до 25.11.2026 виджет iPhone раскадровку
          // не читал вовсе, и фото просто не вставало).
          const SizedBox(height: 12),
          _liveButton(context),
          if (liveActive) ...[
            const SizedBox(height: 8),
            _dropLiveButton(context),
          ],
        ],
      ),
    );
  }

  /// «Живое фото» отдаёт не источник, а признак: дальше вызывающий сам берёт
  /// файл из галереи (`pickMedia`) и отправляет его на подготовку кадров.
  Widget _liveButton(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.pop(context, _kPickLiveVideo),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 18),
        decoration: BoxDecoration(
          color: theme.primary.withOpacity(0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.primary.withOpacity(0.15)),
        ),
        child: Column(
          children: [
            Icon(Icons.motion_photos_on_rounded, size: 30, color: theme.primary),
            const SizedBox(height: 6),
            Text(
              ruEn('Живое фото — видео или гифка',
                  'Live photo — a video or a GIF'),
              style: AppFonts.onest(size: 13, weight: 600, color: theme.primary),
            ),
          ],
        ),
      ),
    );
  }

  /// Выход из живого фото. Отдельная строка нужна потому, что снимок его больше
  /// не вытесняет молча: раскадровка лежит своими ключами, и без явного сброса
  /// виджет оставался с видео навсегда.
  Widget _dropLiveButton(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.pop(context, _kDropLiveVideo),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: theme.textSecondary.withOpacity(0.06),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.motion_photos_off_rounded,
                size: 20, color: theme.textSecondary),
            const SizedBox(width: 8),
            Text(
              ruEn('Убрать живое фото', 'Remove the live photo'),
              style: AppFonts.onest(
                  size: 13, weight: 600, color: theme.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sourceButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required ImageSource source,
  }) {
    return GestureDetector(
      onTap: () => Navigator.pop(context, source),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 24),
        decoration: BoxDecoration(
          color: theme.primary.withOpacity(0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.primary.withOpacity(0.15)),
        ),
        child: Column(
          children: [
            Icon(icon, size: 32, color: theme.primary),
            const SizedBox(height: 8),
            Text(
              label,
              style: AppFonts.onest(size: 13, weight: 600, color: theme.primary),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// PHOTO DESTINATION SHEET — куда отправить фото из парного виджета
// ══════════════════════════════════════════════════════════════════════════════

/// Результат выбора направлений для загруженного фото.
class _PhotoDestinations {
  final bool toPairWidget;
  final bool toPartnerWidget;
  final bool toMemories;
  const _PhotoDestinations({
    required this.toPairWidget,
    required this.toPartnerWidget,
    required this.toMemories,
  });
}

class _PhotoDestinationSheet extends StatefulWidget {
  final AppTheme theme;
  final String partnerName;
  final bool initialToPairWidget;
  final bool initialToPartnerWidget;
  final bool initialToMemories;

  const _PhotoDestinationSheet({
    required this.theme,
    required this.partnerName,
    required this.initialToPairWidget,
    required this.initialToPartnerWidget,
    required this.initialToMemories,
  });

  @override
  State<_PhotoDestinationSheet> createState() => _PhotoDestinationSheetState();
}

class _PhotoDestinationSheetState extends State<_PhotoDestinationSheet> {
  late bool _toPairWidget = widget.initialToPairWidget;
  late bool _toPartnerWidget = widget.initialToPartnerWidget;
  late bool _toMemories = widget.initialToMemories;

  AppTheme get _t => widget.theme;

  @override
  Widget build(BuildContext context) {
    final partner = widget.partnerName.isNotEmpty
        ? widget.partnerName
        : LocaleService.current.partnerFallback;
    final nothingSelected =
        !_toPairWidget && !_toPartnerWidget && !_toMemories;

    return Container(
      decoration: BoxDecoration(
        color: _t.cardSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: _t.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            LocaleService.current.whereToSendPhoto,
            style: AppFonts.onest(size: 18, weight: 800, color: _t.textPrimary),
          ),
          const SizedBox(height: 16),
          _destTile(
            icon: Icons.dashboard_customize_rounded,
            title: LocaleService.current.captionDestPairWidget,
            subtitle: LocaleService.current.captionDestPairWidgetSub(partner),
            value: _toPairWidget,
            onChanged: (v) => setState(() => _toPairWidget = v),
          ),
          _destTile(
            icon: Icons.favorite_rounded,
            title: LocaleService.current.captionDestPartnerWidget,
            subtitle: LocaleService.current.captionDestPartnerWidgetSub(partner),
            value: _toPartnerWidget,
            onChanged: (v) => setState(() => _toPartnerWidget = v),
          ),
          _destTile(
            icon: Icons.photo_album_rounded,
            title: LocaleService.current.captionDestMemories,
            subtitle: LocaleService.current.captionDestMemoriesSub,
            value: _toMemories,
            onChanged: (v) => setState(() => _toMemories = v),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: nothingSelected
                  ? null
                  : () => Navigator.pop(
                      context,
                      _PhotoDestinations(
                        toPairWidget: _toPairWidget,
                        toPartnerWidget: _toPartnerWidget,
                        toMemories: _toMemories,
                      ),
                    ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _t.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: _t.surfaceMuted,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
              child: Text(
                LocaleService.current.sendLabel,
                style: AppFonts.onest(size: 15, weight: 700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _destTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _t.primary.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: _t.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppFonts.onest(size: 14, weight: 700, color: _t.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppFonts.onest(size: 11.5, height: 1.25, color: _t.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch.adaptive(
            value: value,
            activeColor: _t.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// MUSIC EDITOR SHEET
// ══════════════════════════════════════════════════════════════════════════════

/// Supported music services for the info dialog
const List<Map<String, dynamic>> _musicServicesList = [
  {
    'name': 'Spotify',
    'supported': true,
    'color': Color(0xFF1DB954),
    'icon': Icons.music_note_rounded,
  },
  {
    'name': 'YouTube Music',
    'supported': true,
    'color': Color(0xFFFF0000),
    'icon': Icons.play_circle_rounded,
  },
  {
    'name': 'Apple Music',
    'supported': true,
    'color': Color(0xFFFC3C44),
    'icon': Icons.apple_rounded,
  },
  {
    'name': 'Deezer',
    'supported': true,
    'color': Color(0xFFA238FF),
    'icon': Icons.album_rounded,
  },
  {
    'name': 'SoundCloud',
    'supported': true,
    'color': Color(0xFFFF5500),
    'icon': Icons.cloud_rounded,
  },
  {
    'name': 'Yandex Music',
    'supported': true,
    'color': Color(0xFFFFCC00),
    'icon': Icons.library_music_rounded,
  },
  {
    'name': 'Tidal',
    'supported': true,
    'color': Color(0xFF000000),
    'icon': Icons.waves_rounded,
  },
  {
    'name': 'VK Music',
    'supported': true,
    'color': Color(0xFF0077FF),
    'icon': Icons.music_video_rounded,
  },
  {
    'name': 'YouTube',
    'supported': true,
    'color': Color(0xFFFF0000),
    'icon': Icons.smart_display_rounded,
  },
  {
    'name': 'Audio file',
    'supported': true,
    'color': Color(0xFF8B5CF6),
    'icon': Icons.audio_file_rounded,
  },
  {
    'name': 'Amazon Music',
    'supported': false,
    'color': Color(0xFF25D1DA),
    'icon': Icons.shopping_bag_rounded,
  },
  {
    'name': 'Pandora',
    'supported': false,
    'color': Color(0xFF005483),
    'icon': Icons.radio_rounded,
  },
];

class _MusicEditorSheet extends StatefulWidget {
  final AppTheme theme;
  final String initialTitle;
  final String initialArtist;
  final String initialUrl;
  final String initialCoverUrl;
  final void Function({
    required String title,
    required String artist,
    String? url,
    String? coverUrl,
  }) onSave;

  const _MusicEditorSheet({
    required this.theme,
    required this.initialTitle,
    required this.initialArtist,
    required this.initialUrl,
    required this.initialCoverUrl,
    required this.onSave,
  });

  @override
  State<_MusicEditorSheet> createState() => _MusicEditorSheetState();
}

class _MusicEditorSheetState extends State<_MusicEditorSheet> {
  late TextEditingController _titleCtrl;
  late TextEditingController _artistCtrl;
  late TextEditingController _urlCtrl;
  late FocusNode _urlFocus;

  bool _isFetching = false;
  String? _coverUrl;
  Timer? _debounce;
  String? _lastFetchedUrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initialTitle);
    _artistCtrl = TextEditingController(text: widget.initialArtist);
    _urlCtrl = TextEditingController(text: widget.initialUrl);
    _coverUrl = widget.initialCoverUrl.isNotEmpty ? widget.initialCoverUrl : null;

    _urlFocus = FocusNode();
    _urlFocus.addListener(() {
      if (!_urlFocus.hasFocus) _triggerFetch();
    });
  }

  /// Сохранение с догрузкой. Прежняя кнопка на пустых полях просто выходила
  /// молча (`if (title.isEmpty || artist.isEmpty) return`), и человек с
  /// вставленной ссылкой упирался в мёртвую кнопку без единого слова.
  Future<void> _saveMusic() async {
    final url = _urlCtrl.text.trim();
    final needMeta =
        _titleCtrl.text.trim().isEmpty || _artistCtrl.text.trim().isEmpty;
    if (needMeta && url.isNotEmpty && url != _lastFetchedUrl) {
      await _triggerFetch();
    }
    if (!mounted) return;

    final title = _titleCtrl.text.trim();
    final artist = _artistCtrl.text.trim();
    if (title.isEmpty || artist.isEmpty) {
      // Снекбар отсюда не виден: лист лежит маршрутом поверх Scaffold, и
      // сообщение уезжает под него (те же грабли, что у «Ждём человека»).
      setState(() => _error = LocaleService.current.musicMetaNotFound);
      return;
    }
    widget.onSave(
      title: title,
      artist: artist,
      url: url.isNotEmpty ? url : null,
      coverUrl: _coverUrl,
    );
  }

  /// Подгрузка по вставке ссылки, а не по уходу курсора из поля. Раньше
  /// сработать успевал только тот, кто нажимал куда-то ещё перед сохранением;
  /// остальные вписывали автора и название руками, хотя приложение умеет их
  /// доставать само.
  void _onUrlChanged(String value) {
    final url = value.trim();
    if (_error != null) setState(() => _error = null);
    _debounce?.cancel();
    if (!url.startsWith('http') || !url.contains('.')) return;
    _debounce = Timer(const Duration(milliseconds: 600), () {
      if (url != _lastFetchedUrl) _triggerFetch();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _urlCtrl.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  Future<void> _triggerFetch() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty || !url.startsWith('http')) return;
    if (!mounted || _isFetching) return;
    _lastFetchedUrl = url;
    setState(() => _isFetching = true);
    final meta = await _fetchMusicMeta(url);
    if (!mounted) return;
    setState(() {
      _isFetching = false;
      if ((meta['title']?.isNotEmpty ?? false) && _titleCtrl.text.isEmpty) {
        _titleCtrl.text = meta['title']!;
      }
      if ((meta['artist']?.isNotEmpty ?? false) && _artistCtrl.text.isEmpty) {
        _artistCtrl.text = meta['artist']!;
      }
      if (meta['cover']?.isNotEmpty ?? false) {
        _coverUrl = meta['cover'];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.theme.primary;
    // Ссылка, обложка и два поля выше маленького экрана, особенно с открытой
    // клавиатурой: лист листается, а не обрезает «Сохранить».
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: widget.theme.cardSurface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: widget.theme.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            // ── Header with info button ──
            Row(
              children: [
                Expanded(
                  child: Text(
                    LocaleService.current.music,
                    style: AppFonts.onest(size: 18, weight: 800, color: widget.theme.textPrimary),
                  ),
                ),
                GestureDetector(
                  onTap: () => _showServicesInfo(context),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: primary.withOpacity(0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 20,
                      color: primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // ─── Link Section (first — paste link to auto-fill below) ───
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: widget.theme.surfaceMuted,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: widget.theme.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF22C55E).withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.link_rounded,
                          size: 16,
                          color: Color(0xFF22C55E),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        LocaleService.current.streamingLink,
                        style: AppFonts.onest(size: 14, weight: 700, color: widget.theme.textPrimary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // URL field with fetch button
                  TextField(
                    controller: _urlCtrl,
                    focusNode: _urlFocus,
                    keyboardType: TextInputType.url,
                    style: AppFonts.onest(size: 15),
                    onChanged: _onUrlChanged,
                    onSubmitted: (_) => _triggerFetch(),
                    decoration: InputDecoration(
                      hintText: LocaleService.current.pasteLinkFromService,
                      hintStyle: TextStyle(fontFamily: AppFonts.body, 
                        color: widget.theme.textMuted,
                      ),
                      prefixIcon: Icon(
                        Icons.link_rounded,
                        color: primary,
                        size: 20,
                      ),
                      suffixIcon: _isFetching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.grey,
                                ),
                              ),
                            )
                          : IconButton(
                              icon: Icon(
                                Icons.manage_search_rounded,
                                color: primary,
                              ),
                              tooltip: LocaleService.current.autoFetchSongInfo,
                              onPressed: _triggerFetch,
                            ),
                      filled: true,
                      fillColor: widget.theme.cardSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: primary,
                          width: 1.5,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // ─── Song Details Section ───
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    primary.withOpacity(0.04),
                    const Color(0xFFEC4899).withOpacity(0.03),
                  ],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: primary.withOpacity(0.12)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // Album cover preview
                      if (_coverUrl != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: StorageImage(
                              imageUrl: _coverUrl!,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: primary.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  Icons.music_note_rounded,
                                  size: 22,
                                  color: primary,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: primary.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              Icons.music_note_rounded,
                              size: 16,
                              color: primary,
                            ),
                          ),
                        ),
                      Text(
                        LocaleService.current.songDetails,
                        style: AppFonts.onest(size: 14, weight: 700, color: widget.theme.textPrimary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _buildField(
                    _titleCtrl,
                    LocaleService.current.trackName,
                    Icons.audiotrack_rounded,
                  ),
                  const SizedBox(height: 10),
                  _buildField(
                    _artistCtrl,
                    LocaleService.current.artist,
                    Icons.person_rounded,
                  ),
                ],
              ),
            ),

            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _error!,
                  style: AppFonts.onest(
                    size: 13.5,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _isFetching ? null : _saveMusic,
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  LocaleService.current.save,
                  style: AppFonts.onest(size: 15, weight: 700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Music metadata fetching (same logic as Memory Lane) ──

  /// Метаданные трека по ссылке. Разбор живёт в [MusicMetaService] — одной
  /// копией на оба экрана: пока копий было две, они разошлись, и в виджете
  /// Яндекс.Музыка подставляла в поля мусор вместо названия.
  Future<Map<String, String?>> _fetchMusicMeta(String url) =>
      MusicMetaService.instance.fetch(url);

  void _showServicesInfo(BuildContext context) {
    final primary = widget.theme.primary;
    showAppSheet<void>(
      context,
      builder: (ctx) => SheetScaffold(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      primary.withOpacity(0.15),
                      const Color(0xFFEC4899).withOpacity(0.1),
                    ],
                  ),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.music_note_rounded, color: primary, size: 28),
              ),
              const SizedBox(height: 14),
              Text(
                'Supported Services',
                style: AppFonts.onest(size: 18, weight: 800, color: widget.theme.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Paste a link from any supported service',
                style: AppFonts.onest(size: 12, color: widget.theme.textMuted),
              ),
              const SizedBox(height: 18),
              ..._musicServicesList.map(
                (svc) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: (svc['color'] as Color).withOpacity(0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: (svc['color'] as Color).withOpacity(0.12),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          svc['icon'] as IconData,
                          size: 20,
                          color: svc['color'] as Color,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            svc['name'] as String,
                            style: AppFonts.onest(size: 14, weight: 600, color: widget.theme.textPrimary),
                          ),
                        ),
                        Icon(
                          svc['supported'] == true
                              ? Icons.check_circle_rounded
                              : Icons.cancel_rounded,
                          size: 20,
                          color: svc['supported'] == true
                              ? const Color(0xFF22C55E)
                              : const Color(0xFFEF4444),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: TextButton.styleFrom(
                    foregroundColor: primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'Got it',
                    style: TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildField(TextEditingController ctrl, String hint, IconData icon) {
    return TextField(
      controller: ctrl,
      style: AppFonts.onest(size: 15),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontFamily: AppFonts.body, color: widget.theme.textMuted),
        prefixIcon: Icon(icon, color: widget.theme.primary, size: 20),
        filled: true,
        fillColor: widget.theme.surfaceMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: widget.theme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
    );
  }
}

/// Один размер виджета в карточке каталога.
///
/// В Android каждый размер — свой `AppWidgetProvider`, общего «виджета с
/// выбором размера» не бывает. Поэтому размер выбирается до установки:
/// выбранный вариант определяет и превью, и того провайдера, что уйдёт на
/// рабочий стол.
/// Сетка месяцев для превью каталога: точка — месяц, ряд — год.
/// Повторяет `WidgetImages.monthsGrid` на нативной стороне.
class _MonthsGridPainter extends CustomPainter {
  const _MonthsGridPainter({
    required this.filled,
    required this.rows,
    required this.dot,
    required this.gap,
    required this.past,
    required this.current,
    required this.future,
  });

  final int filled;
  final int rows;
  final double dot;
  final double gap;
  final Color past;
  final Color current;
  final Color future;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = true;
    final r = dot / 2;
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < 12; col++) {
        final i = row * 12 + col;
        paint.color = i < filled
            ? past
            : i == filled
                ? current
                : future;
        canvas.drawCircle(
          Offset(col * (dot + gap) + r, row * (dot + gap) + r),
          r,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_MonthsGridPainter old) =>
      old.filled != filled ||
      old.rows != rows ||
      old.dot != dot ||
      old.past != past ||
      old.current != current ||
      old.future != future;
}

class _WidgetSizeOption {
  const _WidgetSizeOption({
    required this.label,
    required this.qualifiedName,
    required this.previewBuilder,
    this.hint,
  });

  /// Метка сегмента, например «4×2».
  final String label;

  /// Подпись под меткой: чем этот размер отличается.
  final String? hint;

  final String qualifiedName;

  /// Построитель превью. Именно функция: карточка собирала превью всех трёх
  /// размеров разом, а показывала одно — на раскрытии раздела это стоило
  /// заметной паузы.
  final Widget Function() previewBuilder;
}

/// Сворачивающийся раздел каталога виджетов.
///
/// Заголовок с иконкой и счётчиком, содержимое раскрывается анимацией. Нужен,
/// чтобы прежние виджеты не заслоняли новый каталог: их список длинный, а
/// смотреть в первую очередь надо новые.
/// Карточка каталога: в каком разделе стоит и как строится.
///
/// Строится лениво — свёрнутый раздел не должен собирать превью.
class _CatalogCard {
  const _CatalogCard(this.entry, this.build, {this.half = false});

  /// Что о виджете знает поиск: название, раздел, цена, классы на столе.
  final CatalogEntry entry;

  /// Ключ раздела из [WidgetPanels].
  String get section => entry.section;

  final Widget Function() build;

  /// Маленькая плитка: соседние такие встают по две в ряд (бенто).
  final bool half;
}

class _CollapsibleWidgetSection extends StatelessWidget {
  const _CollapsibleWidgetSection({
    required this.cs,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.expanded,
    required this.onToggle,
    required this.itemsBuilder,
    required this.count,
  });

  final ColorScheme cs;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool expanded;
  final VoidCallback onToggle;
  /// Содержимое строится лениво — только когда раздел раскрыт.
  ///
  /// Раньше сюда приходил готовый список, и все карточки со всеми превью
  /// строились на каждый build, даже у свёрнутого раздела. Раскрытие после
  /// этого перестраивало полтора десятка превью разом, и приложение заметно
  /// подвисало.
  final List<Widget> Function() itemsBuilder;

  /// Число в бейдже. Считается без построения виджетов: карточки, без
  /// разделительных отступов и рекламы.
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(26),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: cs.secondaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child:
                        Icon(icon, size: 20, color: cs.onSecondaryContainer),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontFamily: 'Unbounded',
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            fontVariations: const [FontVariation('wght', 700)],
                            letterSpacing: -0.3,
                            color: cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.expand_more_rounded,
                        color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          alignment: Alignment.topCenter,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: itemsBuilder(),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Размеры превью маскота в каталоге: те же четыре, что и на столе.
enum _MascotPreviewSize { strip, small, wide, large }
