import 'dart:async';

/// Пускает работу по одной на каждый ключ: следующая начинается, когда
/// прошлая кончилась, чем бы ни кончилась.
///
/// Нужен там, где запись читают, правят и пишут целиком: две такие правки
/// вперемешку прочитали бы одно и то же, и вторая стёрла бы первую.
class SerialLock {
  final Map<String, Completer<void>> _busy = {};

  Future<T> run<T>(String key, Future<T> Function() work) async {
    // После ожидания место мог занять другой — проверяем заново.
    while (_busy[key] != null) {
      await _busy[key]!.future;
    }
    final mine = _busy[key] = Completer<void>();
    try {
      return await work();
    } finally {
      _busy.remove(key);
      mine.complete();
    }
  }
}
