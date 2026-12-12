import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/chat/chat_file_service.dart';

/// Где файл чата лежит на телефоне, пока его открывает чужое приложение.
void main() {
  test('папка — номер записи media, имя — как у человека', () {
    expect(chatFileRelPath('pb://media/abc123def456ghi/doc_x1.pdf', 'Билеты.pdf'), 'abc123def456ghi/Билеты.pdf');
  });

  test('имя без пути и запрещённых знаков', () {
    expect(chatFileRelPath('pb://media/abc123def456ghi/a.pdf', '../../etc/passwd'), 'abc123def456ghi/passwd');
    expect(chatFileRelPath('pb://media/abc123def456ghi/a.pdf', 'a:b*c?.txt'), 'abc123def456ghi/a_b_c_.txt');
    expect(chatFileRelPath('pb://media/abc123def456ghi/a.pdf', ''), 'abc123def456ghi/a.pdf');
  });

  test('неотправленный файл с телефона — папка по пути, не пусто', () {
    final p = chatFileRelPath('/data/user/0/x/files/chat_outbox/123_doc.pdf', 'doc.pdf');
    expect(p.endsWith('/doc.pdf'), isTrue);
    expect(p.split('/').first, isNotEmpty);
    expect(p, chatFileRelPath('/data/user/0/x/files/chat_outbox/123_doc.pdf', 'doc.pdf'));
  });
}
