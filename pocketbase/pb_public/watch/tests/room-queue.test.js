/* Очередь просмотра (room/queue.js).
 *
 *  1. несколько ссылок разом, повторы и негодные отсеяны; список у обоих и в базе;
 *  2. порядок меняется пальцем и стрелками, у партнёра тоже;
 *  3. из браузера правку записывает приложение партнёра;
 *  4. ролик кончился: следующий включается сам обоим и уходит из очереди,
 *     «Не надо» останавливает обоих;
 *  5. сохранённая очередь на месте при входе, продолжает с запомненной секунды;
 *  6. прежняя сборка и сайт хранят через сервер: оба вышли и вернулись — список цел.
 *
 * Запуск: node pocketbase/pb_public/watch/tests/room-queue.test.js
 */
const { chromium } = require('/home/alelx/.hermes/hermes-agent/node_modules/playwright');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..');
const PORT = Number(process.env.PORT) || 8814;
const HOST = 'http://127.0.0.1:' + PORT;
const PROD = 'https://togetherly.day';
const FILM = PROD + '/watch/tests/clip60.mp4';
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.woff2': 'font/woff2', '.jpg': 'image/jpeg', '.png': 'image/png', '.svg': 'image/svg+xml' };

/** Сервер очереди в памяти: ключ — комната. Настоящий проверяет
 *  pocketbase/watch_queue.test.py. */
const base = {};
let queueDown = false;
const queueApi = (req, res) => {
  let text = '';
  req.on('data', (c) => { text += c; });
  req.on('end', () => {
    const say = (code, data) => { res.writeHead(code, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(data)); };
    if (queueDown || !req.headers.authorization) { say(401, { ok: false }); return; }
    const body = JSON.parse(text);
    const rows = base[body.room] = base[body.room] || {};
    if (!body.ops) { say(200, { ok: true, items: Object.values(rows) }); return; }
    JSON.parse(body.ops).forEach((op) => { if (op.drop) delete rows[op.url]; else rows[op.url] = Object.assign({ at: 0 }, rows[op.url], op); });
    say(200, { ok: true });
  });
};

const serve = () => new Promise((done) => {
  const srv = http.createServer((req, res) => {
    if (req.url === '/api/watch/queue') { queueApi(req, res); return; }
    if (req.url.startsWith('/api/link/preview')) {
      const n = (decodeURIComponent(req.url).match(/n=(\d+)/) || [])[1];
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ success: true, title: 'Ролик ' + n, image: '' }));
      return;
    }
    if (req.url.startsWith('/api/')) {
      const up = https.request(PROD + req.url, { method: req.method,
        headers: { 'content-type': req.headers['content-type'] || 'application/json' } },
      (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res); });
      req.pipe(up);
      return;
    }
    let p = decodeURIComponent(req.url.split('?')[0]);
    if (p.endsWith('/')) p += 'index.html';
    const file = path.join(ROOT, p);
    if (!file.startsWith(ROOT) || !fs.existsSync(file)) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream' });
    res.end(fs.readFileSync(file));
  }).listen(PORT, () => done(srv));
});

let ok = true;
const check = (name, good, extra = '') => { console.log((good ? '  ✓ ' : '  ✗ ') + name, extra); if (!good) ok = false; };
const newRoom = async () => (await (await fetch(PROD + '/api/watch/new', { method: 'POST' })).json()).room;
const src = (p) => p.evaluate(() => (document.querySelector('#player video') || {}).src || '');
const time = (p) => p.evaluate(() => (document.querySelector('#player video') || {}).currentTime || 0);
const seen = (p, sel) => p.locator(sel).isVisible();

const SHOT = '/tmp/claude-1000/s/801153113000/scratchpad/';


const clip = (n) => PROD + '/watch/tests/clip60.mp4?n=' + n + '.mp4';

