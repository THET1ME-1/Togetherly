// Зов в комнату совместного просмотра (TOG-123): лист «Поделиться →
// Togetherly», зов партнёра, ответы на «Позвать». Украинский и китайский — в
// `../uk/watch_invite.dart` и `../zh/watch_invite.dart`. Полноту сверяет
// test/l10n/watch_invite_strings_test.dart. Имя партнёра не склоняем.

const Map<String, Map<String, String>> watchInviteStrings = {
  'wi.title': {'ru': 'Посмотреть вместе?', 'en': 'Watch together?', 'pt': 'Assistir juntos?', 'it': 'Guardarlo insieme?', 'es': '¿Verlo juntos?', 'fr': 'Regarder ensemble ?', 'de': 'Zusammen schauen?'},
  'wi.call': {'ru': 'Позвать и включить', 'en': 'Invite and play', 'pt': 'Chamar e assistir', 'it': 'Invita e guarda', 'es': 'Invitar y ver', 'fr': 'Inviter et lancer', 'de': 'Einladen und starten'},
  'wi.wish': {'ru': 'Сохранить в «{list}»', 'en': 'Save to “{list}”', 'pt': 'Salvar em “{list}”', 'it': 'Salva in «{list}»', 'es': 'Guardar en «{list}»', 'fr': 'Ajouter à « {list} »', 'de': 'In „{list}“ speichern'},
  'wi.invites': {'ru': '{name} зовёт смотреть вместе', 'en': '{name} invites you to watch together', 'pt': '{name} te chama para assistir juntos', 'it': '{name} ti invita a guardare insieme', 'es': '{name} te invita a ver algo juntos', 'fr': '{name} t’invite à regarder ensemble', 'de': '{name} möchte mit dir schauen'},
  'wi.open': {'ru': 'Комната уже открыта', 'en': 'The room is open', 'pt': 'A sala já está aberta', 'it': 'La stanza è aperta', 'es': 'La sala está abierta', 'fr': 'Le salon est ouvert', 'de': 'Der Raum ist offen'},
  'wi.join': {'ru': 'Смотреть', 'en': 'Join', 'pt': 'Assistir', 'it': 'Guarda', 'es': 'Ver', 'fr': 'Rejoindre', 'de': 'Mitschauen'},
  'wi.sent': {'ru': 'Приглашение отправлено', 'en': 'Invitation sent', 'pt': 'Convite enviado', 'it': 'Invito inviato', 'es': 'Invitación enviada', 'fr': 'Invitation envoyée', 'de': 'Einladung gesendet'},
  'wi.soon': {'ru': 'Приглашение уже отправлено, подождите немного', 'en': 'Already invited, give it a moment', 'pt': 'O convite já foi enviado, espere um pouco', 'it': 'Invito già inviato, aspetta un momento', 'es': 'Ya enviaste la invitación, espera un poco', 'fr': 'Invitation déjà envoyée, patiente un peu', 'de': 'Schon eingeladen, warte einen Moment'},
  'wi.failed': {'ru': 'Приглашение не отправилось, проверьте связь', 'en': 'Couldn’t send the invitation, check your connection', 'pt': 'O convite não foi enviado, verifique a conexão', 'it': 'Invito non inviato, controlla la connessione', 'es': 'No se pudo enviar la invitación, revisa la conexión', 'fr': 'Invitation non envoyée, vérifie ta connexion', 'de': 'Einladung nicht gesendet, prüfe die Verbindung'},
  // «Что посмотрим» и «Продолжить» (TOG-126), вечер кино (TOG-129).
  'wl.plan': {'ru': 'Что посмотрим', 'en': 'Watchlist', 'pt': 'Para assistir', 'it': 'Da vedere', 'es': 'Para ver', 'fr': 'À regarder', 'de': 'Merkliste'},
  'wl.add': {'ru': 'Добавить', 'en': 'Add', 'pt': 'Adicionar', 'it': 'Aggiungi', 'es': 'Añadir', 'fr': 'Ajouter', 'de': 'Hinzufügen'},
  'wl.link': {'ru': 'Ссылка на видео', 'en': 'Video link', 'pt': 'Link do vídeo', 'it': 'Link del video', 'es': 'Enlace del vídeo', 'fr': 'Lien de la vidéo', 'de': 'Link zum Video'},
  'wl.bad': {'ru': 'Такую ссылку комната не откроет', 'en': 'The room can’t play this link', 'pt': 'A sala não abre este link', 'it': 'La stanza non apre questo link', 'es': 'La sala no abre este enlace', 'fr': 'Le salon ne peut pas ouvrir ce lien', 'de': 'Diesen Link kann der Raum nicht öffnen'},
  'wl.later': {'ru': 'Посмотреть потом', 'en': 'Watch later', 'pt': 'Ver depois', 'it': 'Guarda più tardi', 'es': 'Ver más tarde', 'fr': 'Regarder plus tard', 'de': 'Später ansehen'},
  'wl.added': {'ru': 'Добавлено в «Что посмотрим»', 'en': 'Added to your watchlist', 'pt': 'Adicionado à lista', 'it': 'Aggiunto alla lista', 'es': 'Añadido a la lista', 'fr': 'Ajouté à votre liste', 'de': 'Zur Merkliste hinzugefügt'},
  'wl.failed': {'ru': 'Не получилось, проверьте связь', 'en': 'That didn’t work, check your connection', 'pt': 'Não deu certo, verifique a conexão', 'it': 'Non ha funzionato, controlla la connessione', 'es': 'No se pudo, revisa la conexión', 'fr': 'Échec, vérifie ta connexion', 'de': 'Das hat nicht geklappt, prüfe die Verbindung'},
  'wl.resume': {'ru': 'Продолжить', 'en': 'Continue', 'pt': 'Continuar', 'it': 'Continua', 'es': 'Continuar', 'fr': 'Continuer', 'de': 'Weiterschauen'},
  'wl.evening': {'ru': 'Назначить вечер', 'en': 'Plan a movie night', 'pt': 'Marcar a noite', 'it': 'Fissa la serata', 'es': 'Fijar la noche', 'fr': 'Planifier la soirée', 'de': 'Filmabend planen'},
  'wl.eveningTitle': {'ru': 'Кино: {title}', 'en': 'Movie: {title}', 'pt': 'Filme: {title}', 'it': 'Film: {title}', 'es': 'Cine: {title}', 'fr': 'Film : {title}', 'de': 'Film: {title}'},
  'wl.remove': {'ru': 'Убрать из списка', 'en': 'Remove from list', 'pt': 'Tirar da lista', 'it': 'Togli dalla lista', 'es': 'Quitar de la lista', 'fr': 'Retirer de la liste', 'de': 'Von der Liste entfernen'},
  'wl.together': {'ru': 'Смотрели вместе', 'en': 'Watched together', 'pt': 'Assistimos juntos', 'it': 'Visto insieme', 'es': 'Lo vimos juntos', 'fr': 'Regardé ensemble', 'de': 'Zusammen geschaut'},
  'wl.playFilm': {'ru': 'Играть', 'en': 'Play', 'pt': 'Reproduzir', 'it': 'Riproduci', 'es': 'Reproducir', 'fr': 'Lecture', 'de': 'Abspielen'},
  'wl.pauseFilm': {'ru': 'Пауза', 'en': 'Pause', 'pt': 'Pausar', 'it': 'Pausa', 'es': 'Pausa', 'fr': 'Pause', 'de': 'Pause'},
  'wl.linkHint': {'ru': 'Можно сразу несколько', 'en': 'Several at once is fine', 'pt': 'Pode colar vários de uma vez', 'it': 'Anche più di uno insieme', 'es': 'Pueden ser varios a la vez', 'fr': 'Plusieurs à la fois, c’est possible', 'de': 'Auch mehrere auf einmal'},
  'wl.all': {'ru': 'Порядок', 'en': 'Reorder', 'pt': 'Ordem', 'it': 'Ordine', 'es': 'Orden', 'fr': 'Ordre', 'de': 'Reihenfolge'},
  'wl.playAll': {'ru': 'Включить по порядку', 'en': 'Play in order', 'pt': 'Tocar em ordem', 'it': 'Riproduci in ordine', 'es': 'Reproducir en orden', 'fr': 'Lire dans l’ordre', 'de': 'Der Reihe nach abspielen'},
  'wl.empty': {'ru': 'Накидайте ссылок, и видео пойдут одно за другим', 'en': 'Drop in some links and they’ll play one after another', 'pt': 'Colem links e os vídeos tocam em sequência', 'it': 'Aggiungete dei link e i video partiranno in fila', 'es': 'Añadid enlaces y los vídeos irán uno tras otro', 'fr': 'Ajoutez des liens, les vidéos s’enchaîneront', 'de': 'Fügt Links hinzu, die Videos laufen nacheinander'},
};
