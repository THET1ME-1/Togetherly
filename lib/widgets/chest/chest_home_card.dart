import 'dart:async';

import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/chest.dart';
import '../../services/locale_service.dart';
import '../../models/user_data.dart';
import '../../screens/chest_screen.dart';
import '../../services/catalog_service.dart';
import '../../services/chest_service.dart';
import '../../services/fair_service.dart';
import '../../services/fortune_service.dart';
import '../../services/pair_jar_service.dart';
import '../../services/pb_data_service.dart';
import '../../services/plus_service.dart';
import '../../services/pocketbase_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/profile_theme.dart';
import '../../utils/readable_text.dart';
import '../common/ambient_image.dart';
import '../fair/fair_words.dart';
import '../fortune/fortune_layer.dart';
import 'chest_frames.dart';
import 'chest_prize_image.dart';
import 'jar_drops.dart';
import '../unfold/unfold_route.dart';

/// Блок сундука на главной, между таймером и остальными разделами (макет
/// «Сундук недели», экран 1). Живой сундук слева, справа название, строка про
/// призы и чип «N из 3». Нажатие ведёт на экран сундука, по возвращении
/// остаток перечитывается.
///
/// Стоит на главной постоянно, а не первую неделю (решение заказчика
/// 27.09.2026). Убрать его можно без релиза: поле `app_config.chest_enabled`
/// в false — блок пропадает, а сервер перестаёт открывать сундук.
///
/// Фон — яркий цвет темы (`primaryContainer`), а не приглушённая поверхность:
/// блок должен выделяться на главной. Цвет из палитры, а не свой, чтобы блок
/// жил во всех двадцати пяти палитрах (решение заказчика 27.09.2026).
class ChestHomeCard extends StatefulWidget {
  const ChestHomeCard({
    super.key,
    required this.theme,
    required this.groupId,
    this.partnerName,
    this.onCoins,
    this.userData,
  });

  final AppTheme theme;
  final String groupId;
  final String? partnerName;
  final ValueChanged<int>? onCoins;

  /// Профиль — сундук кладёт туда выпавшую рамку и надевает её.
  final UserData? userData;

  @override
  State<ChestHomeCard> createState() => _ChestHomeCardState();
}

class _ChestHomeCardState extends State<ChestHomeCard> with WidgetsBindingObserver {
  ChestState? _state;
  bool _enabled = true;

  /// Сезонный сундук, который сервер поставил на главную (`home`), и его
  /// остаток открытий. null — на главной обычный.
  SeasonChest? _season;
  ChestState? _seasonState;

