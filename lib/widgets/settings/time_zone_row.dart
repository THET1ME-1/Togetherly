import 'package:flutter/material.dart';

import '../../dict_strings.dart';
import '../../services/app_zone.dart';
import '../../services/device_time_zone.dart';
import '../../services/locale_service.dart';
import '../../theme/profile_theme.dart';
import '../settings_scaffold.dart';

/// `UTC+3`, `UTC−3:30`, `UTC` — смещение для подписи.
String utcLabel(Duration offset) {
  if (offset == Duration.zero) return 'UTC';
  final m = offset.inMinutes.abs();
  final sign = offset.isNegative ? '−' : '+';
  final rest = m % 60;
  return 'UTC$sign${m ~/ 60}${rest == 0 ? '' : ':${rest.toString().padLeft(2, '0')}'}';
}

/// Строка «Часовой пояс» в разделе «Оформление» (12.12.2026). Владелец:
/// «менять не в настройках телефона, а в настройках приложения».
class TimeZoneRow extends StatelessWidget {
  const TimeZoneRow({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = LocaleService.instance.language.code;
    return ValueListenableBuilder<String?>(
      valueListenable: AppZone.instance.name,
      builder: (context, zone, _) => SettingsRow(
        key: const ValueKey('settings-time-zone'),
        icon: Icons.schedule_rounded,
        title: trKey('set.tzTitle'),
        subtitle: zone == null
            ? trKey('set.tzAuto')
            : '${AppZone.cityName(zone, lang)} · ${utcLabel(AppZone.offsetOf(zone, DateTime.now()))}',
        trailing: const SettingsChevron(),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TimeZoneScreen(scheme: Theme.of(context).colorScheme),
          ),
        ),
      ),
    );
  }
}

/// Выбор пояса: «Как на телефоне» первой строкой, ниже все города с поиском.
/// Список по смещению, внутри — по городу: так рядом лежат соседи по часам.
class TimeZoneScreen extends StatefulWidget {
  const TimeZoneScreen({super.key, required this.scheme});

  final ColorScheme scheme;

  @override
  State<TimeZoneScreen> createState() => _TimeZoneScreenState();
}

class _TimeZoneScreenState extends State<TimeZoneScreen> {
  final _query = TextEditingController();
  final DateTime _now = DateTime.now();
  late final String _lang = LocaleService.instance.language.code;
  late final Map<String, Duration> _offsets = {for (final z in AppZone.zones()) z: AppZone.offsetOf(z, _now)};
  String? _phone;
  late List<String> _shown = _sorted(AppZone.zones());

  @override
  void initState() {
    super.initState();
    phoneTimeZone().then((z) {
      if (mounted) setState(() => _phone = z);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<String> _sorted(List<String> zones) => zones
    ..sort((a, b) {
      final byOffset = _offsets[a]!.compareTo(_offsets[b]!);
      return byOffset != 0 ? byOffset : AppZone.cityName(a, _lang).compareTo(AppZone.cityName(b, _lang));
    });

  void _search(String q) => setState(() => _shown = _sorted(AppZone.search(q, _lang)));

  Future<void> _pick(String? zone) async {
    await AppZone.instance.set(zone);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = widget.scheme;
    final chosen = AppZone.instance.name.value;
    final searching = _query.text.trim().isNotEmpty;
    return Theme(
      data: ProfileTheme.data(scheme),
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: scheme.surface,
          appBar: AppBar(
            backgroundColor: scheme.surface,
            surfaceTintColor: Colors.transparent,
            centerTitle: true,
            title: Text(
              trKey('set.tzTitle'),
              style: TextStyle(
                fontFamily: 'Unbounded',
                fontSize: 22,
                fontWeight: FontWeight.w600,
                fontVariations: const [FontVariation('wght', 600)],
                color: scheme.onSurface,
              ),
            ),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  trKey('set.tzHint'),
                  style: TextStyle(fontFamily: 'Onest', fontSize: 14, height: 1.35, color: scheme.onSurfaceVariant),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  key: const ValueKey('tz-search'),
                  controller: _query,
                  onChanged: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: trKey('set.tzSearch'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: scheme.surfaceContainerHigh,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom + 24),
                  itemCount: _shown.length + (searching ? 0 : 1) + (_shown.isEmpty ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (!searching && i == 0) {
                      return _ZoneTile(
                        key: const ValueKey('tz-auto'),
                        title: trKey('set.tzAuto'),
                        subtitle: _phone == null
                            ? utcLabel(_now.timeZoneOffset)
                            : '${AppZone.cityName(_phone!, _lang)} · ${utcLabel(_now.timeZoneOffset)}',
                        selected: chosen == null,
                        onTap: () => _pick(null),
                      );
                    }
                    final index = i - (searching ? 0 : 1);
                    if (_shown.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(trKey('set.tzNothing'),
                            textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                      );
                    }
                    final zone = _shown[index];
                    final region = zone.substring(0, zone.lastIndexOf('/')).replaceAll('_', ' ');
                    return _ZoneTile(
                      key: ValueKey('tz-$zone'),
                      title: AppZone.cityName(zone, _lang),
                      subtitle: '${utcLabel(_offsets[zone]!)} · $region',
                      selected: chosen == zone,
                      onTap: () => _pick(zone),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ZoneTile extends StatelessWidget {
  const _ZoneTile({super.key, required this.title, required this.subtitle, required this.selected, required this.onTap});

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: 'Onest', fontWeight: FontWeight.w600, color: scheme.onSurface)),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: 'Onest', color: scheme.onSurfaceVariant)),
      trailing: selected ? Icon(Icons.check_rounded, color: scheme.primary) : null,
      selected: selected,
      onTap: onTap,
    );
  }
}
