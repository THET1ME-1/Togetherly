import 'package:flutter/material.dart';
import '../profile/miss_you_week_chart.dart';
import '../../theme/profile_theme.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/partner_profile.dart';
import '../../services/gifts_service.dart';
import '../../widgets/avatar_widget.dart';
import '../../widgets/common/app_dialog.dart';
import '../../services/locale_service.dart';
import '../../services/pb_data_service.dart';
import '../../services/pocketbase_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/m3_loading.dart';
import 'gift_memo_sheet.dart';
import '../../widgets/common/gift_image.dart';

/// Тело профиля-«Открытки»: шапка с аватаром и чипами, полка подарков со
/// счётчиками, столбики «скучаю» по дням недели.
///
/// Один и тот же виджет обслуживает экран партнёра ([isSelf] = false) и личный
/// профиль на странице «Профиль» ([isSelf] = true) — меняются лишь заголовки и
/// возможность тапнуть по аватару, чтобы отредактировать свой профиль.
/// Данные грузятся по [uid]: подарки, полученные этим человеком, и его дни
/// «скучаю». Возвращает [Column] без собственной прокрутки — родитель сам
/// решает, обернуть ли в [ListView]/[RefreshIndicator] или встроить в скролл.
class GiftProfileBody extends StatefulWidget {
  const GiftProfileBody({
    super.key,
    required this.theme,
    required this.groupId,
    required this.uid,
    required this.name,
    this.avatarUrl,
    this.daysTogether,
    this.isSelf = false,
    this.onAvatarTap,
    this.showHeader = true,
    this.counterpartName,
    this.counterpartUid = '',
    this.showMissWeek = true,
    this.showGiftsTitle = true,
  });

  final AppTheme theme;
  final String groupId;
  final String uid;
  final String name;
  final String? avatarUrl;
  final int? daysTogether;

  /// true — личный профиль (свои данные, тап по аватару правит профиль).
  final bool isSelf;

  /// Тап по аватару (для личного профиля — открыть редактирование).
  final VoidCallback? onAvatarTap;

  /// false — не рисовать внутреннюю шапку (её даёт ProfileHero сверху).
  final bool showHeader;

  /// Имя второго в паре — им подписаны записки в листе подарка. Пусто —
  /// подпись станет обезличенной («от партнёра»), но лист всё равно откроется.
  final String? counterpartName;

  /// Номер второго в паре: его имя ставится только на его подарки, подарки
  /// из других пар подписаны своими дарителями.
  final String counterpartUid;

  /// false — не рисовать столбики «Я скучаю». Нужно экрану одной полки, где
  /// кроме подарков не должно быть ничего.
  final bool showMissWeek;

  /// false — полка без заголовка над ней: на своём экране название уже стоит
  /// в шапке, и второй раз его писать незачем.
  final bool showGiftsTitle;

  @override
  State<GiftProfileBody> createState() => GiftProfileBodyState();
}

/// Публичен, чтобы родитель мог дёрнуть [reload] из [RefreshIndicator].
class GiftProfileBodyState extends State<GiftProfileBody> {
  List<GiftTally> _shelf = const [];

  /// Все записи подарков, включая убранные с полки (их сервер отдаёт только
  /// своему получателю).
  List<Map<String, dynamic>> _all = const [];

  /// Записи на полке: из них лист собирает записки по тапу на полке.
  List<Map<String, dynamic>> _gifts = const [];

