import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/trips_text.dart';
import '../../models/memory.dart';
import '../../models/trip.dart';
import '../../services/countries_service.dart';
import '../../theme/fonts.dart';
import 'trip_form_screen.dart' show TripPickTile;
import 'trip_scope.dart';

/// Что лежит в поездке: все воспоминания пары сеткой, ближайшие по датам
/// первыми. Отметил — в поездке, снял — нет.
class TripMemoriesScreen extends StatefulWidget {
  const TripMemoriesScreen({super.key, required this.scope, required this.tripId});

  final TripScope scope;
  final String tripId;

  @override
  State<TripMemoriesScreen> createState() => _TripMemoriesScreenState();
}

class _TripMemoriesScreenState extends State<TripMemoriesScreen> {
  late final Set<String> _was;
  late final Set<String> _on;
  late final List<Memory> _list;

  @override
  void initState() {
    super.initState();
    final shelf = widget.scope.shelf();
    final t = shelf.book.trips[widget.tripId];
    _was = {if (t != null) for (final m in shelf.inside(t)) m.id};
    _on = {..._was};
    int far(Memory m) {
      final a = t?.start, b = t?.end;
      if (a == null || b == null) return 0;
      final d = dayOnly(m.createdAt);
      return d.isBefore(a) ? a.difference(d).inDays : (d.isAfter(b) ? d.difference(b).inDays : 0);
    }

    // Своя страна вперёд чужих, внутри — по близости дат, потом новые.
    int rank(Memory m) => _was.contains(m.id) ? 0 : (t != null && shelf.codeOf(m.id) == t.code ? 1 : 2);
    _list = shelf.memories.values.toList()
      ..sort((x, y) {
        final r = rank(x).compareTo(rank(y));
        if (r != 0) return r;
        final n = far(x).compareTo(far(y));
        return n != 0 ? n : y.createdAt.compareTo(x.createdAt);
      });
  }

  Future<void> _save() async {
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final svc = CountriesService.instance;
    await svc.putMemories(_on.difference(_was).toList(), widget.tripId);
    await svc.putMemories(_was.difference(_on).toList(), '');
    if (mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scope.theme.colorScheme;
    final changed = _on.length != _was.length || !_on.containsAll(_was);
    return Theme(
      data: widget.scope.theme,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              TripTopBar(title: trCount('mem', _on.length), close: true),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  final columns = (box.maxWidth / 118).floor().clamp(3, 8);
                  final side = (box.maxWidth - 32 - 6 * (columns - 1)) / columns;
                  return GridView.builder(
                    key: const ValueKey('trip-memories'),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns, mainAxisSpacing: 6, crossAxisSpacing: 6),
                    itemCount: _list.length,
                    itemBuilder: (_, i) {
                      final m = _list[i];
                      return TripPickTile(
                        memory: m,
                        size: side,
                        on: _on.contains(m.id),
                        onTap: () => setState(() {
                          if (!_on.remove(m.id)) _on.add(m.id);
                        }),
                      );
                    },
                  );
                }),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 14 + MediaQuery.paddingOf(context).bottom),
                child: FilledButton(
                  key: const ValueKey('trip-memories-save'),
                  onPressed: changed ? _save : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    shape: const StadiumBorder(),
                    textStyle: AppFonts.onest(size: 16, weight: 700),
                  ),
                  child: Text(tr('save')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
