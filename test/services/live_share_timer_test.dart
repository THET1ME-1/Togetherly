import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/chat/live_share_timer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «Делиться, где я» из чата на срок (экран 7 макета, 12.12.2026). Таймер
/// выключает доступ по сроку, только если сам его включил: человек, который
/// делился и раньше, не должен потерять карту пары из-за чата.
void main() {
  late DateTime now;
  late bool on;
  late int ons, offs;

  LiveShareTimer timer({bool grant = true}) => LiveShareTimer(
        isOn: () => on,
        turnOff: () async {
          offs++;
          on = false;
        },
        clock: () => now,
      );
  Future<bool> turnOn() async {
    ons++;
    on = true;
    return true;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 12, 12, 10);
    on = false;
    ons = 0;
    offs = 0;
  });

  test('был выключен — включает и по сроку выключает', () async {
    final t = timer();
    final until = await t.start(const Duration(hours: 1), turnOn: turnOn);
    expect(until, DateTime(2026, 12, 12, 11).millisecondsSinceEpoch);
    expect((ons, t.owned, t.active), (1, true, true));
    now = DateTime(2026, 12, 12, 10, 59);
    expect(await t.check(), isFalse);
    now = DateTime(2026, 12, 12, 11);
    expect(await t.check(), isTrue);
    expect((offs, on, t.active), (1, false, false));
  });

  test('уже делился — не трогает ни при включении, ни по сроку', () async {
    on = true;
    final t = timer();
    await t.start(const Duration(minutes: 15), turnOn: turnOn);
    expect((ons, t.owned), (0, false));
    now = now.add(const Duration(minutes: 16));
    expect(await t.check(), isTrue);
    expect((offs, on), (0, true));
  });

  test('нет разрешения — ничего не начато', () async {
    final t = timer();
    final until = await t.start(const Duration(hours: 1), turnOn: () async => false);
    expect(until, isNull);
    expect(t.active, isFalse);
  });

  test('срок переживает перезапуск приложения', () async {
    await timer().start(const Duration(hours: 8), turnOn: turnOn);
    final after = timer();
    await after.load();
    expect(after.active, isTrue);
    now = now.add(const Duration(hours: 9));
    expect(after.expired, isTrue);
    await after.check();
    expect(offs, 1);
    final again = timer();
    await again.load();
    expect(again.active, isFalse);
  });

  test('«Остановить» раньше срока', () async {
    final t = timer();
    await t.start(const Duration(hours: 1), turnOn: turnOn);
    await t.stop();
    expect((offs, t.active), (1, false));
    on = true;
    final other = timer();
    await other.start(const Duration(hours: 1), turnOn: turnOn);
    await other.stop();
    expect((offs, on), (1, true));
  });

  test('повторный старт продлевает и помнит, кто включал', () async {
    final t = timer();
    await t.start(const Duration(minutes: 15), turnOn: turnOn);
    now = now.add(const Duration(minutes: 10));
    await t.start(const Duration(hours: 1), turnOn: turnOn);
    expect((ons, t.owned), (1, true));
    expect(t.until, DateTime(2026, 12, 12, 11, 10).millisecondsSinceEpoch);
  });
}
