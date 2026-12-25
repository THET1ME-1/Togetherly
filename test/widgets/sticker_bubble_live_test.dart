import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_sticker.dart';
import 'package:love_app/widgets/chat/sticker_bubble.dart';
import 'package:love_app/widgets/common/ambient_image.dart';

/// Стикер без эффекта стоит в ленте живым Ту, как в листе стикеров
/// (25.12.2026, владелец: «не картинкой, а анимацией как в выборе стикера»).
void main() {
  const box = Rect.fromLTWH(-0.02, -0.1, 1.05, 1.16);

  setUp(() => StickerCatalog.instance.stickers.value = const [
        ChatStickerInfo(id: 'bday', names: {'ru': 'С днём рождения'}, live: box),
        ChatStickerInfo(id: 'old', names: {'ru': 'Без видео'}),
      ]);

  Future<void> show(WidgetTester tester, ChatAttachment att, {bool still = false}) => tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Center(child: ChatStickerBubble(att: att)),
        ),
      ));

  const plain = ChatAttachment(kind: ChatAttachKind.sticker, sid: 'bday');

  testWidgets('без эффекта — живой Ту ровно на месте картинки', (tester) async {
    await show(tester, plain);
    final live = find.byType(AmbientNetworkImage);
    expect(live, findsOneWidget);
    expect(tester.widget<AmbientNetworkImage>(live).url, endsWith('/bday/live.webp?v=1'));
    final bubble = tester.getRect(find.byType(ChatStickerBubble));
    expect(bubble.size, const Size(kChatStickerSize, kChatStickerSize));
    final r = tester.getRect(live);
    expect(r.left, closeTo(bubble.left + box.left * 150, 0.01));
    expect(r.top, closeTo(bubble.top + box.top * 150, 0.01));
    expect(r.width, closeTo(box.width * 150, 0.01));
    expect(r.height, closeTo(box.height * 150, 0.01));
    // Пока видео качается — картинка, и стоит она там же, где стояла бы сама.
    expect(tester.getRect(find.byType(CachedNetworkImage)), bubble);
  });

  testWidgets('с эффектом — неподвижная картинка', (tester) async {
    await show(tester, const ChatAttachment(kind: ChatAttachKind.sticker, sid: 'bday', fx: 'bday'));
    expect(find.byType(AmbientNetworkImage), findsNothing);
  });

  testWidgets('разовый эффект: до показа картинка, после — живой Ту, с Togetherly+ — картинка', (tester) async {
    const once = ChatAttachment(kind: ChatAttachKind.sticker, sid: 'bday', fx: 'bday', once: true);
    final seen = ValueNotifier<Set<String>>({});
    final playing = ValueNotifier<String?>(null);
    Future<void> put({bool plus = false}) => tester.pumpWidget(MaterialApp(
          home: Center(
            child: ChatStickerBubble(att: once, messageId: 'm', seen: seen, playing: playing, plus: plus),
          ),
        ));
    await put();
    expect(find.byType(AmbientNetworkImage), findsNothing);
    // Эффект пошёл: Ту рисует страница, круг начнётся с первого кадра после него.
    playing.value = 'm';
    seen.value = {'m'};
    await tester.pump();
    expect(find.byType(AmbientNetworkImage), findsNothing);
    playing.value = null;
    await tester.pump();
    expect(find.byType(AmbientNetworkImage), findsOneWidget);
    await put(plus: true);
    expect(find.byType(AmbientNetworkImage), findsNothing);
  });

  testWidgets('«меньше движения» и набор без видео — картинка', (tester) async {
    await show(tester, plain, still: true);
    expect(find.byType(AmbientNetworkImage), findsNothing);
    await show(tester, const ChatAttachment(kind: ChatAttachKind.sticker, sid: 'old'));
    expect(find.byType(AmbientNetworkImage), findsNothing);
  });

  testWidgets('список пришёл позже ленты — стикер оживает сам', (tester) async {
    final list = StickerCatalog.instance.stickers.value;
    StickerCatalog.instance.stickers.value = const [];
    await show(tester, plain);
    expect(find.byType(AmbientNetworkImage), findsNothing);
    StickerCatalog.instance.stickers.value = list;
    await tester.pump();
    expect(find.byType(AmbientNetworkImage), findsOneWidget);
  });
}
