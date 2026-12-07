// Строки раздела. Одна запись — все языки сразу: так новый язык это
// колонка в словаре, а не ещё один класс на полторы тысячи членов.
//
// Правится руками. Ключ без перевода на выбранный язык откатывается на
// английский (см. `trDict` в ../dict_strings.dart), поэтому пустых мест
// на экране не бывает.

const Map<String, Map<String, String>> timerExpandableTimerCardStrings = {
  // Название системного таймера пары: «статус + имя партнёра». Раньше
  // предлог был вшит по-английски, и русский экран показывал
  // «Влюблённые with akio».
  'timerTitleWithPartner': {
    'ru': '{label} с {name}',
    'en': '{label} with {name}',
    'pt': '{label} com {name}',
    'it': '{label} con {name}',
    'es': '{label} con {name}',
    'fr': '{label} avec {name}',
    'de': '{label} mit {name}',
  },
  'noTimers': {
    'ru': 'Нет таймеров',
    'en': 'No timers',
    'pt': 'Sem cronômetros',
    'it': 'Nessun timer',
    'es': 'Sin temporizadores',
    'fr': 'Aucun minuteur',
    'de': 'Keine Timer',
  },
  'createTimer': {
    'ru': 'Создать таймер',
    'en': 'Create Timer',
    'pt': 'Criar um cronômetro',
    'it': 'Crea un timer',
    'es': 'Crear un temporizador',
    'fr': 'Créer un minuteur',
    'de': 'Timer erstellen',
  },
  'timerSaveFailed': {
    'ru': 'Не удалось сохранить. Проверьте связь и попробуйте ещё раз',
    'en': 'Could not save. Check your connection and try again',
    'pt': 'Não foi possível salvar. Verifique a conexão e tente novamente',
    'it': 'Salvataggio non riuscito. Controlla la connessione e riprova',
    'es': 'No se pudo guardar. Revisa la conexión e inténtalo de nuevo',
    'fr': 'Enregistrement impossible. Vérifiez la connexion et réessayez',
    'de': 'Speichern fehlgeschlagen. Verbindung prüfen und erneut versuchen',
  },
  'editTimer': {
    'ru': 'Редактировать таймер',
    'en': 'Edit Timer',
    'pt': 'Editar o cronômetro',
    'it': 'Modifica il timer',
    'es': 'Editar el temporizador',
    'fr': 'Modifier le minuteur',
    'de': 'Timer bearbeiten',
  },
  'timerNameLabel': {
    'ru': 'НАЗВАНИЕ',
    'en': 'NAME',
    'pt': 'NOME',
    'it': 'NOME',
    'es': 'NOMBRE',
    'fr': 'NOM',
    'de': 'NAME',
  },
  // Пустое название: раньше «Сохранить» молча не срабатывал, и люди писали,
  // что кнопка не нажимается (письмо 07.12.2026).
  'timerNameRequired': {
    'ru': 'Впишите название таймера',
    'en': 'Enter a name for the timer',
    'pt': 'Dê um nome ao cronômetro',
    'it': 'Dai un nome al timer',
    'es': 'Escribe un nombre para el temporizador',
    'fr': 'Donnez un nom au minuteur',
    'de': 'Gib dem Timer einen Namen',
  },
  'egAnniversary': {
    'ru': 'Напр. Годовщина',
    'en': 'E.g. Anniversary',
    'pt': 'Ex. Aniversário',
    'it': 'Es. Anniversario',
    'es': 'Ej. Aniversario',
    'fr': 'Ex. Anniversaire',
    'de': 'Z. B. Jubiläum',
  },
  'targetDate': {
    'ru': 'ЦЕЛЕВАЯ ДАТА',
    'en': 'TARGET DATE',
    'pt': 'DATA ALVO',
    'it': 'DATA OBIETTIVO',
    'es': 'FECHA OBJETIVO',
    'fr': 'DATE CIBLE',
    'de': 'ZIELDATUM',
  },
  'startDate': {
    'ru': 'ДАТА НАЧАЛА',
    'en': 'START DATE',
    'pt': 'DATA DE INÍCIO',
    'it': 'DATA D’INIZIO',
    'es': 'FECHA DE INICIO',
    'fr': 'DATE DE DÉBUT',
    'de': 'STARTDATUM',
  },
  'dateFormatHint': {
    'ru': 'дд.мм.гггг',
    'en': 'dd.mm.yyyy',
    'pt': 'dd.mm.aaaa',
    'it': 'gg.mm.aaaa',
    'es': 'dd.mm.aaaa',
    'fr': 'jj.mm.aaaa',
    'de': 'tt.mm.jjjj',
  },
  'symbolLabel': {
    'ru': 'СИМВОЛ',
    'en': 'SYMBOL',
    'pt': 'SÍMBOLO',
    'it': 'SIMBOLO',
    'es': 'SÍMBOLO',
    'fr': 'SYMBOLE',
    'de': 'SYMBOL',
  },
  'countdownMode': {
    'ru': 'Режим отсчёта',
    'en': 'Countdown Mode',
    'pt': 'Contagem regressiva',
    'it': 'Conto alla rovescia',
    'es': 'Cuenta atrás',
    'fr': 'Décompte',
    'de': 'Countdown',
  },
  'countdownPastDateWarning': {
    'ru':
        'Целевая дата уже прошла — таймер покажет нули. Выберите будущую дату.',
    'en':
        'Target date has already passed — the timer will show zeros. Please pick a future date.',
    'pt':
        'A data alvo já passou — o cronômetro vai mostrar zeros. Escolha uma data futura.',
    'it':
        'La data obiettivo è già passata — il timer mostrerà zeri. Scegli una data futura.',
    'es':
        'La fecha objetivo ya pasó — el temporizador mostrará ceros. Elige una fecha futura.',
    'fr':
        'La date cible est déjà passée — le minuteur affichera des zéros. Choisis une date future.',
    'de':
        'Das Zieldatum liegt in der Vergangenheit — der Timer zeigt Nullen. Wähle ein Datum in der Zukunft.',
  },
  'setAsMain': {
    'ru': 'Сделать основным',
    'en': 'Set as Main',
    'pt': 'Como principal',
    'it': 'Come principale',
    'es': 'Como principal',
    'fr': 'Comme minuteur principal',
    'de': 'Als Haupttimer',
  },
  'saveSettings': {
    'ru': 'СОХРАНИТЬ',
    'en': 'SAVE SETTINGS',
    'pt': 'SALVAR',
    'it': 'SALVA',
    'es': 'GUARDAR',
    'fr': 'ENREGISTRER',
    'de': 'SPEICHERN',
  },
  'deleteTimerQuestion': {
    'ru': 'Удалить таймер?',
    'en': 'Delete Timer?',
    'pt': 'Excluir o cronômetro?',
    'it': 'Eliminare il timer?',
    'es': '¿Borrar el temporizador?',
    'fr': 'Supprimer le minuteur ?',
    'de': 'Timer löschen?',
  },
};
