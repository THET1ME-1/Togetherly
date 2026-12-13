// Конверт победителя «Одной ёлки на всех» и выбор эмоции Ту (13.12.2026).
// Русский и английский — как на сайте игр (togetherly-games/site/assets/tree/
// tree-text.js), чтобы письмо в приложении и на сайте читалось одинаково.
// Украинский и китайский — в `../uk/giant_tree.dart` и `../zh/giant_tree.dart`;
// полноту сверяет test/l10n/giant_tree_strings_test.dart. Названия эмоций —
// подписи настроений `mood_<id>` (moods.dart). `{names}` — подпись игрушки
// («Аня и Саша»).

const Map<String, Map<String, String>> giantTreeStrings = {
  'gt.letterFrom': {'ru': 'Письмо от ёлки', 'en': 'A letter from the tree', 'pt': 'Uma carta da árvore', 'it': 'Una lettera dall’albero', 'es': 'Una carta del árbol', 'fr': 'Une lettre du sapin', 'de': 'Ein Brief vom Baum'},
  'gt.seal': {'ru': 'ПОБЕДИТЕЛЬ · ЁЛКА 2026 · ПОБЕДИТЕЛЬ · ЁЛКА 2026 ·', 'en': 'WINNER · TREE 2026 · WINNER · TREE 2026 ·', 'pt': 'VENCEDOR · ÁRVORE 2026 · VENCEDOR · ÁRVORE 2026 ·', 'it': 'VINCITORE · ALBERO 2026 · VINCITORE · ALBERO 2026 ·', 'es': 'GANADOR · ÁRBOL 2026 · GANADOR · ÁRBOL 2026 ·', 'fr': 'GAGNANT · SAPIN 2026 · GAGNANT · SAPIN 2026 ·', 'de': 'GEWINNER · BAUM 2026 · GEWINNER · BAUM 2026 ·'},
  'gt.tapSeal': {'ru': 'Нажмите на печать', 'en': 'Tap the seal', 'pt': 'Toque no selo', 'it': 'Tocca il sigillo', 'es': 'Toca el sello', 'fr': 'Touchez le sceau', 'de': 'Tippe auf das Siegel'},
  'gt.openLetter': {'ru': 'Открыть письмо', 'en': 'Open the letter', 'pt': 'Abrir a carta', 'it': 'Apri la lettera', 'es': 'Abrir la carta', 'fr': 'Ouvrir la lettre', 'de': 'Brief öffnen'},
  'gt.forever.title': {'ru': 'Togetherly+ навсегда', 'en': 'Togetherly+ forever', 'pt': 'Togetherly+ para sempre', 'it': 'Togetherly+ per sempre', 'es': 'Togetherly+ para siempre', 'fr': 'Togetherly+ pour toujours', 'de': 'Togetherly+ für immer'},
  'gt.month.title': {'ru': 'Togetherly+ на месяц', 'en': 'Togetherly+ for a month', 'pt': 'Togetherly+ por um mês', 'it': 'Togetherly+ per un mese', 'es': 'Togetherly+ por un mes', 'fr': 'Togetherly+ pour un mois', 'de': 'Togetherly+ für einen Monat'},
  'gt.week.title': {'ru': 'Togetherly+ на неделю', 'en': 'Togetherly+ for a week', 'pt': 'Togetherly+ por uma semana', 'it': 'Togetherly+ per una settimana', 'es': 'Togetherly+ por una semana', 'fr': 'Togetherly+ pour une semaine', 'de': 'Togetherly+ für eine Woche'},
  'gt.forever.text': {
    'ru': 'Ваша игрушка выиграла главный приз. Плюс навсегда, рамка «Звезда главной ёлки» и эмоции Ту уже ваши: выберите эмоцию каждому.',
    'en': 'Your ornament won the main prize. Plus forever, the “Star of the big tree” frame and Tu emotions are yours: pick an emotion each.',
    'pt': 'Seu enfeite ganhou o prêmio principal. Plus para sempre, a moldura “Estrela da grande árvore” e as emoções do Tu já são de vocês: cada um escolhe uma emoção.',
    'it': 'Il vostro addobbo ha vinto il premio principale. Plus per sempre, la cornice “Stella del grande albero” e le emozioni di Tu sono vostre: scegliete un’emozione a testa.',
    'es': 'Vuestro adorno ganó el premio principal. Plus para siempre, el marco «Estrella del gran árbol» y las emociones de Tu ya son vuestros: elegid una emoción cada uno.',
    'fr': 'Votre décoration a gagné le grand prix. Plus pour toujours, le cadre « Étoile du grand sapin » et les émotions de Tu sont à vous : choisissez une émotion chacun.',
    'de': 'Euer Schmuck hat den Hauptpreis gewonnen. Plus für immer, der Rahmen „Stern des großen Baums“ und Tu-Emotionen gehören euch: Sucht euch jeder eine Emotion aus.',
  },
  'gt.forever.textNames': {
    'ru': '{names}, ваша игрушка выиграла главный приз. Плюс навсегда, рамка «Звезда главной ёлки» и эмоции Ту уже ваши: выберите эмоцию каждому.',
    'en': '{names}, your ornament won the main prize. Plus forever, the “Star of the big tree” frame and Tu emotions are yours: pick an emotion each.',
    'pt': '{names}, seu enfeite ganhou o prêmio principal. Plus para sempre, a moldura “Estrela da grande árvore” e as emoções do Tu já são de vocês: cada um escolhe uma emoção.',
    'it': '{names}, il vostro addobbo ha vinto il premio principale. Plus per sempre, la cornice “Stella del grande albero” e le emozioni di Tu sono vostre: scegliete un’emozione a testa.',
    'es': '{names}, vuestro adorno ganó el premio principal. Plus para siempre, el marco «Estrella del gran árbol» y las emociones de Tu ya son vuestros: elegid una emoción cada uno.',
    'fr': '{names}, votre décoration a gagné le grand prix. Plus pour toujours, le cadre « Étoile du grand sapin » et les émotions de Tu sont à vous : choisissez une émotion chacun.',
    'de': '{names}, euer Schmuck hat den Hauptpreis gewonnen. Plus für immer, der Rahmen „Stern des großen Baums“ und Tu-Emotionen gehören euch: Sucht euch jeder eine Emotion aus.',
  },
  'gt.month.text': {
    'ru': 'Ваша игрушка выиграла месяц Togetherly+ для вас обоих и эмоции Ту: выберите эмоцию каждому. Плюс откроется в приложении за пару минут.',
    'en': 'Your ornament won a month of Togetherly+ for both of you and Tu emotions: pick one each. Plus opens in the app within a couple of minutes.',
    'pt': 'Seu enfeite ganhou um mês de Togetherly+ para os dois e emoções do Tu: cada um escolhe uma. O Plus abre no app em poucos minutos.',
    'it': 'Il vostro addobbo ha vinto un mese di Togetherly+ per entrambi e le emozioni di Tu: sceglietene una a testa. Plus si attiva nell’app in un paio di minuti.',
    'es': 'Vuestro adorno ganó un mes de Togetherly+ para los dos y emociones de Tu: elegid una cada uno. Plus se activa en la app en un par de minutos.',
    'fr': 'Votre décoration a gagné un mois de Togetherly+ pour vous deux et des émotions de Tu : choisissez-en une chacun. Plus s’ouvre dans l’appli d’ici quelques minutes.',
    'de': 'Euer Schmuck hat einen Monat Togetherly+ für euch beide und Tu-Emotionen gewonnen: Sucht euch jeder eine aus. Plus öffnet sich in der App in ein paar Minuten.',
  },
  'gt.month.textNames': {
    'ru': '{names}, ваша игрушка выиграла месяц Togetherly+ для вас обоих и эмоции Ту: выберите эмоцию каждому. Плюс откроется в приложении за пару минут.',
    'en': '{names}, your ornament won a month of Togetherly+ for both of you and Tu emotions: pick one each. Plus opens in the app within a couple of minutes.',
    'pt': '{names}, seu enfeite ganhou um mês de Togetherly+ para os dois e emoções do Tu: cada um escolhe uma. O Plus abre no app em poucos minutos.',
    'it': '{names}, il vostro addobbo ha vinto un mese di Togetherly+ per entrambi e le emozioni di Tu: sceglietene una a testa. Plus si attiva nell’app in un paio di minuti.',
    'es': '{names}, vuestro adorno ganó un mes de Togetherly+ para los dos y emociones de Tu: elegid una cada uno. Plus se activa en la app en un par de minutos.',
    'fr': '{names}, votre décoration a gagné un mois de Togetherly+ pour vous deux et des émotions de Tu : choisissez-en une chacun. Plus s’ouvre dans l’appli d’ici quelques minutes.',
    'de': '{names}, euer Schmuck hat einen Monat Togetherly+ für euch beide und Tu-Emotionen gewonnen: Sucht euch jeder eine aus. Plus öffnet sich in der App in ein paar Minuten.',
  },
  'gt.week.text': {
    'ru': 'Ваша игрушка выиграла неделю Togetherly+ для вас обоих и эмоции Ту: выберите эмоцию каждому. Плюс откроется в приложении за пару минут.',
    'en': 'Your ornament won a week of Togetherly+ for both of you and Tu emotions: pick one each. Plus opens in the app within a couple of minutes.',
    'pt': 'Seu enfeite ganhou uma semana de Togetherly+ para os dois e emoções do Tu: cada um escolhe uma. O Plus abre no app em poucos minutos.',
    'it': 'Il vostro addobbo ha vinto una settimana di Togetherly+ per entrambi e le emozioni di Tu: sceglietene una a testa. Plus si attiva nell’app in un paio di minuti.',
    'es': 'Vuestro adorno ganó una semana de Togetherly+ para los dos y emociones de Tu: elegid una cada uno. Plus se activa en la app en un par de minutos.',
    'fr': 'Votre décoration a gagné une semaine de Togetherly+ pour vous deux et des émotions de Tu : choisissez-en une chacun. Plus s’ouvre dans l’appli d’ici quelques minutes.',
    'de': 'Euer Schmuck hat eine Woche Togetherly+ für euch beide und Tu-Emotionen gewonnen: Sucht euch jeder eine aus. Plus öffnet sich in der App in ein paar Minuten.',
  },
  'gt.week.textNames': {
    'ru': '{names}, ваша игрушка выиграла неделю Togetherly+ для вас обоих и эмоции Ту: выберите эмоцию каждому. Плюс откроется в приложении за пару минут.',
    'en': '{names}, your ornament won a week of Togetherly+ for both of you and Tu emotions: pick one each. Plus opens in the app within a couple of minutes.',
    'pt': '{names}, seu enfeite ganhou uma semana de Togetherly+ para os dois e emoções do Tu: cada um escolhe uma. O Plus abre no app em poucos minutos.',
    'it': '{names}, il vostro addobbo ha vinto una settimana di Togetherly+ per entrambi e le emozioni di Tu: sceglietene una a testa. Plus si attiva nell’app in un paio di minuti.',
    'es': '{names}, vuestro adorno ganó una semana de Togetherly+ para los dos y emociones de Tu: elegid una cada uno. Plus se activa en la app en un par de minutos.',
    'fr': '{names}, votre décoration a gagné une semaine de Togetherly+ pour vous deux et des émotions de Tu : choisissez-en une chacun. Plus s’ouvre dans l’appli d’ici quelques minutes.',
    'de': '{names}, euer Schmuck hat eine Woche Togetherly+ für euch beide und Tu-Emotionen gewonnen: Sucht euch jeder eine aus. Plus öffnet sich in der App in ein paar Minuten.',
  },
  'gt.pickEmotions': {'ru': 'Выбрать эмоции', 'en': 'Pick emotions', 'pt': 'Escolher emoções', 'it': 'Scegli le emozioni', 'es': 'Elegir emociones', 'fr': 'Choisir les émotions', 'de': 'Emotionen wählen'},
  'gt.done': {'ru': 'Готово', 'en': 'Done', 'pt': 'Pronto', 'it': 'Fatto', 'es': 'Listo', 'fr': 'C’est fait', 'de': 'Fertig'},
  'gt.emoTitle': {'ru': 'Эмоция Ту для каждого', 'en': 'A Tu emotion for each', 'pt': 'Uma emoção do Tu para cada um', 'it': 'Un’emozione di Tu a testa', 'es': 'Una emoción de Tu para cada uno', 'fr': 'Une émotion de Tu pour chacun', 'de': 'Eine Tu-Emotion für jeden'},
  'gt.emoText': {
    'ru': 'Каждый выбирает одну, две разные. Обе будут у вас обоих. Выбрать можно до 26 декабря, потом выберет ёлка.',
    'en': 'Each of you picks one, two different ones. Both of you get both. Pick until December 26, then the tree picks.',
    'pt': 'Cada um escolhe uma, duas diferentes. Os dois ficam com as duas. Dá para escolher até 26 de dezembro, depois a árvore escolhe.',
    'it': 'Ognuno ne sceglie una, due diverse. Le avrete entrambi tutte e due. Si sceglie fino al 26 dicembre, poi sceglie l’albero.',
    'es': 'Cada uno elige una, dos distintas. Los dos tendréis las dos. Se puede elegir hasta el 26 de diciembre; luego elige el árbol.',
    'fr': 'Chacun en choisit une, deux différentes. Vous aurez tous les deux les deux. Choix possible jusqu’au 26 décembre, ensuite le sapin choisit.',
    'de': 'Jeder wählt eine, zwei verschiedene. Ihr bekommt beide beide. Wählen könnt ihr bis zum 26. Dezember, danach wählt der Baum.',
  },
  'gt.emoMine': {'ru': 'Ваша', 'en': 'Yours', 'pt': 'Sua', 'it': 'Tua', 'es': 'Tuya', 'fr': 'La vôtre', 'de': 'Deine'},
  'gt.emoPartner': {'ru': 'Партнёр', 'en': 'Partner', 'pt': 'Parceiro', 'it': 'Partner', 'es': 'Pareja', 'fr': 'Partenaire', 'de': 'Partner'},
  'gt.emoTaken': {'ru': 'Эту уже выбрал партнёр', 'en': 'Your partner already picked this one', 'pt': 'Essa o parceiro já escolheu', 'it': 'Questa l’ha già scelta il partner', 'es': 'Esta ya la eligió tu pareja', 'fr': 'Votre partenaire l’a déjà choisie', 'de': 'Die hat dein Partner schon gewählt'},
  'gt.emoSoon': {'ru': 'Через пару минут эмоции появятся в выборе настроения', 'en': 'The emotions show up in the mood picker in a couple of minutes', 'pt': 'Em poucos minutos as emoções aparecem na escolha de humor', 'it': 'Tra un paio di minuti le emozioni compaiono nella scelta dell’umore', 'es': 'En un par de minutos las emociones aparecen al elegir el ánimo', 'fr': 'Dans quelques minutes, les émotions apparaissent dans le choix d’humeur', 'de': 'In ein paar Minuten tauchen die Emotionen bei der Stimmungswahl auf'},
  'gt.err': {'ru': 'Не получилось. Попробуйте ещё раз.', 'en': 'Something went wrong. Try again.', 'pt': 'Não deu certo. Tente de novo.', 'it': 'Non è andata. Riprova.', 'es': 'No ha salido. Inténtalo de nuevo.', 'fr': 'Ça n’a pas marché. Réessayez.', 'de': 'Hat nicht geklappt. Versuch es noch einmal.'},
  'gt.tooLate': {'ru': 'Неделя выбора закончилась, эмоцию выбрала ёлка', 'en': 'The week to pick is over, the tree picked for you', 'pt': 'A semana de escolha acabou, a árvore escolheu', 'it': 'La settimana per scegliere è finita, ha scelto l’albero', 'es': 'La semana para elegir terminó; eligió el árbol', 'fr': 'La semaine de choix est finie, le sapin a choisi', 'de': 'Die Woche zum Wählen ist vorbei, der Baum hat gewählt'},
};
