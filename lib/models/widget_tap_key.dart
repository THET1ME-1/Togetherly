/// Своё ли это нажатие на виджет.
///
/// Ссылка `loveapp://miss` сразу шлёт «Скучаю», `loveapp://mood?id=…` ставит
/// настроение, а открыть такую ссылку может любая страница и любое приложение
/// (отчёт о безопасности 01.01.2027). Поэтому виджет iPhone добавляет к ней
/// метку `k`, которую приложение положило в общую с ним папку. Без метки
/// ссылка только открывает приложение. На Android виджеты шлют такое своим
/// приёмником (`TapKey.kt`), ссылкой — никогда.
class WidgetTapKey {
  const WidgetTapKey(this.value, {this.fresh = false});

  /// Ничему не верим: метки ещё нет.
  static const none = WidgetTapKey('');

  final String value;

  /// Метку завели в этот самый запуск: виджеты на экране нарисованы прежней
  /// сборкой и знать её не могут. Первому нажатию после обновления верим.
  final bool fresh;

  /// Ссылка, которая сама делает дело, а не открывает экран.
  static bool acts(Uri uri) =>
      uri.host == 'miss' || uri.host == 'mood' && (uri.queryParameters['id'] ?? '').isNotEmpty;

  bool allows(Uri uri) {
    if (!acts(uri)) return true;
    final k = uri.queryParameters['k'] ?? '';
    return k.isEmpty ? fresh : value.isNotEmpty && k == value;
  }
}
