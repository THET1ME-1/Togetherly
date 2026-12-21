/// Очередь заметки, написанной на рабочем столе: лежит на диске, пока сервер
/// не подтвердил.
///
/// Обращение 790 (21.12.2026): заметка с виджета Android «удаляется сразу».
/// Окно правки будит Dart через WorkManager, задача отчитывается, едва
/// запустив движок, и Android вправе заморозить процесс раньше, чем запрос
/// уйдёт. Досылки не было, а синхронизация при открытии приложения клала на
/// листик прежнюю заметку с сервера — поверх неотправленной.
///
/// Те же ключи пишет `NoteEditorActivity.kt`.
class WidgetNoteOutbox {
  const WidgetNoteOutbox({required this.read, required this.write, required this.send});

  final Future<String?> Function(String key) read;
  final Future<void> Function(String key, String value) write;

  /// Отправка на сервер; true — сервер принял.
  final Future<bool> Function(String groupId, Map<String, dynamic> note) send;

  String _k(String g, String name) => 'note_${g}_pending_$name';

  Future<void> put(String g, {required String text, required String author, required int atMs}) async {
    await write(_k(g, 'text'), text);
    await write(_k(g, 'author'), author);
    await write(_k(g, 'at'), '$atMs');
    await write(_k(g, 'send'), '1');
  }

  /// Досылает заметку. true — неотправленного не осталось, и листик можно
  /// обновлять с сервера.
  Future<bool> flush(String g) async {
    if (await read(_k(g, 'send')) != '1') return true;
    final at = await read(_k(g, 'at')) ?? '';
    final ms = int.tryParse(at);
    if (ms == null) {
      // Отметка прежних сборок: время и текст они не сохраняли, а на листике
      // давно может стоять заметка партнёра — отправлять её от себя нельзя.
      await write(_k(g, 'send'), '0');
      return true;
    }
    final sent = await send(g, {
      'text': await read(_k(g, 'text')) ?? '',
      'author': await read(_k(g, 'author')) ?? '',
      'at': ms,
    });
    if (!sent) return false;
    // Пока уходила эта, человек мог написать следующую — её отметку не гасим.
    if (await read(_k(g, 'at')) != at) return false;
    await write(_k(g, 'send'), '0');
    await write(_k(g, 'at'), '');
    return true;
  }
}
