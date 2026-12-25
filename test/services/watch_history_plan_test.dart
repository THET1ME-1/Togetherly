import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/watch_history_service.dart';

WatchEntry entry(String id, {int seconds = 0, int length = 0, bool planned = false, String kind = 'youtube', DateTime? updated}) =>
    WatchEntry(
      id: id,
      url: 'https://youtu.be/$id',
      kind: kind,
      title: id,
      thumb: '',
      seconds: seconds,
      length: length,
      planned: planned,
      updated: updated ?? DateTime(2026, 12, 20),
    );

void main() {
  final now = DateTime(2026, 12, 25);

  test('продолжаем не с первой минуты и не с титров', () {
    expect(entry('a', seconds: 59, length: 5400).resumeAt, 0);
    expect(entry('a', seconds: 60, length: 5400).resumeAt, 60);
    expect(entry('a', seconds: 5309, length: 5400).resumeAt, 5309);
    expect(entry('a', seconds: 5310, length: 5400).resumeAt, 0);
    expect(entry('a', seconds: 700).resumeAt, 700, reason: 'длину плеер не сказал');
  });

  test('подпись места', () {
    expect(entry('a', seconds: 4323).resumeLabel, '1:12:03');
    expect(entry('a', seconds: 723).resumeLabel, '12:03');
    expect(entry('a', seconds: 65).resumeLabel, '1:05');
  });

  test('«Продолжить» — свежее недосмотренное, без списка, своих файлов и воспоминаний', () {
    final all = [
      entry('plan', seconds: 600, planned: true),
      entry('memory', seconds: 600, kind: 'memory'),
      entry('fresh', seconds: 600, length: 5400),
      entry('older', seconds: 600, length: 5400),
    ];
    expect(resumable(all, now)?.id, 'fresh');
    expect(resumable([entry('old', seconds: 600, updated: DateTime(2026, 12, 1))], now), isNull);
  });

  WatchEntry q(String id, double ord) =>
      WatchEntry(id: id, url: id, kind: '', title: id, thumb: '', seconds: 0, planned: true, ord: ord);
  String order(List<WatchEntry> all) => queueOf(all).map((e) => e.id).join();

  test('очередь идёт по месту, при равном — одинаково у обоих', () {
    expect(order([q('c', 3), q('a', 1), entry('seen'), q('b', 2)]), 'abc');
    expect(order([q('b', 1), q('a', 1)]), order([q('a', 1), q('b', 1)]));
  });

  test('перестановка меняет одно число', () {
    final all = [q('a', 1), q('b', 2), q('c', 3)];
    String moved(String id, int to) {
      final rest = all.where((e) => e.id != id).toList();
      return order([...rest, q(id, ordAt(rest, to))]);
    }

    expect(moved('c', 0), 'cab');
    expect(moved('a', 2), 'bca');
    expect(moved('a', 1), 'bac');
  });

  test('двадцать перестановок в одно место порядок не путают', () {
    var all = [q('a', 1798214512), q('b', 1798214513), q('c', 1798214514)];
    for (var i = 0; i < 20; i++) {
      final last = all.last;
      final rest = all.sublist(0, 2);
      all = queueOf([...rest, q(last.id, ordAt(rest, 1))]);
      expect(all[1].id, last.id, reason: 'шаг $i');
    }
  });
}
