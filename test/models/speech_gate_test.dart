import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/speech_gate.dart';

/// Замеры раз в 200 мс.
class _Call {
  final gate = SpeechGate();
  int step = 0;

  bool play(List<double> levels) {
    var talking = gate.talking;
    for (final level in levels) {
      talking = gate.add(level, Duration(milliseconds: 200 * step++));
    }
    return talking;
  }
}

void main() {
  test('тишина и одиночный стук — не голос', () {
    final call = _Call();
    expect(call.play(List.filled(20, 0.002)), isFalse);
    expect(call.play([0.4, 0.002, 0.002]), isFalse);
  });

  test('голос слышен со второго замера', () {
    final call = _Call()..play(List.filled(10, 0.002));
    expect(call.play([0.08]), isFalse);
    expect(call.play([0.1]), isTrue);
  });

  test('пауза между словами не обрывает речь, а конец отпускает', () {
    final call = _Call()..play(List.filled(10, 0.002));
    expect(call.play([0.1, 0.1, 0.003, 0.003, 0.003]), isTrue);
    expect(call.play(List.filled(5, 0.003)), isFalse);
  });

  test('ровный звук фильма в микрофоне становится фоном', () {
    final call = _Call();
    var last = true;
    for (var i = 0; i < 8; i++) {
      last = call.play([0.03, 0.036, 0.028, 0.033, 0.03, 0.037, 0.029, 0.034, 0.031, 0.03]);
    }
    expect(last, isFalse, reason: 'фильм сам себя не приглушает');
    expect(call.play([0.15, 0.18]), isTrue, reason: 'голос поверх фильма слышен');
  });

  test('долгий рассказ не становится фоном', () {
    final call = _Call()..play(List.filled(10, 0.004));
    for (var i = 0; i < 30; i++) {
      expect(call.play([0.12, 0.15, 0.1, 0.02, 0.13]), isTrue, reason: 'секунда $i');
    }
  });

  test('битые числа не роняют', () {
    final call = _Call();
    expect(call.play([double.nan, double.infinity, -1, 5]), isFalse);
  });
}
