
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../theme/fonts.dart';
import 'package:flutter/services.dart';
import '../widgets/common/late_build.dart';
import '../widgets/mood/mood_year_sheet.dart';
import '../models/cycle_entry.dart';
import '../models/memory.dart';
import '../models/mood_entry.dart';
import '../models/mood_trend.dart';
import '../services/custom_mood_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/ui_prefs.dart';
import '../widgets/mood/mood_vessel.dart';
import '../models/mood_vessel.dart';
import '../models/pair_data.dart';
import 'vessel_story_screen.dart';
import '../models/user_data.dart';
import '../services/cycle_service.dart';
import '../dict_strings.dart' show ruEn;
import '../services/locale_service.dart';
import '../services/chat_service.dart';
import '../services/memory_repository.dart';
import '../services/mood_service.dart';
import '../services/widget_service.dart';
import '../theme/app_theme.dart';
import '../theme/profile_theme.dart';
import '../widgets/app_sheet.dart';
import '../widgets/mood/day_mood_lanes.dart';
import '../theme/cycle_colors.dart';
import '../utils/calendar_day.dart';
import '../utils/calendar_swipe.dart';
import '../utils/cycle_math.dart';
import '../widgets/cycle/cycle_tips_strip.dart';
import '../widgets/cycle_analytics.dart';
import '../widgets/mood/mood_ring_stats.dart';
import '../widgets/mood/month_year_wheel.dart';
import '../widgets/mood/mood_trend_chart.dart';
import '../widgets/mood_image.dart';
import '../l10n/dates_text.dart';
import '../models/date_recurrence.dart' show dayKey;
import '../models/pair_date.dart';
import '../services/pair_dates_service.dart';
import '../widgets/dates/next_date_card.dart';
import 'dates/date_form_screen.dart';
import 'dates/pair_dates_screen.dart';
import 'home/widgets/day_log_sheet.dart';

/// Режим календаря настроений.
enum _CalMode { week, month, year }

/// Экран «Календарь настроений».
///
/// Сетка календаря повторяет ScoreMaster (M3 Expressive): ячейка-день —
/// тональный контейнер со скруглением и числом дня; день с настроением залит
/// мягким цветом эмоции и показывает саму эмодзи; сегодня обведён. Чипы
/// Неделя/Месяц/Год заливаются `primary`, период листается стрелками в любом
/// режиме. Ниже сетки — распределение и график среднего настроения.
class MoodCalendarScreen extends StatefulWidget {
  final PairData pairData;
  final MoodService moodService;
  final WidgetService widgetService;

  final AppTheme theme;

  /// Нужен листу дня: пункт «Цикл» показывается только женскому полу.
  final UserData? userData;

  const MoodCalendarScreen({
    super.key,
    required this.pairData,
    required this.moodService,
    required this.widgetService,
    required this.theme,
    this.userData,
  });

  @override
  State<MoodCalendarScreen> createState() => _MoodCalendarScreenState();
}

class _MoodCalendarScreenState extends State<MoodCalendarScreen> {
  _CalMode _calMode = _CalMode.month;

  /// Вид экрана: сетка календаря или сосуд. Выбор человека переживает выход —
  /// это привычка, а не разовое любопытство.
  bool _vesselView = false;
  late DateTime _calAnchor;

  /// Открыт барабан месяца и года под заголовком периода.
  bool _wheelOpen = false;

  /// Куда уехал период последним листанием (`1` вперёд, `-1` назад, `0` —
  /// не листали): сетка въезжает с той стороны, куда ушёл палец.
  int _slideDir = 0;

  /// Сколько воспоминаний легло в каждый день — для сосуда.
  ///
  /// Сосуд считает события пары, а не только настроения: вечер, с которого
  /// осталась пачка снимков, — это ровно то, ради чего его смотрят.
  Map<String, List<MemoryType>> _memoryDays = const {};
  StreamSubscription? _memoriesSub;

  /// Дни, когда пара разговаривала в чате.
  ///
  /// Берём из истории сообщений, которая и так лежит на устройстве. Она не
  /// бесконечная (кэш держит последние сотни), поэтому дальняя история в
  /// сосуде разговоров не покажет — за неё отвечает серверный счёт, его
  /// заводим отдельно.
  Set<String> _chatDays = const {};
  StreamSubscription? _chatSub;
  double _calendarScale = 1.0;
  double _baseScale = 1.0;
  bool _legendExpanded = false;
  bool _myCycleExpanded = false;
  bool _partnerCycleExpanded = false;

  MoodService get _mood => widget.moodService;
  PairData get _pair => widget.pairData;
  WidgetService get _ws => widget.widgetService;
  CycleService get _cycle => CycleService.instance;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _calAnchor = DateTime(now.year, now.month, now.day);
    _mood.addListener(_onChanged);
    // Отметки цикла рисуются прямо в сетке настроений, поэтому экран следит и
    // за ними: поставленная в листе менструация красит ячейку сразу.
    _cycle.addListener(_onChanged);
    unawaited(_loadViewPref());

