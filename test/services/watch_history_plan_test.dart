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

  test('дальше идёт тот, кто дольше ждёт, и не тот, что кончился', () {
    final all = [entry('new', planned: true), entry('seen'), entry('mid', planned: true), entry('old', planned: true)];
    expect(nextPlanned(all)?.id, 'old');
    expect(nextPlanned(all, after: 'https://youtu.be/old')?.id, 'mid');
    expect(nextPlanned([entry('seen')]), isNull);
  });
}
