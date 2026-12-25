import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/watch_voice_service.dart';

void main() {
  test('свой уровень — из микрофона, чужой — из входящего звука', () {
    final levels = voiceLevels([
      ('media-source', {'kind': 'audio', 'audioLevel': 0.4}),
      ('inbound-rtp', {'kind': 'audio', 'audioLevel': '0.2'}),
      ('inbound-rtp', {'kind': 'video', 'audioLevel': 0.9}),
      ('track', {'kind': 'audio', 'audioLevel': 0.8}),
      ('transport', {}),
    ]);
    expect(levels.mine, 0.4);
    expect(levels.peer, 0.2);
  });

  test('отчётов нет — тишина', () {
    final levels = voiceLevels(const []);
    expect(levels.mine, 0);
    expect(levels.peer, 0);
  });
}
