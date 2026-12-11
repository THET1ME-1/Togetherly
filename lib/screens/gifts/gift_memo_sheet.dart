import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trEnglish, trKey;
import '../../models/gift.dart';
import '../../models/partner_profile.dart';
import '../../services/locale_service.dart';
import '../../services/nickname_service.dart';
import '../../services/pb_data_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/fonts.dart';
import '../../theme/profile_theme.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/avatar_widget.dart';
import '../../widgets/common/app_dialog.dart';
import '../../widgets/common/gift_image.dart';
import '../../widgets/connect_expressive.dart';
import '../../widgets/gifts/gift_photo_card.dart';

/// Что осталось от подарков одного вида: даты, записки, ответы, место встречи.
///
/// До этого листа записку показывал только момент вручения. Кто закрыл его не
/// дочитав, письмо терял насовсем, хотя текст всё это время лежал в базе —
/// именно с такой жалобой пришёл первый человек.
///
/// Вид — вариант А макета (https://claude.ai/artifact/WopVZAazctPjMYiZiUiY3g):
/// сверху подарок на «печеньке» и сколько раз его дарили, ниже карточка на
/// каждый раз. Прежний лист называли кривым: мелкая серая строка сверху,
/// записки одним цветом, ответ и встреча неотличимы друг от друга.
Future<void> showGiftMemoSheet(
  BuildContext context, {
  required AppTheme theme,
  required Gift gift,
  required List<GiftMemo> memos,
  required String myUid,
  String? counterpartName,
  String counterpartUid = '',
  String shelfOwnerUid = '',
  GiftHideRequest? onHide,
  List<String> Function(String senderUid)? idsFromSender,
}) {
  // Тему и строки снимаем ДО открытия листа: он переживает экран, и обращение
  // к мёртвому состоянию уже стоило проекту сотен падений.
  final scheme = ProfileTheme.themeFor(theme).colorScheme;
  final ru = LocaleService.instance.isRussian;
  final s = LocaleService.current;
  // Имена дарителей из других пар: лист открывается сразу, имя встаёт, когда
  // карточка человека приехала, а до тех пор подпись обезличенная.
  final names = _senderNamesOf(
    memos,
    skip: {myUid, shelfOwnerUid, counterpartUid, kChestSenderUid},
  );

  return showAppSheet<void>(
    context,
    background: scheme.surfaceContainerLow,
    builder: (sheetContext) => Theme(
      data: ProfileTheme.data(scheme),
      child: SheetScaffold(
        child: FutureBuilder<Map<String, String>>(
          future: names,
          initialData: const {},
          builder: (_, snap) => GiftMemoSheetBody(
            gift: gift,
            memos: memos,
            myUid: myUid,
            shelfOwnerUid: shelfOwnerUid,
            counterpartName: counterpartName,
            counterpartUid: counterpartUid,
            senderNames: snap.data ?? const {},
            scheme: scheme,
            ru: ru,
            strings: s,
            onHide: onHide,
            idsFromSender: idsFromSender,
            onEmpty: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ),
    ),
  );
}

/// Убрать подарки с номерами [ids] со своей полки. Ответ — номера убранных
/// записей, null — сервер не принял (полку трогать нельзя).
typedef GiftHideRequest = Future<Set<String>?> Function(Set<String> ids);

/// Пункт меню карточки на своей полке.
enum GiftHideChoice {
  /// Этот подарок.
  one,

  /// Несколько таких же — числом (дубли).
  some,

  /// Все подарки того же человека, любого вида.
  allFromSender,
}

/// Лист подарка, из которого на своей полке подарок можно убрать (11.12.2026,
/// письмо Nesso: «в профиле подарок от бывшего партнёра, не желаю его
/// видеть»). Без [onHide] — прежний лист только для чтения: так открывается
/// полка партнёра.
class GiftMemoSheetBody extends StatefulWidget {
  const GiftMemoSheetBody({
    super.key,
    required this.gift,
    required this.memos,
    required this.myUid,
    this.shelfOwnerUid = '',
    required this.counterpartName,
    this.counterpartUid = '',
    this.senderNames = const {},
    required this.scheme,
    required this.ru,
    required this.strings,
    this.onHide,
    this.idsFromSender,
    this.onEmpty,
  });

  final Gift gift;
  final List<GiftMemo> memos;
  final String myUid;
  final String shelfOwnerUid;
  final String? counterpartName;
  final String counterpartUid;
  final Map<String, String> senderNames;
  final ColorScheme scheme;
  final bool ru;
  final AppStrings strings;
  final GiftHideRequest? onHide;

  /// Номера всех подарков этого дарителя на полке (любого вида): больше
  /// одного — в меню карточки есть «убрать все подарки этого человека».
  final List<String> Function(String senderUid)? idsFromSender;

  /// Убран последний подарок листа — листу больше нечего показывать.
  final VoidCallback? onEmpty;

  @override
  State<GiftMemoSheetBody> createState() => _GiftMemoSheetBodyState();
}

class _GiftMemoSheetBodyState extends State<GiftMemoSheetBody> {
  late List<GiftMemo> _memos = List.of(widget.memos);
  bool _busy = false;

  /// Номера, которые человек решил убрать, или null — передумал.
  Future<Set<String>?> _pick(GiftMemo memo, GiftHideChoice choice) async {
    switch (choice) {
      case GiftHideChoice.one:
        final ok = await AppDialog.confirm(
          context,
          icon: Icons.visibility_off_rounded,
          title: trKey('gs.confirmOneTitle'),
          message: trKey('gs.confirmOneBody'),
          confirmLabel: trKey('gs.confirmAction'),
          destructive: true,
        );
        return ok ? {memo.id} : null;
      case GiftHideChoice.some:
        // Само окно выбора числа и есть подтверждение: в нём кнопка
        // «Убрать N» и отмена.
        final count = await showGiftCountSheet(
          context,
          gift: widget.gift,
          total: _memos.length,
          scheme: widget.scheme,
        );
        if (count == null) return null;
        return giftsToHide(_memos, count).toSet();
      case GiftHideChoice.allFromSender:
        final ids = widget.idsFromSender?.call(memo.senderUid) ?? const [];
        if (ids.isEmpty) return null;
        final ok = await AppDialog.confirm(
          context,
          icon: Icons.visibility_off_rounded,
          title: trKey('gs.confirmAllTitle'),
          message: trKey(
            'gs.confirmAllBody',
          ).replaceAll('{count}', '${ids.length}'),
          confirmLabel: trKey('gs.confirmAction'),
          destructive: true,
        );
        return ok ? ids.toSet() : null;
    }
  }

  Future<void> _hide(GiftMemo memo, GiftHideChoice choice) async {
    final request = widget.onHide;
    if (request == null || _busy) return;
    final ids = await _pick(memo, choice);
    if (ids == null || ids.isEmpty || !mounted) return;
    setState(() => _busy = true);
    final gone = await request(ids);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (gone != null) {
        _memos = _memos.where((m) => !gone.contains(m.id)).toList();
      }
    });
    if (gone != null && _memos.isEmpty) widget.onEmpty?.call();
  }

  @override
  Widget build(BuildContext context) => GiftMemoList(
    gift: widget.gift,
    memos: _memos,
    myUid: widget.myUid,
    shelfOwnerUid: widget.shelfOwnerUid,
    counterpartName: widget.counterpartName,
    counterpartUid: widget.counterpartUid,
    senderNames: widget.senderNames,
    scheme: widget.scheme,
    ru: widget.ru,
    strings: widget.strings,
    onHide: widget.onHide == null ? null : _hide,
    allFromCount: (uid) => widget.idsFromSender?.call(uid).length ?? 0,
  );
}

