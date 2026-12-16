import 'package:flutter/material.dart';

import '../dict_strings.dart';
import 'gender_text.dart';

/// Насколько человеку плохо.
///
/// У настроений цвет говорит, насколько хорошо, — здесь он говорит обратное.
/// Раньше все шестнадцать чипов были одинаковой обводкой, и «Температура»
/// читалась ровно как «Аллергия».
enum AilmentSeverity {
  /// Мешает, но живётся: усталость, бессонница, аллергия.
  light(Color(0xFFFFC800)),

  /// Болит: горло, спина, живот, голова.
  medium(Color(0xFFFF8A3D)),

  /// Свалило: температура, общее недомогание.
  hard(Color(0xFFFA282F));

  const AilmentSeverity(this.color);

  /// Цвет уровня. Тона взяты из палитры настроений: жёлтый «счастья» и
  /// красный «злости», между ними тёплый оранжевый.
  final Color color;
}

/// Один пункт каталога недомоганий («болячки»).
class Ailment {
  final String id;
  final String emoji;

  /// Насколько плохо. Задаёт цвет чипа.
  final AilmentSeverity severity;

  const Ailment(this.id, this.emoji, this.severity);

  /// Название живёт в словаре (`lib/l10n/dict/ailments.dart`): язык там колонка,
  /// а не пара полей в модели.
  String get localizedLabel => trKey('ailment_$id');
}

/// Каталог недомоганий. Порядок = порядок отображения в пикере.
const List<Ailment> kAilments = [
  Ailment('unwell', '🤒', AilmentSeverity.hard),
  Ailment('headache', '🤕', AilmentSeverity.medium),
  Ailment('heartburn', '🔥', AilmentSeverity.light),
  Ailment('nausea', '🤢', AilmentSeverity.medium),
  Ailment('cold', '🤧', AilmentSeverity.medium),
  Ailment('fever', '🌡️', AilmentSeverity.hard),
  Ailment('stomach', '😣', AilmentSeverity.medium),
  Ailment('throat', '😷', AilmentSeverity.medium),
  Ailment('cough', '🫁', AilmentSeverity.medium),
  Ailment('tooth', '🦷', AilmentSeverity.medium),
  Ailment('back', '🦴', AilmentSeverity.medium),
  Ailment('cramps', '💢', AilmentSeverity.medium),
  Ailment('dizzy', '😵‍💫', AilmentSeverity.light),
  Ailment('fatigue', '😴', AilmentSeverity.light),
  Ailment('insomnia', '🌙', AilmentSeverity.light),
  Ailment('allergy', '🌿', AilmentSeverity.light),
];

/// Найти болячку по id (для восстановления выбора из сохранённого статуса).
Ailment? ailmentById(String id) {
  for (final a in kAilments) {
    if (a.id == id) return a;
  }
  return null;
}

/// Отмеченные состояния в порядке показа: сперва тяжёлые, внутри уровня —
/// порядок каталога. Незнакомые сборке id отбрасываются.
///
/// Первое уходит в `id` записи, а его видят выпущенные сборки (по 1.46.2 они
/// читают одно состояние), поэтому первым стоит самое тяжёлое.
List<Ailment> orderAilments(Iterable<String> ids) {
  final want = ids.toSet();
  final picked = [for (final a in kAilments) if (want.contains(a.id)) a];
  int rank(Ailment a) => switch (a.severity) {
        AilmentSeverity.hard => 0,
        AilmentSeverity.medium => 1,
        AilmentSeverity.light => 2,
      };
  final place = {for (var i = 0; i < kAilments.length; i++) kAilments[i].id: i};
  picked.sort((a, b) {
    final byRank = rank(a).compareTo(rank(b));
    return byRank != 0 ? byRank : place[a.id]!.compareTo(place[b.id]!);
  });
  return picked;
}

/// Одно состояние из набора самочувствия. Подпись и знак лежат в записи на
/// случай, если сборка не знает этот id (состояние завели позже).
class AilmentEntry {
  final String id;
  final String label;
  final String emoji;

  const AilmentEntry({required this.id, this.label = '', this.emoji = ''});

  /// Подпись на языке смотрящего: из словаря сборки, а незнакомое состояние —
  /// подписью из записи (её писал телефон партнёра на своём языке).
  String get shownLabel => ailmentById(id)?.localizedLabel ?? label;

  /// Уровень тяжести; у незнакомого сборке состояния — средний.
  AilmentSeverity get severity => ailmentById(id)?.severity ?? AilmentSeverity.medium;
}

/// Заголовок плашки партнёра: «Аня приболела» — род по полу из профиля
/// (`users.gender` через [plainGender]); пол не указан или свой — «приболел(а)».
String ailmentBannerTitle(String name, String gender) {
  final key = switch (plainGender(gender)) {
    'female' => 'ail.titleF',
    'male' => 'ail.titleM',
    _ => 'ail.titleX',
  };
  return trKey(key).replaceAll('{name}', name);
}

/// Кнопка «Я здоров(а)» в листе выбора — по своему полу.
String ailmentHealthyLabel(String gender) => switch (plainGender(gender)) {
      'female' => trKey('ail.healthyF'),
      'male' => trKey('ail.healthyM'),
      _ => trKey('clearAilment'),
    };

/// Строка листа дня и подобных мест: все состояния через запятую.
String ailmentsLine(List<AilmentEntry> entries) =>
    entries.map((e) => e.shownLabel).join(', ');

/// Запись самочувствия для `groups.member_ailments[uid]`.
///
/// Прежние поля (`id`, `label`, `emoji`) остаются: выпущенные сборки читают
/// только их и покажут первое состояние с подписью из всех. Весь набор лежит
/// в `items` — сервер карту не разбирает и кладёт как есть.
Map<String, dynamic> ailmentRecord(List<Ailment> list, DateTime now) {
  final first = list.first;
  return {
    'id': first.id,
    'label': list.map((a) => a.localizedLabel).join(', '),
    'emoji': first.emoji,
    // В UTC с «Z»: плашка партнёра пишет «2 ч. назад», а время без пояса
    // телефон в другом поясе прочитал бы как своё местное и сдвинул бы
    // подпись на разницу часов. `DateTime.tryParse` всех сборок «Z» понимает.
    'updatedAt': now.toUtc().toIso8601String(),
    'items': [
      for (final a in list) {'id': a.id, 'label': a.localizedLabel, 'emoji': a.emoji},
    ],
  };
}
