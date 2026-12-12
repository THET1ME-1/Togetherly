// Скрепка в чате и новое поле ввода (12.12.2026, макет
// https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K). Украинский и китайский —
// в `../uk/chat_attach.dart` и `../zh/chat_attach.dart`; полноту сверяет
// test/l10n/chat_attach_strings_test.dart.

const Map<String, Map<String, String>> chatAttachStrings = {
  'ca.attach': {'ru': 'Прикрепить', 'en': 'Attach', 'pt': 'Anexar', 'it': 'Allega', 'es': 'Adjuntar', 'fr': 'Joindre', 'de': 'Anhängen'},
  'ca.memory': {'ru': 'Воспоминание', 'en': 'Memory', 'pt': 'Memória', 'it': 'Ricordo', 'es': 'Recuerdo', 'fr': 'Souvenir', 'de': 'Erinnerung'},
  // Лист скрепки.
  'ca.seesNow': {'ru': '{name} увидит сразу', 'en': '{name} will see it right away', 'pt': '{name} vai ver na hora', 'it': '{name} lo vedrà subito', 'es': '{name} lo verá al momento', 'fr': '{name} le verra tout de suite', 'de': '{name} sieht es sofort'},
  'ca.photos': {'ru': 'Фото и видео', 'en': 'Photos & videos', 'pt': 'Fotos e vídeos', 'it': 'Foto e video', 'es': 'Fotos y vídeos', 'fr': 'Photos et vidéos', 'de': 'Fotos und Videos'},
  'ca.photosSub': {'ru': 'До 10 за раз, альбомом', 'en': 'Up to 10 at once, as an album', 'pt': 'Até 10 de uma vez, em álbum', 'it': 'Fino a 10 insieme, in album', 'es': 'Hasta 10 a la vez, en álbum', 'fr': 'Jusqu’à 10 d’un coup, en album', 'de': 'Bis zu 10 auf einmal, als Album'},
  'ca.camera': {'ru': 'Камера', 'en': 'Camera', 'pt': 'Câmera', 'it': 'Fotocamera', 'es': 'Cámara', 'fr': 'Appareil photo', 'de': 'Kamera'},
  'ca.cameraSub': {'ru': 'Снять и отправить', 'en': 'Shoot and send', 'pt': 'Tirar e enviar', 'it': 'Scatta e invia', 'es': 'Hacer y enviar', 'fr': 'Prendre et envoyer', 'de': 'Aufnehmen und senden'},
  'ca.file': {'ru': 'Файл', 'en': 'File', 'pt': 'Arquivo', 'it': 'File', 'es': 'Archivo', 'fr': 'Fichier', 'de': 'Datei'},
  'ca.place': {'ru': 'Место', 'en': 'Place', 'pt': 'Local', 'it': 'Luogo', 'es': 'Lugar', 'fr': 'Lieu', 'de': 'Ort'},
  'ca.song': {'ru': 'Песня', 'en': 'Song', 'pt': 'Música', 'it': 'Canzone', 'es': 'Canción', 'fr': 'Chanson', 'de': 'Song'},
  'ca.micHint': {'ru': 'Голосовое и кружок — как раньше, удержанием круглой кнопки справа', 'en': 'Voice and video notes work as before: hold the round button on the right', 'pt': 'Áudio e vídeo redondo como antes: segure o botão redondo à direita', 'it': 'Vocali e video tondi come prima: tieni premuto il pulsante tondo a destra', 'es': 'Notas de voz y vídeo como antes: mantén pulsado el botón redondo a la derecha', 'fr': 'Vocaux et vidéos ronds comme avant : maintiens le bouton rond à droite', 'de': 'Sprach- und Videonachrichten wie bisher: runden Knopf rechts gedrückt halten'},
  // Заглушки текста сообщения для старых сборок и пушей.
  'ca.fbPhoto': {'ru': 'Фото', 'en': 'Photo', 'pt': 'Foto', 'it': 'Foto', 'es': 'Foto', 'fr': 'Photo', 'de': 'Foto'},
  'ca.fbAlbum': {'ru': 'Альбом · {count}', 'en': 'Album · {count}', 'pt': 'Álbum · {count}', 'it': 'Album · {count}', 'es': 'Álbum · {count}', 'fr': 'Album · {count}', 'de': 'Album · {count}'},
  'ca.fbVideo': {'ru': 'Видео', 'en': 'Video', 'pt': 'Vídeo', 'it': 'Video', 'es': 'Vídeo', 'fr': 'Vidéo', 'de': 'Video'},
  'ca.fbFile': {'ru': 'Файл: {name}', 'en': 'File: {name}', 'pt': 'Arquivo: {name}', 'it': 'File: {name}', 'es': 'Archivo: {name}', 'fr': 'Fichier : {name}', 'de': 'Datei: {name}'},
  'ca.fbAudio': {'ru': 'Аудио: {name}', 'en': 'Audio: {name}', 'pt': 'Áudio: {name}', 'it': 'Audio: {name}', 'es': 'Audio: {name}', 'fr': 'Audio : {name}', 'de': 'Audio: {name}'},
  'ca.fbSong': {'ru': 'Песня: {title}', 'en': 'Song: {title}', 'pt': 'Música: {title}', 'it': 'Canzone: {title}', 'es': 'Canción: {title}', 'fr': 'Chanson : {title}', 'de': 'Song: {title}'},
  'ca.fbPlace': {'ru': 'Место: {title}', 'en': 'Place: {title}', 'pt': 'Local: {title}', 'it': 'Luogo: {title}', 'es': 'Lugar: {title}', 'fr': 'Lieu : {title}', 'de': 'Ort: {title}'},
  'ca.fbPlaceBare': {'ru': 'Место', 'en': 'Place', 'pt': 'Local', 'it': 'Luogo', 'es': 'Lugar', 'fr': 'Lieu', 'de': 'Ort'},
  'ca.fbLive': {'ru': 'Делюсь, где я', 'en': 'Sharing where I am', 'pt': 'Compartilhando onde estou', 'it': 'Condivido dove sono', 'es': 'Comparto dónde estoy', 'fr': 'Je partage où je suis', 'de': 'Teile, wo ich bin'},
};