/// Окно «Сколько убрать?» для дублей: число от 1 до [total] кнопками −/+
/// и ползунком. Ответ — выбранное число или null, если человек передумал.
Future<int?> showGiftCountSheet(
  BuildContext context, {
  required Gift gift,
  required int total,
  required ColorScheme scheme,
}) {
  return showAppSheet<int>(
    context,
    background: scheme.surfaceContainerLow,
    builder: (sheetContext) => Theme(
      data: ProfileTheme.data(scheme),
      child: SheetScaffold(
        child: _GiftCountPicker(
          gift: gift,
          total: total,
          scheme: scheme,
          onDone: (n) => Navigator.of(sheetContext).pop(n),
        ),
      ),
    ),
  );
}

class _GiftCountPicker extends StatefulWidget {
  const _GiftCountPicker({
    required this.gift,
    required this.total,
    required this.scheme,
    required this.onDone,
  });

  final Gift gift;
  final int total;
  final ColorScheme scheme;
  final void Function(int? count) onDone;

  @override
  State<_GiftCountPicker> createState() => _GiftCountPickerState();
}

class _GiftCountPickerState extends State<_GiftCountPicker> {
  int _count = 1;

  void _set(int n) => setState(() => _count = n.clamp(1, widget.total));

  @override
  Widget build(BuildContext context) {
    final scheme = widget.scheme;
    final stepStyle = IconButton.styleFrom(
      backgroundColor: scheme.secondaryContainer,
      foregroundColor: scheme.onSecondaryContainer,
      disabledBackgroundColor: scheme.surfaceContainerHigh,
      minimumSize: const Size(52, 52),
    );
    // Прокрутка — на низком экране (телефон лёжа, крупный шрифт) окно
    // иначе обрезалось бы снизу вместе с кнопками.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CookieClip(
                size: 56,
                child: ColoredBox(
                  color: scheme.primaryContainer,
                  child: Center(child: GiftImage(widget.gift.key, side: 36)),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trKey('gs.countTitle'),
                      style: AppFonts.unbounded(
                        size: 20,
                        weight: 800,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    // Название и число — двумя строками: подпись числа
                    // начинается с заглавной, после точки она смотрелась бы
                    // чужой.
                    for (final line in [
                      widget.gift.title,
                      trKey('gs.countTotal')
                          .replaceAll('{count}', '${widget.total}'),
                    ])
                      Text(
                        line,
                        style: AppFonts.onest(
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              IconButton(
                key: const ValueKey('gift-count-minus'),
                style: stepStyle,
                onPressed: _count > 1 ? () => _set(_count - 1) : null,
                icon: const Icon(Icons.remove_rounded),
              ),
              Expanded(
                child: Text(
                  '$_count',
                  textAlign: TextAlign.center,
                  style: AppFonts.unbounded(
                    size: 40,
                    weight: 800,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('gift-count-plus'),
                style: stepStyle,
                onPressed: _count < widget.total
                    ? () => _set(_count + 1)
                    : null,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          // Ползунок — для больших чисел: тридцать дублей кнопкой «+»
          // не набрать.
          if (widget.total > 2)
            Slider(
              value: _count.toDouble(),
              min: 1,
              max: widget.total.toDouble(),
              divisions: widget.total - 1,
              onChanged: (v) => _set(v.round()),
            ),
          const SizedBox(height: 4),
          Text(
            trKey('gs.countHint'),
            style: AppFonts.onest(
              size: 14,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => widget.onDone(null),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 52),
                    foregroundColor: scheme.onSurface,
                  ),
                  child: Text(LocaleService.current.cancel),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => widget.onDone(_count),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 52),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: scheme.errorContainer,
                    foregroundColor: scheme.onErrorContainer,
                  ),
                  child: Text(
                    trKey('gs.countAction').replaceAll('{count}', '$_count'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Лист «Скрытые подарки»: всё, что человек убрал со своей полки, с кнопкой
/// «Вернуть» у каждого. Скрытые видит только он сам.
Future<void> showHiddenGiftsSheet(
  BuildContext context, {
  required AppTheme theme,
  required List<GiftMemo> memos,
  required String myUid,
  required Future<bool> Function(GiftMemo memo) onRestore,
  String? counterpartName,
  String counterpartUid = '',
  String shelfOwnerUid = '',
}) {
  final scheme = ProfileTheme.themeFor(theme).colorScheme;
  final ru = LocaleService.instance.isRussian;
  final s = LocaleService.current;
  final names = _senderNamesOf(
    memos,
    skip: {myUid, shelfOwnerUid, counterpartUid, kChestSenderUid},
  );
  return showAppSheet<void>(
    context,
    background: scheme.surfaceContainerLow,
    builder: (sheetContext) => Theme(
      data: ProfileTheme.data(scheme),
      child: SheetScaffold(
        child: FutureBuilder<Map<String, String>>(
          future: names,
          initialData: const {},
          builder: (_, snap) => HiddenGiftsList(
            memos: memos,
            myUid: myUid,
            shelfOwnerUid: shelfOwnerUid,
            counterpartName: counterpartName,
            counterpartUid: counterpartUid,
            senderNames: snap.data ?? const {},
            scheme: scheme,
            ru: ru,
            strings: s,
            onRestore: onRestore,
            onEmpty: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class HiddenGiftsList extends StatefulWidget {
  const HiddenGiftsList({
    super.key,
    required this.memos,
    required this.myUid,
    this.shelfOwnerUid = '',
    this.counterpartName,
    this.counterpartUid = '',
    this.senderNames = const {},
    required this.scheme,
    required this.ru,
    required this.strings,
    required this.onRestore,
    this.onEmpty,
  });

  final List<GiftMemo> memos;
  final String myUid;
  final String shelfOwnerUid;
  final String? counterpartName;
  final String counterpartUid;
  final Map<String, String> senderNames;
  final ColorScheme scheme;
  final bool ru;
  final AppStrings strings;

  /// Вернуть подарок на полку. true — сервер принял.
  final Future<bool> Function(GiftMemo memo) onRestore;

  /// Вернули последний — листу больше нечего показывать.
  final VoidCallback? onEmpty;

  @override
  State<HiddenGiftsList> createState() => _HiddenGiftsListState();
}

class _HiddenGiftsListState extends State<HiddenGiftsList> {
  late List<GiftMemo> _memos = List.of(widget.memos);
  final Set<String> _busy = {};

  GiftMemoLabels get _labels => GiftMemoLabels(
    myUid: widget.myUid,
    shelfOwnerUid: widget.shelfOwnerUid,
    counterpartName: widget.counterpartName,
    counterpartUid: widget.counterpartUid,
    senderNames: widget.senderNames,
    ru: widget.ru,
    strings: widget.strings,
  );

  Future<void> _restore(GiftMemo memo) async {
    if (_busy.contains(memo.id)) return;
    setState(() => _busy.add(memo.id));
    final ok = await widget.onRestore(memo);
    if (!mounted) return;
    setState(() {
      _busy.remove(memo.id);
      if (ok) _memos = _memos.where((m) => m.id != memo.id).toList();
    });
    if (ok && _memos.isEmpty) widget.onEmpty?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = widget.scheme;
    final labels = _labels;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            trKey('gs.hiddenTitle'),
            style: AppFonts.unbounded(
              size: 22,
              weight: 800,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            trKey('gs.hiddenNote'),
            style: AppFonts.onest(size: 14, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: _memos.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final memo = _memos[i];
                final gift = GiftCatalog.byKey(memo.giftKey);
                final who = labels.senderOf(memo.senderUid);
                final busy = _busy.contains(memo.id);
                return Container(
                  padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    children: [
                      CookieClip(
                        size: 46,
                        child: ColoredBox(
                          color: scheme.surfaceContainerHighest,
                          child: Center(
                            child: GiftImage(memo.giftKey, side: 30),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              gift?.title ?? memo.giftKey,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.onest(
                                size: 15,
                                weight: 700,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            for (final line in [
                              labels.senderLabel(who, memo.senderUid),
                              labels.dateLabel(memo.sentAt),
                            ])
                              Text(
                                line,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.onest(
                                  size: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Компактная кнопка: большая из темы листа (56 точек)
                      // сжимала подпись «от кого» до одного слова.
                      FilledButton.tonal(
                        key: ValueKey('hidden-gift-restore-${memo.id}'),
                        onPressed: busy ? null : () => _restore(memo),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          backgroundColor: scheme.secondaryContainer,
                          foregroundColor: scheme.onSecondaryContainer,
                          textStyle: AppFonts.onest(size: 14, weight: 700),
                        ),
                        child: Text(trKey('gs.restore')),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Подписи карточки подарка: от кого и когда. Общие для листа подарка и
/// листа скрытых.
class GiftMemoLabels {
  const GiftMemoLabels({
    required this.myUid,
    this.shelfOwnerUid = '',
    this.counterpartName,
    this.counterpartUid = '',
    this.senderNames = const {},
    required this.ru,
    required this.strings,
  });

  final String myUid;
  final String shelfOwnerUid;
  final String? counterpartName;
  final String counterpartUid;
  final Map<String, String> senderNames;
  final bool ru;
  final AppStrings strings;

  String _tr(String r, String e) => ru ? r : trEnglish(e);

  bool get _zh => LocaleService.instance.language == AppLanguage.zh;
  bool get _uk => LocaleService.instance.language == AppLanguage.uk;

  /// «14 июля» для этого года и «14 июля 2025» для прошлых: без года две
  /// годовщины подряд читаются как одна.
  String dateLabel(DateTime? date) {
    if (date == null) return _tr('дата потерялась', 'date lost');
    final day = strings.dayLogDate(date);
    if (date.year == DateTime.now().year) return day;
    return _zh ? '${date.year}年$day' : '$day ${date.year}';
  }

  GiftSender senderOf(String uid) =>
      giftSenderOf(senderUid: uid, myUid: myUid, shelfOwnerUid: shelfOwnerUid);

  String? nameOf(String uid) => giftSenderName(
    senderUid: uid,
    counterpartUid: counterpartUid,
    counterpartName: counterpartName,
    known: senderNames,
  );

  String senderLabel(GiftSender who, String uid) {
    switch (who) {
      case GiftSender.me:
        return _tr('от вас', 'from you');
      case GiftSender.counterpart:
        final name = nameOf(uid);
        if (name != null && name.isNotEmpty) {
          if (_zh) return '来自 $name';
          if (_uk) return 'від $name';
          // Имя ставится после перевода: строку с подставленным именем
          // таблица по образцу не находит.
          if (ru) return 'от $name';
          return trEnglish('from {0}').replaceAll('{0}', name);
        }
        return _tr('от партнёра', 'from your partner');
      case GiftSender.unknown:
        return _tr('от партнёра', 'from your partner');
      case GiftSender.chest:
        return _tr('из сундука', 'from the chest');
    }
  }
}

/// Имена дарителей на полке за сеанс: лист открывают снова и снова, а
/// карточку человека хватит спросить один раз.
final Map<String, String> _senderNameCache = {};

/// Имена тех, кто дарил, кроме [skip]: псевдоним, если человек его задал,
/// иначе имя из карточки. Карточку сервер отдаёт только тому, с кем у
/// человека есть общая пара, — другим имени не будет, подпись останется
/// «от партнёра».
Future<Map<String, String>> _senderNamesOf(
  List<GiftMemo> memos, {
  required Set<String> skip,
}) async {
  final uids = {
    for (final m in memos)
      if (m.senderUid.isNotEmpty && !skip.contains(m.senderUid)) m.senderUid,
  };
  final out = <String, String>{};
  for (final uid in uids) {
    var name = _senderNameCache[uid] ?? '';
    if (name.isEmpty) {
      final card = await PbDataService().loadPartnerCard(uid);
      name = (card?['displayName'] as String?)?.trim() ?? '';
      if (name.isNotEmpty) _senderNameCache[uid] = name;
    }
    final shown = NicknameService.instance.resolve(uid, name).trim();
    if (shown.isNotEmpty) out[uid] = shown;
  }
  return out;
}

/// «2 раза», «5 раз» — число рядом со словом на каждом языке приложения.
String giftTimesLabel(int n, {required bool ru}) {
  final m10 = n % 10, m100 = n % 100;
  final few = m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14);
  if (ru) return '$n ${few ? 'раза' : 'раз'}';
  final one = n == 1;
  return switch (LocaleService.instance.language) {
    AppLanguage.zh => '$n 次',
    AppLanguage.uk =>
      '$n ${m10 == 1 && m100 != 11
          ? 'раз'
          : few
          ? 'рази'
          : 'разів'}',
    AppLanguage.pt => one ? 'uma vez' : '$n vezes',
    AppLanguage.de => one ? 'einmal' : '$n-mal',
    AppLanguage.fr => one ? 'une fois' : '$n fois',
    AppLanguage.es => one ? 'una vez' : '$n veces',
    AppLanguage.it => one ? 'una volta' : '$n volte',
    AppLanguage.ru || AppLanguage.en => one ? 'once' : '$n times',
  };
}

class GiftMemoList extends StatelessWidget {
  const GiftMemoList({
    super.key,
    required this.gift,
    required this.memos,
    required this.myUid,
    this.shelfOwnerUid = '',
    required this.counterpartName,
    this.counterpartUid = '',
    this.senderNames = const {},
    required this.scheme,
    required this.ru,
    required this.strings,
    this.onHide,
    this.allFromCount,
  });

  final Gift gift;

  /// Пункт меню «убрать с полки» у карточки. null — полка чужая, меню у
  /// карточек нет.
  final void Function(GiftMemo memo, GiftHideChoice choice)? onHide;

  /// Сколько подарков этого дарителя на полке — для пункта «убрать все».
  final int Function(String senderUid)? allFromCount;

  /// Номер партнёра открытой пары: его имя ставится только на его подарки.
  final String counterpartUid;

  /// Имена дарителей по номеру — подарки из других пар подписаны ими.
  final Map<String, String> senderNames;
  final List<GiftMemo> memos;
  final String myUid;

  /// Чья это полка. Нужна, когда своя личность неизвестна: полумёртвая сессия
  /// отдаёт пустой uid, и подпись «от вас» превращалась в «от партнёра» —
  /// человек видел свой подарок как присланный ему (жалоба 14 августа 2026).
  final String shelfOwnerUid;
  final String? counterpartName;
  final ColorScheme scheme;
  final bool ru;
  final AppStrings strings;

  String _tr(String r, String e) => ru ? r : trEnglish(e);

  bool get _zh => LocaleService.instance.language == AppLanguage.zh;
  bool get _uk => LocaleService.instance.language == AppLanguage.uk;

  GiftMemoLabels get _labels => GiftMemoLabels(
    myUid: myUid,
    shelfOwnerUid: shelfOwnerUid,
    counterpartName: counterpartName,
    counterpartUid: counterpartUid,
    senderNames: senderNames,
    ru: ru,
    strings: strings,
  );

  String _dateLabel(DateTime? date) => _labels.dateLabel(date);

  GiftSender _senderOf(String uid) => _labels.senderOf(uid);

  String? _nameOf(String uid) => _labels.nameOf(uid);

  String _senderLabel(GiftSender who, String uid) =>
      _labels.senderLabel(who, uid);

  /// Сколько подарков дарителя можно убрать разом. Только у человека: себя
  /// и сундук «всеми подарками этого человека» не убирают.
  int _allFrom(GiftMemo memo, GiftSender who) {
    if (who != GiftSender.counterpart && who != GiftSender.unknown) return 0;
    if (memo.senderUid.isEmpty) return 0;
    return allFromCount?.call(memo.senderUid) ?? 0;
  }

  /// Ответ пишет хозяин полки. Своя полка — «Ваш ответ», чужая — просто
  /// «Ответ», чтобы не выдать партнёрские слова за свои.
  bool get _replyIsMine =>
      shelfOwnerUid.isEmpty || myUid.isEmpty || shelfOwnerUid == myUid;

  @override
  Widget build(BuildContext context) {
    final latest = memos
        .map((m) => m.sentAt)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final summary = [
      giftTimesLabel(memos.length, ru: ru),
      if (latest != null)
        _zh
            ? '最近一次 ${_dateLabel(latest)}'
            : _uk
            ? 'останній ${_dateLabel(latest)}'
            : ru
            ? 'последний ${_dateLabel(latest)}'
            : trEnglish('last on {0}').replaceAll('{0}', _dateLabel(latest)),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              CookieClip(
                size: 84,
                child: ColoredBox(
                  color: scheme.primaryContainer,
                  child: Center(child: GiftImage(gift.key, side: 54)),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      gift.title,
                      style: AppFonts.unbounded(
                        size: 22,
                        weight: 800,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (memos.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          summary,
                          style: AppFonts.onest(
                            size: 12.5,
                            weight: 700,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (memos.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _tr(
                  'Этого подарка на полке ещё нет.',
                  'This gift is not on the shelf yet.',
                ),
                style: AppFonts.onest(size: 15, color: scheme.onSurfaceVariant),
              ),
            )
          else
            // Полка иногда собирает десятки одинаковых подарков — список
            // прокручивается внутри листа, а не растягивает его на весь экран.
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: memos.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final who = _senderOf(memos[i].senderUid);
                  return _MemoCard(
                    memo: memos[i],
                    scheme: scheme,
                    ru: ru,
                    strings: strings,
                    dateLabel: _dateLabel(memos[i].sentAt),
                    senderLabel: _senderLabel(who, memos[i].senderUid),
                    counterpartName: _nameOf(memos[i].senderUid),
                    sender: who,
                    replyIsMine: _replyIsMine,
                    onHide: onHide == null
                        ? null
                        : (choice) => onHide!(memos[i], choice),
                    allFromCount: _allFrom(memos[i], who),
                    sameKindCount: memos.length,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _MemoCard extends StatelessWidget {
  const _MemoCard({
    required this.memo,
    required this.scheme,
    required this.ru,
    required this.strings,
    required this.dateLabel,
    required this.senderLabel,
    required this.sender,
    required this.replyIsMine,
    this.counterpartName,
    this.onHide,
    this.allFromCount = 0,
    this.sameKindCount = 0,
  });

  final GiftMemo memo;
  final String? counterpartName;

  /// Пункт меню «убрать с полки». null — полка чужая, меню нет.
  final void Function(GiftHideChoice choice)? onHide;

  /// Больше одного — в меню есть «убрать все подарки этого человека».
  final int allFromCount;

  /// Сколько таких же подарков в листе: больше одного — в меню есть
  /// «убрать несколько таких».
  final int sameKindCount;
  final ColorScheme scheme;
  final bool ru;
  final AppStrings strings;
  final String dateLabel;
  final String senderLabel;
  final GiftSender sender;
  final bool replyIsMine;

  String _tr(String r, String e) => ru ? r : trEnglish(e);

  /// Меню карточки на своей полке: убрать этот подарок или все подарки
  /// того же человека.
  Widget _menu() {
    Widget item(IconData icon, String label, {String? count}) => Row(
      children: [
        Icon(icon, size: 20, color: scheme.onSurfaceVariant),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
        if (count != null) ...[
          const SizedBox(width: 12),
          Text(
            count,
            style: AppFonts.onest(
              size: 14,
              weight: 700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    return SizedBox(
      width: 32,
      height: 32,
      child: PopupMenuButton<GiftHideChoice>(
        key: ValueKey('gift-memo-more-${memo.id}'),
        padding: EdgeInsets.zero,
        iconSize: 20,
        icon: Icon(Icons.more_vert_rounded, color: scheme.onSurfaceVariant),
        // Без тени, как всё в приложении: меню отделяет от листа тон.
        elevation: 0,
        color: scheme.surfaceContainerHighest,
        position: PopupMenuPosition.under,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onSelected: (choice) => onHide?.call(choice),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: GiftHideChoice.one,
            child: item(Icons.visibility_off_rounded, trKey('gs.hide')),
          ),
          if (sameKindCount > 1)
            PopupMenuItem(
              value: GiftHideChoice.some,
              child: item(
                Icons.filter_none_rounded,
                trKey('gs.hideSome'),
                count: '$sameKindCount',
              ),
            ),
          if (allFromCount > 1)
            PopupMenuItem(
              value: GiftHideChoice.allFromSender,
              child: item(
                Icons.person_off_rounded,
                trKey('gs.hideAllFrom'),
                count: '$allFromCount',
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meeting = <String>[
      if (memo.place.isNotEmpty) memo.place,
      if (memo.date != null)
        '${strings.dayLogDate(memo.date!)}, '
            '${memo.date!.hour.toString().padLeft(2, '0')}:'
            '${memo.date!.minute.toString().padLeft(2, '0')}',
    ].join(' · ');

    // Кто подарил: аватар дарителя, у сундука — его значок.
    final Widget who = sender == GiftSender.chest
        ? Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: scheme.tertiaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.redeem_rounded,
              size: 15,
              color: scheme.onTertiaryContainer,
            ),
          )
        : AvatarWidget(
            uid: memo.senderUid,
            // Буква на пустом аватаре — от имени, а не от подписи «от …».
            name: sender == GiftSender.counterpart ? counterpartName : null,
            size: 26,
            primary: scheme.primary,
            showFrame: false,
          );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Дате — сколько ей нужно, но подписи «от кого» остаётся хотя бы
          // 48 точек: на 320 точках со шрифтом 1,3 и кнопкой меню «3 августа
          // 2025» иначе вылезала за карточку, теперь чуть уменьшается.
          LayoutBuilder(
            builder: (_, box) {
              final dateRoom = math.max(
                0.0,
                box.maxWidth - 26 - 8 - 8 - 48 - (onHide != null ? 32 : 0),
              );
              return Row(
                children: [
                  who,
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      senderLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.onest(
                        size: 13.5,
                        weight: 700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: dateRoom),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        dateLabel,
                        maxLines: 1,
                        style: AppFonts.onest(
                          size: 13,
                          weight: 600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  if (onHide != null) _menu(),
                ],
              );
            },
          ),
          if (memo.photo.isNotEmpty) ...[
            const SizedBox(height: 10),
            GiftPhotoCard(
              photo: memo.photo,
              scheme: scheme,
              authorName: senderLabel,
              maxHeight: 220,
            ),
          ],
          if (memo.note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              memo.note,
              style: AppFonts.onest(
                size: 16,
                height: 1.45,
                color: scheme.onSurface,
              ),
            ),
          ],
          if (memo.reply.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.reply_rounded, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          replyIsMine
                              ? _tr('Ваш ответ', 'Your reply')
                              : _tr('Ответ', 'Reply'),
                          style: AppFonts.onest(
                            size: 11.5,
                            weight: 700,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          memo.reply,
                          style: AppFonts.onest(
                            size: 14.5,
                            height: 1.4,
                            color: scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (meeting.isNotEmpty) ...[
            const SizedBox(height: 10),
            // Встреча — пилюлей другого тона: место и время не должны
            // сливаться ни с запиской, ни с ответом.
            Container(
              padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
              decoration: BoxDecoration(
                color: scheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.place_rounded,
                    size: 17,
                    color: scheme.onTertiaryContainer,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      meeting,
                      style: AppFonts.onest(
                        size: 13,
                        weight: 700,
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!memo.hasText) ...[
            const SizedBox(height: 6),
            Text(
              _tr('Без записки', 'No note'),
              style: AppFonts.onest(size: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
