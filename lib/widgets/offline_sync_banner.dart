import 'dart:async';

import 'package:flutter/material.dart';

import '../dict_strings.dart';
import '../services/network/server_reach.dart';
import '../services/offline/connectivity_service.dart';
import '../services/media_service.dart';
import '../services/offline/outbox_service.dart';
import 'common/m3_wave_progress.dart';

/// Глобальная тонкая плашка состояния поверх любого экрана (через
/// `MaterialApp.builder`). Показывается, только когда человеку есть что решать:
/// • офлайн — некликабельная подсказка (сразу, на четыре секунды: дальше она
///   только закрывала бы «Назад» и заголовок, а приложение работает из кэша);
/// • сжатие видео — своя строка с реальной долей от кодека (десятки секунд, и
///   отправку затеял сам человек);
/// • есть «ядовитые» операции (сервер упорно отверг) — КЛИКАБЕЛЬНАЯ плашка
///   «повторить» (вызывает [OutboxService.retryPoison]), показывается сразу;
/// • интернет есть, а наш сервер в этой сети закрыт (TOG-16, [ServerReach]) —
///   некликабельный совет про VPN; уходит сам, как только сервер ответил.
///
/// **Про фоновую отправку молчим.** Плашку «Синхронизация…» чинили четырежды
/// (таймаут на операцию, полосы, лимит попыток, счётчик живых операций), и она
/// всё равно всплывала: любой дефект очереди и любая медленная сеть тут же
/// превращались в вечную серую доску поверх шапки. Состояние очереди — кухня
/// приложения, а не решение пользователя; человеку важны только «нет сети» и
/// «правка не сохранилась, повторить». Решение от 26.07.
/// Цвета берутся из текущей темы. Пустые зоны прозрачны для касаний.
class OfflineSyncBanner extends StatelessWidget {
  const OfflineSyncBanner({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              // Material (прозрачный) даёт корректный DefaultTextStyle/Directionality
              // оверлею поверх MaterialApp.builder — иначе Flutter рисует текст с
              // «жёлтым подчёркиванием» (нет Material-предка).
              child: Material(
                type: MaterialType.transparency,
                child: _SyncChips(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SyncChips extends StatefulWidget {
  @override
  State<_SyncChips> createState() => _SyncChipsState();
}

class _SyncChipsState extends State<_SyncChips> {
  StreamSubscription<bool>? _connSub;
  late final ServerReach _reach = ServerReach.instance;

  /// Нажат крестик у «Не сохранилось»: плашка спрашивает, выбросить ли правки.
  bool _confirmDrop = false;

  /// О связи уже сказали: плашка ушла и вернётся, когда состояние сменится.
  bool _told = false;
  String? _link;
  Timer? _hide;
  static const _tellFor = Duration(seconds: 4);

  void _watchLink() {
    final reach = _reach.state.value;
    final link = !ConnectivityService.instance.isOnline || reach == ServerReachState.offline
        ? 'offline'
        : reach == ServerReachState.blocked
            ? 'blocked'
            : reach == ServerReachState.blockedByVpn
                ? 'vpn'
                : null;
    if (link == _link) return;
    _link = link;
    _told = false;
    _hide?.cancel();
    if (link == null) return;
    _hide = Timer(_tellFor, () {
      if (mounted) setState(() => _told = true);
    });
  }

  @override
  void initState() {
    super.initState();
    _watchLink();
    OutboxService.instance.poisonCount.addListener(_onChange);
    MediaService.instance.compressProgress.addListener(_onChange);
    _reach.state.addListener(_onChange);
    _connSub =
        ConnectivityService.instance.onOnlineChanged.listen((_) => _onChange());
  }

  void _onChange() {
    if (!mounted) return;
    _watchLink();
    setState(() {});
  }

  @override
  void dispose() {
    _hide?.cancel();
    OutboxService.instance.poisonCount.removeListener(_onChange);
    MediaService.instance.compressProgress.removeListener(_onChange);
    _reach.state.removeListener(_onChange);
    _connSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final poison = OutboxService.instance.poisonCount.value;
    final reach = _reach.state.value;
    // Подключение к сети есть, а не отвечает никто — для человека это тоже
    // «нет сети».
    final online = ConnectivityService.instance.isOnline &&
        reach != ServerReachState.offline;
    final byVpn = reach == ServerReachState.blockedByVpn;
    final blocked = online && (byVpn || reach == ServerReachState.blocked);
    final compressing = MediaService.instance.compressProgress.value;
    final scheme = Theme.of(context).colorScheme;

    final chips = <Widget>[];

    if (blocked && !_told) {
      // Интернет есть, а наш сервер в этой сети закрыт (TOG-16). Без этой
      // строки человек видел «Не сохранилось» и вечную загрузку и решал, что
      // сломалось приложение. Касания плашка пропускает: она ложится поверх
      // кнопки «назад», а связь и так перепроверяет каждый запрос — включил
      // человек VPN, первое же соединение снимет плашку.
      chips.add(IgnorePointer(
        child: _chip(
          context,
          icon: Icons.vpn_lock_rounded,
          text: trKey(byVpn ? 'vpnBlocksServerChip' : 'serverBlockedChip'),
          bg: scheme.errorContainer,
          fg: scheme.onErrorContainer,
        ),
      ));
    } else if (!online && !_told) {
      // Офлайн — показываем сразу (важное состояние).
      chips.add(IgnorePointer(
        child: _chip(
          context,
          icon: Icons.cloud_off_rounded,
          text: ruEn('Нет сети', 'Offline'),
          bg: scheme.surfaceContainerHighest,
          fg: scheme.onSurfaceVariant,
        ),
      ));
    } else if (compressing != null) {
      // Сжатие видео идёт десятки секунд. Без своей строки это выглядело как
      // застрявшая синхронизация, поэтому показываем сразу, без дебаунса, и с
      // настоящей долей от кодека.
      chips.add(IgnorePointer(
        child: _chip(
          context,
          spinner: true,
          text: ruEn('Сжатие видео…', 'Compressing video…'),
          bg: scheme.surfaceContainerHighest,
          fg: scheme.onSurfaceVariant,
          progress: compressing,
        ),
      ));
    }

    // «Ядовитые» операции — кликабельно: повторить отправку. Показываем сразу.
    // Рядом крестик: правку, которую не лечит повтор, можно выбросить, иначе
    // плашка висела до выхода из аккаунта (TOG-79). Окно подтверждения отсюда
    // не открыть — плашка стоит над навигатором, — поэтому спрашиваем в ней же.
    if (poison > 0 && !_confirmDrop) {
      chips.add(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: GestureDetector(
              onTap: () => OutboxService.instance.retryPoison(),
              child: _chip(
                context,
                icon: Icons.refresh_rounded,
                text: ruEn('Не сохранилось — повторить', "Didn't sync — retry"),
                bg: scheme.errorContainer,
                fg: scheme.onErrorContainer,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Material(
            color: scheme.errorContainer,
            shape: const CircleBorder(),
            child: InkWell(
              key: const ValueKey('sync_drop'),
              customBorder: const CircleBorder(),
              onTap: () => setState(() => _confirmDrop = true),
              child: SizedBox(
                width: 34,
                height: 34,
                child: Icon(Icons.close_rounded, size: 17, color: scheme.onErrorContainer,
                    semanticLabel: ruEn('Убрать', 'Dismiss')),
              ),
            ),
          ),
        ],
      ));
    } else if (poison > 0) {
      chips.add(Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                ruEn('Эти правки не сохранятся. Убрать?', "These changes won't be saved. Dismiss?"),
                style: TextStyle(
                  color: scheme.onErrorContainer,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            const SizedBox(width: 4),
            TextButton(
              key: const ValueKey('sync_drop_keep'),
              onPressed: () => setState(() => _confirmDrop = false),
              style: TextButton.styleFrom(foregroundColor: scheme.onErrorContainer, visualDensity: VisualDensity.compact),
              child: Text(ruEn('Оставить', 'Keep')),
            ),
            FilledButton(
              key: const ValueKey('sync_drop_confirm'),
              onPressed: () {
                setState(() => _confirmDrop = false);
                OutboxService.instance.dropAllPoison();
              },
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
                visualDensity: VisualDensity.compact,
              ),
              child: Text(ruEn('Убрать', 'Dismiss')),
            ),
          ],
        ),
      ));
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SizeTransition(
            sizeFactor: anim, axisAlignment: -1, child: child),
      ),
      child: chips.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              key: ValueKey(
                  '${!online && !_told}-${blocked && !_told}-${poison > 0}-${compressing != null}'),
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final c in chips)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 4), child: c),
                ],
              ),
            ),
    );
  }

  Widget _chip(
    BuildContext context, {
    IconData? icon,
    bool spinner = false,
    required String text,
    required Color bg,
    required Color fg,
    double? progress,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
        ),
        // Ширина — по содержимому. Раньше стояло растягивание по поперечной оси,
        // и чип с полосой распирало во всю ширину экрана: вместо короткого
        // сообщения получалась серая доска поверх шапки.
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _chipRow(context, icon: icon, spinner: spinner, text: text, fg: fg),
            // Волновая полоса под строкой — только там, где доля настоящая
            // (сжатие видео). Ширину задаём сами, иначе она снова растянет чип.
            if (progress != null) ...[
              const SizedBox(height: 7),
              SizedBox(
                width: 150,
                child: M3WaveProgress(
                  value: progress,
                  minHeight: 3,
                  wavelength: 16,
                  color: fg,
                  trackColor: fg.withValues(alpha: 0.22),
                ),
              ),
            ],
          ],
        ),
      );

  Widget _chipRow(
    BuildContext context, {
    IconData? icon,
    bool spinner = false,
    required String text,
    required Color fg,
  }) =>
      Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinner)
              SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(strokeWidth: 2, color: fg),
              )
            else if (icon != null)
              Icon(icon, size: 15, color: fg),
            const SizedBox(width: 7),
            // Длинная строка (совет про VPN по-немецки при крупном шрифте)
            // переносится, а не вылезает за край экрана.
            Flexible(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: fg,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ],
        );
}
