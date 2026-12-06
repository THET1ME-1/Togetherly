import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/deep_link_service.dart';

/// Обращение 718 (06.12.2026, iPhone 16 Pro): виджет рисования только
/// открывал приложение — и при закрытом, и при открытом. На iPhone нажатие на
/// виджет приходит ссылкой `loveapp://…`, её разбирает `app_links`, и до
/// главной доезжают только хосты из `DeepLinkService._widgetHosts`. `draw` в
/// этом списке не было, поэтому рисование с виджета на iPhone не открывалось
/// никогда (на Android ссылки идут через home_widget, там всё работало).
///
/// Сторож: каждый хост, который шлют виджеты iPhone, обязан доходить до
/// главной. Исключения — ссылки, которым достаточно открыть приложение.
void main() {
  const justOpensApp = {'home', 'mascot'};

  test('все ссылки виджетов iPhone доходят до главной', () {
    final hosts = <String>{};
    for (final f in Directory('ios/TogetherlyWidget').listSync().whereType<File>()) {
      if (!f.path.endsWith('.swift')) continue;
      for (final m in RegExp(r'loveapp://([a-z_]+)').allMatches(f.readAsStringSync())) {
        hosts.add(m.group(1)!);
      }
    }
    expect(hosts, contains('draw'));
    final lost = [
      for (final h in hosts)
        if (!justOpensApp.contains(h) && !DeepLinkService.isWidgetAction(Uri.parse('loveapp://$h'))) h,
    ];
    expect(lost, isEmpty, reason: 'эти нажатия на iPhone теряются по дороге: $lost');
  });

  test('рисунок с виджета несёт номер холста', () {
    expect(DeepLinkService.isWidgetAction(Uri.parse('loveapp://draw?canvas=abc')), isTrue);
  });
}
