import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common/guide_hint.dart';
import '../widgets/common/hint_bubble.dart';
import 'hint_calm.dart';
import 'mascot_guide_service.dart';
import 'ui_prefs.dart';

/// Есть ли на экране место, у которого вставать подсказке. Блок главной за
/// краем экрана живёт, но не разложен (`HomeBlockSlot`): преобразование у него
/// нулевое, и подсказка выскочила бы в левом верхнем углу.
bool hintTargetLaid(GlobalKey key) {
  final box = key.currentContext?.findRenderObject();
  if (box == null) return false;
  return box.getTransformTo(null).storage.any((v) => v != 0);
}

/// Очередь одноразовых подсказок о новых функциях.
///
/// Подсказок стало несколько, и показывать их разом нельзя: три пузыря на
/// одном экране — это не объяснение, а завал. Здесь они идут по одной, следующая
/// начинается после того, как закрыли предыдущую. Порядок — тот, в котором их
/// поставили в очередь.
///
/// Каждая подсказка гаснет навсегда: ключ пишется в [UiPrefs] сразу при показе,
/// а не по кнопке «Понятно», — иначе закрытый тапом мимо пузырь возвращался бы
/// при каждом заходе на главную.
class HintQueue {
  HintQueue._();

  static final HintQueue instance = HintQueue._();

  final List<_Pending> _queue = [];
  bool _running = false;
  final List<Completer<void>> _idle = [];

  /// Дождаться, когда подсказок не останется: после них главная просит
  /// разрешение на уведомления, а не поверх облачка Ту.
  Future<void> whenIdle() {
    if (!_running && _queue.isEmpty) return Future<void>.value();
    final c = Completer<void>();
    _idle.add(c);
    return c.future;
  }

  /// Пауза между подсказками: без неё вторая появляется в тот же кадр, и
  /// человек видит подмену пузыря, а не новую подсказку.
  static const Duration _gap = Duration(milliseconds: 700);

  /// Ставит подсказку в очередь, если её ещё не показывали.
  ///
  /// [key] — ключ в prefs, [targetKey] — виджет, на который смотрит стрелка.
  /// [ready] спрашивают перед самым показом: за время очереди человек мог уйти
  /// с экрана или закрыть пару.
  void enqueue({
    required BuildContext context,
    required String key,
    required GlobalKey targetKey,
    required String text,
    required String gotIt,
    required IconData icon,
    required AppTheme theme,
    HintSide side = HintSide.above,
    bool Function()? ready,
  }) {
    if (_queue.any((h) => h.key == key)) return;
    _queue.add(
      _Pending(
        context: context,
        key: key,
        targetKey: targetKey,
        text: text,
        gotIt: gotIt,
        icon: icon,
        theme: theme,
        side: side,
        ready: ready,
      ),
    );
    unawaited(_pump());
  }

  /// Включён ли облачко-гид. Тесты подменяют, иначе спрашивается служба.
  @visibleForTesting
  bool Function()? guideOn;

  bool get _guide => (guideOn ?? () => MascotGuideService.instance.on)();

  /// Ожидание тишины. Тесты подменяют: `HintCalm` меряет настоящие часы, а
  /// в тесте время ненастоящее, и он ждал бы вечно.
  @visibleForTesting
  Future<bool> Function(bool Function() ready)? waitCalm;

  /// У гида свои отметки: кто видел пузырь, ещё не видел облачко. Иначе
  /// владельцу, давно закрывшему все пузыри, проверить гида было нечем.
  static String _guideKey(String key) => 'guide_$key';

  /// Гасит подсказку навсегда — например, когда человек сам нашёл жест.
  /// Гасит обе: и пузырь, и облачко.
  Future<void> markSeen(String key) async {
    _queue.removeWhere((h) => h.key == key);
    await UiPrefs.markHintSeen(key);
    await UiPrefs.markHintSeen(_guideKey(key));
  }

  /// Забыть очередь целиком. Нужно тестам: очередь — синглтон, и остаток от
  /// прошлой проверки утекал бы в следующую.
  @visibleForTesting
  void reset() {
    _queue.clear();
    _running = false;
    _wakeIdle();
  }

  void _wakeIdle() {
    final waiting = List<Completer<void>>.of(_idle);
    _idle.clear();
    for (final c in waiting) {
      if (!c.isCompleted) c.complete();
    }
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (_queue.isNotEmpty) {
        final hint = _queue.removeAt(0);
        final seenKey = _guide ? _guideKey(hint.key) : hint.key;
        if (await UiPrefs.hintSeen(seenKey)) continue;
        // Ждём спокойного момента: окна поверх главной (лист покупки Плюса и
        // прочие) закрыты, и после них прошло несколько тихих секунд.
        // Подсказка поверх листа — это не подсказка, а помеха.
        bool ready() =>
            hint.context.mounted &&
            (hint.ready == null || hint.ready!()) &&
            hintTargetLaid(hint.targetKey);
        final calm = await (waitCalm ?? HintCalm.instance.waitCalm)(ready);
        if (!calm || !hint.context.mounted) continue;

        // Ключ пишем перед показом: подсказка одноразовая независимо от того,
        // дочитали её или закрыли тапом мимо.
        await UiPrefs.markHintSeen(hint.key);
        await UiPrefs.markHintSeen(seenKey);
        if (!hint.context.mounted) continue;
        // Тем, кому включён облачко-гид, подсказывает облачко у кнопки.
        if (seenKey != hint.key) {
          await showGuideHint(
            hint.context,
            targetKey: hint.targetKey,
            text: hint.text,
            gotIt: hint.gotIt,
            theme: hint.theme,
          );
        } else {
          await showHintBubble(
            hint.context,
            targetKey: hint.targetKey,
            text: hint.text,
            gotIt: hint.gotIt,
            icon: hint.icon,
            theme: hint.theme,
            side: hint.side,
          );
        }
        if (_queue.isNotEmpty) await Future<void>.delayed(_gap);
      }
    } finally {
      _running = false;
      if (_queue.isEmpty) _wakeIdle();
    }
  }
}

class _Pending {
  _Pending({
    required this.context,
    required this.key,
    required this.targetKey,
    required this.text,
    required this.gotIt,
    required this.icon,
    required this.theme,
    required this.side,
    this.ready,
  });

  final BuildContext context;
  final String key;
  final GlobalKey targetKey;
  final String text;
  final String gotIt;
  final IconData icon;
  final AppTheme theme;
  final HintSide side;
  final bool Function()? ready;
}
