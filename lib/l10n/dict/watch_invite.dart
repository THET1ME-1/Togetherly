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
};
