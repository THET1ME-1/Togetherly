// Подписи разделов на главном экране настроек (29.11.2026). Раньше все пункты
// лежали одним свитком, теперь каждый раздел — строка с итогом, а пункты на
// своём экране. Украинский и китайский — в `../uk/settings_hub.dart` и
// `../zh/settings_hub.dart`; полноту сверяет
// test/l10n/settings_hub_strings_test.dart.

const Map<String, Map<String, String>> settingsHubStrings = {
  'set.lookHint': {'ru': 'Тема, иконка, язык', 'en': 'Theme, icon, language', 'pt': 'Tema, ícone, idioma', 'it': 'Tema, icona, lingua', 'es': 'Tema, icono, idioma', 'fr': 'Thème, icône, langue', 'de': 'Design, Symbol, Sprache'},
  'set.lookHintNoIcon': {'ru': 'Тема и язык', 'en': 'Theme and language', 'pt': 'Tema e idioma', 'it': 'Tema e lingua', 'es': 'Tema e idioma', 'fr': 'Thème et langue', 'de': 'Design und Sprache'},
  'set.homeHint': {'ru': 'Кнопка действия, вкладки и блоки', 'en': 'Action button, tabs and blocks', 'pt': 'Botão de ação, abas e blocos', 'it': 'Pulsante azione, schede e blocchi', 'es': 'Botón de acción, pestañas y bloques', 'fr': 'Bouton d’action, onglets et blocs', 'de': 'Aktionstaste, Tabs und Blöcke'},
  'set.calendarTitle': {'ru': 'Календарь телефона', 'en': 'Phone calendar', 'pt': 'Calendário do celular', 'it': 'Calendario del telefono', 'es': 'Calendario del móvil', 'fr': 'Calendrier du téléphone', 'de': 'Handykalender'},
  'set.calendarOff': {'ru': 'Добавлять наши даты в календарь', 'en': 'Add our dates to your calendar', 'pt': 'Adicionar nossas datas ao calendário', 'it': 'Aggiungi le nostre date al calendario', 'es': 'Añadir nuestras fechas al calendario', 'fr': 'Ajouter nos dates au calendrier', 'de': 'Unsere Daten in den Kalender eintragen'},
  'set.dataHint': {'ru': 'Архив, память телефона, конфиденциальность', 'en': 'Archive, phone storage, privacy', 'pt': 'Arquivo, armazenamento, privacidade', 'it': 'Archivio, memoria, privacy', 'es': 'Archivo, almacenamiento, privacidad', 'fr': 'Archive, stockage, confidentialité', 'de': 'Archiv, Speicher, Datenschutz'},
  'set.aboutHint': {'ru': 'Поддержка, канал, условия', 'en': 'Support, channel, terms', 'pt': 'Suporte, canal, termos', 'it': 'Assistenza, canale, termini', 'es': 'Soporte, canal, términos', 'fr': 'Assistance, chaîne, conditions', 'de': 'Support, Kanal, Bedingungen'},
  'set.motionTitle': {'ru': 'Анимации', 'en': 'Animations', 'pt': 'Animações', 'it': 'Animazioni', 'es': 'Animaciones', 'fr': 'Animations', 'de': 'Animationen'},
  'set.motionHint': {'ru': 'Выключите, если приложение тормозит', 'en': 'Turn off if the app feels slow', 'pt': 'Desative se o app estiver lento', 'it': 'Disattiva se l’app è lenta', 'es': 'Desactívalas si la app va lenta', 'fr': 'Désactivez-les si l’app rame', 'de': 'Ausschalten, wenn die App ruckelt'},
  // Часовой пояс в настройках приложения (12.12.2026).
  'set.tzTitle': {'ru': 'Часовой пояс', 'en': 'Time zone', 'pt': 'Fuso horário', 'it': 'Fuso orario', 'es': 'Zona horaria', 'fr': 'Fuseau horaire', 'de': 'Zeitzone'},
  'set.tzAuto': {'ru': 'Как на телефоне', 'en': 'Same as phone', 'pt': 'Igual ao celular', 'it': 'Come sul telefono', 'es': 'Como en el móvil', 'fr': 'Comme sur le téléphone', 'de': 'Wie auf dem Handy'},
  'set.tzHint': {'ru': 'По этому поясу партнёр видит ваше время, и по нему приходят напоминания', 'en': 'Your partner sees your time in this zone, and reminders follow it too', 'pt': 'Seu par vê sua hora neste fuso, e os lembretes também seguem ele', 'it': 'Il partner vede la tua ora in questo fuso, e i promemoria lo seguono', 'es': 'Tu pareja ve tu hora en esta zona, y los recordatorios también la siguen', 'fr': 'Ton partenaire voit ton heure dans ce fuseau, et les rappels le suivent aussi', 'de': 'Dein Partner sieht deine Uhrzeit in dieser Zone, und Erinnerungen richten sich danach'},
  'set.tzSearch': {'ru': 'Город или пояс', 'en': 'City or zone', 'pt': 'Cidade ou fuso', 'it': 'Città o fuso', 'es': 'Ciudad o zona', 'fr': 'Ville ou fuseau', 'de': 'Stadt oder Zone'},
  'set.tzNothing': {'ru': 'Ничего не нашлось', 'en': 'Nothing found', 'pt': 'Nada encontrado', 'it': 'Nessun risultato', 'es': 'No hay resultados', 'fr': 'Aucun résultat', 'de': 'Nichts gefunden'},
  'set.accountHint': {'ru': 'Почта, вход, пароль', 'en': 'Email, sign-in, password', 'pt': 'E-mail, login, senha', 'it': 'Email, accesso, password', 'es': 'Correo, acceso, contraseña', 'fr': 'E-mail, connexion, mot de passe', 'de': 'E-Mail, Anmeldung, Passwort'},
};
