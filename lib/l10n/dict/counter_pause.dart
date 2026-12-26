// Пауза в счёте отношений (26.12.2026). Украинский и китайский — в
// `../uk/counter_pause.dart` и `../zh/counter_pause.dart`; полноту сверяет
// test/l10n/counter_pause_strings_test.dart. Метка `{date}` — день и месяц.

const Map<String, Map<String, String>> counterPauseStrings = {
  'cp.pause': {
    'ru': 'Поставить на паузу',
    'en': 'Pause the counter',
    'pt': 'Pausar a contagem',
    'it': 'Metti in pausa',
    'es': 'Poner en pausa',
    'fr': 'Mettre en pause',
    'de': 'Zähler anhalten',
  },
  'cp.pickDay': {
    'ru': 'С какого дня пауза?',
    'en': 'Paused from which day?',
    'pt': 'Pausar a partir de que dia?',
    'it': 'In pausa da quale giorno?',
    'es': '¿Desde qué día la pausa?',
    'fr': 'En pause depuis quel jour ?',
    'de': 'Ab welchem Tag pausieren?',
  },
  'cp.since': {
    'ru': 'На паузе с {date}',
    'en': 'Paused since {date}',
    'pt': 'Em pausa desde {date}',
    'it': 'In pausa dal {date}',
    'es': 'En pausa desde el {date}',
    'fr': 'En pause depuis le {date}',
    'de': 'Pausiert seit dem {date}',
  },
  'cp.resume': {
    'ru': 'Продолжить',
    'en': 'Resume',
    'pt': 'Continuar',
    'it': 'Riprendi',
    'es': 'Continuar',
    'fr': 'Reprendre',
    'de': 'Fortsetzen',
  },
  'cp.remove': {
    'ru': 'Удалить паузу',
    'en': 'Delete pause',
    'pt': 'Excluir pausa',
    'it': 'Elimina pausa',
    'es': 'Eliminar pausa',
    'fr': 'Supprimer la pause',
    'de': 'Pause löschen',
  },
  'cp.past': {
    'ru': 'Пауза',
    'en': 'Pause',
    'pt': 'Pausa',
    'it': 'Pausa',
    'es': 'Pausa',
    'fr': 'Pause',
    'de': 'Pause',
  },
};
