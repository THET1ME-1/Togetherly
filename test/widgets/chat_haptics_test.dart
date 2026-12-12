import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/chat_haptics.dart';

/// Отклики чата: у каждого события свой рисунок вибрации, чтобы человек
/// различал их, не глядя на экран (владелец 12.12.2026: «вибро-отклики
/// разнообразные»).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <String>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add((call.arguments as String).split('.').last);
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 200));

  test('лёгкое касание — щелчок выбора', () async {
    await ChatHaptics.tap();
    expect(calls, ['selectionClick']);
  });

  test('первая буква — мягкий щелчок, как смена формы кнопки', () async {
    await ChatHaptics.morph();
    expect(calls, ['selectionClick']);
  });

  test('отправка — двойной: средний и следом лёгкий', () async {
    await ChatHaptics.send();
    await settle();
    expect(calls, ['mediumImpact', 'lightImpact']);
  });

  test('отмена записи — один тяжёлый', () async {
    await ChatHaptics.cancel();
    expect(calls, ['heavyImpact']);
  });

  test('закрепление записи — два лёгких подряд', () async {
    await ChatHaptics.lock();
    await settle();
    expect(calls, ['lightImpact', 'lightImpact']);
  });

  test('открыть лист — лёгкий, закрыть — щелчок', () async {
    await ChatHaptics.open();
    await ChatHaptics.close();
    expect(calls, ['lightImpact', 'selectionClick']);
  });

  test('начало записи — средний', () async {
    await ChatHaptics.recordStart();
    expect(calls, ['mediumImpact']);
  });

  test('подъём для перестановки и сброс на место различаются', () async {
    await ChatHaptics.lift();
    await ChatHaptics.drop();
    expect(calls, ['mediumImpact', 'lightImpact']);
  });
}