  @override
  void initState() {
    super.initState();
    PairJarService.instance.bindGroup(widget.groupId);
    PairJarService.instance.addListener(_onJar);
    FortuneService.instance.placeChanged.addListener(_loadPlace);
    FairService.instance.state.addListener(_onJar);
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didUpdateWidget(ChestHomeCard old) {
    super.didUpdateWidget(old);
    if (old.groupId != widget.groupId) {
      PairJarService.instance.bindGroup(widget.groupId);
      _load();
    }
  }

  @override
  void dispose() {
    PairJarService.instance.removeListener(_onJar);
    FortuneService.instance.placeChanged.removeListener(_loadPlace);
    FairService.instance.state.removeListener(_onJar);
    _warm?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    FortuneController.drop();
    super.dispose();
  }

  /// Телефону тесно — стол наготове уходит первым.
  @override
  void didHaveMemoryPressure() => FortuneController.drop();

  // Капля упала на другом экране (ролик за монеты, подарок) — блок обновляется
  // без перечитывания сервера.
  void _onJar() {
    if (mounted) setState(() {});
  }

  /// В прошлый раз ушли от стола гадания — блок зовёт обратно к нему.
  bool _table = false;
  Map<String, dynamic>? _tell;
  Timer? _warm;

  Future<void> _loadPlace() async {
    final f = FortuneService.instance;
    final table = await f.lastWasTable(widget.groupId);
    final state = await f.cached(widget.groupId);
    if (!mounted) return;
    setState(() {
      _tell = state;
      _table = table && FortuneService.isOpen(state);
    });
    _warm?.cancel();
    final uid = PocketBaseService().userId ?? '';
    if (!_table && !(FortuneService.isOpen(state) && FortuneController.plays(state, uid, DateTime.now()))) {
      unawaited(f.warmNext(null));
      return;
    }
    // Люди заходят и сразу жмут «Погадать»: стол готовится с первого кадра.
    // Он в своём процессе, и главная от этого не рвётся.
    _warm = Timer(Duration.zero, () {
      if (!mounted) return;
      unawaited(FortuneController.warm(FortuneHost(
        groupId: widget.groupId,
        partnerName: widget.partnerName ?? '',
        plus: () => PlusService.instance.active,
        noAd: () => !PlusService.instance.active && (_state?.noAd ?? false),
        showAd: () async => const FortuneAd(),
        openPlus: () async => PlusService.instance.active,
      )));
    });
    if (!_table) return;
    // Партнёр мог вытянуть карту, пока мы были не здесь.
    final fresh = await f.api(widget.groupId, const {'op': 'state'});
    if (!mounted || fresh['net'] == true) return;
    setState(() {
      _tell = fresh;
      _table = FortuneService.isOpen(fresh);
    });
  }

  Future<void> _load() async {
    unawaited(_loadPlace());
    // Кому открыта ярмарка, решает сервер: у таких вместо сундука прилавок.
    unawaited(FairService.instance.load(groupId: widget.groupId));
    final results = await Future.wait([
      ChestService.instance.state(groupId: widget.groupId),
      PbDataService().fetchChestEnabled(),
    ]);
    if (!mounted) return;
    setState(() {
      _state = (results[0] as ChestState?) ?? _state;
      _enabled = results[1] as bool;
    });
    // Сезонный сундук на главной вместо обычного — решает сервер флагом
    // `home`. Кончился сезон или флаг снят — на главной снова обычный.
    final home = _state?.homeSeason;
    if (home == null) {
      if (_season != null) setState(() => _season = _seasonState = null);
      return;
    }
    ChestFrames.prefetch(home.file('idle'));
    final st = await ChestService.instance.state(groupId: widget.groupId, chest: home.key);
    if (!mounted) return;
    setState(() {
      _season = home;
      _seasonState = st ?? _seasonState;
    });
  }

  /// Карточка как источник перехода: экран сундука вырастает из неё.
  final GlobalKey<UnfoldSourceState> _source = GlobalKey<UnfoldSourceState>();

  Future<void> _openScreen() async {
    await Navigator.of(context).push(
      unfoldFrom<void>(
        // Экран растёт из карточки, а сам сундук перелетает на своё место.
        // Сезонный сундук для этого открывается сразу на своей странице:
        // прежде он входил занавесом с обычного сундука, и лететь было некуда.
        _source.currentState,
        (_) => ChestScreen(
          theme: widget.theme,
          groupId: widget.groupId,
          partnerName: widget.partnerName,
          onCoins: widget.onCoins,
          userData: widget.userData,
          initialSeason: _season,
          initialSeasonState: _seasonState,
          openFortune: _table,
        ),
        settings: const RouteSettings(name: '/chest'),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    if (_table) return _fortuneCard(context);
    final cs = ProfileTheme.schemeFor(widget.theme);
    final fair = FairService.instance.state.value;
    final season = fair != null ? null : _season;
    final counted = fair?.chest ?? (season != null ? _seasonState : _state);
    final left = counted?.left ?? season?.perDay ?? 3, perDay = counted?.perDay ?? season?.perDay ?? 3;
    // В тёмной теме контейнер темы тёмный и сливается с фоном главной, поэтому
    // там фон — сам основной цвет темы, а чип — наоборот.
    // Цвет текста считается по контрасту к фону: в части палитр пара
    // контейнер/«на контейнере» даёт белый по светлому — около 2,5:1.
    // Сезонный сундук — в ночных цветах сезона с сервера: блок сразу видно.
    final dark = cs.brightness == Brightness.dark;
    final night = season?.palette;
    final bg = fair != null ? const Color(0xFF1F5A48) : night?.surface ?? (dark ? cs.primary : cs.primaryContainer);
    final fg = fair != null ? const Color(0xFFFFF4E0) : night?.ink ?? readableTextOn(bg);
    final chipBg = fair != null ? const Color(0xFFF0BF62) : night?.fill ?? (dark ? cs.onPrimary : cs.primary);
    final chipFg = fair != null ? const Color(0xFF3D1420) : night?.onFill ?? readableTextOn(chipBg);
    final lang = LocaleService.instance.language.code;
    final jar = PairJarService.instance.groupId == widget.groupId ? PairJarService.instance.jar : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: UnfoldSource(
        key: _source,
        fill: bg,
        radius: 28,
        builder: (_, _) => Material(
        color: bg,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openScreen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 16, 10),
            child: Row(
              children: [
                // Сундук общий с экраном сундука: при входе он перелетает на
                // своё место там, при выходе возвращается сюда.
                if (fair != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 2, 2, 2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Stack(
                        children: [
                          Image.asset('assets/fair/card.webp', width: 104, height: 112, fit: BoxFit.cover, excludeFromSemantics: true),
                          Positioned(left: 23.7, top: 14.9, width: 56.7, height: 10.6, child: FittedBox(child: FairSign(trKey('fr.title')))),
                        ],
                      ),
                    ),
                  )
                else
                UnfoldShared(
                  tag: chestUnfoldTag(season?.key),
                  child: season != null
                      ? ChestFrames(
                          key: ValueKey(season.file('idle')),
                          url: season.file('idle'),
                          still: null,
                          stillUrl: season.file('still'),
                          side: 112,
                        )
                      : ListenableBuilder(
                          listenable: CatalogService.instance,
                          builder: (context, _) => ChestFrames(
                            key: ValueKey(CatalogService.instance.giftArt('chest_idle')?.smUrl),
                            url: CatalogService.instance.giftArt('chest_idle')?.smUrl,
                            still: kChestStill,
                            side: 112,
                          ),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fair != null ? trKey('fr.title') : season?.nameIn(lang) ?? trKey('chestWeekTitle'),
                        style: TextStyle(
                          fontFamily: ProfileTheme.displayFont,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (jar == null && season != null)
                        Text(season.hintIn(lang), style: TextStyle(fontSize: 13, height: 1.35, color: fg))
                      else if (jar == null && fair != null)
                        Text(trKey('fr.card'), style: TextStyle(fontSize: 13, height: 1.35, color: fg))
                      else if (jar == null)
                        Text(
                          // Togetherly+ — главный приз, с него описание и начинается.
                          // На iPhone Плюса нет как понятия, а купившему его не
                          // выиграть — им прежний текст.
                          trKey(
                            PlusService.instance.active
                                ? 'chestCardTextFree'
                                : PlusService.instance.visible
                                ? 'chestCardTextPlus'
                                : 'chestCardText',
                          ),
                          style: TextStyle(fontSize: 13, height: 1.35, color: fg),
                        )
                      else ...[
                        // Копилка пары (макет «Копилка пары», вариант А): строка
                        // и десять капель. Мои — цветом чипа, партнёра светлые: так
                        // видно, кто сколько положил.
                        Text(
                          jar.capped
                              ? trKey('jarCapped')
                              : trKey('jarLine').replaceAll('{k}', '${jar.count}').replaceAll('{n}', '${jar.size}'),
                          style: TextStyle(fontSize: 13, height: 1.35, color: fg),
                        ),
                        const SizedBox(height: 7),
                        JarDrops(
                          jar: jar,
                          mine: chipBg,
                          partner: Color.lerp(bg, Colors.white, 0.78)!,
                          dropHeight: 26,
                          gap: 2,
                        ),
                      ],
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(999)),
                            child: Text(
                              trKey('chestLeftChip').replaceAll('{n}', '$left').replaceAll('{m}', '$perDay'),
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: chipFg),
                            ),
                          ),
                          if (jar != null && jar.bonus > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                trKey('jarBonusChip').replaceAll('{n}', '${jar.bonus}'),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF2A2D30),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  /// Блок гадания: тот же размер и устройство, что у сундука, цвета комнаты.
  Widget _fortuneCard(BuildContext context) {
    const bg = Color(0xFF3A1728), ink = Color(0xFFF6E3CC), gold = Color(0xFFEFC267), onGold = Color(0xFF3A1320);
    final waits = FortuneController.dotOf(_tell ?? const {}, PocketBaseService().userId ?? '', DateTime.now());
    final name = (widget.partnerName ?? '').trim();
    final mine = (_tell?['mine'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: UnfoldSource(
        key: _source,
        fill: bg,
        radius: 28,
        builder: (_, _) => Material(
          color: bg,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('home-fortune'),
            onTap: _openScreen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 16, 10),
              child: Row(
                children: [
                  AmbientNetworkImage(FortuneService.ballUrl(_tell), width: 112, height: 112),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trKey('ft.title'),
                          style: const TextStyle(
                            fontFamily: ProfileTheme.displayFont,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          waits
                              ? (name.isEmpty ? trKey('ft.waits') : trKey('ft.waitsNamed').replaceAll('{name}', name))
                              : trKey('ft.about'),
                          style: const TextStyle(fontSize: 13, height: 1.35, color: ink),
                        ),
                        const SizedBox(height: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(color: gold, borderRadius: BorderRadius.circular(999)),
                          child: Text(
                            waits
                                ? trKey('ft.draw')
                                : mine == 0 && !PlusService.instance.active
                                    ? trKey('ft.free')
                                    : trKey('ft.start'),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: onGold),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