  /// Убранные с полки — только на своей полке.
  List<GiftMemo> _hidden = const [];
  WeekStats _week = const WeekStats([0, 0, 0, 0, 0, 0, 0]);
  int _giftsTotal = 0;
  int _missTotal = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final data = PbDataService();
    // Свои подарки собираем по ВСЕМ связям (groupId пустой): полка пустовала,
    // когда подарок пришёл в другой паре. Партнёрская — строго его группа.
    final gifts = await data.fetchGiftsFor(
      groupId: widget.isSelf ? '' : widget.groupId,
      uid: widget.uid,
    );
    final miss = await data.fetchMissYouFor(
      groupId: widget.groupId,
      uid: widget.uid,
    );
    if (!mounted) return;
    setState(() {
      _setRecords(gifts);
      _week = parseWeekdays(miss?['by_weekday']);
      _missTotal = (miss?['count'] as num?)?.toInt() ?? 0;
      _loading = false;
    });
  }

  /// Разложить записи по полке и «Скрытым». Вызывать внутри setState.
  void _setRecords(List<Map<String, dynamic>> all) {
    _all = all;
    _gifts = shownGiftRecords(all);
    _hidden = widget.isSelf ? hiddenGiftMemos(all) : const [];
    _shelf = tallyGifts(_gifts);
    _giftsTotal = _gifts.length;
  }

  /// Есть ли у подарков этого вида слова — по этому полка ставит метку.
  bool _hasTextOf(String key) => memosOfKey(_gifts, key).any((m) => m.hasText);

  /// Убрать подарки с полки или вернуть их. Полка меняется сразу после
  /// ответа сервера, без перечитывания.
  Future<bool> _setHidden(Set<String> ids, {required bool hidden}) async {
    final ok = await GiftsService.instance.setHidden(ids, hidden: hidden);
    if (!mounted) return ok;
    if (ok) {
      setState(() => _setRecords(withHiddenFlag(_all, ids, hidden: hidden)));
    }
    return ok;
  }

  /// Подсказка внизу экрана: убрали — с кнопкой «Вернуть», не вышло — почему.
  void _say(bool ok, String message, {VoidCallback? undo}) {
    if (!mounted) return;
    if (!ok) {
      AppSnack.error(context, trKey('gs.failed'));
      return;
    }
    AppSnack.success(
      context,
      message,
      actionLabel: undo == null ? null : trKey('gs.restore'),
      onAction: undo,
    );
  }

  Future<Set<String>?> _hideFromSheet(Set<String> ids) async {
    final ok = await _setHidden(ids, hidden: true);
    _say(
      ok,
      ids.length == 1
          ? trKey('gs.removed')
          : trKey('gs.removedMany').replaceAll('{count}', '${ids.length}'),
      undo: () async =>
          _say(await _setHidden(ids, hidden: false), trKey('gs.restored')),
    );
    return ok ? ids : null;
  }

  void _openMemos(GiftTally tally) {
    final own = widget.isSelf;
    showGiftMemoSheet(
      context,
      theme: widget.theme,
      gift: tally.gift,
      memos: memosOfKey(_gifts, tally.key),
      myUid: PocketBaseService().userId ?? '',
      shelfOwnerUid: widget.uid,
      counterpartName: widget.counterpartName,
      counterpartUid: widget.counterpartUid,
      // Убрать можно только со своей полки: подарки партнёра — его.
      onHide: own ? _hideFromSheet : null,
      idsFromSender: own ? (uid) => shownGiftIdsFrom(_gifts, uid) : null,
    );
  }

  void _openHidden() {
    showHiddenGiftsSheet(
      context,
      theme: widget.theme,
      memos: _hidden,
      myUid: PocketBaseService().userId ?? '',
      shelfOwnerUid: widget.uid,
      counterpartName: widget.counterpartName,
      counterpartUid: widget.counterpartUid,
      onRestore: (memo) async {
        final ok = await _setHidden({memo.id}, hidden: false);
        _say(ok, trKey('gs.restored'));
        return ok;
      },
    );
  }

  /// Полка с кнопкой «Скрытые · N» под ней (только своя полка, только
  /// когда есть что вернуть).
  Widget _shelfBlock(AppTheme t, AppStrings s) {
    final shelf = _shelf.isEmpty
        ? _Empty(theme: t, text: s.partnerGiftsEmpty)
        : _Shelf(
            theme: t,
            shelf: _shelf,
            hasTextOf: _hasTextOf,
            onTap: _openMemos,
          );
    if (_hidden.isEmpty) return shelf;
    final cs = ProfileTheme.themeFor(t).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        shelf,
        const SizedBox(height: 8),
        TextButton.icon(
          key: const ValueKey('gift-shelf-hidden'),
          onPressed: _openHidden,
          style: TextButton.styleFrom(
            foregroundColor: cs.onSurfaceVariant,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          icon: const Icon(Icons.visibility_off_rounded, size: 18),
          label: Text(
            trKey('gs.hiddenButton').replaceAll('{count}', '${_hidden.length}'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final s = LocaleService.current;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: M3Loading(color: Color(0xFFFF7E8B))),
      );
    }
    return Column(
      children: [
        if (widget.showHeader) ...[
          _Hero(
            theme: t,
            uid: widget.uid,
            name: widget.name,
            avatarUrl: widget.avatarUrl,
            daysTogether: widget.daysTogether,
            giftsChip: s.partnerGiftsChip(_giftsTotal),
            missChip: s.partnerMissChip(_missTotal),
            onAvatarTap: widget.onAvatarTap,
          ),
          const SizedBox(height: 20),
        ],
        if (widget.showGiftsTitle)
          _Block(
            theme: t,
            title: widget.isSelf ? s.selfGiftsTitle : s.partnerGiftsTitle,
            trailing: _giftsTotal > 0 ? '$_giftsTotal' : null,
            child: _shelfBlock(t, s),
          )
        else
          _shelfBlock(t, s),
        if (widget.showMissWeek) ...[
          const SizedBox(height: 20),
          _Block(
            theme: t,
            title: widget.isSelf ? s.selfMissTitle : s.partnerMissTitle,
            child: _week.isEmpty
                ? _Empty(theme: t, text: s.partnerMissEmpty)
                : MissYouWeekChart(theme: t, week: _week),
          ),
        ],
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.theme,
    required this.uid,
    required this.name,
    required this.avatarUrl,
    required this.daysTogether,
    required this.giftsChip,
    required this.missChip,
    this.onAvatarTap,
  });

  final AppTheme theme;
  final String uid;
  final String name;
  final String? avatarUrl;
  final int? daysTogether;
  final String giftsChip;
  final String missChip;
  final VoidCallback? onAvatarTap;

  @override
  Widget build(BuildContext context) {
    final s = LocaleService.current;
    // AvatarWidget сам разбирается с форматом ссылки и кэшем: свой
    // NetworkImage показывал пустой круг на аватарах из группы.
    Widget avatar = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: theme.cardSurface,
      ),
      child: AvatarWidget(
        uid: uid,
        liveUrl: avatarUrl,
        name: name,
        size: 82,
        primary: theme.primary,
      ),
    );
    if (onAvatarTap != null) {
      avatar = GestureDetector(onTap: onAvatarTap, child: avatar);
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.primary.withValues(alpha: 0.18),
            theme.primary.withValues(alpha: 0.06),
          ],
        ),
      ),
      child: Column(
        children: [
          avatar,
          const SizedBox(height: 10),
          Text(
            name,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          if (daysTogether != null) ...[
            const SizedBox(height: 2),
            Text(
              s.partnerDaysTogether(daysTogether!),
              style: TextStyle(fontSize: 13.5, color: theme.textSecondary),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _Chip(
                theme: theme,
                icon: Icons.card_giftcard_rounded,
                text: giftsChip,
              ),
              _Chip(theme: theme, icon: Icons.mail_rounded, text: missChip),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.theme, required this.icon, required this.text});

  final AppTheme theme;

  /// Иконка вместо прежнего эмодзи в строке: та красилась системой и в тёмной
  /// теме светилась ярче самого числа.
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(
        color: theme.cardSurface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: theme.primary),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({
    required this.theme,
    required this.title,
    required this.child,
    this.trailing,
  });

  final AppTheme theme;
  final String title;
  final Widget child;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = ProfileTheme.themeFor(theme).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: ProfileTheme.bodyFont,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
              if (trailing != null)
                Text(
                  trailing!,
                  style: TextStyle(
                    fontFamily: ProfileTheme.displayFont,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: cs.primary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.theme,
    required this.shelf,
    required this.hasTextOf,
    required this.onTap,
  });

  final AppTheme theme;
  final List<GiftTally> shelf;

  /// Хранит ли этот подарок записку — по нему рисуется уголок с точкой.
  final bool Function(String key) hasTextOf;

  final void Function(GiftTally tally) onTap;

  @override
  Widget build(BuildContext context) {
    final cs = ProfileTheme.themeFor(theme).colorScheme;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: shelf.map((t) {
        final withText = hasTextOf(t.key);
        return SizedBox(
          width: 76,
          height: 76,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(22),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onTap(t),
                  child: SizedBox(
                    width: 76,
                    height: 76,
                    child: Center(child: GiftImage(t.gift.key, side: 46)),
                  ),
                ),
              ),
              // Точка в нижнем углу: у этого подарка есть что перечитать.
              // Без неё полка выглядит нажимаемой везде одинаково, а слова
              // приложены далеко не к каждому.
              if (withText)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cs.primary,
                    ),
                  ),
                ),
              if (t.count > 1)
                Positioned(
                  right: -3,
                  top: -3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${t.count}',
                      style: TextStyle(
                        fontFamily: ProfileTheme.displayFont,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: cs.onPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.theme, required this.text});

  final AppTheme theme;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = ProfileTheme.themeFor(theme).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: ProfileTheme.bodyFont,
          fontSize: 13.5,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}
