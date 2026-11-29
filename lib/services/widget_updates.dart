import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:home_widget/home_widget.dart';

typedef WidgetUpdateSend = Future<void> Function({
  String? name,
  String? androidName,
  String? iOSName,
  String? qualifiedAndroidName,
});

/// Все команды «обновить виджет рабочего стола» — через этот шлюз, не прямо
/// `HomeWidget.updateWidget`.
///
/// 29.11.2026, замер на телефоне владельца: первые 5–7 секунд после каждого
/// запуска главная дёргалась паузами по 40–100 мс, и всё время паузы занимал
/// «Frame Request Pending» — кадр заказан, а сигнала кадра нет. Сигнал Android
/// доставляет через главный поток, а тот был загружен на 75–100%: за минуту
/// приложение разослало 575 команд «обновить» по 26 видам виджетов, хотя на
/// рабочем столе стоял один, и каждую рассылку главный поток обрабатывал.
///
/// Шлюз:
/// • на Android отсеивает виды, которых нет на рабочем столе (список у
///   системы спрашивается раз, перечитывается при возврате в приложение и
///   после закрепления — [installedChanged]); не узнался — обновляет всё;
/// • в приложении на экране склеивает повторы: просьбы об одном виджете за
///   [window] уходят одной командой;
/// • в фоне (пуш, нажатие на виджет, плановое обновление) отправляет сразу:
///   фоновая задача кончится раньше, чем склейка успеет.
class WidgetUpdates {
  WidgetUpdates._();

  /// В приложении на экране (main после runApp). Фоновые входы не ставят.
  static bool foreground = false;

  static const Duration window = Duration(milliseconds: 300);

  static WidgetUpdateSend _send = _homeWidget;
  static Future<Set<String>> Function() _installedProviders = _fromSystem;
  static bool _android = !kIsWeb && Platform.isAndroid;

  static Future<void> _homeWidget({String? name, String? androidName, String? iOSName, String? qualifiedAndroidName}) =>
      HomeWidget.updateWidget(name: name, androidName: androidName, iOSName: iOSName, qualifiedAndroidName: qualifiedAndroidName)
          .then((_) {});

  static Future<Set<String>> _fromSystem() async => {
        for (final w in await HomeWidget.getInstalledWidgets())
          if (w.androidClassName != null) _short(w.androidClassName!),
      };

  static String _short(String cls) => cls.split('.').last;

  static Future<Set<String>?>? _installed;
  static AppLifecycleListener? _life;

  static final Map<String, _Pending> _pending = {};
  static Timer? _flushTimer;

  /// Список стоящих виджетов поменялся (закрепили, сняли, вернулись в
  /// приложение) — перечитать при следующем обновлении.
  static void installedChanged() => _installed = null;

  static Future<Set<String>?> _installedNow() {
    return _installed ??= _installedProviders().then<Set<String>?>((s) => s, onError: (Object e) {
      debugPrint('WidgetUpdates: список виджетов не узнался ($e) — обновляем все');
      _installed = null;
      return null;
    });
  }

  static void _listenLifecycle() {
    if (_life != null) return;
    try {
      WidgetsBinding.instance;
    } catch (_) {
      return;
    }
    _life = AppLifecycleListener(onStateChange: (s) {
      if (s == AppLifecycleState.resumed) installedChanged();
    });
  }

  /// Обновить виджет. Те же имена, что у `HomeWidget.updateWidget`.
  static Future<void> update({String? name, String? androidName, String? iOSName, String? qualifiedAndroidName}) {
    final req = _Request(name, androidName, iOSName, qualifiedAndroidName);
    if (!foreground) return _deliver(req);
    _listenLifecycle();
    final p = _pending.putIfAbsent(req.key, () => _Pending(req));
    _flushTimer ??= Timer(window, _flush);
    return p.done.future;
  }

  static Future<void> _flush() async {
    _flushTimer = null;
    final batch = _pending.values.toList();
    _pending.clear();
    for (final p in batch) {
      try {
        await _deliver(p.req);
        p.done.complete();
      } catch (e, s) {
        p.done.completeError(e, s);
      }
    }
  }

  static Future<void> _deliver(_Request r) async {
    if (_android) {
      final installed = await _installedNow();
      if (installed != null && !installed.contains(_short(r.provider))) return;
    }
    await _send(name: r.name, androidName: r.androidName, iOSName: r.iOSName, qualifiedAndroidName: r.qualifiedAndroidName);
  }

  @visibleForTesting
  static void debugReset({WidgetUpdateSend? send, Future<Set<String>> Function()? installedProviders, bool? android}) {
    _send = send ?? _homeWidget;
    _installedProviders = installedProviders ?? _fromSystem;
    _android = android ?? (!kIsWeb && Platform.isAndroid);
    _installed = null;
    _pending.clear();
    _flushTimer?.cancel();
    _flushTimer = null;
    foreground = false;
  }
}

class _Request {
  _Request(this.name, this.androidName, this.iOSName, this.qualifiedAndroidName);
  final String? name, androidName, iOSName, qualifiedAndroidName;

  /// Класс провайдера на Android (для сверки со списком стоящих).
  String get provider => qualifiedAndroidName ?? androidName ?? name ?? '';

  String get key => '$provider|${iOSName ?? name ?? ''}';
}

class _Pending {
  _Pending(this.req);
  final _Request req;
  final Completer<void> done = Completer<void>();
}
