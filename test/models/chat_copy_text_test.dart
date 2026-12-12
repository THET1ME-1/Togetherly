// Пункт «Копировать» в меню сообщения: что уходит в буфер и когда пункта нет.
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_msg.dart';
import 'package:love_app/l10n/dict/chat_pins.dart';
import 'package:love_app/l10n/uk/chat_pins.dart';
import 'package:love_app/l10n/zh/chat_pins.dart';

ChatMsg message(
  String text, {
  bool deleted = false,
  int? callMs,
  List<ChatAttachment> attachments = const [],
  bool attachTextAuto = false,
}) =>
    ChatMsg(
      id: 'm1',
      uid: 'partner',
      name: 'Аня',
      text: text,
      ts: 1,
      deleted: deleted,
      callMs: callMs,
      attachments: attachments,
      attachTextAuto: attachTextAuto,
    );

void main() {
  const photo = ChatAttachment(kind: ChatAttachKind.photo, url: 'a.webp');

  test('обычный текст копируется как написан, с переносами', () {
    expect(chatCopyText(message('привет\nкак ты?')), 'привет\nкак ты?');
  });

  test('подпись под фото копируется', () {
    expect(chatCopyText(message('мы на море', attachments: const [photo])), 'мы на море');
  });

  test('заглушку у фото без подписи не копируем', () {
    final m = message('Фото', attachments: const [photo], attachTextAuto: true);
    expect(chatCopyText(m), '');
  });

  test('удалённое, звонок и пустое — пункта нет', () {
    expect(chatCopyText(message('было', deleted: true)), '');
    expect(chatCopyText(message('Звонок', callMs: 5000)), '');
    expect(chatCopyText(message('   ')), '');
  });

  test('подписи есть на всех девяти языках', () {
    for (final key in ['chatCopyText', 'chatCopied']) {
      for (final lang in ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de']) {
        expect((chatPinsStrings[key]?[lang] ?? '').trim(), isNotEmpty, reason: '$key:$lang');
      }
      expect(chatPinsUk[key], isNotNull, reason: '$key:uk');
      expect(chatPinsZh[key], isNotNull, reason: '$key:zh');
    }
  });
}
