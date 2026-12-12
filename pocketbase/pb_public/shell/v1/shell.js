/* ══════════════════════════════════════════════════════════════════
   Оболочка Togetherly: одна шапка и один подвал на все сайты.

     <script src="https://togetherly.day/shell/v1/shell.js" data-site="games"></script>

   Скрипт сам вставляет шапку первым элементом <body> и подвал последним,
   подсвечивает текущий сайт и рисует состояние аккаунта.

   Аккаунт общий, и держится это на ОДНОЙ вещи: токен сессии живёт в cookie
   с Domain=.togetherly.day, а не в localStorage. Хранилище привязано к
   origin, поэтому вход на профиле для игр был бы невидим. Читает и пишет
   cookie только этот файл — сайты зовут TG.token() и TG.setToken().
   ══════════════════════════════════════════════════════════════════ */
(function () {
  'use strict';

  var API   = 'https://togetherly.day';
  var COOK  = 'tg_session';
  var PAIR  = 'tg_pair';
  var self  = document.currentScript;
  var SITE  = (self && self.dataset.site) || '';
  var NOHEAD = self && self.dataset.head === 'off';
  /* Язык у игр — это РАЗНЫЕ адреса (/en/...), а не переключатель в скрипте:
     иначе поисковик видит одну страницу и весь нерусский трафик теряется.
     Поэтому сайт сам передаёт, куда ведёт вторая версия этой же страницы. */
  var LANG    = (self && self.dataset.lang) || '';
  var LANGALT = (self && self.dataset.langAlt) || '';
  var NOFOOT = self && self.dataset.foot === 'off';

  var SITES = [
    { id: 'app',     name: 'Приложение', icon: 'smartphone', href: 'https://togetherly.day/' },
    { id: 'games',   name: 'Игры',       icon: 'joystick',   href: 'https://games.togetherly.day/' },
    { id: 'profile', name: 'Профиль',    icon: 'mail',       href: 'https://profile.togetherly.day/' },
    { id: 'watch',   name: 'Смотреть',   icon: 'movie',      href: 'https://togetherly.day/watch/room/' },
  ];
  var TITLES = { app: '', games: 'игры', profile: 'профиль', watch: 'просмотр' };

  /* ── cookie на общий домен ─────────────────────────────────────
     Срок — год: PocketBase сам решает, жив ли токен, а короткая кука
     выкидывала бы человека раньше времени. */
  function readCookie(name) {
    var m = document.cookie.match(new RegExp('(?:^|; )' + name + '=([^;]*)'));
    return m ? decodeURIComponent(m[1]) : '';
  }
  function writeCookie(name, value, days) {
    var host = location.hostname;
    var base = /(^|\.)togetherly\.day$/.test(host) ? '; Domain=.togetherly.day' : '';
    var exp = days > 0
      ? '; Max-Age=' + (days * 86400)
      : '; Expires=Thu, 01 Jan 1970 00:00:00 GMT';
    document.cookie = name + '=' + encodeURIComponent(value) + '; Path=/' + base + exp +
      '; SameSite=Lax' + (location.protocol === 'https:' ? '; Secure' : '');
  }

  /* Тема тоже общая: выбрал тёмную на играх — она тёмная и в профиле.
     Поэтому cookie, а не localStorage. Сайт может не поддерживать тему вовсе
     (лендинг) — тогда атрибут просто никем не читается и ничего не портит. */
  var THEME = 'tg_theme';
  function applyTheme(mode) {
    document.documentElement.setAttribute('data-theme', mode);
    writeCookie(THEME, mode, 365);
    var b = document.querySelector('.tg-theme');
    if (b) {
      b.querySelector('.tg-ms').textContent = mode === 'dark' ? 'light_mode' : 'dark_mode';
      b.title = mode === 'dark' ? 'Светлая тема' : 'Тёмная тема';
    }
  }

  var TG = window.TG = {
    api: API,
    theme: function () { return document.documentElement.getAttribute('data-theme') || 'light'; },
    setTheme: applyTheme,
    token: function () { return readCookie(COOK); },
    setToken: function (t) { writeCookie(COOK, t || '', t ? 365 : 0); },
    signOut: function () { TG.setToken(''); writeCookie(PAIR, '', 0); location.reload(); },
    /* Перерисовать шапку после входа или выхода: она строится один раз при
       загрузке, и без этого остаётся гостевой на том самом сайте, где человек
       только что вошёл. */
    refresh: function () {
      TG._me = null;
      var old = document.querySelector('.tg-shell-head');
      if (old) old.replaceWith(buildHead());
    },
    /* Профиль спрашиваем один раз на страницу: имя и аватар нужны только шапке. */
    me: function () {
      if (TG._me) return TG._me;
      var t = TG.token();
      if (!t) return (TG._me = Promise.resolve(null));
      var want = TG.pairId();
      TG._me = fetch(API + '/api/profile/web' + (want ? '?pair=' + encodeURIComponent(want) : ''),
        { headers: { Authorization: t } })
        .then(function (r) { return r.ok ? r.json() : null; })
        .then(function (d) {
          // Сервер мог отказать в выборе (пара распалась) и отдать другую —
          // кука повторяет его ответ, иначе сервис игр звал бы не ту пару.
          if (d && d.pair && d.pair.id && d.pair.id !== want) writeCookie(PAIR, d.pair.id, 365);
          return d;
        })
        .catch(function () { return null; });
      return TG._me;
    },
    /* Какая из пар выбрана на сайтах. Кука общая на все поддомены: выбрал
       партнёра в играх — тот же партнёр в профиле. */
    pairId: function () { return readCookie(PAIR); },
    setPair: function (id) {
      writeCookie(PAIR, id, 365);
      // Комнаты, приглашения и дома на странице уже спросили сервер про
      // прежнюю пару — проще и честнее открыть страницу заново.
      location.reload();
    },
  };

  /* Пару можно передать ссылкой: приложение открывает игры с той связью,
     что выбрана у человека в профиле (`?pair=<id>`). */
  var PAIR_ID = /^[A-Za-z0-9_-]{6,32}$/;
  (function () {
    var m = /[?&]pair=([^&#]+)/.exec(location.search);
    if (!m) return;
    var id = decodeURIComponent(m[1]);
    if (PAIR_ID.test(id)) writeCookie(PAIR, id, 365);
    // Параметр сделал своё — убираем из адреса: иначе перезагрузка после
    // выбора другой пары в листе вернула бы эту, а ссылкой «поделиться»
    // уехала бы чужая пара
    try {
      var u = new URL(location.href);
      u.searchParams.delete('pair');
      history.replaceState(history.state, '', u.pathname + u.search + u.hash);
    } catch (_) { /* старый браузер — адрес остаётся как был */ }
  })();

  /* Аватар бывает двух видов: внешняя ссылка у входа через сервисы и
     pb://media/<id>/<файл> у своих. Второй — защищённый файл, и прямая
     ссылка на него отвечает 404: нужен файловый токен, свой на человека.
     Берём один раз на страницу. */
  var fileToken = null;
  function avatarSrc(raw) {
    if (!raw) return Promise.resolve('');
    if (/^https?:/i.test(raw)) return Promise.resolve(raw);
    var m = /^pb:\/\/([^/]+)\/([^/]+)\/(.+)$/.exec(raw);
    if (!m) return Promise.resolve('');
    var url = API + '/api/files/' + m[1] + '/' + m[2] + '/' + m[3];
    if (fileToken !== null) {
      return Promise.resolve(fileToken ? url + '?token=' + encodeURIComponent(fileToken) : '');
    }
    return fetch(API + '/api/files/token', { method: 'POST', headers: { Authorization: TG.token() } })
      .then(function (r) { return r.json(); })
      .then(function (j) {
        fileToken = j.token || '';
        return fileToken ? url + '?token=' + encodeURIComponent(fileToken) : '';
      })
      .catch(function () { fileToken = ''; return ''; });
  }

  function el(tag, cls, html) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (html != null) n.innerHTML = html;
    return n;
  }
  function esc(s) {
    return String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;')
      .replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  /* ── шрифты ──────────────────────────────────────────────────
     Сайт мог не подключить Material Symbols — тогда вместо значков
     вылезли бы их имена словами. Добавляем, если тега ещё нет. */
  function ensureFonts() {
    var need = [
      'https://fonts.googleapis.com/css2?family=Unbounded:wght@400;600;700;800&family=Onest:wght@400;500;600;700&display=swap',
      'https://fonts.googleapis.com/css2?family=Material+Symbols+Rounded:opsz,wght,FILL,GRAD@24,400,1,0&display=block',
    ];
    need.forEach(function (href) {
      var key = href.split('family=')[1].split(':')[0];
      if (document.querySelector('link[href*="family=' + key + '"]')) return;
      var l = document.createElement('link');
      l.rel = 'stylesheet'; l.href = href;
      document.head.appendChild(l);
    });
  }

  /* ── меню аккаунта ───────────────────────────────────────────
     На широком экране выпадает под кнопкой, на телефоне выезжает
     снизу: до верхнего угла большим пальцем не дотянуться. */
  function closeMenu() {
    var m = document.querySelector('.tg-menu-wrap');
    if (m) m.remove();
    document.removeEventListener('keydown', onEsc);
  }
  function onEsc(e) { if (e.key === 'Escape') closeMenu(); }

  /* ── выбор партнёра ──────────────────────────────────────────────
     Повторяет лист «Выберите партнёра» из профиля приложения: аватар, имя,
     тип отношений его цветом, у выбранной обводка и галочка. */
  var T = LANG === 'en'
    ? { partner: 'Partner', pick: 'Select partner', close: 'Close', you: 'Partner',
        rel: { couple: 'In Love', married: 'Married', friends: 'Friends',
               buddies: 'Best Friends', custom: 'Custom Status' } }
    : { partner: 'Партнёр', pick: 'Выберите партнёра', close: 'Закрыть', you: 'Партнёр',
        rel: { couple: 'Влюблённые', married: 'Женаты', friends: 'Друзья',
               buddies: 'Лучшие друзья', custom: 'Свой статус' } };
  // Цвета типов — те же, что у строки в профиле приложения
  var REL_COLOR = { couple: '#E91E8C', married: '#9B59B6', friends: '#3498DB',
                    buddies: '#2ECC71', custom: 'var(--primary)' };

  function pairOf(pairs, id) {
    for (var i = 0; i < pairs.length; i++) if (pairs[i].id === id) return pairs[i];
    return pairs[0];
  }
  function pairName(p) {
    if (!p) return '';
    var names = (p.others || []).map(function (o) { return o.name || T.you; });
    return (names.join(', ') || T.you) + (p.more ? ' +' + p.more : '');
  }
  function relLabel(p) {
    if (p.type === 'custom' && p.label) return p.label;
    return T.rel[p.type] || T.rel.couple;
  }

  function openPairs(pairs, currentId) {
    closeMenu();
    var wrap = el('div', 'tg-menu-wrap tg-pairs-wrap');
    wrap.innerHTML = '<div class="tg-menu-scrim"></div>' +
      '<div class="tg-menu tg-pairs" role="dialog" aria-modal="true" aria-label="' + esc(T.pick) + '">' +
        '<div class="tg-grab"></div>' +
        '<div class="tg-pairs-head"><h3>' + esc(T.pick) + '</h3>' +
          '<button class="tg-icon tg-pairs-x" type="button" aria-label="' + esc(T.close) + '">' +
          '<span class="tg-ms">close</span></button></div>' +
        '<div class="tg-pairs-list"></div></div>';
    var list = wrap.querySelector('.tg-pairs-list');
    pairs.forEach(function (p) {
      var on = p.id === currentId;
      var first = (p.others || [])[0] || {};
      var letter = ((first.name || '?').trim().charAt(0) || '?').toUpperCase();
      var card = el('button', 'tg-pair' + (on ? ' on' : ''));
      card.type = 'button';
      card.setAttribute('aria-pressed', on ? 'true' : 'false');
      card.innerHTML = '<span class="tg-pair-ava">' + esc(letter) + '</span>' +
        '<span class="tg-pair-txt"><span class="tg-pair-nm">' + esc(pairName(p)) + '</span>' +
        '<span class="tg-pair-rel" style="color:' + (REL_COLOR[p.type] || REL_COLOR.couple) + '">' +
          esc(relLabel(p)) + '</span></span>' +
        (on ? '<span class="tg-ms tg-pair-ok">check_circle</span>' : '');
      card.addEventListener('click', function () {
        if (p.id === currentId) return closeMenu();
        closeMenu();
        TG.setPair(p.id);
      });
      // Буква остаётся, пока фото не доехало, и при мёртвой ссылке
      avatarSrc(first.avatar).then(function (src) {
        if (!src) return;
        var img = new Image();
        img.alt = '';
        img.onload = function () {
          var slot = card.querySelector('.tg-pair-ava');
          if (slot) { slot.textContent = ''; slot.append(img); }
        };
        img.src = src;
      });
      list.appendChild(card);
    });
    document.body.appendChild(wrap);
    wrap.querySelector('.tg-menu-scrim').addEventListener('click', closeMenu);
    wrap.querySelector('.tg-pairs-x').addEventListener('click', closeMenu);
    document.addEventListener('keydown', onEsc);
    var chosen = wrap.querySelector('.tg-pair.on') || wrap.querySelector('.tg-pair');
    if (chosen) chosen.focus({ preventScroll: true });
  }

  function openMenu(anchor) {
    closeMenu();
    var wrap = el('div', 'tg-menu-wrap');
    var items = [
      ['account_circle', 'Перейти в профиль', 'https://profile.togetherly.day/'],
      ['smartphone', 'Перейти в приложение', API + '/'],
    ];
    wrap.innerHTML = '<div class="tg-menu-scrim"></div><div class="tg-menu" role="menu">' +
      items.map(function (i) {
        return '<a class="tg-menu-i" role="menuitem" href="' + i[2] + '">' +
          '<span class="tg-ms">' + i[0] + '</span>' + esc(i[1]) + '</a>';
      }).join('') +
      '<button class="tg-menu-i tg-menu-out" role="menuitem" type="button">' +
        '<span class="tg-ms">logout</span>Выйти из аккаунта</button></div>';

    document.body.appendChild(wrap);
    wrap.querySelector('.tg-menu-scrim').addEventListener('click', closeMenu);
    wrap.querySelector('.tg-menu-out').addEventListener('click', function () {
      closeMenu(); TG.signOut();
    });
    document.addEventListener('keydown', onEsc);

    // Партнёр — первой строкой, если пар больше одной: как строка «Партнёр»
    // в профиле приложения, она открывает лист «Выберите партнёра».
    TG.me().then(function (d) {
      var pairs = (d && d.pairs) || [];
      if (pairs.length < 2 || !wrap.isConnected) return;
      var cur = pairOf(pairs, d.pair && d.pair.id);
      var row = el('button', 'tg-menu-i tg-pair-row');
      row.type = 'button';
      row.setAttribute('role', 'menuitem');
      row.innerHTML = '<span class="tg-ms">person</span>' +
        '<span class="tg-pair-txt"><span class="tg-pair-k">' + esc(T.partner) + '</span>' +
        '<span class="tg-pair-v">' + esc(pairName(cur)) + '</span></span>' +
        '<span class="tg-ms tg-pair-go">chevron_right</span>';
      row.addEventListener('click', function () { openPairs(pairs, cur && cur.id); });
      var menu = wrap.querySelector('.tg-menu');
      menu.insertBefore(el('div', 'tg-menu-sep'), menu.firstChild);
      menu.insertBefore(row, menu.firstChild);
    });

    // На широком экране прижимаем к кнопке; на узком лист и так внизу.
    if (window.innerWidth > 720 && anchor) {
      var r = anchor.getBoundingClientRect();
      var menu = wrap.querySelector('.tg-menu');
      menu.classList.add('tg-menu-pop');
      menu.style.top = Math.round(r.bottom + 8) + 'px';
      menu.style.right = Math.round(document.documentElement.clientWidth - r.right) + 'px';
    }
  }

  /* ── шапка ── */
  /* Нижний лист навигации для телефона. Четыре сайта плюс язык в одну строку
     на 393 точках не встают, а прокрутка вбок прячет их насовсем. */
  /* Лист «Выберите партнёра» по просьбе страницы: ёлка на сайте игр
     спрашивает, с кем человек вешает игрушку. Пар меньше двух — false. */
  TG.pickPair = function () {
    return TG.me().then(function (d) {
      var pairs = (d && d.pairs) || [];
      if (pairs.length < 2) return false;
      var cur = pairOf(pairs, d.pair && d.pair.id);
      openPairs(pairs, cur && cur.id);
      return true;
    });
  };

  function openNav() {
    closeMenu();
    var wrap = el('div', 'tg-menu-wrap tg-nav-wrap');
    var sites = SITES.map(function (x) {
      return '<a class="tg-menu-i' + (x.id === SITE ? ' on' : '') + '" href="' + x.href + '">' +
        '<span class="tg-ms">' + x.icon + '</span>' + esc(x.name) + '</a>';
    }).join('');
    var lang = (LANG && LANGALT)
      ? '<div class="tg-menu-sep"></div><a class="tg-menu-i" href="' + esc(LANGALT) + '">' +
        '<span class="tg-ms">translate</span>' +
        (LANG === 'ru' ? 'English version' : 'Русская версия') + '</a>'
      : '';
    wrap.innerHTML = '<div class="tg-menu-scrim"></div><div class="tg-menu" role="menu">' +
      sites + lang + '</div>';
    document.body.appendChild(wrap);
    wrap.querySelector('.tg-menu-scrim').addEventListener('click', closeMenu);
    document.addEventListener('keydown', onEsc);
  }

  function buildHead() {
    var head = el('header', 'tg-shell-head');
    var tail = TITLES[SITE] ? '&nbsp;<span class="tg-site">· ' + esc(TITLES[SITE]) + '</span>' : '';
    head.innerHTML =
      '<button class="tg-icon tg-burger" type="button" aria-label="Меню">' +
        '<span class="tg-ms">menu</span></button>' +
      '<a class="tg-brand" href="' + (SITE === 'app' ? '/' : API + '/') + '">' +
        '<img src="' + API + '/shell/v1/app-icon.webp" alt="" width="30" height="30">' +
        'Togetherly' + tail + '</a>' +
      '<nav class="tg-switch">' + SITES.map(function (s) {
        return '<a href="' + s.href + '"' + (s.id === SITE ? ' class="on"' : '') + '>' +
          '<span class="tg-ms">' + s.icon + '</span><span>' + esc(s.name) + '</span></a>';
      }).join('') + '</nav>' +
      '<span class="tg-sp"></span>' +
      (LANG && LANGALT
        ? '<nav class="tg-switch tg-lang">' +
            '<a class="on" href="' + esc(location.pathname) + '">' + esc(LANG.toUpperCase()) + '</a>' +
            '<a href="' + esc(LANGALT) + '">' + esc(LANG === 'ru' ? 'EN' : 'RU') + '</a>' +
          '</nav>'
        : '') +
      '<button class="tg-icon tg-theme" type="button" title="Тёмная тема">' +
        '<span class="tg-ms">dark_mode</span></button>' +
      '<span class="tg-account"></span>';

    head.querySelector('.tg-burger').addEventListener('click', openNav);
    head.querySelector('.tg-theme').addEventListener('click', function () {
      applyTheme(TG.theme() === 'dark' ? 'light' : 'dark');
    });

    var box = head.querySelector('.tg-account');
    if (!TG.token()) {
      box.innerHTML = '<a class="tg-enter" href="https://profile.togetherly.day/">Войти</a>';
    } else {
      // Пока профиль едет, показываем нейтральный кружок: пустое место в шапке
      // прыгает, когда данные доезжают.
      box.innerHTML = '<button class="tg-acc" type="button" aria-haspopup="menu">' +
        '<span class="tg-ava tg-ms" style="font-size:16px">person</span></button>';
      box.querySelector('.tg-acc').addEventListener('click', function (ev) {
        openMenu(ev.currentTarget);
      });
      TG.me().then(function (d) {
        var p = d && d.pair && (d.pair.names || []).filter(function (x) { return x.me; })[0];
        if (!p) p = d && d.pair && (d.pair.names || [])[0];
        if (!p) return;
        var letter = (p.name || '?').trim().charAt(0).toUpperCase();
        var a = box.querySelector('.tg-acc');
        a.innerHTML = '<span class="tg-ava">' + esc(letter) + '</span>' +
          '<span class="tg-nm">' + esc(p.name || '') + '</span>';
        // Буква остаётся, пока картинка не доехала, и возвращается при мёртвой
        // ссылке: пустой кружок читается как поломка.
        avatarSrc(p.avatar).then(function (src) {
          if (!src) return;
          var img = new Image();
          img.alt = '';
          img.onload = function () {
            var slot = a.querySelector('.tg-ava');
            if (slot) { slot.innerHTML = ''; slot.append(img); }
          };
          img.src = src;
        });
      });
    }
    return head;
  }

  /* ── подвал ── */
  function buildFoot() {
    var col = function (title, links) {
      return '<div class="tg-col"><h5>' + title + '</h5><ul>' + links.map(function (l) {
        return '<li><a href="' + l[1] + '">' + esc(l[0]) + '</a></li>';
      }).join('') + '</ul></div>';
    };
    var f = el('footer', 'tg-shell-foot');
    f.innerHTML =
      '<div class="tg-foot-in"><div class="tg-cols">' +
        '<div class="tg-about"><h4>Togetherly</h4>' +
        '<p>Приложение для двоих: общая лента воспоминаний, чат, холст на двоих, ' +
        'совместный просмотр и виджеты на экране телефона.</p>' +
        '<div class="tg-stores">' +
          '<a class="tg-store" href="https://play.google.com/store/apps/details?id=com.togetherly.love">' +
            '<span class="tg-ms">android</span>Google Play</a>' +
          '<a class="tg-store" href="https://apps.apple.com/app/id6748585863">' +
            '<span class="tg-ms">phone_iphone</span>App Store</a>' +
          '<a class="tg-store" href="https://github.com/THET1ME-1/Togetherly/releases/latest">' +
            '<span class="tg-ms">download</span>APK</a>' +
        '</div></div>' +
        col('ПРОДУКТ', [['Приложение', API + '/'], ['Togetherly+', API + '/#plus'],
                        ['Виджеты', API + '/#widgets'], ['Совместный просмотр', API + '/watch/room/']]) +
        col('САЙТЫ', [['Игры для пар', 'https://games.togetherly.day/'],
                      ['Профиль пары', 'https://profile.togetherly.day/'],
                      ['Открытая разработка', 'https://github.com/THET1ME-1/Togetherly']]) +
        col('ПОДДЕРЖКА', [['Написать в бот', 'https://t.me/TogetherlyBugsBot'],
                          ['Удалить аккаунт', API + '/delete-account/'],
                          ['Безопасность детей', API + '/child-safety/']]) +
      '</div>' +
      '<div class="tg-legal"><span>© ' + new Date().getFullYear() + ' Togetherly</span>' +
        '<span class="tg-sp"></span>' +
        '<a href="' + API + '/privacy-policy/">Конфиденциальность</a>' +
        '<a href="' + API + '/terms/">Условия</a>' +
        '<a href="https://t.me/TogetherlyBugsBot">Контакты</a>' +
      '</div></div><div class="tg-word">TOGETHERLY</div>';
    return f;
  }

  function mount() {
    ensureFonts();
    // Тему ставим ДО вставки шапки: иначе первый кадр рисуется в чужой.
    applyTheme(readCookie(THEME) ||
      (window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'));
    if (!NOHEAD && !document.querySelector('.tg-shell-head')) {
      document.body.insertBefore(buildHead(), document.body.firstChild);
    }
    if (!NOFOOT && !document.querySelector('.tg-shell-foot')) {
      document.body.appendChild(buildFoot());
    }
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', mount);
  else mount();
})();
