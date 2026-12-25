/* Строки комнаты, добавленные планом «удобнее всех» (TOG-123…130).
 *
 * Общий словарь (`../i18n.js`) держит все страницы раздела; здесь только то,
 * что нужно комнате, — ключ сразу на девяти языках, и пропуск виден глазами.
 * Полноту сверяет tests/room-words.test.js.
 */
window.RoomWords = (() => {
  'use strict';

  const WORDS = {
    invite: {
      ru: 'Позвать', en: 'Invite', pt: 'Chamar', uk: 'Покликати', zh: '邀请',
      de: 'Einladen', fr: 'Inviter', es: 'Invitar', it: 'Invita',
    },
    duck: {
      ru: 'Тише, когда говорите', en: 'Quieter while you talk', pt: 'Baixar quando vocês falam',
      uk: 'Тихіше, коли говорите', zh: '说话时调低视频', de: 'Leiser, wenn ihr redet',
      fr: 'Moins fort quand vous parlez', es: 'Bajar cuando habláis', it: 'Più basso quando parlate',
    },
    holdPeer: {
      ru: '{name}: видео догружается', en: '{name}: video is loading', pt: '{name}: o vídeo está carregando',
      uk: '{name}: відео довантажується', zh: '{name}：视频加载中', de: '{name}: Video lädt noch',
      fr: '{name} : la vidéo charge', es: '{name}: el vídeo está cargando', it: '{name}: il video sta caricando',
    },
    holdMe: {
      ru: 'Видео догружается, партнёр ждёт', en: 'Loading, your partner is waiting',
      pt: 'Carregando, seu par está esperando', uk: 'Відео довантажується, партнер чекає', zh: '加载中，对方在等你',
      de: 'Video lädt, drüben wird gewartet', fr: 'Chargement, on t’attend',
      es: 'Cargando, tu pareja te espera', it: 'Caricamento, il partner ti aspetta',
    },
    holdSkip: {
      ru: 'Смотреть дальше', en: 'Keep playing', pt: 'Continuar', uk: 'Дивитися далі', zh: '继续播放',
      de: 'Weiterschauen', fr: 'Continuer', es: 'Seguir viendo', it: 'Continua',
    },
    partner: {
      ru: 'Партнёр', en: 'Partner', pt: 'Seu par', uk: 'Партнер', zh: '对方',
      de: 'Drüben', fr: 'Partenaire', es: 'Tu pareja', it: 'Partner',
    },
    react: { ru: 'Реакция', en: 'Reaction', pt: 'Reação', uk: 'Реакція', zh: '表情', de: 'Reaktion', fr: 'Réaction', es: 'Reacción', it: 'Reazione' },
    mood_laugh: { ru: 'Смешно', en: 'Funny', pt: 'Engraçado', uk: 'Смішно', zh: '好笑', de: 'Lustig', fr: 'Drôle', es: 'Qué risa', it: 'Divertente' },
    mood_love: { ru: 'Люблю', en: 'Love it', pt: 'Amei', uk: 'Люблю', zh: '喜欢', de: 'Liebe ich', fr: 'J’adore', es: 'Me encanta', it: 'Lo adoro' },
    mood_kiss: { ru: 'Целую', en: 'Kiss', pt: 'Beijo', uk: 'Цілую', zh: '亲亲', de: 'Kuss', fr: 'Bisou', es: 'Beso', it: 'Bacio' },
    mood_surprise: { ru: 'Вот это да', en: 'Wow', pt: 'Uau', uk: 'Оце так', zh: '哇', de: 'Wow', fr: 'Waouh', es: 'Guau', it: 'Wow' },
    mood_fear: { ru: 'Страшно', en: 'Scary', pt: 'Que medo', uk: 'Страшно', zh: '好怕', de: 'Gruselig', fr: 'Ça fait peur', es: 'Qué miedo', it: 'Che paura' },
    mood_very_sad: { ru: 'Плачу', en: 'Crying', pt: 'Chorando', uk: 'Плачу', zh: '哭了', de: 'Ich weine', fr: 'Je pleure', es: 'Lloro', it: 'Piango' },
    finished: { ru: 'Досмотрели', en: 'That’s the end', pt: 'Terminamos', uk: 'Додивилися', zh: '看完了', de: 'Zu Ende geschaut', fr: 'C’est fini', es: 'Lo terminamos', it: 'Finito' },
    save: { ru: 'Сохранить в воспоминания', en: 'Save to memories', pt: 'Salvar nas memórias', uk: 'Зберегти у спогади', zh: '保存到回忆', de: 'In Erinnerungen speichern', fr: 'Ajouter aux souvenirs', es: 'Guardar en recuerdos', it: 'Salva nei ricordi' },
    saved: { ru: 'Сохранено в воспоминаниях', en: 'Saved to memories', pt: 'Salvo nas memórias', uk: 'Збережено у спогадах', zh: '已保存到回忆', de: 'In Erinnerungen gespeichert', fr: 'Ajouté aux souvenirs', es: 'Guardado en recuerdos', it: 'Salvato nei ricordi' },
    saveFailed: { ru: 'Не сохранилось, проверьте связь', en: 'Couldn’t save, check your connection', pt: 'Não foi salvo, verifique a conexão', uk: 'Не збереглося, перевірте зв’язок', zh: '未保存，请检查网络', de: 'Nicht gespeichert, prüfe die Verbindung', fr: 'Non enregistré, vérifie ta connexion', es: 'No se guardó, revisa la conexión', it: 'Non salvato, controlla la connessione' },
    bothFelt: { ru: 'Здесь вы чувствовали одно и то же', en: 'You felt the same here', pt: 'Aqui vocês sentiram o mesmo', uk: 'Тут ви відчували те саме', zh: '这些时刻你们感受一样', de: 'Hier habt ihr dasselbe gefühlt', fr: 'Ici, vous avez ressenti la même chose', es: 'Aquí sentisteis lo mismo', it: 'Qui avete provato lo stesso' },
    queue: { ru: 'Очередь', en: 'Queue', pt: 'Fila', uk: 'Черга', zh: '队列', de: 'Warteschlange', fr: 'File', es: 'Cola', it: 'Coda' },
    queueEmpty: { ru: 'Накидайте ссылок, и видео пойдут одно за другим', en: 'Drop in some links and they’ll play one after another', pt: 'Cole links e os vídeos tocam em sequência', uk: 'Накидайте посилань, і відео підуть одне за одним', zh: '多加几个链接，视频会依次播放', de: 'Fügt Links hinzu, die Videos laufen nacheinander', fr: 'Ajoutez des liens, les vidéos s’enchaîneront', es: 'Añadid enlaces y los vídeos irán uno tras otro', it: 'Aggiungete dei link e i video partiranno in fila' },
    queueLink: { ru: 'Ссылка или сразу несколько', en: 'One link or several', pt: 'Um link ou vários', uk: 'Посилання або одразу кілька', zh: '一个或多个链接', de: 'Ein Link oder mehrere', fr: 'Un lien ou plusieurs', es: 'Un enlace o varios', it: 'Un link o più di uno' },
    queueAdd: { ru: 'Добавить в очередь', en: 'Add to queue', pt: 'Adicionar à fila', uk: 'Додати до черги', zh: '加入队列', de: 'Zur Warteschlange hinzufügen', fr: 'Ajouter à la file', es: 'Añadir a la cola', it: 'Aggiungi alla coda' },
    queueBad: { ru: 'Такую ссылку комната не откроет', en: 'The room can’t play this link', pt: 'A sala não abre este link', uk: 'Таке посилання кімната не відкриє', zh: '房间无法打开此链接', de: 'Diesen Link kann der Raum nicht öffnen', fr: 'Le salon ne peut pas ouvrir ce lien', es: 'La sala no abre este enlace', it: 'La stanza non apre questo link' },
    queueFull: { ru: 'В очереди помещается {n} видео', en: 'The queue holds {n} videos', pt: 'A fila comporta {n} vídeos', uk: 'У черзі вміщується {n} відео', zh: '队列最多 {n} 个视频', de: 'In die Warteschlange passen {n} Videos', fr: 'La file contient {n} vidéos au maximum', es: 'En la cola caben {n} vídeos', it: 'La coda contiene {n} video' },
    queueFailed: { ru: 'Очередь не сохранилась, проверьте связь', en: 'The queue wasn’t saved, check your connection', pt: 'A fila não foi salva, verifique a conexão', uk: 'Черга не збереглася, перевірте зв’язок', zh: '队列未保存，请检查网络', de: 'Warteschlange nicht gespeichert, prüfe die Verbindung', fr: 'File non enregistrée, vérifie ta connexion', es: 'La cola no se guardó, revisa la conexión', it: 'Coda non salvata, controlla la connessione' },
    queueMove: { ru: 'Переставить', en: 'Reorder', pt: 'Reordenar', uk: 'Переставити', zh: '调整顺序', de: 'Verschieben', fr: 'Déplacer', es: 'Reordenar', it: 'Riordina' },
    queueDrop: { ru: 'Убрать из очереди', en: 'Remove from queue', pt: 'Tirar da fila', uk: 'Прибрати з черги', zh: '移出队列', de: 'Aus der Warteschlange entfernen', fr: 'Retirer de la file', es: 'Quitar de la cola', it: 'Togli dalla coda' },
    nextIn: { ru: 'Дальше через {n}: {title}', en: 'Next in {n}: {title}', pt: 'Próximo em {n}: {title}', uk: 'Далі через {n}: {title}', zh: '{n} 秒后播放：{title}', de: 'Weiter in {n}: {title}', fr: 'Suite dans {n} : {title}', es: 'Siguiente en {n}: {title}', it: 'Prossimo tra {n}: {title}' },
    cancel: { ru: 'Не надо', en: 'Cancel', pt: 'Cancelar', uk: 'Не треба', zh: '取消', de: 'Abbrechen', fr: 'Annuler', es: 'Cancelar', it: 'Annulla' },
    now: { ru: 'Сейчас', en: 'Play now', pt: 'Agora', uk: 'Зараз', zh: '立即播放', de: 'Jetzt', fr: 'Maintenant', es: 'Ahora', it: 'Adesso' },
    nextSoon: { ru: 'Дальше через {n}', en: 'Next in {n}', pt: 'Próximo em {n}', uk: 'Далі через {n}', zh: '{n} 秒后播放下一个', de: 'Weiter in {n}', fr: 'Suite dans {n}', es: 'Siguiente en {n}', it: 'Prossimo tra {n}' },
    nextUp: { ru: 'Дальше из вашего списка', en: 'Next on your list', pt: 'Próximo da lista', uk: 'Далі з вашого списку', zh: '清单里的下一部', de: 'Als Nächstes auf eurer Liste', fr: 'Ensuite dans votre liste', es: 'Siguiente de vuestra lista', it: 'Il prossimo della lista' },
    close: { ru: 'Закрыть', en: 'Close', pt: 'Fechar', uk: 'Закрити', zh: '关闭', de: 'Schließen', fr: 'Fermer', es: 'Cerrar', it: 'Chiudi' },
    otherVideo: {
      ru: 'Партнёр смотрит другое видео', en: 'Your partner is watching something else',
      pt: 'Seu par está vendo outro vídeo', uk: 'Партнер дивиться інше відео', zh: '对方正在看别的视频',
      de: 'Drüben läuft gerade ein anderes Video', fr: 'Ton partenaire regarde autre chose',
      es: 'Tu pareja está viendo otra cosa', it: 'Il tuo partner sta guardando altro',
    },
    switchVideo: {
      ru: 'Включить моё', en: 'Play mine', pt: 'Ver o meu', uk: 'Увімкнути моє', zh: '播放我的',
      de: 'Meins starten', fr: 'Lancer la mienne', es: 'Poner el mío', it: 'Metti il mio',
    },
    keepVideo: {
      ru: 'Смотреть это', en: 'Keep watching', pt: 'Continuar este', uk: 'Дивитися це', zh: '继续看',
      de: 'Weiterschauen', fr: 'Garder celle-ci', es: 'Seguir con este', it: 'Resta su questo',
    },
  };

  const t = (key, vars) => {
    const row = WORDS[key] || {};
    let text = row[window.I18N.lang] || row.en || key;
    for (const k of Object.keys(vars || {})) text = text.split('{' + k + '}').join(String(vars[k]));
    return text;
  };

  /** Проставить строки разметке: `data-word` — текст, `data-word-aria` — подпись. */
  const mount = () => {
    document.querySelectorAll('[data-word]').forEach((el) => { el.textContent = t(el.dataset.word); });
    document.querySelectorAll('[data-word-aria]').forEach((el) => { el.setAttribute('aria-label', t(el.dataset.wordAria)); });
  };

  return { t, mount, WORDS };
})();
