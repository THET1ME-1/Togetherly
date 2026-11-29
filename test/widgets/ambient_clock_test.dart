import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/common/ambient_clock.dart';

/// Общие часы фоновых анимаций (29.11.2026). Замер на телефоне владельца:
/// неподвижная главная давала 88 кадров в секунду — снег темы, телевизор
/// сундука, Ту и качание ёлки держали каждый свой таймер на каждый кадр
/// экрана, и телефон пересобирал весь экран без остановки. Фоновые анимации
/// идут от одних часов в 30 тиков: все обновляются в одном кадре, и кадров
/// не больше 30 в секунду.
void main() {
  tearDown(AmbientClock.debugReset);

  void run(void Function(FakeAsync async) body) => fakeAsync((async) {
        AmbientClock.debugNow = () => async.elapsed;
        body(async);
      });

  test('30 тиков в секунду', () {
    run((async) {
      var n = 0;
      final t = AmbientTicker((_) => n++)..start();
      async.elapse(const Duration(seconds: 1));
      expect(n, inInclusiveRange(29, 31));
      t.dispose();
    });
  });

  test('две анимации тикают одними моментами — в одном кадре', () {
    run((async) {
      final a = <Duration>[], b = <Duration>[];
      final ta = AmbientTicker((_) => a.add(async.elapsed))..start();
      async.elapse(const Duration(milliseconds: 50));
      final tb = AmbientTicker((_) => b.add(async.elapsed))..start();
      async.elapse(const Duration(milliseconds: 500));
      expect(b, isNotEmpty);
      expect(a.toSet().containsAll(b), isTrue, reason: 'у второй нет своих моментов: $a / $b');
      ta.dispose();
      tb.dispose();
    });
  });

  test('время анимации — от её старта, как у обычного тикера', () {
    run((async) {
      async.elapse(const Duration(seconds: 3));
      Duration? last;
      final t = AmbientTicker((e) => last = e)..start();
      async.elapse(const Duration(seconds: 1));
      expect(last!.inMilliseconds, inInclusiveRange(960, 1000));
      t.dispose();
    });
  });

  test('без работающих анимаций часы стоят', () {
    run((async) {
      final t = AmbientTicker((_) {})..start();
      async.elapse(const Duration(milliseconds: 100));
      t.stop();
      expect(AmbientClock.debugRunning, isFalse);
      expect(async.pendingTimers, isEmpty);
      t.dispose();
    });
  });

  test('заглушённая анимация (экран под другим) не тикает', () {
    run((async) {
      var n = 0;
      final t = AmbientTicker((_) => n++)..start();
      t.muted = true;
      async.elapse(const Duration(milliseconds: 500));
      expect(n, 0);
      expect(AmbientClock.debugRunning, isFalse, reason: 'тикать некому — часы стоят');
      t.muted = false;
      async.elapse(const Duration(milliseconds: 100));
      expect(n, greaterThan(0));
      t.dispose();
    });
  });

  testWidgets('экран, накрытый другим, свою анимацию глушит сам', (tester) async {
    var n = 0;
    await tester.pumpWidget(TickerMode(enabled: false, child: _Probe(onTick: () => n++)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(n, 0);
    await tester.pumpWidget(TickerMode(enabled: true, child: _Probe(onTick: () => n++)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(n, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });
}

class _Probe extends StatefulWidget {
  const _Probe({required this.onTick});
  final VoidCallback onTick;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with AmbientTickerMixin {
  late final AmbientTicker _t = createAmbientTicker((_) => widget.onTick());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _t.start();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
