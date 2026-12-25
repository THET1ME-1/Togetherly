/* Комната совместного просмотра.
 *
 * Сервер ничего не хранит: комната — это канал в Centrifugo, который живёт,
 * пока в нём есть люди. Ссылка на видео и переписка существуют только в
 * открытых вкладках.
 *
 * Синхронизация: тот, кто трогает плеер, шлёт в канал своё состояние
 * (играет/пауза + секунда). Остальные подтягиваются, если разошлись больше
 * чем на полторы секунды — иначе дёрганье от каждого мелкого расхождения.
 *
 * Канал, вход, звонок и подстройку под клавиатуру комната берёт у
 * `../pair.js` (`TgPair`) — они общие с совместной лентой (`/watch/reels/`).
 */
(() => {
  'use strict';

  // Метки приложения в адресе: `nb=1` — комната открыта нативным окном во
  // весь экран (iPhone, 12.10.2026: встроенный браузер терял там касания у
  // каждого четвёртого), `b` — номер сборки. По ним делится замер касаний, а
  // окну нужен отступ под вырез экрана — см. `.native-window` в room.css.
  const NATIVE_WINDOW = /[?&]nb=1\b/.test(location.search);
  const APP_BUILD = Number((location.search.match(/[?&]b=(\d{1,6})\b/) || [])[1] || 0);
  if (NATIVE_WINDOW) document.documentElement.classList.add('native-window');

  const DRIFT = 1.5;          // допустимое расхождение, секунды
  const MISS = 10;            // дальше этого от цели перемотка считается промахом, секунды
  const HAND_MS = 1500;       // событие плеера считается ручным, если касание было не раньше
  const HEARTBEAT = 3000;     // как часто ведущий шлёт своё время

  const $ = (sel) => document.querySelector(sel);
  const state = {
    room: '', me: '',
    player: null, kind: '', applying: false, aimAt: null, touchedAt: 0, lead: false, actedAt: 0, lastSent: 0, viewers: 1,
    lastLink: '',
    // Что показывать пришедшему позже: ссылка, переписка этой вкладки и
    // отложенная команда для плеера, который ещё грузится.
    url: '', log: [], synced: false, pending: null, joinedAt: 0,
    // Ролик из адреса комнаты (?src=): включаем его, как только канал ожил.
    wanted: '',
    // Вошли по зову партнёра (?join=1): ролик и секунда — его.
    joining: false,
    // Сколько людей в комнате, канал уже сказал. До ответа `viewers` — догадка.
    counted: false,
    // Партнёр ответил, что у него пусто: ждать ролик не от кого.
    nothing: false,
    // Партнёр был в комнате хотя раз: просмотр общий.
    wasTogether: false,
    // Партнёр, передавший нам состояние, уже смотрит свой ролик.
    roomBusy: false,
    // Как подписывать свои сообщения. Приложение присылает имя (?name=), у
    // гостя из браузера его нет — он остаётся «Гостем».
    name: '',
    // Файл с диска: сам он никуда не уходит, партнёру достаётся только имя,
    // чтобы он открыл у себя такой же.
    file: null,
    // VK и Rutube не отвечают на вопросы, а сами рассказывают о себе
    // событиями: последнее услышанное держим здесь.
    remote: { time: 0, playing: false, ready: false },
  };

  /** Канал пары (`TgPair.enter`): есть, когда сервер пустил. */
  let ch = null;
  const subscribed = () => !!(ch && ch.subscribed());
  const LOG_LIMIT = 60;

  const PLATFORMS = [
    ['YouTube', '#FF0033', 'M8 5.5v13l11-6.5z'],
    ['VK', '#0077FF', 'M4 7h3c.4 3.6 2 5.6 3.2 5.9V7h2.8v4.3c1.2-.1 2.4-1.5 2.8-4.3H19c-.3 2.2-1.4 3.9-2.4 4.6 1 .6 2.3 2 2.9 4.4h-3c-.5-1.6-1.6-2.9-3-3v3H10C6.7 16 4.6 12.4 4 7z'],
    ['Rutube', 'currentColor', 'M5 6h9.5c2.2 0 3.5 1.2 3.5 3s-1.3 3-3.5 3H12l4 6h-3l-3.6-6H8v6H5V6zm3 2.4v2.2h6c.7 0 1.1-.4 1.1-1.1S14.7 8.4 14 8.4H8z'],
    ['Vimeo', '#17D5FF', 'M20 8.8c-.1 2-1.5 4.7-4.2 8.2-2.8 3.6-5.2 5.4-7.1 5.4-1.2 0-2.2-1.1-3-3.3l-1.6-6C3.5 10.9 3 9.8 2.4 9.8c-.1 0-.6.3-1.4.9L0 9.6c1-.9 2-1.8 3-2.7 1.3-1.2 2.3-1.8 3-1.8 1.6-.2 2.6 1 3 3.4.4 2.7.7 4.3.9 5 .5 2.3 1 3.4 1.6 3.4.5 0 1.2-.7 2.1-2.2.9-1.4 1.4-2.5 1.5-3.3.1-1-.3-1.5-1.4-1.5-.5 0-1 .1-1.5.3.9-3.1 2.7-4.6 5.3-4.5 1.9.1 2.8 1.4 2.7 3.8z'],
  ];

  function drawPlatforms(el, size) {
    if (!el) return;
    el.innerHTML = PLATFORMS.map(([name, color, path]) =>
      `<span class="chip"><svg viewBox="0 0 24 24" width="${size}" height="${size}" ` +
      `aria-hidden="true"><path d="${path}" fill="${color}"/></svg>${name}</span>`
    ).join('');
  }

  // ── комната ───────────────────────────────────────────────────────────────

  const roomFromHash = TgPair.roomFromHash;
  const storedAuth = TgPair.storedAuth;
  const inAppWebView = TgPair.inApp;

  // ── источники видео ───────────────────────────────────────────────────────

  /** Достаёт из введённого настоящий адрес: первый и без соседей.
   *
   *  В поле уже лежит ссылка (приложение кладёт её параметром `?src=`), и
   *  вставка добавляется к ней, а не заменяет: в историю за 12–13 августа
   *  легло 49 включений вида `<ссылка> <та же ссылка>`, `<ютуб><ivi>` и
   *  `hhttps://…`. Человек при этом смотрит прежний ролик и думает, что кнопка
   *  сломана. Само поле теперь выделяется при нажатии, но выпущенные сборки
   *  открывают комнату с прежним адресом, поэтому чистим и здесь. */
  function cleanLink(raw) {
    let s = String(raw == null ? '' : raw).trim();
    if (!s) return '';
    // Лишняя буква перед схемой — палец задел клавишу мимо поля.
    s = s.replace(/(^|\s)[a-z](https?:\/\/)/i, '$1$2');
    const at = s.search(/https?:\/\//i);
    // Схемы нет вовсе. Мобильные браузеры её давно не показывают, поэтому из
    // адресной строки копируется «youtu.be/xxx» — `new URL()` такое не берёт, и
    // включение молча срывалось («ссылку вставляем, а видео не включается»,
    // 24.08.2026). Дописываем схему сами, если в строке есть что-то похожее на
    // домен; обычный текст остаётся текстом и честно получает отказ.
    if (at < 0) {
      const bare = s.match(/(^|\s)((?:[a-z0-9-]+\.)+[a-z]{2,}(?:[/?#][^\s]*)?)/i);
      return bare ? 'https://' + bare[2] : s;
    }
    let one = s.slice(at).split(/\s/)[0];
    // Вторая ссылка прилипла без пробела: режем по её схеме.
    const more = one.slice(1).search(/https?:\/\//i);
    if (more >= 0) one = one.slice(0, more + 1);
    return one;
  }

  /** Разбирает ссылку в описание источника или null, если площадка чужая. */
  function parseSource(raw) {
    let url;
    try {
      url = new URL(cleanLink(raw));
    } catch (_) {
      return null;
    }
    const host = url.hostname.replace(/^www\./, '');

    if (host === 'youtu.be') {
      return { kind: 'youtube', id: url.pathname.slice(1) };
    }
    if (host.endsWith('youtube.com')) {
      const v = url.searchParams.get('v');
      if (v) return { kind: 'youtube', id: v };
      const m = url.pathname.match(/\/(embed|shorts|live)\/([^/?]+)/);
      if (m) return { kind: 'youtube', id: m[2] };
    }
    if (host.endsWith('vimeo.com')) {
      const m = url.pathname.match(/\/(\d+)/);
      if (m) return { kind: 'vimeo', id: m[1] };
    }
    if (host.endsWith('vk.com') || host.endsWith('vk.ru') || host.endsWith('vkvideo.ru')) {
      // vk.com/video-123_456 либо ?z=video-123_456
      const m = (url.pathname + url.search).match(/video(-?\d+)_(\d+)/);
      if (m) return { kind: 'vk', id: m[1] + '_' + m[2] };
    }
    if (host.endsWith('rutube.ru')) {
      // Шортсы играют тем же встроенным плеером, что и обычные ролики, а путь
      // у них свой — раньше в комнату их было не поставить.
      // Ролик «доступ по ссылке» (/video/private/<номер>/?p=<ключ>) — так
      // выкладывают мультфильмы и фильмы; без ключа плеер его не покажет,
      // а без этой ветки комната отказывала ссылке целиком (письмо Муны,
      // 12.12.2026). Ссылку на сам плеер (/play/embed/<номер>) тоже берём.
      const m = url.pathname.match(/\/(?:video\/private|video|shorts|play\/embed)\/([0-9a-f]+)/i);
      if (m) {
        const key = url.searchParams.get('p') || '';
        const src = { kind: 'rutube', id: m[1].toLowerCase() };
        if (/^[A-Za-z0-9_-]{1,128}$/.test(key)) src.key = key;
        return src;
      }
    }
    if (host.endsWith('disk.yandex.ru') || host.endsWith('disk.yandex.com') || host === 'yadi.sk') {
      // Диск отдаёт настоящую ссылку на файл через открытый API, поэтому
      // видео играет в нашем плеере и синхронизируется посекундно.
      return { kind: 'yadisk', id: url.href };
    }
    if (host.endsWith('dropbox.com')) {
      // dl=1 превращает страницу в сам файл.
      url.searchParams.delete('dl');
      url.searchParams.set('raw', '1');
      return { kind: 'video', id: url.href };
    }
    if (host === 'mega.nz' || host === 'mega.io') {
      const m = url.pathname.match(/\/(?:file|embed)\/([^/]+)/);
      if (m) return { kind: 'mega', id: m[1] + url.hash };
    }
    if (host === 'drive.google.com') {
      // Диск отдаёт только свой просмотрщик: файл он не выдаёт, а плеером
      // изнутри управлять нельзя — отсюда режим пульта ниже.
      const m = url.pathname.match(/\/file\/d\/([^/]+)/);
      if (m) return { kind: 'drive', id: m[1] };
    }
    // Прямая ссылка на файл: браузер играет её сам, поэтому синхронизация тут
    // такая же точная, как у своего файла с диска.
    if (/\.(mp4|m4v|webm|ogv|ogg|mov)$/i.test(url.pathname)) {
      return { kind: 'video', id: url.href };
    }
    return null;
  }

  /** Ссылка ведёт на папку Google Диска, а не на файл. */
  function isDriveFolder(raw) {
    try {
      const url = new URL(cleanLink(raw));
      return url.hostname.replace(/^www\./, '') === 'drive.google.com' &&
        /\/folders\//.test(url.pathname);
    } catch (_) {
      return false;
    }
  }

  function embedUrl(src) {
    switch (src.kind) {
      case 'youtube':
        return `https://www.youtube.com/embed/${src.id}?enablejsapi=1&rel=0&playsinline=1`;
      case 'vimeo':
        return `https://player.vimeo.com/video/${src.id}?api=1&playsinline=1`;
      case 'vk': {
        const [oid, id] = src.id.split('_');
        return `https://vk.com/video_ext.php?oid=${oid}&id=${id}&js_api=1`;
      }
      case 'rutube':
        return `https://rutube.ru/play/embed/${src.id}/` + (src.key ? `?p=${src.key}` : '');
      case 'drive':
        return `https://drive.google.com/file/d/${src.id}/preview`;
      case 'mega':
        return `https://mega.nz/embed/${src.id}`;
      default:
        return '';
    }
  }

  // ── плееры ────────────────────────────────────────────────────────────────
  //
  // У каждой площадки свой способ управления. Общий интерфейс: play, pause,
  // seek, time. Где площадка не отдаёт время (VK, Rutube), синхронизация идёт
  // «вслепую»: команды доходят, а положение подтягивается при старте.

  /** Свой файл и прямая ссылка играют в обычном <video>: полное управление,
   *  секунда в секунду. */
  function mountVideo(src, label) {
    const holder = $('#player');
    holder.innerHTML = '';
    const v = document.createElement('video');
    // Реферера здесь быть не должно (Яндекс отвечает 403), и его снимает
    // страничная мета в index.html. Вешать `referrerPolicy` на сам тег
    // бесполезно: у медиа-элементов такого атрибута нет, запрос всё равно
    // уходит с реферером — проверено, файл после этого не открывается.
    v.src = src;
    v.controls = true;
    v.playsInline = true;
    v.preload = 'metadata';
    v.className = 'player__video';
    // Прямая ссылка, которая не открылась (не видео, закрытый доступ, чужой
    // кодек): плеер стоит пустым, и без слова это выглядит поломкой кнопки.
    // Свой файл (blob:) сюда не относится — ссылки у него нет.
    if (!String(src).startsWith('blob:')) {
      v.addEventListener('error', () => setStatus(I18N.t('room.badLink'), true), { once: true });
    }
    holder.appendChild(v);

    state.kind = 'video';
    state.player = { video: v };
    setManual(false);
    applyVolume();
    volumeRefresh();

    // Руками ли тронули плеер: касание, клик или клавиша по нему самому.
    const byHand = () => Date.now() - state.touchedAt < HAND_MS;
    ['pointerdown', 'touchstart', 'keydown'].forEach((ev) =>
      v.addEventListener(ev, () => { state.touchedAt = Date.now(); }, { capture: true, passive: true }));
    // Человек сам повёл ползунок — прежняя цель комнаты ему больше не указ.
    v.addEventListener('seeking', () => { if (byHand()) state.aimAt = null; });

    const tell = (cmd) => {
      if (state.applying) return;
      // Команду комнаты плеер выполнил мимо: просили 30-ю секунду, а встал в
      // начале или в конце. Так ведёт себя телефон с файлом в несколько
      // гигабайт (обращение 189), и `seeked` у него приходит и через две
      // секунды, и через двадцать. Промахнувшийся плеер не рассылает своё
      // время вовсе, пока до цели не дошёл: прежний срок в десять секунд
      // истекал раньше опоздавшего `seeked`, и компьютер снова улетал в
      // начало. Пауза или «играть», нажатые руками на таком телефоне,
      // уходят без времени (`stay`): партнёр остаётся там, где стоит. Вести
      // комнату такой плеер не берётся — его время неверное.
      if (state.aimAt !== null && Math.abs(v.currentTime - state.aimAt) > DRIFT) {
        if (!byHand()) return;
        send(cmd, 0, { stay: true });
        return;
      }
      state.aimAt = null;
      leadHere();
      send(cmd, v.currentTime);
    };
    v.addEventListener('play', () => tell('play'));
    // Загрузка: `waiting` — кадров не хватает, `playing` — пошло дальше.
    v.addEventListener('waiting', () => { if (!v.paused) waiting.mine(true); });
    ['playing', 'pause', 'ended', 'error'].forEach((ev) => v.addEventListener(ev, () => waiting.mine(false)));
    v.addEventListener('ended', () => { void ended(); });
    v.addEventListener('pause', () => finish.paused());
    // Конец файла браузер тоже объявляет паузой. Своей волей её никто не
    // нажимал, а партнёр, получив её, улетал в конец фильма.
    v.addEventListener('pause', () => { if (!v.ended) tell('pause'); });
    // Из перемотки уходит только «играем». Браузер держит `paused`, пока
    // догружает кусок после прыжка, и прежнее `tell(v.paused ? …)` рассылало
    // партнёру ложную паузу — у обоих ролик замирал. Настоящую паузу шлёт
    // событие `pause`, оно никуда не делось.
    // Дошли куда просили — дальше перемотки снова свои, их надо рассылать.
    v.addEventListener('seeked', () => {
      if (state.aimAt === null) return;
      // Встать на ближайший ключевой кадр в паре секунд от цели — это доехал,
      // а не промах; промах — начало или конец файла.
      if (Math.abs(v.currentTime - state.aimAt) <= MISS) { state.aimAt = null; return; }
      // Промах виден и человеку у этого экрана: иначе он смотрит начало
      // фильма и не понимает, почему партнёр видит другое.
      setStatus(I18N.t('room.seekMissed'), true);
    });
    v.addEventListener('seeked', () => { if (!v.paused) tell('play'); });

    if (state.pending) {
      const p = state.pending;
      state.pending = null;
      v.addEventListener('loadedmetadata', () => apply(p.cmd, p.at), { once: true });
    }
    setStatus(label);
  }

  /** Партнёр включил свой файл: показываем, какой именно, и ждём такой же. */
  function askForFile(info) {
    const holder = $('#player');
    holder.innerHTML = '';
    const box = document.createElement('div');
    box.className = 'player__empty';
    const title = document.createElement('span');
    title.textContent = I18N.t('room.fileWanted', { name: info.name });
    const btn = document.createElement('button');
    btn.className = 'btn btn--light btn--compact';
    btn.textContent = I18N.t('room.fileChoose');
    btn.addEventListener('click', () => $('#file').click());
    box.appendChild(title);
    box.appendChild(btn);
    holder.appendChild(box);
    state.file = info;
    state.kind = '';
    setManual(false);
    volumeRefresh();
  }

  function openLocalFile(file) {
    const info = { name: file.name, size: file.size };
    mountVideo(URL.createObjectURL(file), I18N.t('room.filePlaying', { name: file.name }));
    state.url = '';
    state.file = info;
    send('file', 0, info);
    reportSource({ kind: 'file', id: file.name }, 'file://' + file.name);
  }

  /** Публичная ссылка Диска ведёт на страницу, а нам нужен сам файл: его адрес
   *  выдаёт открытый API Яндекса. Ссылка временная, поэтому каждый участник
   *  запрашивает её у себя. */
  function mountYaDisk(publicUrl) {
    setStatus(I18N.t('room.resolving'));
    const api = 'https://cloud-api.yandex.net/v1/disk/public/resources/download?public_key='
      + encodeURIComponent(publicUrl);
    fetch(api, { referrerPolicy: 'no-referrer' })
      .then((r) => r.json())
      .then((d) => {
        if (!d || !d.href) throw new Error('no href');
        state.url = publicUrl;
        mountVideo(d.href, I18N.t('room.playing', { name: labels.yadisk }));
        reportSource({ kind: 'yadisk', id: publicUrl }, publicUrl);
      })
      .catch(() => setStatus(I18N.t('room.badLink'), true));
  }

  function mountPlayer(src, url) {
    waiting.reset();
    finish.reset();
    upNext.stop();
    react.reset();
    if (src.kind === 'yadisk') {
      state.kind = 'yadisk';
      setManual(false);
      mountYaDisk(src.id);
      if (url) state.url = url;
      return;
    }
    if (src.kind === 'video') {
      mountVideo(src.id, I18N.t('room.playing', { name: I18N.t('room.fileSource') }));
      if (url) state.url = url;
      reportSource(src, url || src.id);
      return;
    }

    const holder = $('#player');
    holder.innerHTML = '';
    state.kind = src.kind;
    if (url) state.url = url;
    setManual(!!MANUAL[src.kind]);

    const frame = document.createElement('iframe');
    // Исключение из страничного `no-referrer`: ютуб на запрос без реферера
    // отвечает ошибкой 153 и не играет НИ ОДНОГО ролика (жалоба 1 августа —
    // «совершенно любое видео»). У iframe атрибут referrerpolicy работает и
    // перебивает мету, поэтому площадки снова видят, откуда пришёл человек, а
    // ссылки дисков в теге <video> остаются без реферера.
    frame.referrerPolicy = 'strict-origin-when-cross-origin';
    frame.src = embedUrl(src);
    frame.allow = 'autoplay; fullscreen; encrypted-media; picture-in-picture';
    frame.allowFullscreen = true;
    frame.id = 'frame';
    holder.appendChild(frame);

    if (src.kind === 'youtube') {
      whenYT((ready) => {
        // Пока ждали API, могли включить другой ролик — тогда кадр уже не наш.
        if (!frame.isConnected || state.kind !== 'youtube') return;
        if (!ready) {
          // API не доехал: командовать плеером нечем, зато ролик может играть.
          // Отдаём комнате пульт — смотреть по отсчёту всё равно можно.
          setManual(true);
          // Командовать некому — и громкостью тоже.
          state.player = null;
          volumeRefresh();
          // Чаще всего API не доехал потому, что ютуб не отвечает вовсе (в
          // России без VPN), и кадр под ним пустой. «Играет: YouTube» над
          // пустым кадром заставляло включать ролики по десятку подряд
          // (обращение 26.11.2026) — говорим, что ютуб молчит и что делать.
          setStatus(I18N.t('room.ytSilent'), true);
          return;
        }
        state.player = new YT.Player('frame', {
          events: {
            onReady: () => {
              applyVolume();
              volumeRefresh();
              // Позиция, доставшаяся от того, кто уже смотрит: применяем её,
              // как только плеер готов принимать команды.
              if (!state.pending) return;
              apply(state.pending.cmd, state.pending.at);
              state.pending = null;
            },
            onStateChange: (e) => {
              waiting.mine(e.data === YT.PlayerState.BUFFERING);
              if (e.data === YT.PlayerState.ENDED) void ended();
              if (e.data === YT.PlayerState.PAUSED) finish.paused();
              if (state.applying) return;
              if (e.data === YT.PlayerState.PLAYING) { leadHere(); send('play', ytTime()); }
              if (e.data === YT.PlayerState.PAUSED) { leadHere(); send('pause', ytTime()); }
            },
          },
        });
      });
    } else {
      state.player = { frame };
      state.remote = { time: 0, playing: false, ready: false };
      if (src.kind === 'vk') {
        // Плеер VK начинает слушать только после init.
        frame.addEventListener('load', () => talk({ method: 'init' }));
      }
      if (src.kind === 'vimeo') {
        // Vimeo рассказывает о себе только подписчикам, а подписку принимает
        // не раньше, чем поднимется сам. Ловить единственный момент готовности
        // ненадёжно, поэтому просим несколько раз: лишняя подписка безвредна.
        const subscribe = () => {
          ['ready', 'play', 'pause', 'playProgress', 'seeked', 'bufferstart', 'bufferend'].forEach((ev) => {
            talk(JSON.stringify({ method: 'addEventListener', value: ev }));
          });
        };
        frame.addEventListener('load', subscribe);
        [400, 1200, 2500, 4500].forEach((ms) => setTimeout(subscribe, ms));
      }
      // Отложенная команда сама применится, как только плеер отзовётся.
    }
    volumeRefresh();
    setStatus(I18N.t('room.playing', { name: labelOf(src.kind) }));
    reportSource(src, url || state.url);
  }

  // ── API ютуба ─────────────────────────────────────────────────────────────
  //
  // Скрипт `iframe_api` грузится по требованию, а не тегом в разметке. Пока он
  // стоял обычным `<script src>`, страница целиком зависела от доступности
  // ютуба: у операторов, которые его замедляют, запрос не отвечает и не рвётся,
  // разбор документа до конца не доходит, room.js не выполняется — и комната
  // открывается мёртвой. Снаружи это выглядит поломкой устройства: заголовок,
  // поля и кнопки на месте, но ни одно нажатие не работает, ссылку не включить,
  // в чат не написать (жалоба с айфона 18.08.2026; у партнёра на Android, где
  // ютуб отвечал, всё работало). Замер: при зависшем youtube.com `load` не
  // наступает и через 25 секунд.
  //
  // Теперь без ютуба живут и чат, и свои файлы, и остальные площадки, а сам он
  // нужен ровно там, где включают его ролик. Стережёт
  // tests/room-youtube-hang.test.js.
  const YT_WAIT = 12000;      // сколько ждём API, прежде чем счесть его недоступным
  let ytAsked = false;
  const ytQueue = [];

  function ytDone(ready) {
    const ok = ready && !!(window.YT && window.YT.Player);
    // Не доехал — следующая ссылка пробует заново, со своим сроком. Иначе
    // вторая ссылка после неудачи ждала бы вечно и висела на «Играет»,
    // а пара включает ролики как раз один за другим (обращение 26.11.2026).
    if (!ok) ytAsked = false;
    while (ytQueue.length) ytQueue.shift()(ok);
  }

  /** Зовёт `done(true)`, когда API ютуба готов, и `done(false)`, если он не
   *  доехал: ролик тогда просто играет без синхронизации, под пультом. */
  function whenYT(done) {
    if (window.YT && window.YT.Player) { done(true); return; }
    ytQueue.push(done);
    if (ytAsked) return;
    ytAsked = true;
    // API зовёт эту функцию сам, когда поднимется.
    const prev = window.onYouTubeIframeAPIReady;
    window.onYouTubeIframeAPIReady = () => {
      if (typeof prev === 'function') { try { prev(); } catch (_) { /* чужой обработчик */ } }
      ytDone(true);
    };
    const tag = document.createElement('script');
    tag.src = 'https://www.youtube.com/iframe_api';
    tag.async = true;
    tag.onerror = () => ytDone(false);
    document.head.appendChild(tag);
    // Ютуб чаще не отказывает, а молчит: без своего срока ждали бы вечно.
    setTimeout(() => ytDone(false), YT_WAIT);
  }

  const labels = {
    youtube: 'YouTube', vimeo: 'Vimeo', vk: 'VK Видео', rutube: 'Rutube',
    drive: 'Google Диск', mega: 'MEGA', yadisk: 'Яндекс Диск',
  };
  /** Плеер Google Диска команд не принимает вовсе — только ему нужен пульт. */
  const MANUAL = { drive: true, mega: true };
  const labelOf = (k) => labels[k] || k;

  const ytTime = () => {
    try {
      if (state.kind === 'video') return state.player.video.currentTime || 0;
      if (state.kind === 'vk' || state.kind === 'rutube' || state.kind === 'vimeo') {
        return state.remote.time || 0;
      }
      return state.player.getCurrentTime() || 0;
    } catch (_) { return 0; }
  };

  /** `stay` — команда без времени: выполнить паузу или «играть» там, где
   *  стоим. Её шлёт плеер, промахнувшийся с перемоткой (см. `tell`). */
  function apply(cmd, at, stay) {
    if (stay) at = ytTime();
    state.applying = true;
    try {
      if (state.kind === 'video' && state.player && state.player.video) {
        const v = state.player.video;
        if (Math.abs(v.currentTime - at) > DRIFT) {
          v.currentTime = at;
          // Куда нас послали: пока перемотка не дошла, свои события плеера
          // сверяются с этой точкой (см. `tell` в mountVideo).
          state.aimAt = at;
        }
        if (cmd === 'play') v.play().catch(() => {});
        if (cmd === 'pause') v.pause();
      } else if (state.kind === 'youtube' && state.player && state.player.seekTo) {
        const now = ytTime();
        if (Math.abs(now - at) > DRIFT) state.player.seekTo(at, true);
        if (cmd === 'play') state.player.playVideo();
        if (cmd === 'pause') state.player.pauseVideo();
      } else if (state.kind === 'vk' || state.kind === 'rutube') {
        if (!state.remote.ready) {
          // Плеер ещё не поздоровался: команду выполним, когда он ответит.
          state.pending = { cmd: cmd, at: at };
        } else if (state.kind === 'vk') {
          if (Math.abs(state.remote.time - at) > DRIFT) talk({ method: 'seek', time: at });
          talk({ method: cmd === 'play' ? 'play' : 'pause' });
          state.remote.playing = cmd === 'play';
          state.remote.time = at;
        } else {
          if (Math.abs(state.remote.time - at) > DRIFT) {
            talk(JSON.stringify({ type: 'player:setCurrentTime', data: { time: at } }));
          }
          talk(JSON.stringify({ type: 'player:' + cmd, data: {} }));
          state.remote.playing = cmd === 'play';
          state.remote.time = at;
        }
      } else if (state.kind === 'vimeo') {
        if (Math.abs(state.remote.time - at) > DRIFT) {
          talk(JSON.stringify({ method: 'setCurrentTime', value: at }));
        }
        talk(JSON.stringify({ method: cmd === 'play' ? 'play' : 'pause' }));
        state.remote.playing = cmd === 'play';
        state.remote.time = at;
      }
    } catch (_) { /* плеер ещё не готов — команда придёт со следующим тактом */ }
    // Пока флаг стоит, свои же события плеера в комнату не уходят. Прежние
    // 300 мс были короче буферизации после прыжка: `seeked` приходил уже с
    // опущенным флагом, и ответ улетал партнёру — начиналось эхо. Ставим с
    // запасом на догрузку куска.
    setTimeout(() => { state.applying = false; }, state.kind === 'video' ? 1500 : 2500);
  }

  /** Рассказывает приложению, что сейчас включили: комната живёт во встроенном
   *  браузере, и без этого приложение не знает, что писать в историю. В обычном
   *  браузере вызов просто ничего не делает. */
  function reportSource(src, url) {
    try {
      const bridge = window.flutter_inappwebview;
      if (!bridge || !bridge.callHandler) return;
      const info = { url: url || '', kind: src.kind || '', title: '', thumb: '' };
      if (src.kind === 'youtube') {
        info.thumb = 'https://img.youtube.com/vi/' + src.id + '/hqdefault.jpg';
        try { info.title = state.player.getVideoData().title || ''; } catch (_) { /* ещё грузится */ }
      }
      bridge.callHandler('watchSource', info);
    } catch (_) { /* приложения рядом нет */ }
  }

  // ── ждём, пока догрузится (TOG-130) ──────────────────────────────────────

  const waiting = RoomWaiting({
    pause: () => apply('pause', ytTime()),
    play: () => apply('play', ytTime()),
    playing: () => !MANUAL[state.kind] && isPlaying(),
    send: (on) => { if (state.viewers > 1 || !on) send('load', ytTime(), { on: on, name: state.name }); },
    show: (view) => {
      const box = $('#hold');
      // Ждущему одному человеку говорить не о чем: крутилку рисует плеер.
      const on = !!view && state.viewers > 1;
      box.hidden = !on;
      if (!on) return;
      box.classList.toggle('hold--me', view.who === 'me');
      $('#holdText').textContent = view.who === 'me'
        ? RoomWords.t('holdMe')
        : RoomWords.t('holdPeer', { name: view.name || RoomWords.t('partner') });
    },
  });

  // ── реакции и «Досмотрели» (TOG-126…128) ─────────────────────────────────

  const react = RoomReact({ time: () => ytTime(), send: (id, at) => send('react', at, { id: id }) });

  const videoLength = () => {
    try {
      if (state.kind === 'video') return state.player.video.duration || 0;
      if (state.kind === 'youtube') return state.player.getDuration() || 0;
      return state.remote.length || 0;
    } catch (_) { return 0; }
  };
  const videoTitle = () => {
    try { return state.player.getVideoData().title || ''; } catch (_) { return ''; }
  };
  /** Вопрос приложению; в браузере и у прежней сборки ответ пустой. */
  const askApp = (name, data) => {
    const bridge = window.flutter_inappwebview;
    if (!bridge || typeof bridge.callHandler !== 'function') return Promise.resolve(null);
    return Promise.resolve(bridge.callHandler(name, data)).catch(() => null);
  };

  const finish = RoomFinish({
    time: () => ytTime(),
    length: videoLength,
    playing: () => isPlaying(),
    lead: () => state.lead,
    url: () => state.url,
    title: videoTitle,
    together: () => state.wasTogether,
    top: () => { react.close(); return react.top(); },
    shared: () => react.shared(),
    words: () => react.words(),
    app: askApp,
    play: (item) => queue.play(item),
    next: () => queue.first(),
    send: (type) => send(type, 0),
    note: (text) => note(text),
  });

  // ── окошко поверх приложений (TOG-125) ───────────────────────────────────

  /** Приложение свернулось в окошко: на странице остаётся один кадр. */
  window.roomPip = (on) => {
    document.body.classList.toggle('pip', on === true);
    window.dispatchEvent(new Event('resize'));
  };
  /** Кнопка на окошке: пауза и «играть» у обоих, как в самой комнате. */
  window.roomToggle = () => {
    if (!state.kind || MANUAL[state.kind]) return;
    const cmd = isPlaying() ? 'pause' : 'play';
    const at = ytTime();
    leadHere();
    apply(cmd, at);
    send(cmd, at);
    playingTell();
  };

  let playingTold = false;
  function playingTell() {
    const on = !!state.kind && isPlaying();
    if (on === playingTold) return;
    playingTold = on;
    askApp('watchPlaying', { on: on });
  }

  // ── очередь ──────────────────────────────────────────────────────────────

  /** Запрос от имени вошедшего; без входа, без связи и при отказе — null.
   *  `keepalive` — правка доедет, даже если комнату тут же закрыли. Тело такого
   *  запроса не больше 64 КБ, поэтому длинная пачка уходит обычным. */
  async function asMe(path, body) {
    const auth = storedAuth();
    if (!auth) return null;
    const text = body ? JSON.stringify(body) : '';
    try {
      const res = await fetch(path, body
        ? { method: 'POST', keepalive: text.length < 20000, headers: { 'Content-Type': 'application/json', Authorization: auth.token }, body: text }
        : { headers: { Authorization: auth.token } });
      return res.ok ? await res.json() : null;
    } catch (_) { return null; }
  }
  const askQueue = (body) => asMe('/api/watch/queue', Object.assign({ room: state.room }, body));

  const queue = RoomQueue({
    playable: (raw) => (parseSource(raw) ? cleanLink(raw) : ''),
    thumb: (url) => { const s = parseSource(url); return s && s.kind === 'youtube' ? 'https://img.youtube.com/vi/' + s.id + '/hqdefault.jpg' : ''; },
    app: askApp,
    send: (data) => send('queue', 0, data),
    pair: () => (state.room || TgPair.roomFromHash()).length === 8,
    server: askQueue,
    // Название и обложка: новая сборка узнаёт их сама, остальным — сервер.
    card: async (url) => {
      const card = await askApp('watchCard', { url: url });
      if (card) return card;
      const res = await asMe('/api/link/preview?url=' + encodeURIComponent(url));
      const image = String((res && res.image) || '');
      return res && res.success ? { title: String(res.title || '').trim(), thumb: /^https:/.test(image) ? image : '' } : null;
    },
    note: (text) => note(text),
    play: (item) => { upNext.stop(); startAt = item.at || 0; applyWanted(item.url); },
  });

  /** Ролик кончился: следующий включается сам, если не отменить. Включает
   *  ведущий, а второй страхует через три секунды — вдруг тот вышел. */
  const NEXT_SHORT = 5;           // после обычного ролика, секунд
  const NEXT_LONG = 20;           // когда на экране «Досмотрели»: есть что нажать
  const upNext = {
    timer: 0,
    stop() {
      clearInterval(upNext.timer);
      $('#upNext').hidden = true;
      $('#finishNextSmall').textContent = RoomWords.t('nextUp');
    },
    /** [card] — счёт идёт внутри карточки «Досмотрели», второй плашки нет. */
    start(seconds, card) {
      upNext.stop();
      const item = queue.first();
      if (!item) return;
      const was = state.url;
      let left = seconds + (state.lead ? 0 : 3);
      const tick = () => {
        // Очередь переставили или ролик уже сменили — счёт больше не о том.
        const now = queue.first();
        if (!now || state.url !== was) { upNext.stop(); return; }
        const n = Math.max(0, left - (state.lead ? 0 : 3));
        if (card) $('#finishNextSmall').textContent = RoomWords.t('nextSoon', { n: n });
        else $('#upNextText').textContent = RoomWords.t('nextIn', { n: n, title: now.title || now.url });
        if (left <= 0) { finish.hide(); queue.play(now); return; }
        left -= 1;
      };
      $('#upNext').hidden = !!card;
      tick();
      upNext.timer = setInterval(tick, 1000);
    },
  };

  let endedAt = 0;
  /** Площадки говорят о конце по два раза подряд — считаем один. */
  async function ended() {
    if (Date.now() - endedAt < 4000) return;
    endedAt = Date.now();
    const card = await finish.ended();
    upNext.start(card ? NEXT_LONG : NEXT_SHORT, card);
  }

  /** Точка у «смотрят: 2»: фильм идёт у обоих, и последний такт сошёлся. */
  function togetherDot() {
    const near = state.lead || Date.now() - (state.pacedAt || 0) < 3 * HEARTBEAT;
    const on = state.viewers > 1 && !!state.kind && !MANUAL[state.kind] && isPlaying() && $('#hold').hidden && near;
    $('#viewers').classList.toggle('is-together', on);
  }

  // ── чужие плееры ─────────────────────────────────────────────────────────
  //
  // VK принимает объекты {method:'play'}, Rutube — строку {type:'player:play'}.
  // Оба сами рассказывают о паузе, старте и перемотке, поэтому обычная кнопка
  // в плеере работает как команда для обоих.

  /** Команда, пришедшая раньше готовности чужого плеера, ждёт своей минуты. */
  function flushPending() {
    if (!state.pending) return;
    const wanted = state.pending;
    state.pending = null;
    apply(wanted.cmd, wanted.at);
  }

  function talk(payload) {
    try {
      state.player.frame.contentWindow.postMessage(payload, '*');
    } catch (_) { /* кадр ещё не готов */ }
  }

  function onFrameMessage(e) {
    if (!state.player || !state.player.frame || e.source !== state.player.frame.contentWindow) return;

    let msg = e.data;
    if (typeof msg === 'string') {
      try { msg = JSON.parse(msg); } catch (_) { return; }
    }
    if (!msg || typeof msg !== 'object') return;

    let playing = null;
    let time = null;
    // Длину фильма площадки шлют рядом со временем, каждая в своём поле.
    const length = Number((msg.data && msg.data.duration) || msg.duration);
    if (length > 0) state.remote.length = length;
    if (msg.event === 'ended' || (msg.data && msg.data.state === 'completed')) void ended();

    if (state.kind === 'vk') {
      if (typeof msg.time === 'number') time = msg.time;
      if (msg.event === 'inited') { state.remote.ready = true; applyVolume(); flushPending(); return; }
      if (msg.event === 'started' || msg.event === 'resumed') playing = true;
      if (msg.event === 'paused' || msg.event === 'ended') playing = false;
      if (msg.event === 'seeked') playing = state.remote.playing;
    } else if (state.kind === 'vimeo') {
      const d = msg.data || {};
      if (typeof d.seconds === 'number') time = d.seconds;
      if (msg.event === 'ready') { state.remote.ready = true; applyVolume(); flushPending(); return; }
      if (msg.event === 'bufferstart' || msg.event === 'bufferend') {
        waiting.mine(msg.event === 'bufferstart' && state.remote.playing);
        return;
      }
      if (msg.event === 'play' || msg.event === 'playProgress') playing = true;
      if (msg.event === 'pause' || msg.event === 'ended') playing = false;
      if (msg.event === 'seeked') playing = state.remote.playing;
    } else if (state.kind === 'rutube') {
      const d = msg.data || {};
      if (typeof d.time === 'number') time = d.time;
      if (typeof d.currentTime === 'number') time = d.currentTime;
      if (msg.type === 'player:ready') { state.remote.ready = true; applyVolume(); flushPending(); return; }
      if (msg.type === 'player:changeState') {
        waiting.mine(d.state === 'buffering' && state.remote.playing);
        // Пока крутится реклама, плеер отвечает за неё, а не за фильм.
        if (d.state === 'advert' || d.state === 'buffering' || d.state === 'seeking') return;
        if (d.state === 'playing') { playing = true; state.remote.ready = true; flushPending(); }
        if (d.state === 'pause' || d.state === 'stopped' || d.state === 'completed') playing = false;
      }
    } else {
      return;
    }

    if (time !== null) state.remote.time = time;
    if (playing === null) return;

    const changed = playing !== state.remote.playing;
    state.remote.playing = playing;
    // Пока применяем чужую команду, свои же отголоски обратно не шлём.
    if (changed && !playing) finish.paused();
    if (changed && !state.applying) send(playing ? 'play' : 'pause', state.remote.time);
  }

  // ── пульт ────────────────────────────────────────────────────────────────
  //
  // Плеер Google Диска, VK и Rutube не отдаёт управление, поэтому кнопки жмёт
  // человек. Комната задаёт момент: обратный отсчёт идёт у обоих сразу.

  function showCountdown(seconds) {
    const holder = $('#player');
    let box = holder.querySelector('.countdown');
    if (!box) {
      box = document.createElement('div');
      box.className = 'countdown';
      holder.appendChild(box);
    }
    let left = seconds;
    const tick = () => {
      box.textContent = left > 0 ? String(left) : I18N.t('room.now');
      if (left < 0) { box.remove(); return; }
      left -= 1;
      setTimeout(tick, 1000);
    };
    tick();
  }

  function flashPause() {
    const holder = $('#player');
    const box = document.createElement('div');
    box.className = 'countdown countdown--pause';
    box.textContent = I18N.t('room.pauseNow');
    holder.appendChild(box);
    setTimeout(() => box.remove(), 2600);
  }

  function setManual(on) {
    const bar = $('#manual');
    if (bar) bar.hidden = !on;
    // Кнопка «Синхронизировать» нужна там, где плеер слушается команд: у
    // пульта для Диска и MEGA своё «Начать вместе».
    const sync = $('#resync');
    if (sync) sync.hidden = on || !state.kind;
  }

  /** «Синхронизировать»: партнёр встаёт на моё место в видео.
   *
   *  Ведущий сам выравнивает время раз в три секунды, но только пока играет и
   *  пока ведущий есть: после одновременного нажатия комната остаётся без
   *  ведущего, а на паузе такт не идёт вовсе, и пара расходится. Кнопка — ручной
   *  выход: нажавший становится ведущим и шлёт обычную команду со своим временем.
   *  Метка `resync` нужна только для строки в чате; страница прежней версии
   *  примет команду как обычную паузу или игру. */
  function resync() {
    if (!state.kind || MANUAL[state.kind]) return;
    if (state.viewers <= 1) { setStatus(I18N.t('room.syncAlone'), true); return; }
    leadHere();
    send(isPlaying() ? 'play' : 'pause', ytTime(), { resync: true });
    addSystem(I18N.t('room.syncSent'));
  }

  // ── обмен ────────────────────────────────────────────────────────────────

  /** В канал пары. До подписки реплика и ссылка придерживаются, команды
   *  плеера отбрасываются (`TgPair`). */
  function send(type, at, extra) {
    if (ch) ch.send(type, at, extra);
  }

  // ── кто кого догоняет ────────────────────────────────────────────────────
  //
  // Своё время раз в три секунды шлёт ТОЛЬКО ведущий. Пока это делали оба,
  // выходила качель: у двоих время всегда немного разное (буфер, сеть, разные
  // телефоны), и каждый, увидев расхождение больше DRIFT, перематывал себя к
  // чужому. Перемотка добавляет буферизацию, расхождение растёт — и дальше они
  // возят друг друга по кругу. Жалоба звучит как «видео само отматывается на
  // несколько секунд, и так очень много раз».
  //
  // Ведущим становится тот, кто сам тронул плеер; получивший чужую команду
  // уступает. Одновременное нажатие оставляет комнату без ведущего до
  // следующего действия — это лучше, чем двое, тянущие друг друга.

  /** Я тронул плеер: дальше комната равняется на меня. */
  function leadHere() { state.lead = true; state.actedAt = Date.now(); waiting.touched(); }

  /** Скомандовал кто-то другой: равняюсь на него. */
  function followHere() { state.lead = false; }

  /** Команда пришла от соседа — решаем, кто теперь ведёт.
   *
   *  Обычно уступаю: он только что нажал, ему и вести. Но если я нажал
   *  секунду назад (оба включили ролик разом — так и бывает, когда садятся
   *  смотреть), уступать обоим нельзя: комната останется без ведущего, время
   *  никто не выравнивает и партнёры незаметно расходятся на десяток секунд.
   *  Спор разрешаем по идентификатору — он у каждого свой, и оба приходят к
   *  одному ответу без переговоров. */
  function yieldTo(from) {
    if (Date.now() - (state.actedAt || 0) > 3000) { state.lead = false; return; }
    state.lead = String(state.me) < String(from);
  }

  /** Включает ссылку у себя и рассказывает о ней комнате. */
  function applySource(raw) {
    const src = parseSource(raw);
    if (!src) {
      // Папка Диска — частая ошибка: плеера у неё нет, нужен сам файл
      // (обращение 141). Общий отказ тут путал: Drive стоит в списке годных.
      setStatus(I18N.t(isDriveFolder(raw) ? 'room.driveFolder' : 'room.badLink'), true);
      return false;
    }
    // В комнату и в историю уходит очищенный адрес, а не всё, что набралось в
    // поле: партнёр получает ссылку тем же путём и разбирает её так же.
    const url = cleanLink(raw);
    $('#link').value = url;
    // Включил ролик — значит и веду: комната равняется на моё время.
    leadHere();
    mountPlayer(src, url);
    send('source', 0, { url: url });
    return true;
  }

  /** Чужое сообщение канала (свои отсекает `TgPair`). Сообщения ленты
   *  (`reels-*`) комната пропускает: партнёр может смотреть ленту, пока ты
   *  здесь, — его реплики при этом доходят обычным `chat`. */
  function onMessage(data) {
    if (!data) return;
    switch (data.t) {
      case 'play':
      case 'pause':
        waiting.touched();
        yieldTo(data.from);
        apply(data.t, data.at, data.stay === true);
        if (data.resync === true) addSystem(I18N.t('room.syncGot'));
        break;
      case 'source': {
        const src = parseSource(data.url);
        if (src) { yieldTo(data.from); $('#link').value = data.url; mountPlayer(src, data.url); }
        break;
      }
      case 'chat':
        remember(data.from, data.name, data.text);
        addMessage(data.name || I18N.t('room.guest'), data.text, false);
        cinChat.incoming(data.name || I18N.t('room.guest'), data.text);
        break;
      case 'hello':
        if (queue.first()) send('queue', 0, { all: queue.list() });
        // Кто-то вошёл в уже живую комнату. Сервер ничего не хранит, поэтому
        // ссылку на видео и переписку ему передаёт вкладка того, кто внутри.
        // Пусто — тоже ответ: двое, вошедшие по напоминанию разом, иначе
        // ждали бы друг от друга ролик, которого ни у кого нет.
        if (!state.url && !state.file && !state.log.length) {
          send('empty', 0, { to: data.from });
          break;
        }
        send('state', ytTime(), {
          to: data.from,
          url: state.url,
          file: state.file,
          playing: isPlaying(),
          log: state.log.slice(-LOG_LIMIT),
        });
        break;
      case 'empty':
        if (data.to === state.me) state.nothing = true;
        break;
      case 'state':
        adoptState(data);
        break;
      case 'sync':
        // Ведущий чужое время не догоняет: иначе двое подтягивают друг друга
        // по очереди и ролик дёргается у обоих.
        if (state.lead) break;
        // Стоим и ждём, пока у него догрузится: такт завёл бы фильм раньше.
        if (waiting.held()) break;
        // Свой файл ещё не дошёл до прошлой цели (телефон с тяжёлым файлом):
        // такт ведущего раз в три секунды начинал бы долгую перемотку заново,
        // и плеер так и не доезжал бы никуда. Ждём, пока дойдёт, или новой
        // команды — её `play`/`pause` выполнят как обычно.
        if (state.kind === 'video' && state.aimAt !== null) break;
        if (state.kind && Math.abs(ytTime() - data.at) <= DRIFT) state.pacedAt = Date.now();
        else if (state.kind) {
          apply(data.playing ? 'play' : 'pause', data.at);
        }
        break;
      case 'load':
        waiting.theirs(data.on === true, data.name);
        break;
      case 'react':
        react.theirs(data.id, data.at);
        break;
      case 'queue':
        queue.theirs(data);
        break;
      case 'nextStop':
        upNext.stop();
        break;
      case 'kept':
        finish.kept();
        break;
      case 'countdown':
        showCountdown(3);
        break;
      case 'pauseNow':
        flashPause();
        break;
      case 'file':
        // Файл по сети не передать: партнёр открывает свою копию сам.
        if (state.kind === 'video' && state.file && state.file.name === data.name) break;
        if (!state.kind) askForFile({ name: data.name, size: data.size });
        break;
    }
  }

  /** Переписка живёт только в этой вкладке — из неё же её получает новичок. */
  function remember(from, name, text) {
    state.log.push({ from: from, name: name, text: text });
    if (state.log.length > LOG_LIMIT) state.log.shift();
  }

  const isPlaying = () => {
    try {
      if (state.kind === 'video') return !state.player.video.paused;
      if (state.kind === 'vk' || state.kind === 'rutube' || state.kind === 'vimeo') {
        return state.remote.playing;
      }
      return state.player.getPlayerState() === YT.PlayerState.PLAYING;
    } catch (_) { return false; }
  };

  /** Принимает состояние комнаты: видео с той же секунды и прошлые сообщения. */
  function adoptState(data) {
    if (state.synced || data.to !== state.me) return;
    state.synced = true;
    state.roomBusy = !!data.url && (data.playing === true || data.at > STARTED);
    // Пришёл в комнату, где уже смотрят: веду не я.
    followHere();

    (data.log || []).forEach((m) => {
      remember(m.from, m.name, m.text);
      addMessage(m.name || I18N.t('room.guest'), m.text, m.from === state.me);
    });

    if (state.kind) return;
    if (!data.url) {
      if (data.file) askForFile(data.file);
      return;
    }
    const src = parseSource(data.url);
    if (!src) return;
    $('#link').value = data.url;
    state.pending = { cmd: data.playing ? 'play' : 'pause', at: data.at || 0 };
    mountPlayer(src, data.url);
    // Площадки, кроме YouTube, о готовности не сообщают.
    if (src.kind !== 'youtube') {
      setTimeout(() => {
        if (!state.pending) return;
        apply(state.pending.cmd, state.pending.at);
        state.pending = null;
      }, 1500);
    }
  }

  // ── чат ──────────────────────────────────────────────────────────────────

  function addMessage(who, text, mine) {
    const box = $('#chat');
    const el = document.createElement('div');
    el.className = 'msg' + (mine ? ' msg--mine' : '');
    el.innerHTML = `<span class="msg__who"></span>`;
    el.querySelector('.msg__who').textContent = who;
    el.appendChild(document.createTextNode(text));
    box.appendChild(el);
    box.scrollTop = box.scrollHeight;
  }

  /** Строка статуса в шапке. [loud] — сказать и на телефоне, где её не видно. */
  function setStatus(text, loud) {
    const el = $('#status');
    if (el) el.textContent = text;
    if (loud) note(text);
  }

  // На узком экране строки статуса в шапке нет — не помещается, — и всё, что
  // комната говорила человеку, уходило в скрытый элемент. «Такую ссылку не
  // открыть» не видел никто, и «Включить» выглядела мёртвой: «вставляю ссылку,
  // но видео не включается... ничего не нажимается» (iPhone, 17.09.2026).
  // Отказы, пустое поле и обрыв связи повторяет плашка под шапкой.
  const NOTE_MS = 5000;
  let noteTimer = 0;

  function note(text) {
    const el = $('#note');
    const line = $('#status');
    if (!el || !text) return;
    // Строка статуса видна сама — второй раз не говорим.
    if (line && getComputedStyle(line).display !== 'none') return;
    el.textContent = text;
    el.hidden = false;
    clearTimeout(noteTimer);
    noteTimer = setTimeout(() => { el.hidden = true; }, NOTE_MS);
  }

  // Сообщение от приложения: «нажмите ещё раз, чтобы выйти», «нет доступа к
  // микрофону». Свою плашку приложение рисует под нативным окном, и её не
  // видно — показываем сами.
  window.roomNote = (text) => note(String(text || ''));

  function setViewers(n) {
    const was = state.viewers;
    state.viewers = n;
    state.counted = true;
    inviteRefresh();
    // Ждать больше некого: партнёр вышел.
    if (n <= 1) waiting.skip();
    if (n > 1) state.wasTogether = true;
    const el = $('#viewers');
    if (el) el.textContent = n === 1 ? I18N.t('room.alone') : I18N.t('room.viewers', { n });
    // Комната открыта сразу, поэтому приход партнёра отмечаем строкой в чате.
    // Переподключения дают дребезг 1↔2, поэтому строка не чаще раза в полминуты.
    if (n > 1 && was <= 1 && performance.now() - state.joinedAt > 30000) {
      state.joinedAt = performance.now();
      addSystem(I18N.t('room.partnerJoined'));
    }
  }

  function addSystem(text) {
    const box = $('#chat');
    if (!box) return;
    const el = document.createElement('div');
    el.className = 'msg msg--system';
    el.textContent = text;
    box.appendChild(el);
    box.scrollTop = box.scrollHeight;
  }

  // ── подключение ──────────────────────────────────────────────────────────

  /** Что комната делает с событиями канала (`TgPair.enter`). */
  const channelEvents = {
    message: onMessage,
    viewers: setViewers,
    status: (kind) => {
      if (kind === 'ready') setStatus(I18N.t('room.ready'));
      else if (kind === 'offline') setStatus(I18N.t('room.offline'));
      else if (kind === 'connecting') setStatus(I18N.t('room.connecting'));
      else if (kind === 'lost') setStatus(I18N.t('room.lost'), true);
    },
    subscribed: () => {
      // Пришли с готовым роликом (приложение открывает комнату с ?src=):
      // включаем только теперь. До подписки publish уходит в никуда, и партнёр
      // остаётся с пустым экраном — ровно это и ломало свои ролики.
      if (state.wanted && !state.kind) {
        const wanted = state.wanted;
        state.wanted = '';
        void takeWanted(wanted);
      }
    },
  };

  // ── пришёл со своим роликом (TOG-123) ────────────────────────────────────
  //
  // Раньше ролик из адреса включался сразу, кто бы ни сидел в комнате: у
  // партнёра посреди фильма вставало чужое видео, а вошедший по зову начинал
  // тот же фильм обоим с нуля. Теперь, если в комнате кто-то есть, сперва ждём
  // его состояние: ролик и секунду.
  const COUNT_WAIT = 1200;        // сколько ждём ответа «сколько людей в комнате»
  const STATE_WAIT = 1500;        // сколько ждём состояние от того, кто внутри
  const JOIN_WAIT = 4000;         // то же, когда вошли по зову: ролик точно есть
  const STARTED = 5;              // фильм, ушедший дальше этой секунды, уже смотрят

  const until = async (ready, ms) => {
    const end = Date.now() + ms;
    while (!ready() && Date.now() < end) await new Promise((r) => setTimeout(r, 60));
    return ready();
  };

  /** С какой секунды продолжить (`?at=`): приложение помнит, где встали. */
  let startAt = 0;

  /** Включить ролик из адреса, с запомненного места. */
  function applyWanted(wanted) {
    if (!applySource(wanted) || !(startAt > 0)) return;
    // Плеер ещё поднимается: место уйдёт ему, как только он отзовётся, а
    // партнёр получит его обычной командой «играть».
    if (state.kind === 'video') {
      const v = state.player.video;
      v.addEventListener('loadedmetadata', () => { v.currentTime = startAt; v.play().catch(() => {}); }, { once: true });
    } else if (!MANUAL[state.kind]) {
      state.pending = { cmd: 'play', at: startAt };
    }
  }

  async function takeWanted(wanted) {
    await until(() => state.counted || state.synced, COUNT_WAIT);
    if (state.synced || state.viewers > 1) {
      await until(() => state.synced || state.nothing, state.joining ? JOIN_WAIT : STATE_WAIT);
    }
    // Партнёр ничего не включал или никого нет — ставим своё.
    if (!state.kind || !state.url) { applyWanted(wanted); return; }
    if (state.joining || state.url === cleanLink(wanted)) return;
    if (!state.roomBusy) { applyWanted(wanted); return; }
    $('#offer').hidden = false;
    $('#offerKeep').onclick = () => { $('#offer').hidden = true; };
    $('#offerSwitch').onclick = () => { $('#offer').hidden = true; applyWanted(wanted); };
  }

  /** Ролик из «Поделиться», когда комната уже открыта на этом телефоне. */
  window.roomPlay = (url) => { applySource(String(url || '')); };

  // «Позвать»: пуш партнёру, пока человек в комнате один. Звать умеет
  // приложение; прежние сборки на вопрос не отвечают, и кнопки у них нет.
  const invite = { can: false };

  function inviteRefresh() {
    const btn = $('#invite');
    if (btn) btn.hidden = !invite.can || !state.counted || state.viewers > 1;
  }

  function inviteMount() {
    const bridge = window.flutter_inappwebview;
    if (!bridge || typeof bridge.callHandler !== 'function') return;
    Promise.resolve(bridge.callHandler('watchInvite', { ask: true })).then((yes) => {
      invite.can = yes === true;
      inviteRefresh();
    }).catch(() => {});
    $('#invite').addEventListener('click', () => {
      let title = '';
      try { title = state.player.getVideoData().title || ''; } catch (_) { /* название знает только YouTube */ }
      bridge.callHandler('watchInvite', { src: state.url || '', title });
    });
  }

  /** Ведущий — тот, кто последним трогал плеер: он раз в три секунды шлёт
   *  своё время, чтобы вылечить накопленный дрейф. Остальные молчат — до
   *  13 августа 2026 проверки ведущего тут не было, и время слали ОБА. */
  function heartbeat() {
    setInterval(() => {
      if (!state.lead || !state.kind || !isPlaying()) return;
      // Промахнувшийся с перемоткой плеер своё неверное время не раздаёт.
      if (state.kind === 'video' && state.aimAt !== null) return;
      send('sync', ytTime(), { playing: true });
    }, HEARTBEAT);
  }

  // ── запуск ───────────────────────────────────────────────────────────────

  function shareLink() {
    return location.origin + location.pathname + '#' + (state.room || roomFromHash());
  }

  window.addEventListener('message', onFrameMessage);

  /// Голос: кнопка в шапке комнаты, связь в приложении (`TgPair.voice`).
  ///
  /// В обычном браузере моста нет, поэтому группа кнопок остаётся скрытой:
  /// звонить там нечем. Во встроенном она появляется после первого ответа
  /// приложения. Разговор объявляется классом `calling` на теле: на телефоне
  /// шапке нужно освободить место, и решает это CSS, а не скрипт.
  function voiceBridge() {
    const box = $('#voice');
    if (!box || !TgPair.voice.bridged()) return;

    const call = $('#voiceCall');
    const hang = $('#voiceHang');
    const mic = $('#voiceMic');
    const state = $('#voiceState');
    const time = $('#voiceTime');

    call.addEventListener('click', () => TgPair.voice.say('call'));
    hang.addEventListener('click', () => TgPair.voice.say('hangup'));
    mic.addEventListener('click', () => TgPair.voice.say('mic'));

    const mmss = (sec) => Math.floor(sec / 60) + ':' + String(sec % 60).padStart(2, '0');

    let timer = 0;
    let since = 0;
    const stopClock = () => { clearInterval(timer); timer = 0; };
    const startClock = () => {
      if (timer) return;
      since = Date.now();
      time.textContent = mmss(0);
      // Секунда считается от начала разговора, а не сложением тиков: вкладка в
      // фоне усыпляет интервалы, и счёт отстал бы от настоящего времени.
      timer = setInterval(() => {
        time.textContent = mmss(Math.floor((Date.now() - since) / 1000));
      }, 1000);
    };

    /** Состояние присылает приложение: off, connecting, live, failed. */
    const apply = (raw) => {
      const data = raw || {};
      // Приложение отозвалось — значит звонок отсюда оно понимает.
      box.hidden = false;
      const now = String(data.state || 'off');
      const live = now === 'live';
      const busy = live || now === 'connecting';

      call.hidden = busy;
      hang.hidden = !busy;
      mic.hidden = !live;
      mic.setAttribute('aria-pressed', data.micOn === false ? 'false' : 'true');
      document.body.classList.toggle('calling', busy);

      if (live) {
        startClock();
      } else {
        stopClock();
        if (now === 'connecting') time.textContent = I18N.t('room.voiceRinging');
        else if (now === 'failed') time.textContent = I18N.t('room.voiceFailed');
      }
      state.hidden = !(busy || now === 'failed');
    };

    // Приложение могло ответить раньше этой строки — последнее придёт сразу.
    TgPair.voice.onState(apply);
  }

  // ── громкость ─────────────────────────────────────────────────────────────
  //
  // «Громкость видео отдельно от громкости звонка, и больше диапазона, чтоб
  // можно было сделать потише» (отзыв 06.12.2026). Пока идёт звонок, Android
  // держит телефон в режиме разговора: кнопки громкости крутят звонок, видео
  // идёт вместе с ним, а нижний шаг у звонка громкий.
  //
  // Две ручки в одной панели. «Видео» — громкость самого плеера, у каждой
  // площадки своей командой; хранится в браузере и партнёру не уходит.
  // «Голос» — усиление собеседника, его делает приложение (`volume` по мосту
  // `watchVoice`); строку видно только в разговоре и только у сборки, которая
  // присылает `voiceVolume`, иначе ползунок двигал бы пустоту.
  //
  // Шкала видео по квадрату: середина ползунка — четверть громкости, а нижняя
  // треть разложена мелко, тише любого системного шага.
  const VOLUME_KEY = 'watch-volume';
  const volume = {
    level: 100,               // положение ползунка видео, 0..100
    voice: null,              // усиление голоса 0..2, null — сборка не умеет
    live: false,              // идёт разговор
  };
  try {
    const saved = Number(localStorage.getItem(VOLUME_KEY));
    if (localStorage.getItem(VOLUME_KEY) !== null && saved >= 0 && saved <= 100) volume.level = saved;
  } catch (_) { /* хранилище закрыто — живём на 100 */ }

  /** Положение ползунка 0..100 в громкость 0..1. */
  const videoGain = (level) => (level / 100) * (level / 100);

  /** iPhone и iPad: громкость встроенного плеера там задаёт только система. */
  const IOS = /iPad|iPhone|iPod/.test(navigator.userAgent)
    || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);

  /** Принимает ли нынешний плеер громкость от страницы. */
  function videoVolumeWorks() {
    if (state.kind === 'video') {
      const v = state.player && state.player.video;
      if (!v) return false;
      // На iPhone `volume` только для чтения: присвоение молча не держится.
      // Пробуем один раз на элемент: проверка зовётся на каждое состояние
      // звонка, и пробная громкость могла проскочить в звук.
      if (typeof v.volumeWorks !== 'boolean') {
        const was = v.volume;
        const probe = was === 1 ? 0.5 : 1;
        v.volume = probe;
        v.volumeWorks = v.volume === probe;
        v.volume = was;
      }
      return v.volumeWorks;
    }
    if (IOS) return false;
    if (state.kind === 'youtube') return !!(state.player && state.player.setVolume);
    return state.kind === 'vk' || state.kind === 'vimeo' || state.kind === 'rutube';
  }

  /** Отдаёт плееру громкость с ползунка. Плеер, который ещё не готов,
   *  получит её сам, когда отзовётся (см. onFrameMessage и onReady). */
  function applyVolume() {
    const gain = videoGain(volume.level) * duck.now;
    try {
      if (state.kind === 'video' && state.player && state.player.video) {
        state.player.video.volume = gain;
      } else if (state.kind === 'youtube' && state.player && state.player.setVolume) {
        state.player.setVolume(Math.round(gain * 100));
      } else if (state.kind === 'vk') {
        // Имя команды из их SDK (vk.com/js/api/videoplayer.js), не setVolume.
        talk({ method: 'set_volume', volume: gain });
      } else if (state.kind === 'vimeo') {
        talk(JSON.stringify({ method: 'setVolume', value: gain }));
      } else if (state.kind === 'rutube') {
        talk(JSON.stringify({ type: 'player:setVolume', data: { volume: gain } }));
      }
    } catch (_) { /* плеер ещё не готов */ }
  }

  // ── фильм тише, когда говорите (TOG-124) ─────────────────────────────────
  //
  // Приложение слышит звонок и сообщает «говорят» и «замолчали»
  // (`watchTalking`). Вниз громкость уходит быстро, чтобы не съесть первое
  // слово, назад возвращается медленно. Ползунок «Видео» при этом стоит на
  // месте: приглушение временное и поверх выбранного уровня.
  const DUCK_KEY = 'watch-duck';
  const DUCK_TO = 0.3;            // доля громкости, пока говорят
  const DUCK_DOWN = 260;          // за сколько тише, мс
  const DUCK_UP = 1100;           // за сколько обратно, мс
  // Включает человек сам: звук фильма из динамика микрофон партнёра может
  // принять за голос, и пока это не проверено живым звонком, по умолчанию нет.
  const duck = { on: false, can: false, talking: false, now: 1, timer: 0 };
  try { duck.on = localStorage.getItem(DUCK_KEY) === '1'; } catch (_) { /* хранилище закрыто */ }

  function duckRun() {
    const target = duck.on && duck.talking && volume.live ? DUCK_TO : 1;
    clearInterval(duck.timer);
    if (duck.now === target) return;
    const from = duck.now;
    const began = performance.now();
    const ms = target < from ? DUCK_DOWN : DUCK_UP;
    // Чужому плееру каждое изменение — сообщение: двадцати в секунду хватает
    // для ровного хода и не забивает кадр.
    duck.timer = setInterval(() => {
      const t = Math.min(1, (performance.now() - began) / ms);
      duck.now = from + (target - from) * (t * t * (3 - 2 * t));
      if (t === 1) { duck.now = target; clearInterval(duck.timer); }
      applyVolume();
    }, 50);
  }

  window.watchTalking = (on) => { duck.talking = on === true; duckRun(); };

  /** Кнопок две, панель одна: `#volume` в шапке и `#volumeCin` в полосе
   *  «кино», где шапки нет. Какая из них видна, решает room.css. */
  const volumeButtons = () => ['#volume', '#volumeCin'].map($).filter(Boolean);

  /** Показывает кнопки и строки по тому, что сейчас можно крутить. */
  function volumeRefresh() {
    const btns = volumeButtons();
    if (!btns.length) return;
    const video = videoVolumeWorks();
    const voice = volume.live && volume.voice !== null;
    $('#volVideoRow').hidden = !video;
    $('#volVoiceRow').hidden = !voice;
    // Приглушать нечего, когда плеер не принимает громкость (iPhone, Диск).
    $('#duck').hidden = !(video && volume.live && duck.can);
    btns.forEach((b) => { b.hidden = !video && !voice; });
    if (!video && !voice) mixerClose();
  }

  const percent = (n) => Math.round(n) + '%';

  /** Закрашенная часть дорожки ползунка идёт за пальцем через `--fill`. */
  function paintRange(input, out) {
    const max = Number(input.max) || 100;
    input.style.setProperty('--fill', (Number(input.value) / max) * 100 + '%');
    out.textContent = percent(Number(input.value));
  }

  /** Открывает панель у нажатой кнопки. */
  function mixerOpen(btn) {
    const box = $('#mixer');
    box.hidden = false;
    btn.setAttribute('aria-expanded', 'true');
    // Панель встаёт под кнопкой шапки, а у кнопки внизу экрана (полоса
    // «кино» стоя) — над ней; по краям экрана не вылезает. Стоит она поверх
    // всего, поэтому ложится одинаково и в комнате, и в «кино».
    const b = btn.getBoundingClientRect();
    const w = box.offsetWidth;
    const h = box.offsetHeight;
    const gap = 8;
    const left = Math.min(Math.max(gap, b.right - w), innerWidth - w - gap);
    let top = b.bottom + gap;
    if (top + h > innerHeight - gap) top = b.top - h - gap;
    box.style.left = left + 'px';
    box.style.top = Math.max(gap, Math.min(top, innerHeight - h - gap)) + 'px';
  }

  function mixerClose() {
    const box = $('#mixer');
    if (!box || box.hidden) return;
    box.hidden = true;
    volumeButtons().forEach((b) => b.setAttribute('aria-expanded', 'false'));
  }

  function volumeControls() {
    const btns = volumeButtons();
    const box = $('#mixer');
    if (!btns.length || !box) return;
    const video = $('#volVideo');
    const videoOut = $('#volVideoValue');
    const voice = $('#volVoice');
    const voiceOut = $('#volVoiceValue');

    video.value = String(volume.level);
    paintRange(video, videoOut);
    paintRange(voice, voiceOut);

    btns.forEach((b) => b.addEventListener('click', () => (box.hidden ? mixerOpen(b) : mixerClose())));
    video.addEventListener('input', () => {
      volume.level = Number(video.value);
      paintRange(video, videoOut);
      applyVolume();
    });
    // В хранилище — по отпусканию, а не на каждый шаг пальца.
    video.addEventListener('change', () => {
      try { localStorage.setItem(VOLUME_KEY, String(volume.level)); } catch (_) {}
    });
    voice.addEventListener('input', () => {
      volume.voice = Number(voice.value) / 100;
      paintRange(voice, voiceOut);
      TgPair.voice.say('volume', { value: volume.voice });
    });

    const duckBtn = $('#duck');
    const duckPaint = () => duckBtn.setAttribute('aria-checked', String(duck.on));
    duckPaint();
    duckBtn.addEventListener('click', () => {
      duck.on = !duck.on;
      try { localStorage.setItem(DUCK_KEY, duck.on ? '1' : '0'); } catch (_) {}
      duckPaint();
      duckRun();
    });

    // Касание мимо панели и мимо кнопки закрывает панель.
    document.addEventListener('pointerdown', (e) => {
      if (box.hidden || box.contains(e.target) || btns.some((b) => b.contains(e.target))) return;
      mixerClose();
    }, true);
    document.addEventListener('keydown', (e) => { if (e.key === 'Escape') mixerClose(); });
    // Поворот и клавиатура сдвигают кнопку: панель на старом месте висела бы
    // в воздухе.
    addEventListener('resize', mixerClose);

    // Приложение говорит, идёт ли разговор и сколько стоит голос.
    TgPair.voice.onState((data) => {
      const s = data || {};
      volume.live = s.state === 'live';
      duck.can = s.hearsTalk === true;
      duckRun();
      volume.voice = typeof s.voiceVolume === 'number' ? s.voiceVolume : null;
      if (volume.voice !== null && document.activeElement !== voice) {
        voice.value = String(Math.round(volume.voice * 100));
        paintRange(voice, voiceOut);
      }
      volumeRefresh();
    });
    volumeRefresh();
  }

  /// Кадр во всю площадь, чат поверх.
  ///
  /// Полноэкранный режим самого плеера отдаёт экран площадке целиком, и чат туда
  /// не положить — «нету чата при просмотре на весь экран». Разворачиваем своими
  /// силами: тогда и видео крупное, и переписка на месте.
  function cinemaToggle() {
    const btn = $('#cinema');
    if (!btn) return;
    btn.addEventListener('click', () => {
      setCinema(!document.body.classList.contains('cinema'));
    });
    catchPlayerFullscreen();
  }

  /// Чат убирается и возвращается кнопкой.
  ///
  /// Жалобы 28–29.08.2026: «при просмотре видео мешает чат, неудобно смотреть»,
  /// «не убирается чат во время просмотра». В режиме «кино» переписка лежит
  /// поверх кадра — это хорошо, пока в неё пишут, и мешает, когда просто
  /// смотрят. Выбор помним: человек, убравший чат, не хочет видеть его и
  /// завтра.
  const CHAT_OFF_KEY = 'togetherly.watch.chatOff';

  function chatToggle() {
    const btn = $('#chatToggle');
    if (!btn) return;
    let off = false;
    try { off = localStorage.getItem(CHAT_OFF_KEY) === '1'; } catch (_) {}
    setChatOff(off);
    btn.addEventListener('click', () => {
      setChatOff(!document.body.classList.contains('chat-off'));
    });
  }

  function setChatOff(off) {
    document.body.classList.toggle('chat-off', off);
    const btn = $('#chatToggle');
    if (btn) btn.setAttribute('aria-pressed', off ? 'true' : 'false');
    try { localStorage.setItem(CHAT_OFF_KEY, off ? '1' : '0'); } catch (_) {}
  }

  /// Включает или снимает свой полноэкранный режим.
  function setCinema(on) {
    const was = document.body.classList.contains('cinema');
    document.body.classList.toggle('cinema', on);
    const btn = $('#cinema');
    if (btn) btn.setAttribute('aria-pressed', on ? 'true' : 'false');
    // В режим входят с чистым кадром, из режима выходят с обычным чатом.
    cinChat.set(false);
    // Кнопка громкости сменилась (шапка ↔ полоса): панель у старой ни к чему.
    mixerClose();
    if (was !== on) reportCinema(on);
  }

  /// Окном распоряжается приложение: страница растягивает кадр, а строку
  /// состояния, кнопки навигации и поворот телефона знает только оно (TOG-43,
  /// обращение 488: «кино» на Android шло с панелями и полями, стоя — узкой
  /// полосой). Сборки постарше вызов не знают, и он просто ничего не делает.
  function reportCinema(on) {
    try {
      const bridge = window.flutter_inappwebview;
      if (bridge && typeof bridge.callHandler === 'function') {
        bridge.callHandler('watchCinema', { on: on });
      }
    } catch (_) { /* приложения рядом нет */ }
  }

  /// «Назад» в приложении сперва выключает «кино», а не уводит из комнаты.
  /// Ответ — выключила ли.
  window.roomExitCinema = function () {
    if (!document.body.classList.contains('cinema')) return false;
    setCinema(false);
    return true;
  };

  /// Чат в полноэкранном режиме: свёрнут в кнопку, пока им не пользуются.
  ///
  /// «Строка для ввода и отправки сообщения залезает на само видео и не
  /// убирается» (06.10.2026, уже не первый раз): переписка и поле лежали на
  /// нижней половине кадра насовсем. Теперь кнопка справа внизу разворачивает
  /// чат, пришедшая реплика всплывает на пять секунд и прибавляется к счётчику,
  /// а развёрнутый чат сворачивается сам, когда в нём ничего не делают и поле
  /// пустое.
  const CIN_IDLE_MS = 6000;
  const CIN_TOAST_MS = 5000;
  const cinChat = (() => {
    let unread = 0;
    let idle = 0;
    let toastTimer = 0;
    const open = () => document.body.classList.contains('cin-chat');
    const paint = () => {
      const n = $('#cinChat .cin-fab__n');
      if (!n) return;
      n.textContent = unread > 9 ? '9+' : String(unread);
      n.hidden = unread === 0;
    };
    const hideToast = () => {
      clearTimeout(toastTimer);
      const t = $('#cinToast');
      if (t) t.hidden = true;
    };
    // Сворачиваем, только когда человек не пишет: поле в фокусе или в нём
    // недописанный текст — ждём дальше.
    const arm = () => {
      clearTimeout(idle);
      if (!open()) return;
      idle = setTimeout(() => {
        const input = $('#message');
        if (input && (document.activeElement === input || input.value.trim())) { arm(); return; }
        set(false);
      }, CIN_IDLE_MS);
    };
    const set = (on) => {
      document.body.classList.toggle('cin-chat', on);
      clearTimeout(idle);
      if (!on) return;
      unread = 0;
      paint();
      hideToast();
      const box = $('#chat');
      if (box) box.scrollTop = box.scrollHeight;
      arm();
    };
    const mount = () => {
      const fab = $('#cinChat');
      const toast = $('#cinToast');
      if (!fab || !toast) return;
      fab.addEventListener('click', () => set(true));
      toast.addEventListener('click', () => set(true));
      // Любое касание чата откладывает сворачивание.
      for (const el of [$('.side'), $('.composer')]) {
        if (!el) continue;
        for (const ev of ['pointerdown', 'input', 'focusin', 'scroll', 'keydown']) {
          el.addEventListener(ev, arm, true);
        }
      }
    };
    /// Реплика партнёра пришла: в свёрнутом чате всплывает и считается.
    const incoming = (who, text) => {
      if (!document.body.classList.contains('cinema') || open()) return;
      unread += 1;
      paint();
      // Убравший чат кнопкой «скрыть» не хочет и всплывающих реплик.
      if (document.body.classList.contains('chat-off')) return;
      const t = $('#cinToast');
      if (!t) return;
      t.querySelector('b').textContent = who;
      t.querySelector('span').textContent = text;
      t.hidden = false;
      clearTimeout(toastTimer);
      toastTimer = setTimeout(hideToast, CIN_TOAST_MS);
    };
    return { set, mount, incoming };
  })();

  /// Кнопка «во весь экран» у самого плеера ведёт в наш режим, а не в системный.
  ///
  /// В приложении комната живёт во встроенном браузере, и когда ютуб уходит в
  /// системный полноэкранный режим, кадр накрывает всё окно: писать становится
  /// некуда, а кнопки выхода из WebView не видно — «не получается писать в
  /// приложении, когда смотрим видео» (24.08.2026). Поэтому на телефоне
  /// выходим из системного режима и включаем свой: кадр во всю площадь, чат
  /// поверх. На широком экране не мешаем — там полноэкранный режим и правда
  /// полноэкранный, а чат человек видит в соседней колонке.
  function catchPlayerFullscreen() {
    // Узкий экран — телефон: и в приложении, и в мобильном браузере.
    const narrow = () => Math.min(window.innerWidth, window.innerHeight) < 700;
    const swap = () => {
      const el = document.fullscreenElement || document.webkitFullscreenElement;
      if (!el || !narrow()) return;
      let exit;
      try {
        exit = document.exitFullscreen
          ? document.exitFullscreen()
          : document.webkitExitFullscreen && document.webkitExitFullscreen();
      } catch (_) {}
      // Свой режим включаем в любом случае: даже если системный не отпустил,
      // человек выйдет из него сам и попадёт в комнату с чатом.
      Promise.resolve(exit).catch(() => {}).then(() => setCinema(true));
    };
    document.addEventListener('fullscreenchange', swap);
    document.addEventListener('webkitfullscreenchange', swap);
  }

  // ── экран у двери ────────────────────────────────────────────────────────
  //
  // Сервер пускает в комнату пары только её участников, а набранный руками
  // код не пускает никуда (16.09.2026: к паре пришли двое посторонних и
  // мешали смотреть). Отказ показываем экраном с понятным следующим шагом —
  // войти, сменить аккаунт или завести свою комнату, — а не «нет связи».

  /** Входит в комнату; отказ сервера открывает экран у двери. Поручительства
   *  приложения ждёт `TgPair.enter`; [waitApp] = false — человек только что
   *  вошёл сам, ждать нечего. */
  function enter(room, waitApp) {
    return TgPair.enter(room, channelEvents, waitApp).then((opened) => {
      ch = opened;
      state.room = room;
      state.me = opened.me;
      hideGate();
      void queue.load();
    }, (err) => {
      const why = err && err.denied;
      if (!why) { setStatus(I18N.t('room.lost'), true); return; }
      if (why === 'auth_required') showGate('closed');
      else if (why === 'not_member') showGate('stranger');
      else showGate('missing');
    });
  }

  let pbClient = null;

  /** SDK PocketBase нужен только для входа, поэтому грузится с экраном. */
  function loadPb() {
    if (pbClient) return Promise.resolve(pbClient);
    return new Promise((resolve, reject) => {
      const ready = () => {
        try {
          pbClient = new window.PocketBase(location.origin);
          resolve(pbClient);
        } catch (e) { reject(e); }
      };
      if (window.PocketBase) { ready(); return; }
      const tag = document.createElement('script');
      tag.src = '../vendor/pocketbase.umd.js?v=20260916';
      tag.onload = ready;
      tag.onerror = reject;
      document.head.appendChild(tag);
    });
  }

  function gateSay(text, bad) {
    const el = $('#gateMsg');
    if (!el) return;
    el.textContent = text || '';
    el.classList.toggle('is-bad', !!bad);
  }

  function showGate(mode) {
    const gate = $('#gate');
    if (!gate) return;
    const app = inAppWebView();
    const closed = mode === 'closed';
    const auth = storedAuth();
    gate.dataset.mode = mode;
    $('#gateTitle').textContent = I18N.t('gate.' + mode + 'Title');
    const textKey = closed && app ? 'gate.closedAppText' : 'gate.' + mode + 'Text';
    $('#gateText').textContent = I18N.t(textKey, {
      who: (auth && auth.who) || I18N.t('gate.thisAccount'),
    });
    $('#gateForm').hidden = !closed;
    // Google и Apple во встроенном браузере не пускают — там остаётся почта.
    $('#gateOr').hidden = !closed || app;
    $('#gateProvs').hidden = !closed || app;
    $('#gateActions').hidden = closed;
    $('#gateOther').hidden = mode !== 'stranger';
    $('#gateNew').hidden = closed;
    gateSay('');
    setStatus('');
    gate.hidden = false;
    // Всплывающее окно входа браузер открывает только прямо из нажатия,
    // поэтому SDK должен лежать наготове ещё до него.
    if (closed) loadPb().catch(() => {});
  }

  function hideGate() {
    const gate = $('#gate');
    if (gate) gate.hidden = true;
  }

  let gateBusy = false;

  /** Вход и повторная попытка войти в комнату. */
  async function gateRun(signIn) {
    if (gateBusy) return;
    gateBusy = true;
    gateSay(I18N.t('gate.wait'));
    try {
      await signIn();
      gateSay('');
      await enter(state.room, false);
    } catch (err) {
      const status = err && err.status;
      gateSay(I18N.t(status === 400 ? 'gate.badPair' : 'gate.fail'), true);
    }
    gateBusy = false;
  }

  function wireGate() {
    const form = $('#gateForm');
    if (!form) return;
    form.addEventListener('submit', (ev) => {
      ev.preventDefault();
      const email = $('#gateEmail').value.trim();
      const pass = $('#gatePass').value;
      if (!email || !pass) { gateSay(I18N.t('gate.badPair'), true); return; }
      gateRun(async () => {
        const pb = await loadPb();
        await pb.collection('users').authWithPassword(email, pass);
      });
    });

    document.querySelectorAll('#gateProvs [data-provider]').forEach((btn) => {
      btn.addEventListener('click', () => {
        if (!pbClient) { gateSay(I18N.t('gate.wait')); loadPb().catch(() => {}); return; }
        const pb = pbClient;
        // Вызов идёт синхронно из нажатия: SDK сразу открывает окно входа.
        gateRun(() => pb.collection('users').authWithOAuth2({ provider: btn.dataset.provider }));
      });
    });

    $('#gateOther').addEventListener('click', () => {
      try { localStorage.removeItem('pocketbase_auth'); } catch (_) {}
      if (pbClient) pbClient.authStore.clear();
      showGate('closed');
    });

    $('#gateNew').addEventListener('click', async () => {
      const btn = $('#gateNew');
      if (btn.disabled) return;
      btn.disabled = true;
      try {
        const res = await fetch('/api/watch/new', { method: 'POST' });
        const data = await res.json();
        if (!data.ok || !data.room) throw new Error(data.error || 'new');
        location.replace(location.pathname + '#' + data.room);
        location.reload();
      } catch (_) {
        btn.disabled = false;
        gateSay(I18N.t('hero.createFailed'), true);
      }
    });
  }

  /// Запуск идёт по готовности РАЗМЕТКИ.
  ///
  /// `load` ждёт каждый подресурс страницы, в том числе чужой скрипт: пока
  /// один такой запрос висит, обработчики кнопок не навешены, код комнаты не
  /// проставлен и канал не поднят — комната открыта и мертва. Разметке для
  /// работы хватает самой себя.
  /** Замер «касания не доходят» (обращения 164, 178, 183, 190, сентябрь 2026).
   *
   *  На iPhone в приложении комната иногда открывается, а касания до неё не
   *  доходят вовсе: выход и значки приложения работают, страница молчит. Версия
   *  — полноэкранная реклама перед комнатой, но проверить её на устройстве
   *  нечем. Поэтому страница сама сообщает в статистику, дошло ли до неё первое
   *  касание: «room-touch» с задержкой от открытия или «room-no-touch», если за
   *  45 секунд не пришло ни одного. Только во встроенном браузере приложения:
   *  в Safari и на компьютере вопроса нет. */
  function touchProbe() {
    if (!inAppWebView()) return;
    const born = Date.now();
    const ua = navigator.userAgent;
    const platform = /iPhone|iPad|iPod/.test(ua) ? 'ios' : 'android';
    // Разрез по причинам (25.09.2026): после правок «наугад» касания на iPhone
    // так и терялись в 28% заходов. Кроме факта касания шлём то, что делит
    // гипотезы: версия системы, была ли реклама (`?ad=1` ставит приложение),
    // поднялся ли сокет (подсказка людей «выключить VPN»), доходят ли до
    // страницы щелчки или только начало касания, которое потом отменяют.
    const osm = ua.match(/OS (\d+)_/) || ua.match(/Android (\d+)/);
    const os = osm ? Number(osm[1]) : 0;
    const ad = /[?&]ad=1\b/.test(location.search) ? 1 : 0;
    let subMs = -1;
    const stamp = setInterval(() => {
      if (subscribed() && subMs < 0) { subMs = Date.now() - born; clearInterval(stamp); }
    }, 250);
    const n = { down: 0, start: 0, cancel: 0, click: 0, blur: 0 };
    let done = false;
    const send = (name, data) => {
      try { if (window.umami && window.umami.track) window.umami.track(name, data); } catch (_) { /* статистика не важнее комнаты */ }
    };
    // `b` и `nb` — сборка и вид окна (12.10.2026): без них замер не отвечал,
    // помог ли выпуск, и не мог сравнить нативное окно со встроенным.
    const facts = () => ({ platform, os, ad, b: APP_BUILD, nb: NATIVE_WINDOW ? 1 : 0,
      sub: subscribed() ? 1 : 0, subMs,
      down: n.down, start: n.start, cancel: n.cancel, click: n.click, blur: n.blur });
    const onTouch = () => {
      if (done) return;
      done = true;
      send('room-touch', Object.assign(facts(), { ms: Date.now() - born }));
    };
    document.addEventListener('pointerdown', () => { n.down++; onTouch(); }, { capture: true, passive: true });
    document.addEventListener('touchstart', () => { n.start++; onTouch(); }, { capture: true, passive: true });
    document.addEventListener('touchcancel', () => { n.cancel++; }, { capture: true, passive: true });
    document.addEventListener('click', () => { n.click++; }, { capture: true, passive: true });
    window.addEventListener('blur', () => { n.blur++; });
    setTimeout(() => {
      if (document.hidden) return;
      if (!done) { done = true; send('room-no-touch', facts()); return; }
      // Касания были, а щелчка ни одного: палец до страницы доходит, но
      // нажатие гасится по пути — «ничего не нажимается».
      if (n.click === 0) send('room-no-click', facts());
    }, 45000);
    // Сокет так и не поднялся: страница видна, кнопки молчат.
    setTimeout(() => { if (subMs < 0 && !document.hidden) send('room-no-socket', facts()); }, 20000);
  }

  function start() {
    I18N.mount();
    touchProbe();
    TgPair.viewport(['#link', '#message', '#queueLink']);
    cinemaToggle();
    chatToggle();
    cinChat.mount();
    voiceBridge();
    RoomWords.mount();
    $('#holdSkip').addEventListener('click', () => waiting.skip());
    setInterval(() => { togetherDot(); playingTell(); }, 1000);
    react.mount();
    finish.mount();
    queue.mount();
    $('#upNextStop').addEventListener('click', () => { upNext.stop(); send('nextStop', 0); });
    $('#upNextNow').addEventListener('click', () => { finish.hide(); queue.play(queue.first()); });
    // Сохраняют или закрыли карточку — торопить следующим роликом незачем.
    ['#finishSave', '#finishClose'].forEach((s) => $(s).addEventListener('click', () => { upNext.stop(); send('nextStop', 0); }));
    inviteMount();
    volumeControls();
    $('#chat').dataset.empty = I18N.t('room.chatEmpty');

    const room = roomFromHash();
    if (!room) {
      // Прямой заход без кода: комнаты нет, отправляем на главную.
      location.replace('../');
      return;
    }

    state.room = room;
    $('#code').textContent = room;
    // Приложение без своей шапки: «назад», «скопировать» и «поделиться»
    // отдаём ему — у WebView нет ни navigator.share, ни надёжного буфера.
    const chrome = !!window.__togetherlyChrome && inAppWebView();
    if (chrome) {
      document.body.classList.add('app-chrome');
      $('#back').hidden = false;
      $('#share').hidden = false;
    } else if (navigator.share) {
      $('#share').hidden = false;
    }

    // Приложение открывает комнату сразу с роликом: /watch/room/?src=<адрес>#код.
    const params = new URLSearchParams(location.search);
    const wanted = params.get('src');
    state.joining = params.get('join') === '1';
    startAt = Math.max(0, Number(params.get('at')) || 0);
    if (wanted) {
      state.wanted = wanted;
      $('#link').value = wanted;
    }

    // Имя приходит от приложения (?name=). Без него обе стороны подписывались
    // «Гость», и человек не понимал, кто с ним в комнате. Гость из браузера
    // остаётся гостем: своего имени у него нет.
    state.name = (params.get('name') || '').trim().slice(0, 32);

    wireGate();
    enter(room);
    heartbeat();

    $('#apply').addEventListener('click', () => {
      const el = $('#link');
      const link = el.value.trim() || state.lastLink || '';
      if (!link) {
        // Пустое поле: раньше кнопка молча ничего не делала.
        setStatus(I18N.t('room.empty'), true);
        el.focus();
        return;
      }
      if (!el.value.trim()) el.value = link;
      applySource(link);
    });

    // Первое нажатие по строке освобождает её: прежний адрес уже применён —
    // ролик по нему играет, — и держать его в поле незачем. Вставка попадает в
    // пустую строку, ничего не дописывая в хвост.
    //
    // Раньше тут стояло выделение (`select()` плюс повтор следующим тактом,
    // потому что Safari снимал его сразу). На айфоне это мешало главному:
    // «Вставить» в контекстном меню появляется по долгому нажатию, а повторное
    // выделение закрывало меню. В пустом поле система предлагает вставку сама.
    //
    // Прежний адрес не теряется: пустая строка при нажатии «Включить»
    // означает «оставить как было».
    $('#link').addEventListener('focus', () => {
      const el = $('#link');
      if (!el.value) return;
      state.lastLink = el.value;
      el.value = '';
    });

    $('#together').addEventListener('click', () => {
      send('countdown', 0);
      showCountdown(3);
    });
    $('#pauseBoth').addEventListener('click', () => {
      send('pauseNow', 0);
      flashPause();
    });
    $('#resync').title = I18N.t('room.sync');
    $('#resync').addEventListener('click', resync);

    $('#pick').addEventListener('click', () => $('#file').click());
    $('#file').addEventListener('change', (e) => {
      const file = e.target.files && e.target.files[0];
      if (file) openLocalFile(file);
      e.target.value = '';
    });

    $('#send').addEventListener('click', () => {
      const text = $('#message').value.trim();
      if (!text) return;
      const myName = state.name || I18N.t('room.guest');
      addMessage(I18N.t('room.you'), text, true);
      remember(state.me, myName, text);
      send('chat', 0, { text, name: myName });
      $('#message').value = '';
    });
    $('#message').addEventListener('keydown', (e) => {
      if (e.key === 'Enter') $('#send').click();
    });

    const toApp = (name) => {
      const bridge = window.flutter_inappwebview;
      if (!window.__togetherlyChrome || !bridge || typeof bridge.callHandler !== 'function') return false;
      bridge.callHandler(name, { url: shareLink() });
      return true;
    };
    $('#back').addEventListener('click', () => { toApp('watchBack'); });

    // Сворачивание шапки: выбор помним на этом устройстве.
    const fold = (on) => {
      document.body.classList.toggle('top-folded', on);
      $('#unfold').hidden = !on;
      try { localStorage.setItem('tw.topFolded', on ? '1' : '0'); } catch (_) {}
      // Плеер и чат пересчитывают высоту по resize.
      window.dispatchEvent(new Event('resize'));
    };
    $('#fold').addEventListener('click', () => fold(true));
    $('#unfold').addEventListener('click', () => fold(false));
    try { if (localStorage.getItem('tw.topFolded') === '1') fold(true); } catch (_) {}
    const share = $('#share');
    if (share) {
      share.addEventListener('click', () => {
        if (toApp('watchShare')) return;
        navigator.share({ url: shareLink() }).catch(() => {});
      });
    }
    $('#copy').addEventListener('click', async () => {
      if (toApp('watchCopy')) {
        setStatus(I18N.t('room.copied'), true);
        return;
      }
      try {
        await navigator.clipboard.writeText(shareLink());
        setStatus(I18N.t('room.copied'), true);
      } catch (_) {
        setStatus(shareLink());
      }
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', start);
  } else {
    start();
  }
})();
