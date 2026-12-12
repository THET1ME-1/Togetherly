import '../services/locale_service.dart';
import 'push_cover_texts.dart';

/// Заголовок пуша «Наших точек» (TOG-7): «Аня пришла: Дом», «Аня ушла:
/// Работа». Те же тексты, что шлёт сервер (`push_texts.py`, ключи
/// `point_in_*`/`point_out_*`), — своё уведомление приложения и пример в
/// форме точки совпадают с пушем. Род — по полю профиля `gender`
/// (`female`/`male`), без него — нейтрально («на месте», «уже не здесь»).
String pointPushTitle({
  required bool leave,
  required String gender,
  required String name,
  required String point,
  String? lang,
}) {
  final g = switch (gender) {
    'female' || 'f' => 'f',
    'male' || 'm' => 'm',
    _ => 'x',
  };
  final key = '${leave ? 'point_out' : 'point_in'}_$g';
  final code = lang ?? LocaleService.instance.language.code;
  final texts = kPushCoverTexts[key]!;
  final t = texts[code] ?? texts['en']!;
  return t.replaceAll('{name}', name).replaceAll('{point}', point);
}
