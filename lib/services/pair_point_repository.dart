import '../models/pair_point.dart';
import 'offline/local_store.dart';
import 'offline/outbox_service.dart';
import 'pb_realtime_service.dart';

/// Наши точки (TOG-7): как даты — сначала в местное хранилище, следом
/// заданием в очередь отправки. Точка встаёт на карту сразу и не теряется
/// без сети, партнёру доезжает дельтой канала пары.
class PairPointRepository {
  PairPointRepository._();
  static final PairPointRepository instance = PairPointRepository._();

  static const String _collection = 'pair_points';

  /// Живой список точек пары: кэш плюс дельты канала. Без места — мимо.
  Stream<List<PairPoint>> watch(String groupId) => PbRealtimeService().watchPairPoints(groupId).map(
      (recs) => recs.map(PairPoint.fromPb).where((p) => !(p.lat == 0 && p.lng == 0)).toList());

  Future<void> save(String groupId, PairPoint point) async {
    if (groupId.isEmpty) return;
    final map = point.toMap(groupId: groupId);
    await LocalStore.instance.upsertRaw(_collection, point.id, map);
    await OutboxService.instance.enqueue('pointUpsert', {'groupId': groupId, 'point': map});
  }

  Future<void> remove(String id) async {
    if (id.isEmpty) return;
    await LocalStore.instance.deleteRecord(_collection, id);
    await OutboxService.instance.enqueue('pointDelete', {'id': id});
  }
}
