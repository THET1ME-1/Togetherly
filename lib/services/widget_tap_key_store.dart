import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../models/widget_tap_key.dart';
import 'widget_updates.dart';

/// Метка нажатия для виджетов iPhone: лежит в общей с ними папке под ключом
/// `tap_key`, читает её `TapLink` (`SharedStore.swift`).
class WidgetTapKeyStore {
  WidgetTapKeyStore._();

  static const _key = 'tap_key';
  static Future<WidgetTapKey>? _loaded;

  /// Завести метку при первом запуске и перерисовать виджеты, которые её шлют.
  static Future<WidgetTapKey> load() => _loaded ??= _load();

  static Future<WidgetTapKey> _load() async {
    if (!Platform.isIOS) return WidgetTapKey.none;
    try {
      final old = await HomeWidget.getWidgetData<String>(_key) ?? '';
      if (old.length == 32) return WidgetTapKey(old);
      final r = Random.secure();
      final made = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await HomeWidget.saveWidgetData<String>(_key, made);
      for (final kind in const ['MissWidget4x2Provider', 'MoodTilesWidget2x2Provider', 'LockMissWidget']) {
        await WidgetUpdates.update(iOSName: kind);
      }
      return WidgetTapKey(made, fresh: true);
    } catch (e) {
      debugPrint('WidgetTapKey: $e');
      _loaded = null;
      return WidgetTapKey.none;
    }
  }
}