    for (final p in _pair.partners) {
      _mood.listenToPartner(p.uid);
    }
    _listenMemories();
    _listenChat();
    unawaited(_loadCustomMoods());
    // Наши даты (TOG-61): карточка ближайшей сверху и флажки в клетках.
    _datesService.bind(_pair.isPaired ? _pair.pairId : '');
    _datesService.addListener(_onChanged);
  }

  PairDatesService get _datesService => PairDatesService.instance;

  /// Даты пары со всеми готовыми; без пары — пусто.
  List<PairDate> get _allDates => _datesService.allFor(_pair, myUid: widget.userData?.uid ?? '');

  /// Флажки клеток открытого периода: `ГГГГ-ММ-ДД` → значок первой даты дня.
  Map<String, String> _flagsFor(List<PairDate> dates) {
    final byDay = occurrencesByDay(dates, calendarDay(_periodStart, -7), calendarDay(_periodEnd, 7));
    return {for (final e in byDay.entries) e.key: e.value.first.date.symbol};
  }

  /// Флажки дат для клеток, считаются один раз за кадр в [build].
  Map<String, String> _flags = const {};

  Future<void> _openDate(DateOccurrence o) async {
    if (o.date.isAuto) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PairDatesScreen(
          theme: widget.theme,
          pair: _pair,
          userData: widget.userData,
          widgetService: _ws,
        ),
        settings: const RouteSettings(name: '/pair_dates'),
      ));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (_) => DateFormScreen(
        theme: widget.theme,
        groupId: _pair.pairId,
        existing: o.date,
        occurrenceDay: o.day,
      ),
      settings: const RouteSettings(name: '/date_form'),
    ));
  }

  Future<void> _newDate([DateTime? day]) async {
    await Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (_) => DateFormScreen(theme: widget.theme, groupId: _pair.pairId, initialDay: day),
      settings: const RouteSettings(name: '/date_form'),
    ));
  }

  void _openAllDates() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PairDatesScreen(
        theme: widget.theme,
        pair: _pair,
        userData: widget.userData,
        widgetService: _ws,
      ),
      settings: const RouteSettings(name: '/pair_dates'),
    ));
  }

  /// Карточка ближайшей даты и ряд следующих (вариант «В» макета).
  Widget _datesHeader(ColorScheme scheme, List<PairDate> dates) {
    final now = DateTime.now();
    final upcoming = upcomingOccurrences(dates, now);
    if (upcoming.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: EmptyDatesCard(scheme: scheme, onAdd: _newDate),
      );
    }
    final first = upcoming.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: NextDateCard(
            occurrence: first,
            scheme: scheme,
            now: now,
            line: occurrenceLine(
              first,
              myUid: widget.userData?.uid ?? '',
              partnerName: _pair.partnerDisplayName,
              partnerGender: _ws.firstPartnerData?.gender ?? '',
            ),
            onTap: () => _openDate(first),
          ),
        ),
        const SizedBox(height: 12),
        UpcomingDatesRow(
          occurrences: upcoming.skip(1).take(3).toList(),
          scheme: scheme,
          onOpen: _openDate,
          onAll: _openAllDates,
        ),
      ],
    );
  }

  /// Свои настроения пары: без них кольцо статистики не знает их названий и
  /// балла и считает светлое настроение тёмным (обращение 550).
  Future<void> _loadCustomMoods() async {
    await CustomMoodService.instance.load(_pair.pairId);
    if (mounted) setState(() {});
  }

  void _listenChat() {
    final groupId = _pair.pairId;
    if (groupId.isEmpty) return;
    _chatSub = ChatService.instance
        .watchMessages(groupId, limit: 500)
        .listen((messages) {
      final days = <String>{};
      for (final m in messages) {
        days.add(vesselDayKey(
            DateTime.fromMillisecondsSinceEpoch(m.ts).toLocal()));
      }
      if (!mounted) return;
      setState(() => _chatDays = days);
    });
  }

  void _listenMemories() {
    final groupId = _pair.pairId;
    if (groupId.isEmpty) return;
    _memoriesSub =
        MemoryRepository.instance.watch(groupId).listen((memories) {
      // Виды записей, а не их число: сосуд кладёт этаж на каждый вид, и
      // значок этажа берётся отсюда.
      final byDay = <String, List<MemoryType>>{};
      for (final m in memories) {
        final key = vesselDayKey(m.createdAt.toLocal());
        (byDay[key] ??= <MemoryType>[]).add(m.type);
      }
      if (!mounted) return;
      setState(() => _memoryDays = byDay);
    });
  }

  @override
  void dispose() {
    _mood.removeListener(_onChanged);
    _cycle.removeListener(_onChanged);
    _datesService.removeListener(_onChanged);
    _memoriesSub?.cancel();
    _chatSub?.cancel();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  // ── Период (для статистики) ──

  DateTime get _periodStart {
    switch (_calMode) {
      case _CalMode.week:
        final monday =
            _calAnchor.subtract(Duration(days: _calAnchor.weekday - 1));
        return DateTime(monday.year, monday.month, monday.day);
      case _CalMode.month:
        return DateTime(_calAnchor.year, _calAnchor.month);
      case _CalMode.year:
        return DateTime(_calAnchor.year);
    }
  }

  DateTime get _periodEnd {
    switch (_calMode) {
      case _CalMode.week:
        return _periodStart.add(const Duration(days: 6));
      case _CalMode.month:
        return DateTime(_calAnchor.year, _calAnchor.month + 1, 0);
      case _CalMode.year:
        return DateTime(_calAnchor.year, 12, 31);
    }
  }

  /// Сегодняшний день внутри открытого периода.
  bool get _showsToday {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return !today.isBefore(_periodStart) && !today.isAfter(_periodEnd);
  }

  static String _sentenceCase(String s) =>
      s.isEmpty ? s : s.substring(0, 1).toUpperCase() + s.substring(1).toLowerCase();

  /// Вернуться к текущему периоду после долгого листания.
  void _goToday() {
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    setState(() {
      _slideDir = 0;
      _wheelOpen = false;
      _calAnchor = DateTime(now.year, now.month, now.day);
    });
  }

  void _shiftAnchor(int dir) {
    HapticFeedback.selectionClick();
    setState(() {
      _slideDir = dir;
      // Барабан помнит выбор на момент открытия: после листания он показывал
      // бы прежний месяц.
      _wheelOpen = false;
      switch (_calMode) {
        case _CalMode.week:
          _calAnchor = _calAnchor.add(Duration(days: 7 * dir));
        case _CalMode.month:
          _calAnchor = DateTime(_calAnchor.year, _calAnchor.month + dir, 1);
        case _CalMode.year:
          _calAnchor = DateTime(_calAnchor.year + dir, _calAnchor.month, 1);
      }
    });
  }

  String _calTitle() {
    final months = LocaleService.current.fullMonths; // 1-based, [0] пустой
    final short = LocaleService.current.shortMonths; // 0-based
    switch (_calMode) {
      case _CalMode.week:
        final monday =
            _calAnchor.subtract(Duration(days: _calAnchor.weekday - 1));
        final sunday = monday.add(const Duration(days: 6));
        if (monday.month == sunday.month) {
          return '${monday.day}–${sunday.day} ${months[monday.month]}';
        }
        return '${monday.day} ${short[monday.month - 1]} – '
            '${sunday.day} ${short[sunday.month - 1]}';
      case _CalMode.month:
        return '${months[_calAnchor.month]} ${_calAnchor.year}';
      case _CalMode.year:
        return '${_calAnchor.year}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ProfileTheme.schemeFor(widget.theme);
    final dates = _allDates;
    _flags = _flagsFor(dates);
    return Scaffold(
      backgroundColor: widget.theme.surfaceMuted,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: widget.theme.cardSurface,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              LocaleService.current.moodCalendarTitle,
              style: AppFonts.onest(size: 20, weight: 800, color: widget.theme.textPrimary),
            ),
            centerTitle: true,
            actions: [
              IconButton(
                icon: const Icon(Icons.zoom_out_rounded, size: 22),
                onPressed: _calendarScale > 0.7
                    ? () => setState(() => _calendarScale =
                        (_calendarScale - 0.15).clamp(0.7, 1.5))
                    : null,
                tooltip: LocaleService.current.zoomOut,
              ),
              IconButton(
                icon: const Icon(Icons.zoom_in_rounded, size: 22),
                onPressed: _calendarScale < 1.5
                    ? () => setState(() => _calendarScale =
                        (_calendarScale + 0.15).clamp(0.7, 1.5))
                    : null,
                tooltip: LocaleService.current.zoomIn,
              ),
            ],
          ),

          // ── Наши даты: ближайшая крупно и следующие чипами (TOG-61) ──
          if (_pair.isPaired)
            SliverToBoxAdapter(child: _datesHeader(scheme, dates)),

          // ── Переключатель режима + навигация периода ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: _calControls(scheme),
            ),
          ),

          // ── Легенда ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: LateBuild(builder: (_) => _buildLegend()),
            ),
          ),

          // ── Сосуд: один на пару, вместо двух календарей ──
          if (_vesselView)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: _buildVesselSection(scheme),
              ),
            ),

          // ── Мой календарь ──
          if (!_vesselView)
            SliverToBoxAdapter(
            child: GestureDetector(
              onScaleStart: (_) => _baseScale = _calendarScale,
              onScaleUpdate: (d) => setState(() =>
                  _calendarScale = (_baseScale * d.scale).clamp(0.7, 1.5)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Transform.scale(
                  scale: _calendarScale,
                  alignment: Alignment.topCenter,
                  child: LateBuild(builder: (_) => _buildCalendarSection(
                    scheme: scheme,
                    label: LocaleService.current.myMood,
                    entries: _mood.myEntries,
                    stats: _mood.myStats(from: _periodStart, to: _periodEnd),
                  )),
                ),
              ),
            ),
          ),

          // ── Календари партнёров ──
          if (!_vesselView) ..._pair.partners.map(
            (p) => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Transform.scale(
                  scale: _calendarScale,
                  alignment: Alignment.topCenter,
                  child: LateBuild(builder: (_) => _buildCalendarSection(
                    scheme: scheme,
                    label: LocaleService.current.partnerMood(p.name),
                    entries: _mood.partnerEntries(p.uid),
                    stats: _mood.partnerStats(p.uid,
                        from: _periodStart, to: _periodEnd),
                    isPartner: true,
                    ownerName: p.name,
                  )),
                ),
              ),
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  /// Сосуд месяца — один на пару. Календарей два (свой и партнёрский), а сосуд
  /// общий: он и отвечает на вопрос, сколько нас было друг у друга.
  Widget _buildVesselSection(ColorScheme scheme) {
    final s = LocaleService.current;
    // Сосуд слушается тех же «Неделя · Месяц · Год», что и сетка: раньше он
    // молча рисовал месяц, какой бы период человек ни выбрал, и переключатель
    // выглядел сломанным.
    final days = _vesselDaysForPeriod();
    final filled = days.where((d) => !d.isEmpty).length;
    final both = days.where((d) => d.who == VesselWho.both).length;
    final gaps = vesselGaps(days);
    final prevLevel = vesselHeight(
      layoutVessel(_vesselDaysForPrevPeriod(), columns: _vesselColumns),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _vesselTitle(s),
                  style: AppFonts.unbounded(
                    size: 15,
                    weight: 700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Text(
                s.moodVesselCount(filled, days.length),
                style: AppFonts.onest(
                  size: 13,
                  weight: 700,
                  color: scheme.primary,
                ),
              ),
              // Поделиться сосудом: картинка для сторис собирается на своём
              // экране, там же человек отмечает, что в неё войдёт.
              IconButton(
                onPressed: () => _openVesselStory(days, scheme),
                icon: const Icon(Icons.ios_share_rounded, size: 20),
                tooltip: s.vesselShareTitle,
                visualDensity: VisualDensity.compact,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            s.moodVesselSummary(both, gaps),
            style: AppFonts.onest(size: 12.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          // Без этой строки кладку читают как игру: «я чего-то не понял», —
          // сказал первый же человек, которому её показали.
          Text(
            s.vesselHint,
            style: AppFonts.onest(size: 11.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          MoodVessel(
            days: days,
            columns: _vesselColumns,
            height: 320 * _calendarScale,
            previousLevel: prevLevel,
          ),
          const SizedBox(height: 10),
          // Без подписи значки читаются как украшение: человек видит камеру в
          // блоке и не понимает, чем этот день отличается от соседнего.
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _vesselLegend(scheme, Icons.emoji_emotions_rounded, s.vesselLegendMood,
                  scheme.primary),
              _vesselLegend(scheme, Icons.chat_bubble_rounded,
                  s.vesselLegendChat, scheme.secondary),
              _vesselLegend(scheme, Icons.photo_camera_rounded,
                  s.vesselLegendMemory, scheme.tertiary),
              // Цикл в легенде один, а этажей у него два: свой и партнёрши.
              // Показываем своим цветом — чей этаж, видно по тону, как у точек
              // в календаре.
              _vesselLegend(scheme, Icons.water_drop_rounded,
                  s.vesselLegendCycle,
                  CycleColors.period(Theme.of(context).brightness,
                      partner: false)),
              _vesselLegend(scheme, Icons.favorite_rounded,
                  s.cycleLegendIntimacy, scheme.primary),
            ],
          ),
        ],
      ),
    );
  }

  Widget _vesselLegend(
      ColorScheme scheme, IconData icon, String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: AppFonts.onest(size: 11.5, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  /// Столбцов в кладке. Шесть — предел для телефона: блок уже пальца, и значок
  /// в нём перестаёт читаться.
  int get _vesselColumns =>
      MediaQuery.sizeOf(context).width < 360 ? 5 : 6;

  Future<void> _loadViewPref() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _vesselView = p.getBool(UiPrefs.kMoodVesselView) ?? false);
  }

  Future<void> _saveViewPref(bool vessel) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(UiPrefs.kMoodVesselView, vessel);
  }

  /// Отметки настроения по дням: день → цвет. Берём последнюю за день —
  /// человек мог отметиться дважды, а блок у дня один.
  Map<String, Color> _moodColors(List<MoodEntry> entries) {
    final out = <String, Color>{};
    for (final e in entries) {
      out[e.dayKey] = e.color;
    }
    return out;
  }

  /// Заголовок называет период: «за неделю», «месяц», «год». Иначе на неделе
  /// сверху продолжало стоять «Сосуд месяца», и цифры под ним читались как
  /// ошибка.
  String _vesselTitle(AppStrings s) => switch (_calMode) {
        _CalMode.week => s.moodVesselTitleWeek,
        _CalMode.month => s.moodVesselTitle,
        _CalMode.year => s.moodVesselTitleYear,
      };

  void _openVesselStory(List<VesselDay> days, ColorScheme scheme) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => VesselStoryScreen(
        days: days,
        columns: _vesselColumns,
        title: _vesselTitle(LocaleService.current),
        scheme: scheme,
      ),
    ));
  }

  /// Кладка за выбранный период.
  List<VesselDay> _vesselDaysForPeriod() => switch (_calMode) {
        _CalMode.year => buildVesselYear(
            year: _calAnchor.year,
            mineMoods: _moodColors(_mood.myEntries),
            partnerMoods: _partnerMoodColors(),
            myCycle: _cycle.mine,
            partnerCycle: _cycle.partner,
            memories: _memoryDays,
            chatDays: _chatDays,
          ),
        _ => buildVesselRange(
            from: _periodStart,
            to: _periodEnd,
            mineMoods: _moodColors(_mood.myEntries),
            partnerMoods: _partnerMoodColors(),
            myCycle: _cycle.mine,
            partnerCycle: _cycle.partner,
            memories: _memoryDays,
            chatDays: _chatDays,
          ),
      };

  /// Прошлый такой же период — пунктирная черта «обгони себя вчерашнего».
  List<VesselDay> _vesselDaysForPrevPeriod() {
    switch (_calMode) {
      case _CalMode.week:
        final from = _periodStart.subtract(const Duration(days: 7));
        return buildVesselRange(
          from: from,
          to: from.add(const Duration(days: 6)),
          mineMoods: _moodColors(_mood.myEntries),
          partnerMoods: _partnerMoodColors(),
          myCycle: _cycle.mine,
          partnerCycle: _cycle.partner,
          memories: _memoryDays,
          chatDays: _chatDays,
        );
      case _CalMode.month:
        return buildVesselDays(
          month: DateTime(_calAnchor.year, _calAnchor.month - 1),
          mineMoods: _moodColors(_mood.myEntries),
          partnerMoods: _partnerMoodColors(),
          myCycle: _cycle.mine,
          partnerCycle: _cycle.partner,
          memories: _memoryDays,
          chatDays: _chatDays,
        );
      case _CalMode.year:
        return buildVesselYear(
          year: _calAnchor.year - 1,
          mineMoods: _moodColors(_mood.myEntries),
          partnerMoods: _partnerMoodColors(),
          myCycle: _cycle.mine,
          partnerCycle: _cycle.partner,
          memories: _memoryDays,
          chatDays: _chatDays,
        );
    }
  }

  Map<String, Color> _partnerMoodColors() => _moodColors([
        for (final p in _pair.partners) ..._mood.partnerEntries(p.uid),
      ]);

  // ═══════════════════════════════════════════
  //  КОНТРОЛЫ КАЛЕНДАРЯ (чипы + навигация)
  // ═══════════════════════════════════════════

  Widget _calControls(ColorScheme scheme) {
    final labels = [
      (_CalMode.week, LocaleService.current.week),
      (_CalMode.month, LocaleService.current.month),
      (_CalMode.year, LocaleService.current.year),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (final m in labels) ...[
                _calModeChip(m.$2, m.$1 == _calMode, () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _calMode = m.$1;
                    _slideDir = 0;
                  });
                }, scheme),
                if (m.$1 != _CalMode.year) const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 8),
          // Сетка отвечает «какое было настроение», сосуд — «сколько нас было
          // друг у друга». Выбор человека сохраняется: это привычка, а не
          // разовое любопытство.
          Row(
            children: [
              _calModeChip(LocaleService.current.moodVesselGrid, !_vesselView,
                  () {
                HapticFeedback.selectionClick();
                setState(() => _vesselView = false);
                unawaited(_saveViewPref(false));
              }, scheme),
              const SizedBox(width: 8),
              _calModeChip(LocaleService.current.moodVesselMode, _vesselView,
                  () {
                HapticFeedback.selectionClick();
                setState(() => _vesselView = true);
                unawaited(_saveViewPref(true));
              }, scheme),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _shiftAnchor(-1),
                icon: Icon(Icons.chevron_left_rounded, color: scheme.onSurface),
              ),
              Expanded(
                // Нажатие на «Ноябрь 2026» открывает барабан месяца и года
                // (просьба владельца 08.11.2026).
                child: InkWell(
                  key: const ValueKey('cal_title'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _wheelOpen = !_wheelOpen);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            _calTitle(),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Unbounded',
                              fontWeight: FontWeight.w700,
                              fontVariations: const [FontVariation('wght', 700)],
                              letterSpacing: -0.3,
                              fontSize: 16,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        AnimatedRotation(
                          turns: _wheelOpen ? 0.5 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: Icon(Icons.expand_more_rounded,
                              size: 20, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _shiftAnchor(1),
                icon:
                    Icon(Icons.chevron_right_rounded, color: scheme.onSurface),
              ),
            ],
          ),
          // Ушли от текущего периода — кнопка обратно, без листания назад.
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: _showsToday
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton.icon(
                      key: const ValueKey('cal_today'),
                      onPressed: _goToday,
                      icon: Icon(Icons.today_rounded, size: 18, color: scheme.primary),
                      label: Text(
                        // В словаре строка капсом для заголовков: «СЕГОДНЯ».
                        _sentenceCase(LocaleService.current.today),
                        style: TextStyle(
                          fontFamily: 'Onest',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          fontVariations: const [FontVariation('wght', 700)],
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: _wheelOpen
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: MonthYearWheel(
                      key: ValueKey('wheel-${_calMode.name}'),
                      year: _calAnchor.year,
                      month: _calAnchor.month,
                      firstYear: math.min(2024, _calAnchor.year),
                      lastYear: math.max(DateTime.now().year, _calAnchor.year),
                      yearOnly: _calMode == _CalMode.year,
                      scheme: scheme,
                      onChanged: (year, month) => setState(() {
                        _slideDir = 0;
                        _calAnchor = DateTime(year, month, 1);
                      }),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _calModeChip(
      String label, bool sel, VoidCallback onTap, ColorScheme scheme) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sel ? scheme.primary : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Onest',
              fontSize: 13,
              fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
              color: sel ? scheme.onPrimary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════
  //  ЛЕГЕНДА
  // ═══════════════════════════════════════════

  Widget _buildLegend() {
    final scheme = ProfileTheme.schemeFor(widget.theme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            GestureDetector(
              onTap: () => setState(() => _legendExpanded = !_legendExpanded),
              child: Row(
                children: [
                  Text(
                    LocaleService.current.moods,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: widget.theme.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _legendExpanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: widget.theme.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            // Что значит флажок в углу клетки — рядом с легендой настроений.
            if (_pair.isPaired) ...[
              const SizedBox(width: 16),
              DateFlag(symbol: 'favorite', scheme: scheme, ring: widget.theme.surfaceMuted),
              const SizedBox(width: 6),
              Text(
                dt('dt.legend'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: widget.theme.textSecondary,
                ),
              ),
            ],
          ],
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: MoodOption.all.map((m) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: m.color,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (m.imagePath.isNotEmpty)
                      MoodImage(m.imagePath, width: 22, height: 22),
                    const SizedBox(width: 4),
                    Text(
                      m.localizedLabel,
                      style: TextStyle(
                        fontSize: 12,
                        color: widget.theme.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
          crossFadeState: _legendExpanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 250),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════
  //  СЕКЦИЯ КАЛЕНДАРЯ (карточка-сетка + статистика)
  // ═══════════════════════════════════════════

  /// Первые мгновения экрана: части встают по одной за кадр ([LateBuild]).
  final Stopwatch _born = Stopwatch()..start();
  bool get _opening => _born.elapsedMilliseconds < 700;

  Widget _buildCalendarSection({
    required ColorScheme scheme,
    required String label,
    required List<MoodEntry> entries,
    required Map<String, int> stats,
    bool isPartner = false,
    String ownerName = '',
  }) {
    final byDay = <String, List<MoodEntry>>{};
    for (final e in entries) {
      byDay.putIfAbsent(e.dayKey, () => []).add(e);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Карточка-сетка в духе ScoreMaster. Свайп влево-вправо листает
        // период, как стрелки (просьба владельца 08.11.2026).
        GestureDetector(
          key: ValueKey('cal_swipe-$isPartner'),
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (d) {
            final shift = calendarSwipeShift(d.primaryVelocity ?? 0);
            if (shift != 0) _shiftAnchor(shift);
          },
          child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Unbounded',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
                  letterSpacing: -0.2,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    // Листали — сетка въезжает со стороны, куда ушёл палец;
                    // иначе — снизу, как раньше.
                    position: Tween<Offset>(
                      begin: _slideDir == 0
                          ? const Offset(0, 0.04)
                          : Offset(0.12 * _slideDir, 0),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(
                      '${_calMode.name}-${_calAnchor.toIso8601String()}-$isPartner'),
                  child: _buildGrid(byDay, scheme, isPartner: isPartner),
                ),
              ),
            ],
          ),
          ),
        ),
        const SizedBox(height: 16),
        if (stats.isNotEmpty)
          LateBuild(when: _opening, builder: (_) => MoodRingStats(
            counts: stats,
            images: moodImagesOf(entries),
            scheme: Theme.of(context).colorScheme,
          )),
        const SizedBox(height: 16),
        // Аналитика считает день одним настроением — последним за день.
        if (entries.isNotEmpty)
          LateBuild(when: _opening, builder: (_) => _buildAnalytics(scheme, MoodEntry.latestPerDay(entries))),
        if (!isPartner && CycleService.unlockedFor(widget.userData))
          LateBuild(when: _opening, builder: (_) => _buildCycleBlock(scheme)),
        // Цикл партнёрши: только когда она делится отметками и их хватило на
        // прогноз. Ни своего пола, ни своей подписки тут не спрашиваем — цикл
        // читают, а не ведут, и заплатила за него та, чей это календарь.
        if (isPartner && CycleService.partnerCycleVisible(_cycle.partner))
          LateBuild(when: _opening, builder: (_) => _buildCycleBlock(scheme, partner: true, ownerName: ownerName)),
      ],
    );
  }

  // ═══════════════════════════════════════════
  //  ЦИКЛ: прогноз, средние и графики
  // ═══════════════════════════════════════════

  /// Сворачиваемый блок под календарём: то, что раньше жило отдельным экраном
  /// в настройках. Отметки ставятся в самом календаре, поэтому здесь только
  /// цифры — прогноз, средние длины и графики.
  /// [partner] — блок считается по отметкам партнёрши, которые она разрешила
  /// показывать. Арифметика та же: источник отметок ей безразличен.
  Widget _buildCycleBlock(
    ColorScheme scheme, {
    bool partner = false,
    String ownerName = '',
  }) {
    final s = LocaleService.current;
    // Цвет метки и состояние «развёрнут» у каждого календаря свои: блоков на
    // экране два, и общий флаг раскрывал их парой.
    final accent = _periodColorOf(scheme, partner: partner);
    final expanded = partner ? _partnerCycleExpanded : _myCycleExpanded;
    final periodDays = (partner ? _cycle.partner : _cycle.mine)
        .where((e) => e.kind == CycleKind.period)
        .map((e) => e.day)
        .toList();
    final forecast = CycleMath.predict(periodDays);
    final dayOfCycle = CycleMath.dayOfCycle(periodDays);
    final cycleLen = CycleMath.averageCycleLength(periodDays);
    final periodLen = CycleMath.averagePeriodLength(periodDays);

    String headline;
    String? note;
    if (forecast == null) {
      headline = s.cycleNoDataTitle;
      note = s.cycleNoDataHint;
    } else if (forecast.overdueDays > 0) {
      headline = s.cycleOverdue(forecast.overdueDays);
      note = s.cycleOverdueHint;
    } else {
      final now = DateTime.now();
      final left = forecast.nextPeriod
          .difference(DateTime(now.year, now.month, now.day))
          .inDays;
      headline = left <= 0 ? s.cycleExpectedToday : s.cycleDaysLeft(left);
      note = dayOfCycle == null ? null : s.cycleDayOfCycle(dayOfCycle);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                if (partner) {
                  _partnerCycleExpanded = !_partnerCycleExpanded;
                } else {
                  _myCycleExpanded = !_myCycleExpanded;
                }
              });
            },
            child: Row(
              children: [
                Icon(Icons.water_drop_rounded, size: 18, color: accent),
                const SizedBox(width: 8),
                Text(
                  partner && ownerName.isNotEmpty
                      ? s.cycleOf(ownerName)
                      : s.cycleTitle,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: widget.theme.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dayOfCycle == null ? '' : s.cycleDayOfCycle(dayOfCycle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: widget.theme.textMuted,
                    ),
                  ),
                ),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: widget.theme.textMuted,
                  ),
                ),
              ],
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: expanded
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            firstChild: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headline,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        if (note != null) ...[
                          const SizedBox(height: 5),
                          Text(
                            note,
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onPrimaryContainer
                                  .withValues(alpha: 0.75),
                            ),
                          ),
                        ],
                        if (forecast != null && forecast.irregular) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Icon(Icons.info_rounded,
                                  size: 15, color: scheme.onPrimaryContainer),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.cycleIrregularWarning,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onPrimaryContainer
                                        .withValues(alpha: 0.9),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (cycleLen != null || periodLen != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (cycleLen != null)
                          Expanded(
                            child: _statTile(scheme, s.cycleDaysValue(cycleLen),
                                s.cycleAverageLength),
                          ),
                        if (cycleLen != null && periodLen != null)
                          const SizedBox(width: 10),
                        if (periodLen != null)
                          Expanded(
                            child: _statTile(scheme,
                                s.cycleDaysValue(periodLen), s.cycleAveragePeriod),
                          ),
                      ],
                    ),
                  ],
                  if (forecast != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _statTile(
                            scheme,
                            _shortDate(forecast.nextPeriod),
                            s.cycleNextPeriod,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _statTile(
                            scheme,
                            '${_shortDate(forecast.fertileFrom)} — '
                            '${_shortDate(forecast.fertileTo)}',
                            s.cycleFertileWindow,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  // Советы стоят сразу после прогноза, до статистики: в дни
                  // месячных нужны они, а средняя длина цикла подождёт.
                  CycleTipsStrip(scheme: scheme, accent: accent),
                  const SizedBox(height: 12),
                  CycleAnalytics(
                    scheme: scheme,
                    periodDays: periodDays,
                    periodColor: accent,
                  ),
                  const SizedBox(height: 12),
                  _cycleLegend(scheme, accent),
                ],
              ),
            ),
            secondChild: const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  /// Что значат метки на клетках. Переехала сюда с отдельного экрана цикла —
  /// он удалён, а календарь остался один, и объяснять цвета всё равно надо.
  ///
  /// В списке только то, что календарь РИСУЕТ: закрашенный день с точкой,
  /// обводка ожидаемых и точка близости. Овуляции и фертильных дней тут нет —
  /// они живут в карточках прогноза выше, и рисовать их в легенде значило бы
  /// обещать метки, которых на клетках не существует.
  Widget _cycleLegend(ColorScheme scheme, Color accent) {
    final s = LocaleService.current;
    return Wrap(
      spacing: 14,
      runSpacing: 8,
      children: [
        _legendItem(scheme, s.cycleLegendPeriod, fill: accent),
        _legendItem(scheme, s.cycleLegendPredicted, outline: accent),
        _legendItem(scheme, s.cycleLegendIntimacy, fill: scheme.primary),
      ],
    );
  }

  Widget _legendItem(
    ColorScheme scheme,
    String label, {
    Color? fill,
    Color? outline,
  }) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fill,
              border: outline == null
                  ? null
                  : Border.all(color: outline.withValues(alpha: 0.75), width: 1.5),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(fontSize: 12.5, color: widget.theme.textSecondary),
          ),
        ],
      );

  String _shortDate(DateTime d) =>
      '${d.day} ${LocaleService.current.cycleMonthsGenitive[d.month - 1]}';

  // ═══════════════════════════════════════════
  //  СЕТКА
  // ═══════════════════════════════════════════

  Widget _buildGrid(
    Map<String, List<MoodEntry>> byDay,
    ColorScheme scheme, {
    bool isPartner = false,
  }) {
    switch (_calMode) {
      case _CalMode.week:
        return _weekGrid(byDay, scheme, isPartner: isPartner);
      case _CalMode.month:
        return _monthGrid(byDay, scheme, isPartner: isPartner);
      case _CalMode.year:
        return _yearGrid(byDay, scheme);
    }
  }

  Widget _weekHeader(ColorScheme scheme) {
    final names = LocaleService.current.shortWeekdays; // Пн..Вс
    return Row(
      children: [
        for (final d in names)
          Expanded(
            child: Center(
              child: Text(
                d,
                style: TextStyle(
                  fontFamily: 'Onest',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Ячейка дня: тональный контейнер с числом; день с настроением залит мягким
  /// цветом эмоции и показывает эмодзи; сегодня обведён.
  Widget _moodDayCell(
    DateTime day,
    Map<String, List<MoodEntry>> byDay,
    ColorScheme scheme, {
    required bool isPartner,
    double numberSize = 12,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final key = _dayKey(day);
    final moods = byDay[key] ?? const [];
    final hasMood = moods.isNotEmpty;
    final isToday = _dayKey(now) == key;
    final isFuture = day.isAfter(today);

    final latest = hasMood
        ? moods.reduce((a, b) => a.timestamp.isAfter(b.timestamp) ? a : b)
        : null;

    // Отметки цикла: свои в своей сетке, партнёрские — в партнёрской, и только
    // те, что она разрешила показывать (лишнее отсекает сервер).
    final cycleEntries = isPartner ? _cycle.partner : _cycle.mine;
    final hasPeriod = cycleEntries
        .any((e) => e.kind == CycleKind.period && e.day == day);
    final hasSex = cycleEntries
        .any((e) => e.kind == CycleKind.intimacy && e.day == day);
    // Ожидаемые дни считаем от той же сетки, что рисуем: расчёт не спрашивает,
    // чьи отметки ему дали. Раньше прогноз был только своим, и в паре из двух
    // девушек каждая видела у второй голый календарь без ожидаемых дней.
    final expectsPeriod = !hasPeriod &&
        CycleService.phaseOf(cycleEntries, day) == CyclePhase.predictedPeriod;

    var bg = hasMood
        ? Color.alphaBlend(
            latest!.color.withValues(alpha: 0.22), scheme.surfaceContainerHighest)
        : scheme.surfaceContainerHighest;
    final periodColor = _periodColorOf(scheme, partner: isPartner);
    if (hasPeriod) {
      bg = Color.alphaBlend(periodColor.withValues(alpha: 0.16), bg);
    }

    // Наша дата в этот день — флажок в углу (TOG-61).
    final flag = _flags[dayKey(day)];

    return GestureDetector(
      onTap: () {
        if (isPartner) {
          if (hasMood) _showDayLanes(day, moods);
          return;
        }
        // Будущий день тоже открывает лист: в нём заводят даты наперёд, а
        // настроение там недоступно до самого дня.
        if (isFuture && !_pair.isPaired) return;
        _showDayLog(day);
      },
      onLongPress: hasMood
          ? () => _showDayDetail(day, moods, isPartner: isPartner)
          : null,
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: isFuture && !hasMood ? bg.withValues(alpha: 0.5) : bg,
            borderRadius: BorderRadius.circular(14),
            border: isToday
                ? Border.all(color: scheme.primary, width: 2)
                // Ожидаемые месячные — пунктирный по смыслу контур: прогноз,
                // а не факт, поэтому он тоньше и полупрозрачный.
                : (expectsPeriod
                    ? Border.all(
                        color: periodColor.withValues(alpha: 0.55), width: 1.5)
                    : null),
          ),
          padding: const EdgeInsets.all(3),
          child: Stack(
            alignment: Alignment.center,
            // Флажок даты выступает за угол клетки.
            clipBehavior: Clip.none,
            children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${day.day}',
                style: TextStyle(
                  fontFamily: 'Onest',
                  fontSize: numberSize,
                  fontWeight: hasMood || isToday
                      ? FontWeight.w800
                      : FontWeight.w500,
                  color: isToday && !hasMood
                      ? scheme.primary
                      : (isFuture
                          ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
                          : scheme.onSurface),
                ),
              ),
              if (hasMood && latest!.imagePath.isNotEmpty)
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      // Круглая маска: классические эмодзи — квадратные плитки с
                      // цветным фоном; в круге они выглядят так же округло, как
                      // прозрачные стикеры розового пака (cover заполняет круг).
                      child: ClipOval(
                        child: MoodImage(latest.imagePath, fit: BoxFit.cover),
                      ),
                    ),
                  ),
                ),
            ],
          ),
              // Точки цикла у края клетки: настроение занимает середину, поэтому
              // отметки живут отдельным слоем и не сжимают его. Свои прижаты
              // книзу, партнёрские кверху — владельца видно и на чёрно-белом
              // снимке экрана, и при цветовой слепоте, когда один цвет не
              // спасает.
              if (hasPeriod || hasSex)
                Align(
                  alignment:
                      isPartner ? Alignment.topCenter : Alignment.bottomCenter,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasPeriod) _cycleDot(periodColor),
                      if (hasPeriod && hasSex) const SizedBox(width: 3),
                      if (hasSex) _cycleDot(scheme.primary),
                    ],
                  ),
                ),
              if (flag != null)
                Positioned(
                  top: -6,
                  right: -6,
                  child: DateFlag(symbol: flag, scheme: scheme, ring: scheme.surfaceContainerHigh),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Цвет отметок цикла. Календарей на экране два, поэтому метка обязана
  /// называть владельца сама: свои дни красные, партнёрские сливовые.
  Color _periodColorOf(ColorScheme scheme, {required bool partner}) =>
      CycleColors.period(scheme.brightness, partner: partner);

  Widget _cycleDot(Color color) => Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );

  Widget _weekGrid(
    Map<String, List<MoodEntry>> byDay,
    ColorScheme scheme, {
    bool isPartner = false,
  }) {
    final monday =
        _calAnchor.subtract(Duration(days: _calAnchor.weekday - 1));
    final days = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
    return Column(
      children: [
        _weekHeader(scheme),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final d in days)
              Expanded(
                child: _moodDayCell(d, byDay, scheme,
                    isPartner: isPartner, numberSize: 13),
              ),
          ],
        ),
      ],
    );
  }

  Widget _monthGrid(
    Map<String, List<MoodEntry>> byDay,
    ColorScheme scheme, {
    bool isPartner = false,
  }) {
    final first = DateTime(_calAnchor.year, _calAnchor.month, 1);
    final daysInMonth =
        DateTime(_calAnchor.year, _calAnchor.month + 1, 0).day;
    final leadBlanks = first.weekday - 1; // понедельник = 0

    final cells = <Widget>[];
    for (var i = 0; i < leadBlanks; i++) {
      cells.add(const Expanded(child: SizedBox.shrink()));
    }
    for (var d = 1; d <= daysInMonth; d++) {
      final day = DateTime(_calAnchor.year, _calAnchor.month, d);
      cells.add(Expanded(
        child: _moodDayCell(day, byDay, scheme, isPartner: isPartner),
      ));
    }
    while (cells.length % 7 != 0) {
      cells.add(const Expanded(child: SizedBox.shrink()));
    }
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      final week = cells.sublist(i, i + 7);
      rows.add(LateBuild(when: _opening, builder: (_) => Row(children: week)));
    }
    return Column(
      children: [
        _weekHeader(scheme),
        const SizedBox(height: 6),
        ...rows,
      ],
    );
  }

  /// Год клетками: колонка — неделя, клетка — день, тон — оценка.
  ///
  /// Раньше здесь лежали двенадцать плиток с числом отметок за месяц. По ним
  /// видно, часто ли человек отмечался, и совсем не видно, какими были дни;
  /// сетка отвечает на второй вопрос. Раскладка и склейка серий живут в
  /// `models/mood_year_grid.dart` под тестами.
  Widget _yearGrid(Map<String, List<MoodEntry>> byDay, ColorScheme scheme) {
    final scores = <DateTime, int>{};
    byDay.forEach((key, list) {
      final day = DateTime.tryParse(key);
      if (day == null || day.year != _calAnchor.year || list.isEmpty) return;
      // День бывает отмечен не раз — берём среднее, как и на графике тренда.
      final avg = list.map((e) => e.score).reduce((a, b) => a + b) / list.length;
      scores[DateTime(day.year, day.month, day.day)] = avg.round().clamp(1, 5);
    });

    return MoodYearGridView(
      year: _calAnchor.year,
      scores: scores,
      scheme: scheme,
      onTapDay: (day) => setState(() {
        _calMode = _CalMode.month;
        _calAnchor = DateTime(day.year, day.month, 1);
      }),
    );
  }

  // ═══════════════════════════════════════════
  //  АНАЛИТИКА (тренд и среднее)
  // ═══════════════════════════════════════════

  Widget _buildAnalytics(ColorScheme scheme, List<MoodEntry> entries) {
    if (entries.isEmpty) return const SizedBox.shrink();

    final byDay = <DateTime, List<MoodEntry>>{};
    for (final e in entries) {
      final d = DateTime(e.timestamp.year, e.timestamp.month, e.timestamp.day);
      byDay.putIfAbsent(d, () => []).add(e);
    }

    final sortedDays = byDay.keys.toList()..sort();

    double totalScore = 0;
    for (final e in entries) {
      totalScore += e.score;
    }
    final avgScore = (totalScore / entries.length).toStringAsFixed(1);

    // Самое частое настроение — для плитки статистики.
    final moodCounts = <String, int>{};
    for (final e in entries) {
      moodCounts[e.moodId] = (moodCounts[e.moodId] ?? 0) + 1;
    }
    String? topMoodId;
    var topN = 0;
    moodCounts.forEach((k, v) {
      if (v > topN) {
        topN = v;
        topMoodId = k;
      }
    });
    final topMood = topMoodId != null ? MoodOption.byId(topMoodId!) : null;
    // Картинка — из самих отметок: в паках названия общие, и по названию
    // нашёлся бы смайл стандартного пака вместо выбранного котика.
    final topMoodImage = topMoodId != null ? moodImagesOf(entries)[topMoodId!] : null;

    // За долгий период дни складываются в недели и месяцы: 63 точки за
    // полгода налезали друг на друга.
    final points = moodTrendPoints({
      for (final day in sortedDays)
        day: byDay[day]!.map((e) => e.score).reduce((a, b) => a + b) / byDay[day]!.length,
    });

    String avgText;
    final numAvg = totalScore / entries.length;
    if (numAvg >= 4.5) {
      avgText = LocaleService.current.great;
    } else if (numAvg >= 3.5) {
      avgText = LocaleService.current.good;
    } else if (numAvg >= 2.5) {
      avgText = LocaleService.current.okay;
    } else if (numAvg >= 1.5) {
      avgText = LocaleService.current.bad;
    } else {
      avgText = LocaleService.current.awful;
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  LocaleService.current.averageMood,
                  style: TextStyle(
                    fontFamily: 'Unbounded',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
                    letterSpacing: -0.2,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$avgScore · $avgText',
                  style: TextStyle(
                    fontFamily: 'Onest',
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
        fontVariations: const [FontVariation('wght', 800)],
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // ── Плитки статистики (Material You) ──
          Row(
            children: [
              Expanded(
                  child: _statTile(
                      scheme, '${entries.length}', ruEn('Записей', 'Entries'))),
              const SizedBox(width: 8),
              Expanded(
                  child: _statTile(scheme, '${byDay.length}',
                      ruEn('Дней отмечено', 'Days tracked'))),
              const SizedBox(width: 8),
              Expanded(
                  child: _moodStatTile(
                      scheme, topMood, ruEn('Чаще всего', 'Most often'),
                      image: topMoodImage)),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 128,
            child: MoodTrendChart(
              points: points,
              scheme: scheme,
              emptyText: LocaleService.current.notEnoughData,
              labelOf: (p) => moodTrendPointLabel(
                p,
                ['', ...LocaleService.current.cycleMonthsGenitive],
                LocaleService.current.fullMonths,
                decimalComma: !const ['en', 'zh'].contains(LocaleService.instance.language.code),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Компактная M3-плитка статистики: крупное число + подпись.
  Widget _statTile(ColorScheme scheme, String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Unbounded',
              fontSize: 18,
              fontWeight: FontWeight.w800,
        fontVariations: const [FontVariation('wght', 800)],
              letterSpacing: -0.4,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            style: TextStyle(
              fontFamily: 'Onest',
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
        fontVariations: const [FontVariation('wght', 600)],
              height: 1.1,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// Плитка «частое настроение»: круглая эмодзи вместо числа.
  Widget _moodStatTile(ColorScheme scheme, MoodOption? mood, String label, {String? image}) {
    final path = image ?? mood?.imagePath ?? '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Картинка и название рядом: одной картинкой эмоцию приходилось
          // угадывать.
          Row(
            children: [
              SizedBox(
                height: 26,
                width: 26,
                child: path.isNotEmpty
                    ? ClipOval(
                        child: MoodImage(path, fit: BoxFit.cover),
                      )
                    : Icon(Icons.mood_rounded, size: 22, color: scheme.primary),
              ),
              if (mood != null) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    mood.localizedLabel,
                    key: const ValueKey('top_mood_name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Onest',
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      fontVariations: const [FontVariation('wght', 800)],
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 2,
            style: TextStyle(
              fontFamily: 'Onest',
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
        fontVariations: const [FontVariation('wght', 600)],
              height: 1.1,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════
  //  ПИКЕР НАСТРОЕНИЯ ДНЯ
  // ═══════════════════════════════════════════

  /// Лист дня: настроение, самочувствие и цикл в одном месте.
  void _showDayLog(DateTime day) {
    showDayLogSheet(
      context: context,
      day: DateTime(day.year, day.month, day.day),
      pairData: _pair,
      moodService: _mood,
      widgetService: _ws,
      theme: widget.theme,
      userData: widget.userData,
    );
  }

  // ═══════════════════════════════════════════
  //  ДЕТАЛИ ДНЯ
  // ═══════════════════════════════════════════

  /// День в календаре партнёра: история дня обоих двумя дорожками. Раньше
  /// здесь был список одних его отметок, а свои приходилось искать долгим
  /// нажатием в своём календаре.
  void _showDayLanes(DateTime day, List<MoodEntry> theirs) {
    // В группе партнёров бывает несколько: берём того, чьи это записи.
    final owner = _pair.partners.firstWhere(
      (p) => _mood
          .partnerEntriesForDay(p.uid, day)
          .any((e) => theirs.any((t) => t.id == e.id)),
      orElse: () => _pair.partners.first,
    );
    final cs = ProfileTheme.schemeFor(widget.theme);
    showAppSheet<void>(
      context,
      background: cs.surfaceContainerLow,
      builder: (_) => Theme(
        data: ProfileTheme.data(cs),
        child: SheetScaffold(
          title: LocaleService.current.dayLogDate(day),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: DayMoodLanes(
              mine: _mood.myEntriesForDay(day),
              theirs: theirs,
              myName: widget.userData?.displayName ?? '',
              partnerName: owner.name,
              myUid: widget.userData?.uid ?? '',
              partnerUid: owner.uid,
              myAvatarUrl: widget.userData?.avatarUrl,
              partnerAvatarUrl: owner.avatar,
              myGender: MoodGenders.mine,
              partnerGender: owner.uid == _pair.partnerUid
                  ? (_ws.firstPartnerData?.gender ?? '')
                  : '',
            ),
          ),
        ),
      ),
    );
  }

  void _showDayDetail(
    DateTime day,
    List<MoodEntry> moods, {
    bool isPartner = false,
  }) {
    final dayStr =
        '${day.day.toString().padLeft(2, '0')}.${day.month.toString().padLeft(2, '0')}.${day.year}';
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: widget.theme.cardSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: SafeArea(
          top: false,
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
                dayStr,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: widget.theme.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              if (moods.isEmpty)
                Text(
                  LocaleService.current.noMoodRecorded,
                  style: TextStyle(fontSize: 14, color: widget.theme.textMuted),
                )
              else
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: moods
                          .map(
                            (m) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: m.imagePath.isNotEmpty
                                        ? MoodImage(
                                            m.imagePath,
                                            width: 48,
                                            height: 48,
                                            fit: BoxFit.cover,
                                          )
                                        : Container(
                                            width: 48,
                                            height: 48,
                                            color: m.color,
                                          ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      m.localizedLabel,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: widget.theme.textPrimary,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${m.timestamp.hour.toString().padLeft(2, '0')}:${m.timestamp.minute.toString().padLeft(2, '0')}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: widget.theme.textMuted,
                                    ),
                                  ),
                                  if (!isPartner) ...[
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      onTap: () {
                                        _mood.deleteMoodEntry(m.id);
                                        Navigator.pop(context);
                                      },
                                      child: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                        color: widget.theme.textMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Хелперы ──

  String _dayKey(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }
}
