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
  // Окно перед отправкой.
  'ca.ofCount': {'ru': '{index} из {count}', 'en': '{index} of {count}', 'pt': '{index} de {count}', 'it': '{index} di {count}', 'es': '{index} de {count}', 'fr': '{index} sur {count}', 'de': '{index} von {count}'},
  'ca.close': {'ru': 'Закрыть', 'en': 'Close', 'pt': 'Fechar', 'it': 'Chiudi', 'es': 'Cerrar', 'fr': 'Fermer', 'de': 'Schließen'},
  'ca.crop': {'ru': 'Обрезать', 'en': 'Crop', 'pt': 'Recortar', 'it': 'Ritaglia', 'es': 'Recortar', 'fr': 'Recadrer', 'de': 'Zuschneiden'},
  'ca.draw': {'ru': 'Рисовать', 'en': 'Draw', 'pt': 'Desenhar', 'it': 'Disegna', 'es': 'Dibujar', 'fr': 'Dessiner', 'de': 'Zeichnen'},
  'ca.remove': {'ru': 'Убрать', 'en': 'Remove', 'pt': 'Remover', 'it': 'Rimuovi', 'es': 'Quitar', 'fr': 'Retirer', 'de': 'Entfernen'},
  'ca.addMore': {'ru': 'Добавить ещё', 'en': 'Add more', 'pt': 'Adicionar mais', 'it': 'Aggiungi altro', 'es': 'Añadir más', 'fr': 'Ajouter encore', 'de': 'Mehr hinzufügen'},
  'ca.reorderHint': {'ru': 'Удержи миниатюру и перетащи — поменяется порядок в альбоме', 'en': 'Hold a thumbnail and drag to change the album order', 'pt': 'Segure uma miniatura e arraste para mudar a ordem do álbum', 'it': 'Tieni premuta una miniatura e trascinala per cambiare l’ordine', 'es': 'Mantén una miniatura y arrástrala para cambiar el orden del álbum', 'fr': 'Maintiens une miniature et fais-la glisser pour changer l’ordre', 'de': 'Vorschaubild halten und ziehen, um die Reihenfolge zu ändern'},
  'ca.sharp': {'ru': 'Чётко', 'en': 'Sharp', 'pt': 'Nítido', 'it': 'Nitido', 'es': 'Nítido', 'fr': 'Net', 'de': 'Scharf'},
  'ca.economy': {'ru': 'Экономно', 'en': 'Data saver', 'pt': 'Econômico', 'it': 'Risparmio', 'es': 'Ahorro', 'fr': 'Économe', 'de': 'Sparsam'},
  'ca.album': {'ru': 'Альбомом', 'en': 'As album', 'pt': 'Em álbum', 'it': 'In album', 'es': 'En álbum', 'fr': 'En album', 'de': 'Als Album'},
  'ca.spoiler': {'ru': 'Спрятать', 'en': 'Hide', 'pt': 'Ocultar', 'it': 'Nascondi', 'es': 'Ocultar', 'fr': 'Masquer', 'de': 'Verbergen'},
  'ca.qualitySharpBody': {'ru': 'Качество: чётко. Фото до 2560 точек, видео 1080p, около {size} на всё. «Экономно» — 1280 точек и 720p. Оригинал без сжатия — через «Файл».', 'en': 'Quality: sharp. Photos up to 2560 px, video 1080p, about {size} in total. Data saver is 1280 px and 720p. Originals without compression go through File.', 'pt': 'Qualidade: nítida. Fotos até 2560 px, vídeo 1080p, cerca de {size} no total. Econômico: 1280 px e 720p. Original sem compressão vai por Arquivo.', 'it': 'Qualità: nitida. Foto fino a 2560 px, video 1080p, circa {size} in tutto. Risparmio: 1280 px e 720p. L’originale senza compressione va tramite File.', 'es': 'Calidad: nítida. Fotos hasta 2560 px, vídeo 1080p, unos {size} en total. Ahorro: 1280 px y 720p. El original sin comprimir va por Archivo.', 'fr': 'Qualité : nette. Photos jusqu’à 2560 px, vidéo 1080p, environ {size} au total. Économe : 1280 px et 720p. L’original sans compression passe par Fichier.', 'de': 'Qualität: scharf. Fotos bis 2560 px, Video 1080p, insgesamt etwa {size}. Sparsam: 1280 px und 720p. Original ohne Komprimierung über Datei.'},
  'ca.qualityEconomyBody': {'ru': 'Качество: экономно. Фото до 1280 точек, видео 720p, около {size} на всё. «Чётко» — 2560 точек и 1080p.', 'en': 'Quality: data saver. Photos up to 1280 px, video 720p, about {size} in total. Sharp is 2560 px and 1080p.', 'pt': 'Qualidade: econômica. Fotos até 1280 px, vídeo 720p, cerca de {size} no total. Nítido: 2560 px e 1080p.', 'it': 'Qualità: risparmio. Foto fino a 1280 px, video 720p, circa {size} in tutto. Nitido: 2560 px e 1080p.', 'es': 'Calidad: ahorro. Fotos hasta 1280 px, vídeo 720p, unos {size} en total. Nítido: 2560 px y 1080p.', 'fr': 'Qualité : économe. Photos jusqu’à 1280 px, vidéo 720p, environ {size} au total. Net : 2560 px et 1080p.', 'de': 'Qualität: sparsam. Fotos bis 1280 px, Video 720p, insgesamt etwa {size}. Scharf: 2560 px und 1080p.'},
  'ca.caption': {'ru': 'Подпись…', 'en': 'Caption…', 'pt': 'Legenda…', 'it': 'Didascalia…', 'es': 'Pie de foto…', 'fr': 'Légende…', 'de': 'Bildunterschrift…'},
  'ca.captionAlbum': {'ru': 'Подпись к альбому…', 'en': 'Album caption…', 'pt': 'Legenda do álbum…', 'it': 'Didascalia dell’album…', 'es': 'Pie del álbum…', 'fr': 'Légende de l’album…', 'de': 'Albumunterschrift…'},
  'ca.send': {'ru': 'Отправить', 'en': 'Send', 'pt': 'Enviar', 'it': 'Invia', 'es': 'Enviar', 'fr': 'Envoyer', 'de': 'Senden'},
  'ca.undo': {'ru': 'Отменить шаг', 'en': 'Undo', 'pt': 'Desfazer', 'it': 'Annulla', 'es': 'Deshacer', 'fr': 'Annuler', 'de': 'Rückgängig'},
  'ca.done': {'ru': 'Готово', 'en': 'Done', 'pt': 'Pronto', 'it': 'Fatto', 'es': 'Listo', 'fr': 'Terminé', 'de': 'Fertig'},
  // Камера и пределы.
  'ca.shootPhoto': {'ru': 'Фото', 'en': 'Photo', 'pt': 'Foto', 'it': 'Foto', 'es': 'Foto', 'fr': 'Photo', 'de': 'Foto'},
  'ca.shootPhotoSub': {'ru': 'Один кадр', 'en': 'One shot', 'pt': 'Uma foto', 'it': 'Uno scatto', 'es': 'Una foto', 'fr': 'Une prise', 'de': 'Ein Bild'},
  'ca.shootVideo': {'ru': 'Видео', 'en': 'Video', 'pt': 'Vídeo', 'it': 'Video', 'es': 'Vídeo', 'fr': 'Vidéo', 'de': 'Video'},
  'ca.shootVideoSub': {'ru': 'Со звуком', 'en': 'With sound', 'pt': 'Com som', 'it': 'Con audio', 'es': 'Con sonido', 'fr': 'Avec le son', 'de': 'Mit Ton'},
  'ca.videoTooLong': {'ru': 'Видео длиннее {min} минут не отправить, остальное готово', 'en': 'Videos over {min} minutes can’t be sent, the rest is ready', 'pt': 'Vídeos com mais de {min} minutos não podem ser enviados, o resto está pronto', 'it': 'I video oltre {min} minuti non si possono inviare, il resto è pronto', 'es': 'Los vídeos de más de {min} minutos no se pueden enviar, el resto está listo', 'fr': 'Les vidéos de plus de {min} minutes ne peuvent pas être envoyées, le reste est prêt', 'de': 'Videos über {min} Minuten lassen sich nicht senden, der Rest ist bereit'},
  // Песня, аудио, файл.
  'ca.listenFull': {'ru': 'Слушать полностью', 'en': 'Listen in full', 'pt': 'Ouvir completa', 'it': 'Ascolta per intero', 'es': 'Escuchar completa', 'fr': 'Écouter en entier', 'de': 'Ganz anhören'},
  'ca.play': {'ru': 'Слушать', 'en': 'Play', 'pt': 'Ouvir', 'it': 'Ascolta', 'es': 'Escuchar', 'fr': 'Écouter', 'de': 'Abspielen'},
  'ca.pause': {'ru': 'Пауза', 'en': 'Pause', 'pt': 'Pausar', 'it': 'Pausa', 'es': 'Pausa', 'fr': 'Pause', 'de': 'Pause'},
  'ca.fileNoApp': {'ru': 'Нечем открыть такой файл — сохрани его и открой из «Файлов»', 'en': 'No app can open this file — save it and open it from Files', 'pt': 'Nenhum app abre este arquivo — salve e abra pelo gerenciador de arquivos', 'it': 'Nessuna app apre questo file: salvalo e aprilo da File', 'es': 'Ninguna app abre este archivo: guárdalo y ábrelo desde Archivos', 'fr': 'Aucune app n’ouvre ce fichier : enregistre-le et ouvre-le depuis Fichiers', 'de': 'Keine App öffnet diese Datei – speichere sie und öffne sie in „Dateien“'},
  'ca.fileFailed': {'ru': 'Файл не скачался, попробуй ещё раз', 'en': 'The file didn’t download, try again', 'pt': 'O arquivo não baixou, tente de novo', 'it': 'Il file non si è scaricato, riprova', 'es': 'El archivo no se descargó, inténtalo otra vez', 'fr': 'Le fichier ne s’est pas téléchargé, réessaie', 'de': 'Die Datei wurde nicht geladen, versuch es noch mal'},
  'ca.fileTooBig': {'ru': 'Файлы больше {mb} МБ не отправить', 'en': 'Files over {mb} MB can’t be sent', 'pt': 'Arquivos acima de {mb} MB não podem ser enviados', 'it': 'I file oltre {mb} MB non si possono inviare', 'es': 'Los archivos de más de {mb} MB no se pueden enviar', 'fr': 'Les fichiers de plus de {mb} Mo ne peuvent pas être envoyés', 'de': 'Dateien über {mb} MB lassen sich nicht senden'},
  // Поиск песни.
  'ca.songHint': {'ru': 'Песня или исполнитель', 'en': 'Song or artist', 'pt': 'Música ou artista', 'it': 'Brano o artista', 'es': 'Canción o artista', 'fr': 'Titre ou artiste', 'de': 'Song oder Künstler'},
  'ca.songEmpty': {'ru': 'Найди песню по названию или исполнителю', 'en': 'Find a song by title or artist', 'pt': 'Encontre uma música pelo nome ou artista', 'it': 'Trova un brano per titolo o artista', 'es': 'Busca una canción por título o artista', 'fr': 'Trouve un titre par son nom ou son artiste', 'de': 'Finde einen Song nach Titel oder Künstler'},
  'ca.songNothing': {'ru': 'Ничего не нашлось', 'en': 'Nothing found', 'pt': 'Nada encontrado', 'it': 'Nessun risultato', 'es': 'No se encontró nada', 'fr': 'Rien trouvé', 'de': 'Nichts gefunden'},
  // Альбом в ленте.
  'ca.tapToShow': {'ru': 'Коснись, чтобы открыть', 'en': 'Tap to reveal', 'pt': 'Toque para ver', 'it': 'Tocca per vedere', 'es': 'Toca para ver', 'fr': 'Touche pour voir', 'de': 'Tippen zum Anzeigen'},
  'ca.cancelSend': {'ru': 'Отменить отправку', 'en': 'Cancel sending', 'pt': 'Cancelar envio', 'it': 'Annulla invio', 'es': 'Cancelar envío', 'fr': 'Annuler l’envoi', 'de': 'Senden abbrechen'},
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
