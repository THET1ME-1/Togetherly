/* Очередь просмотра: общий список роликов пары, как плейлист в YouTube.
 *
 * Список один на двоих и тот же, что «Что посмотрим» на экране приложения.
 * Правки летят партнёру сообщением `queue` и сразу ложатся в базу: пишет тот,
 * кто правил. Новая сборка — мостом `watchQueue`, прежняя и браузер — сами,
 * через `/api/watch/queue` по входу в аккаунт. Писать нечем (вошли без
 * аккаунта) — сообщение несёт `keep`, и записывает страница партнёра.
 *
 * Порядок — число `ord`: переставить значит поменять его одной строке, а не
 * переписать весь список, поэтому правки двоих не затирают друг друга.
 *
 * Проверяет tests/room-queue.test.js.
 */
window.RoomQueue = (() => {
  'use strict';

  const LIMIT = 100;

  /** Настоящие ссылки из вставленного текста: по одной на строку или вперемешку. */
  const linksOf = (text) => [...new Set(String(text || '').split(/\s+|(?=https?:\/\/)/i).map((s) => s.trim()).filter(Boolean))];

  /** [room]: `playable(raw)` — очищенная ссылка или '', `app(name, data)`,
   *  `server(body)` — ответ сервера или null, `card(url)`, `pair()` — комната пары,
   *  `send(data)`, `play(item)`, `note(text)`, `thumb(url)`. */
  return function create(room) {
    const $ = (sel) => document.querySelector(sel);
    let items = [];
    let store = '';             // кто хранит: 'app', 'site' или пока никто
    let unsaved = [];           // правки, сделанные до того, как это узнали
    let batch = [];             // правки, что уйдут на сервер одним запросом
    let batchTimer = 0;
    let sending = Promise.resolve();
    let drag = null;

    const sort = () => items.sort((a, b) => a.ord - b.ord || (a.url < b.url ? -1 : 1));
    const nameOf = (it) => it.title || it.url.replace(/^https?:\/\/(www\.|m\.)?/, '').slice(0, 60);

    // ── правки ──

    /** Применить правку у себя. */
    function take(op) {
      const url = String(op.url || '');
      if (!url) return;
      const at = items.findIndex((i) => i.url === url);
      if (op.drop) {
        if (at >= 0) items.splice(at, 1);
      } else {
        const ord = Number(op.ord);
        const next = { url, title: String(op.title || ''), thumb: String(op.thumb || ''), at: Number(op.at) || 0, ord: isFinite(ord) ? ord : tail() };
        if (at >= 0) items[at] = Object.assign({}, items[at], next, { title: next.title || items[at].title, thumb: next.thumb || items[at].thumb });
        else if (items.length < LIMIT) items.push(next);
      }
      sort();
      if (!drag) draw();
    }

    const failed = () => room.note(RoomWords.t('queueFailed'));

    /** Правка в базу. На сервер они идут пачкой и строго по очереди: иначе
     *  «добавил» и «убрал» одной ссылки могли бы прийти наоборот. */
    function keep(op) {
      if (store === 'app') {
        Promise.resolve(room.app('watchQueue', op)).then((ok) => { if (ok !== true) failed(); });
        return;
      }
      batch.push(op);
      clearTimeout(batchTimer);
      batchTimer = setTimeout(flush, 250);
    }
    function flush() {
      clearTimeout(batchTimer);
      if (!batch.length) return;
      const ops = JSON.stringify(batch);
      batch = [];
      sending = sending.then(async () => {
        let res = await room.server({ ops });
        if (!res) {
          // Связь моргнула: правка — это «сделай так», повтор ничего не портит.
          await new Promise((r) => setTimeout(r, 2000));
          res = await room.server({ ops });
        }
        if (!res || !res.ok) failed();
      });
    }

    /** Узнать, кто хранит, и забрать сохранённое. Зовут после каждого входа в
     *  комнату: войти в аккаунт могли уже на странице. */
    let loading = false;
    async function load() {
      if (store || loading) return;
      loading = true;
      let saved = await room.app('watchQueue', { get: true });
      let by = 'app';
      if (!Array.isArray(saved)) {
        const res = await room.server({});
        saved = res && res.items;
        by = 'site';
      }
      loading = false;
      if (!Array.isArray(saved)) { shown(); return; }
      store = by;
      const mine = unsaved;
      unsaved = [];
      saved.forEach(take);
      // Накидали, пока ждали ответа: сохранённое этих правок не знает.
      mine.forEach((op) => { take(op); keep(op); });
      shown();
      if (items.length) room.send({ all: list() });
    }

    /** Без хранения вкладку в комнате пары не показываем: список пропал бы,
     *  как только оба вышли. Прислал партнёр — значит, хранит он. */
    function shown() {
      $('#tabQueue').hidden = room.pair() && !store && !items.length;
    }
    const list = () => items.map((i) => Object.assign({}, i));

    /** Моя правка: себе, партнёру и в базу. */
    function edit(op) {
      take(op);
      room.send({ op: Object.assign({ keep: !store }, op) });
      if (store) keep(op); else unsaved.push(op);
    }

    /** Место в конце: время в секундах, поэтому новые всегда ниже старых. */
    const tail = () => Math.max(Date.now() / 1000, items.length ? items[items.length - 1].ord + 1 : 0);

    async function add(text) {
      const raw = linksOf(text);
      const urls = raw.map(room.playable).filter(Boolean);
      const fresh = [...new Set(urls)].filter((u) => !items.some((i) => i.url === u));
      if (!urls.length) { room.note(RoomWords.t('queueBad')); return false; }
      if (items.length + fresh.length > LIMIT) room.note(RoomWords.t('queueFull', { n: LIMIT }));
      fresh.slice(0, LIMIT - items.length).forEach((url) => edit({ url, title: '', thumb: room.thumb(url), ord: tail() }));
      // Названия приезжают следом, по три за раз: сотня ссылок не должна
      // стать сотней одновременных запросов. До тех пор в строке адрес.
      const ask = async () => {
        for (let url = fresh.shift(); url; url = fresh.shift()) {
          const card = await room.card(url);
          const it = items.find((i) => i.url === url);
          if (card && it && (card.title || card.thumb)) edit(Object.assign({}, it, { title: card.title || it.title, thumb: it.thumb || card.thumb || '' }));
        }
      };
      ask(); ask(); ask();
      return true;
    }

    /** Поставить строку [url] на место [to]. */
    function move(url, to) {
      const it = items.find((i) => i.url === url);
      const rest = items.filter((i) => i.url !== url);
      const spot = Math.max(0, Math.min(to, rest.length));
      if (!it || items.indexOf(it) === spot) { draw(); return; }
      const before = rest[spot - 1], after = rest[spot];
      const ord = !before ? after.ord - 1 : !after ? before.ord + 1 : (before.ord + after.ord) / 2;
      edit(Object.assign({}, it, { ord }));
    }

    const drop = (url) => edit({ url, drop: true });
    /** Включённый уходит из очереди, но в «Недавних» остаётся: `played`. */
    function play(it) { if (!it) return; edit({ url: it.url, drop: true, played: true }); room.play(it); }

    // ── вид ──

    function draw() {
      const n = items.length;
      $('#tabQueueN').textContent = n ? String(n) : '';
      $('#tabQueueN').hidden = !n;
      shown();
      const list = $('#queue');
      list.dataset.empty = RoomWords.t('queueEmpty');
      list.textContent = '';
      items.forEach((it) => {
        const row = document.createElement('li');
        row.className = 'q';
        row.dataset.url = it.url;
        row.innerHTML = '<button class="q__grip" type="button"><svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M5 9h14M5 15h14"/></svg></button>'
          + '<button class="q__play" type="button"><span class="q__pic"><svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor" aria-hidden="true"><path d="M8 5.5v13l11-6.5z"/></svg></span><b></b></button>'
          + '<button class="q__drop" type="button"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg></button>';
        row.querySelector('b').textContent = nameOf(it);
        row.querySelector('.q__grip').setAttribute('aria-label', RoomWords.t('queueMove'));
        row.querySelector('.q__drop').setAttribute('aria-label', RoomWords.t('queueDrop'));
        if (/^https:\/\//.test(it.thumb)) {
          const img = new Image();
          img.alt = '';
          img.loading = 'lazy';
          img.onerror = () => img.remove();
          img.src = it.thumb;
          row.querySelector('.q__pic').appendChild(img);
        }
        list.appendChild(row);
      });
    }

    /** Перетаскивание за ручку. Остальной список прокручивается как обычно. */
    function grab(e) {
      const grip = e.target.closest('.q__grip');
      if (!grip || drag) return;
      e.preventDefault();
      const row = grip.closest('.q');
      const rows = [...$('#queue').children];
      const step = row.offsetHeight + 4;
      drag = { row, rows, from: rows.indexOf(row), to: rows.indexOf(row), y: e.clientY, step, scroll: $('#queue').scrollTop, id: e.pointerId };
      row.classList.add('q--up');
      grip.setPointerCapture(e.pointerId);
    }
    function pull(e) {
      if (!drag || e.pointerId !== drag.id) return;
      const box = $('#queue');
      // У края список подматывается: длинную очередь иначе не переставить.
      const r = box.getBoundingClientRect();
      if (e.clientY < r.top + 36) box.scrollTop -= 8;
      if (e.clientY > r.bottom - 36) box.scrollTop += 8;
      const dy = e.clientY - drag.y + box.scrollTop - drag.scroll;
      drag.row.style.transform = `translateY(${dy}px)`;
      drag.to = Math.max(0, Math.min(drag.rows.length - 1, drag.from + Math.round(dy / drag.step)));
      drag.rows.forEach((row, i) => {
        if (row === drag.row) return;
        const shift = i > drag.from && i <= drag.to ? -1 : i < drag.from && i >= drag.to ? 1 : 0;
        row.style.transform = shift ? `translateY(${shift * drag.step}px)` : '';
      });
    }
    function release(e) {
      if (!drag || e.pointerId !== drag.id) return;
      const { row, to } = drag;
      const cancelled = e.type === 'pointercancel';
      drag = null;
      if (cancelled) draw(); else move(row.dataset.url, to);
    }

    function tab(queue) {
      document.body.classList.toggle('queue-tab', queue);
      $('#tabChat').setAttribute('aria-selected', String(!queue));
      $('#tabQueue').setAttribute('aria-selected', String(queue));
    }

    function mount() {
      const list = $('#queue');
      list.addEventListener('pointerdown', grab);
      list.addEventListener('pointermove', pull);
      list.addEventListener('pointerup', release);
      list.addEventListener('pointercancel', release);
      list.addEventListener('keydown', (e) => {
        const row = e.target.closest('.q');
        const by = e.key === 'ArrowUp' ? -1 : e.key === 'ArrowDown' ? 1 : 0;
        if (!row || !by || !e.target.closest('.q__grip')) return;
        e.preventDefault();
        const { url } = row.dataset;
        move(url, items.findIndex((i) => i.url === url) + by);
        const again = [...list.children].find((r) => r.dataset.url === url);
        if (again) again.querySelector('.q__grip').focus();
      });
      list.addEventListener('click', (e) => {
        const row = e.target.closest('.q');
        if (!row) return;
        if (e.target.closest('.q__drop')) drop(row.dataset.url);
        else if (e.target.closest('.q__play')) play(items.find((i) => i.url === row.dataset.url));
      });
      $('#tabChat').addEventListener('click', () => tab(false));
      $('#tabQueue').addEventListener('click', () => tab(true));
      const link = $('#queueLink');
      link.placeholder = RoomWords.t('queueLink');
      const submit = async () => { if (await add(link.value)) link.value = ''; };
      $('#queueAdd').addEventListener('click', submit);
      link.addEventListener('keydown', (e) => { if (e.key === 'Enter') submit(); });
      // Закрыли комнату сразу после правки: недосланное уходит вдогонку.
      window.addEventListener('pagehide', flush);
      draw();
    }

    return {
      mount,
      load,
      add,
      drop,
      play,
      first: () => items[0] || null,
      has: (url) => items.some((i) => i.url === url),
      list,
      /** Сообщение партнёра: одна правка или весь список вошедшему. */
      theirs(data) {
        if (Array.isArray(data.all)) { data.all.slice(0, LIMIT).forEach((i) => { if (!items.some((x) => x.url === i.url)) take(i); }); return; }
        const op = data.op || {};
        take(op);
        if (op.keep && store) keep(op);
      },
    };
  };
})();
