// Несколько состояний самочувствия и плашка партнёра на главной (16.12.2026,
// просьба людей «несколько на выбор»; плашка — вариант «Б. Заголовок и чипы»
// макета https://claude.ai/artifact/MaZCdVhV9PtdTAjFV4tPry). Украинский и
// китайский — в `../uk/ailment_multi.dart` и `../zh/ailment_multi.dart`;
// полноту сверяет test/l10n/ailment_multi_strings_test.dart. Метка `{name}` —
// имя партнёра. Род у заголовка — по полу из профиля (`plainGender`): F, M,
// X — пол не указан или свой.

const Map<String, Map<String, String>> ailmentMultiStrings = {
  'ail.titleF': {'ru': '{name} приболела', 'en': '{name} isn’t feeling well', 'pt': '{name} não está bem', 'it': '{name} non sta bene', 'es': '{name} no está bien', 'fr': '{name} ne va pas fort', 'de': '{name} geht es nicht gut'},
  'ail.titleM': {'ru': '{name} приболел', 'en': '{name} isn’t feeling well', 'pt': '{name} não está bem', 'it': '{name} non sta bene', 'es': '{name} no está bien', 'fr': '{name} ne va pas fort', 'de': '{name} geht es nicht gut'},
  'ail.titleX': {'ru': '{name} приболел(а)', 'en': '{name} isn’t feeling well', 'pt': '{name} não está bem', 'it': '{name} non sta bene', 'es': '{name} no está bien', 'fr': '{name} ne va pas fort', 'de': '{name} geht es nicht gut'},
  'ail.pickHint': {'ru': 'Партнёр увидит, что вам нездоровится. Можно отметить несколько.', 'en': 'Your partner will see you’re unwell. You can pick several.', 'pt': 'Seu par vai ver que você não está bem. Dá para marcar vários.', 'it': 'Il tuo partner vedrà che non stai bene. Puoi sceglierne più di uno.', 'es': 'Tu pareja verá que no estás bien. Puedes marcar varios.', 'fr': 'Ton partenaire verra que ça ne va pas fort. Tu peux en choisir plusieurs.', 'de': 'Dein Partner sieht, dass es dir nicht gut geht. Du kannst mehrere wählen.'},
  'ail.done': {'ru': 'Готово', 'en': 'Done', 'pt': 'Pronto', 'it': 'Fatto', 'es': 'Listo', 'fr': 'Terminé', 'de': 'Fertig'},
  'ail.healthyF': {'ru': 'Я здорова', 'en': 'I’m fine', 'pt': 'Estou bem', 'it': 'Sto bene', 'es': 'Estoy bien', 'fr': 'Je vais bien', 'de': 'Mir geht es gut'},
  'ail.healthyM': {'ru': 'Я здоров', 'en': 'I’m fine', 'pt': 'Estou bem', 'it': 'Sto bene', 'es': 'Estoy bien', 'fr': 'Je vais bien', 'de': 'Mir geht es gut'},
};
