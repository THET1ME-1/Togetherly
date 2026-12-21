import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/widget_note_outbox.dart';
import 'package:love_app/utils/serial_lock.dart';

/// Обращение 790 (21.12.2026, Pixel 8 Pro): заметка с виджета Android «удаляется
/// сразу». Фоновая отправка не успевала (Android замораживает процесс, как
/// только задача отчиталась), досылки не было, а приложение при открытии клало
/// поверх неотправленной заметки старую с сервера.
void main() {
  late Map<String, String> disk;
  late List<Map<String, dynamic>> server;
  late bool online;

  WidgetNoteOutbox box() => WidgetNoteOutbox(
        read: (k) async => disk[k],
        write: (k, v) async => disk[k] = v,
        send: (g, note) async {
          if (!online) return false;
          server.add(note);
          return true;
        },
      );

  setUp(() {
    disk = {};
    server = [];
    online = true;
  });

  test('без сети заметка ждёт и уходит при следующем открытии с прежним временем', () async {
    online = false;
    await box().put('g', text: 'купи хлеб', author: 'Аня', atMs: 1000);
    expect(await box().flush('g'), isFalse, reason: 'не ушла — старой с сервера её накрывать нельзя');
    online = true;
    expect(await box().flush('g'), isTrue);
    expect(server, [
      {'text': 'купи хлеб', 'author': 'Аня', 'at': 1000}
    ]);
    expect(await box().flush('g'), isTrue);
    expect(server, hasLength(1), reason: 'второй раз не шлём');
  });

  test('ждать нечего — путь свободен', () async => expect(await box().flush('g'), isTrue));

  test('пустая заметка (человек стёр текст) тоже уходит', () async {
    await box().put('g', text: '', author: 'Аня', atMs: 5);
    expect(await box().flush('g'), isTrue);
    expect(server.single['text'], '');
  });

  test('старая отметка без времени и текста не шлёт чужую заметку от моего имени', () async {
    disk = {'note_g_pending_send': '1', 'note_g_text': 'заметка партнёра'};
    expect(await box().flush('g'), isTrue);
    expect(server, isEmpty);
    expect(disk['note_g_pending_send'], '0');
  });

  test('написали новую, пока уходила прежняя, — новая не теряется', () async {
    await box().put('g', text: 'первая', author: 'Аня', atMs: 1);
    final slow = WidgetNoteOutbox(
      read: (k) async => disk[k],
      write: (k, v) async => disk[k] = v,
      send: (g, note) async {
        await box().put('g', text: 'вторая', author: 'Аня', atMs: 2);
        return true;
      },
    );
    expect(await slow.flush('g'), isFalse);
    expect(await box().flush('g'), isTrue);
    expect(server.single['text'], 'вторая');
  });

  test('Kotlin кладёт те же ключи, что читает досылка', () {
    final kt = File('android/app/src/main/kotlin/com/togetherly/love/NoteEditorActivity.kt').readAsStringSync();
    for (final k in ['pending_send', 'pending_text', 'pending_at', 'pending_author']) {
      expect(kt, contains('"\${prefix}$k"'));
    }
  });

  group('общая запись виджета', () {
    test('правки идут по одной, вторая видит первую', () async {
      final lock = SerialLock();
      var data = <String, int>{};
      Future<void> add(String k) => lock.run('g', () async {
            final copy = {...data};
            await Future<void>.delayed(const Duration(milliseconds: 5));
            data = {...copy, k: 1};
          });
      await Future.wait([add('note'), add('ava'), add('zone')]);
      expect(data.keys, containsAll(['note', 'ava', 'zone']));
    });

    test('сорвавшаяся правка не запирает следующие', () async {
      final lock = SerialLock();
      await expectLater(lock.run('g', () async => throw StateError('сеть')), throwsStateError);
      expect(await lock.run('g', () async => 7).timeout(const Duration(seconds: 1)), 7);
    });

    test('поле data целиком пишет только editWidgetData', () {
      final direct = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart') || f.path.endsWith('pb_data_service.dart')) continue;
        if (RegExp(r"upsertWidget\([^;]*'data'", dotAll: true).hasMatch(f.readAsStringSync())) direct.add(f.path);
      }
      expect(direct, isEmpty, reason: 'чтение и запись мимо общей очереди затирают соседние ключи');
    });
  });
}
