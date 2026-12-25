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
