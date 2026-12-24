// «Гадание» вне своей страницы: блок на главной, вкладка у сундука, ошибки
// (24.12.2026). Тексты самой страницы переведены в мастерской
// (`togetherly-badges-hand/fortune/game/lang`). Украинский и китайский — в
// `../uk/fortune.dart` и `../zh/fortune.dart`; полноту сверяет
// test/l10n/fortune_strings_test.dart.

const Map<String, Map<String, String>> fortuneStrings = {
  'ft.title': {'ru': 'Гадание', 'en': 'Fortune', 'pt': 'Cartas', 'it': 'Carte', 'es': 'Cartas', 'fr': 'Tirage', 'de': 'Karten'},
  'ft.waitsNamed': {'ru': '{name} ждёт твою карту', 'en': '{name} is waiting for your card', 'pt': '{name} espera a sua carta', 'it': '{name} aspetta la tua carta', 'es': '{name} espera tu carta', 'fr': '{name} attend ta carte', 'de': '{name} wartet auf deine Karte'},
  'ft.waits': {'ru': 'Партнёр ждёт твою карту', 'en': 'Your partner is waiting for your card', 'pt': 'Seu par espera a sua carta', 'it': 'La tua metà aspetta la tua carta', 'es': 'Tu pareja espera tu carta', 'fr': 'Ta moitié attend ta carte', 'de': 'Dein Schatz wartet auf deine Karte'},
  'ft.about': {'ru': 'Задайте вопрос шару и вытяните карты вдвоём', 'en': 'Ask the orb and draw cards together', 'pt': 'Perguntem à bola e tirem as cartas a dois', 'it': 'Chiedete alla sfera e pescate le carte in due', 'es': 'Preguntad a la bola y sacad las cartas juntos', 'fr': 'Interrogez la boule et tirez les cartes à deux', 'de': 'Fragt die Kugel und zieht zu zweit Karten'},
  'ft.draw': {'ru': 'Вытянуть карту', 'en': 'Draw a card', 'pt': 'Tirar uma carta', 'it': 'Pesca una carta', 'es': 'Sacar una carta', 'fr': 'Tirer une carte', 'de': 'Karte ziehen'},
  'ft.free': {'ru': 'Сегодня бесплатно', 'en': 'Free today', 'pt': 'Grátis hoje', 'it': 'Oggi gratis', 'es': 'Gratis hoy', 'fr': 'Gratuit aujourd’hui', 'de': 'Heute gratis'},
  'ft.start': {'ru': 'Погадать', 'en': 'Read the cards', 'pt': 'Tirar as cartas', 'it': 'Leggi le carte', 'es': 'Echar las cartas', 'fr': 'Tirer les cartes', 'de': 'Karten legen'},
  'ft.failed': {'ru': 'Гадание не загрузилось. Проверь интернет и попробуй ещё раз', 'en': 'The cards didn’t load. Check your internet and try again', 'pt': 'As cartas não carregaram. Verifique a internet e tente de novo', 'it': 'Le carte non si sono caricate. Controlla la connessione e riprova', 'es': 'Las cartas no se cargaron. Revisa tu internet e inténtalo otra vez', 'fr': 'Les cartes n’ont pas chargé. Vérifie ta connexion et réessaie', 'de': 'Die Karten haben nicht geladen. Prüf dein Internet und versuch es noch mal'},
  'ft.photoFailed': {'ru': 'Фото не загрузилось, попробуй ещё раз', 'en': 'The photo didn’t upload, try again', 'pt': 'A foto não foi enviada, tente de novo', 'it': 'La foto non si è caricata, riprova', 'es': 'La foto no se subió, inténtalo otra vez', 'fr': 'La photo n’a pas été envoyée, réessaie', 'de': 'Das Foto wurde nicht hochgeladen, versuch es noch mal'},
};