(async () => {
  const srv = await serve();
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required', '--mute-audio'] });
  /** [saved] — очередь из базы; null — браузер без приложения; [old] —
   *  выпущенная сборка: мост есть, про очередь не знает, вход передаёт. */
  const open = async (room, { url = '', saved = [], old = false, w = 393, h = 852 } = {}) => {
    const ctx = await browser.newContext({ viewport: { width: w, height: h }, hasTouch: true });
    if (old) {
      saved = null;
      await ctx.addInitScript(() => {
        window.__togetherlyAuth = { token: 'test', name: 'Тест' };
        window.flutter_inappwebview = { callHandler: () => Promise.resolve(null) };
      });
    }
    if (saved) {
      await ctx.addInitScript((list) => {
        window.__calls = [];
        window.__togetherlyChrome = 1;
        window.flutter_inappwebview = { callHandler: (name, arg) => {
          window.__calls.push({ name, arg });
          if (name === 'watchQueue') return Promise.resolve(arg.get ? list : true);
          if (name === 'watchCard') return Promise.resolve({ title: 'Ролик ' + (arg.url.match(/n=(\d+)/) || [])[1], thumb: '' });
          return Promise.resolve(null);
        } };
      }, saved);
    }
    const page = await ctx.newPage();
    page.on('pageerror', (e) => check('без ошибок на странице', false, e.message));
    await page.goto(HOST + '/watch/room/?ny=0&lang=ru' + (url ? '&src=' + encodeURIComponent(url) : '') + '#' + room, { waitUntil: 'domcontentloaded' });
    await page.waitForFunction(() => /\d|один/.test(document.querySelector('#viewers').textContent), null, { timeout: 12000 });
    await page.waitForTimeout(1200);
    return page;
  };
  const names = (p) => p.evaluate(() => [...document.querySelectorAll('.q b')].map((b) => b.textContent.replace('Ролик ', '')).join(''));
  const writes = (p) => p.evaluate(() => window.__calls.filter((c) => c.name === 'watchQueue' && !c.arg.get).map((c) => c.arg));
  const settle = (p, want) => p.waitForFunction((w) => [...document.querySelectorAll('.q b')].map((b) => b.textContent.replace('Ролик ', '')).join('') === w, want, { timeout: 5000 }).then(() => true, () => false);

  const listCase = async () => {
    const room = await newRoom();
    const [a, b] = [await open(room), await open(room)];
    await a.click('#tabQueue');
    await b.click('#tabQueue');
    await a.fill('#queueLink', [clip(1), clip(2), clip(1), 'https://ozon.ru/p/1', clip(3), clip(4)].join(' '));
    await a.click('#queueAdd');
    check('накидали четыре разом, лишнее отсеяно', await settle(a, '1234'), await names(a));
    check('у партнёра тот же список', await settle(b, '1234'), await names(b));
    check('поле очистилось, на вкладке число', (await a.inputValue('#queueLink')) === '' && (await a.textContent('#tabQueueN')) === '4');
    check('в базу легли все', new Set((await writes(a)).map((w) => w.url)).size === 4);
    check('партнёр второй раз не пишет', (await writes(b)).length === 0);
    await a.screenshot({ path: SHOT + 'queue.png' });

    // Пальцем: первую строку на третье место.
    const at = async (p, n) => { const r = await p.locator('.q__grip').nth(n).boundingBox(); return [r.x + r.width / 2, r.y + r.height / 2]; };
    const [x, y1] = await at(a, 0), [, y3] = await at(a, 2);
    await a.mouse.move(x, y1); await a.mouse.down();
    for (let i = 1; i <= 8; i++) await a.mouse.move(x, y1 + ((y3 - y1) * i) / 8);
    await a.screenshot({ path: SHOT + 'queue-drag.png' });
    await a.mouse.up();
    check('перетащили первый на третье место', await settle(a, '2314'), await names(a));
    check('порядок поменялся и у партнёра', await settle(b, '2314'), await names(b));
    check('в базу ушла одна строка', (await writes(a)).filter((w) => !w.drop).pop().url === clip(1));
    await b.locator('.q__grip').nth(3).focus();
    await b.keyboard.press('ArrowUp');
    check('стрелкой — тоже, и у первого видно', await settle(b, '2341') && await settle(a, '2341'), await names(a));
    await b.locator('.q__drop').nth(1).click();
    check('убрал один — ушло у обоих', await settle(b, '241') && await settle(a, '241'), await names(a));
    const late = await open(room, { saved: null });
    check('вошедший позже видит очередь', await settle(late, '241'), await names(late));
    await late.click('#tabQueue');
    await late.fill('#queueLink', clip(5));
    await late.press('#queueLink', 'Enter');
    await a.waitForFunction(() => document.querySelectorAll('.q').length === 4, null, { timeout: 5000 });
    await a.waitForTimeout(400);
    check('из браузера записало приложение', (await writes(a)).some((w) => w.url === clip(5)));
    check('негодная ссылка: отказ словами', await (async () => { await a.fill('#queueLink', 'https://ozon.ru/p/2'); await a.click('#queueAdd'); await a.waitForTimeout(200); return (await a.textContent('#note')).includes('не откроет') && (await a.inputValue('#queueLink')) !== ''; })());
  };
  const end = (p) => p.evaluate(() => document.querySelector('#player video').dispatchEvent(new Event('ended')));
  const saved = [{ url: clip(7), title: 'Ролик 7', thumb: '', ord: 10, at: 0 }, { url: clip(8), title: 'Ролик 8', thumb: '', ord: 20, at: 33 }];
  const nextCase = async () => {
    const room = await newRoom();
    const a = await open(room, { url: FILM, saved });
    await a.waitForSelector('#player video', { timeout: 12000 });
    const b = await open(room, { saved });
    await b.waitForSelector('#player video', { timeout: 12000 });
    check('сохранённая очередь на месте', await settle(a, '78'));
    await Promise.all([end(a), end(b)]);
    await a.waitForSelector('#upNext:not([hidden])', { timeout: 3000 });
    check('видно, что дальше и через сколько', /Дальше через \d: Ролик 7/.test(await a.textContent('#upNextText')), await a.textContent('#upNextText'));
    await a.screenshot({ path: SHOT + 'queue-next.png' });
    await b.click('#upNextStop');
    await a.waitForSelector('#upNext', { state: 'hidden', timeout: 3000 });
    await a.waitForTimeout(6500);
    check('«Не надо» остановило обоих', (await src(a)) === FILM && (await src(b)) === FILM);
    await Promise.all([end(a), end(b)]);
    await a.waitForFunction((u) => (document.querySelector('#player video') || {}).src === u, clip(7), { timeout: 12000 });
    await b.waitForFunction((u) => (document.querySelector('#player video') || {}).src === u, clip(7), { timeout: 5000 });
    check('следующий включился сам у обоих', true);
    check('и ушёл из очереди', await settle(a, '8') && await settle(b, '8'), await names(b));
    await a.click('#tabQueue');
    await a.click('.q__play');
    await b.waitForFunction((u) => (document.querySelector('#player video') || {}).src === u, clip(8), { timeout: 6000 });
    await b.waitForTimeout(3000);
    const [ta, tb] = [await time(a), await time(b)];
    check('нажали на строку — с запомненной секунды, вместе', ta >= 33 && Math.abs(ta - tb) < 2.5, `${ta.toFixed(1)} и ${tb.toFixed(1)}`);
    check('пусто — слова вместо пустоты', await a.evaluate(() => document.querySelectorAll('.q').length === 0 && document.querySelector('#queue').dataset.empty.length > 10));
  };
  const oldCase = async () => {
    const room = await newRoom();
    let [a, b] = [await open(room, { old: true }), await open(room, { old: true })];
    await a.click('#tabQueue');
    await b.click('#tabQueue');
    await a.fill('#queueLink', [clip(1), clip(2), clip(3)].join(' '));
    await a.click('#queueAdd');
    check('прежняя сборка: список у обоих, с названиями', await settle(a, '123') && await settle(b, '123'), await names(b));
    await b.locator('.q__grip').nth(2).focus();
    await b.keyboard.press('ArrowUp');
    await settle(a, '132');
    await a.locator('.q__drop').nth(0).click();
    await settle(b, '32');
    // Закрывают сразу после правки, не дожидаясь отправки пачки.
    await a.close();
    await b.close();
    await new Promise((r) => setTimeout(r, 1500));
    a = await open(room, { old: true });
    check('оба вышли и вернулись — очередь цела', await settle(a, '32'), await names(a));
    queueDown = true;
    await a.click('#tabQueue');
    await a.locator('.q__drop').nth(0).click();
    await a.waitForFunction(() => document.querySelector('#note').textContent.includes('не сохранилась'), null, { timeout: 6000 }).then(() => check('не легло в базу — сказано словами', true), () => check('не легло в базу — сказано словами', false));
    queueDown = false;
  };
  const sizeCase = async () => {
    const many = Array.from({ length: 30 }, (_, i) => ({ url: clip(100 + i), title: 'Очень длинное название ролика номер ' + i + ', которое не влезает в строку', thumb: '', ord: i + 1, at: 0 }));
    for (const [w, h] of [[320, 568], [1280, 760]]) {
      const p = await open(await newRoom(), { saved: many, w, h });
      await p.click('#tabQueue');
      const fits = await p.evaluate(() => {
        const box = document.querySelector('#queue'), side = document.querySelector('.side').getBoundingClientRect();
        const add = document.querySelector('.queue-add').getBoundingClientRect();
        return box.scrollHeight > box.clientHeight && box.scrollWidth <= box.clientWidth + 1 && add.bottom <= innerHeight && add.right <= innerWidth
          && [...document.querySelectorAll('.tab')].every((t) => t.getBoundingClientRect().right <= side.right);
      });
      check(w + ' точек: список листается, поле видно, вкладки в ряд', fits);
      await p.screenshot({ path: SHOT + 'queue-' + w + '.png' });
      await p.click('#tabChat');
      check(w + ' точек: чат вернулся', await seen(p, '#message') && !(await seen(p, '#queueLink')));
    }
  };

  const run = (name, fn) => fn().catch((e) => check(name, false, String(e.message).split('\n')[0]));
  await Promise.all([run('список', listCase), run('следующий', nextCase), run('прежняя сборка', oldCase), run('размеры', sizeCase)]);
  await browser.close();
  srv.close();
  console.log(ok ? '\nВСЁ ХОРОШО' : '\nЕСТЬ ПРОБЛЕМЫ');
  process.exit(ok ? 0 : 1);
})();
