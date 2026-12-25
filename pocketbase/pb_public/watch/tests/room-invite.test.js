/* Зов в комнату и приход со своим роликом (TOG-123).
 *
 *  1. вошёл по зову (?src=…&join=1): фильм партнёра не начинается заново;
 *  2. позвавший уже вышел: ролик включается из ссылки;
 *  3. партнёр смотрит другое: его фильм не обрывается, вошедший видит вопрос,
 *     «Смотреть это» оставляет, «Включить моё» меняет обоим;
 *  4. «Позвать» видна, пока человек один и сборка умеет звать, и уходит, когда
 *     партнёр пришёл; у прежней сборки и в браузере кнопки нет;
 *  5. строки комнаты есть на всех языках.
 *
 * Страница локальная, канал и токены — боевые (комнаты открытые, без пары).
 * Запуск: node pocketbase/pb_public/watch/tests/room-invite.test.js
 */
const { chromium } = require('/home/alelx/.hermes/hermes-agent/node_modules/playwright');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..');
const PORT = 8811;
const HOST = 'http://127.0.0.1:' + PORT;
const PROD = 'https://togetherly.day';
const FILM = PROD + '/watch/tests/clip60.mp4';
const OTHER = PROD + '/watch/tests/clip60.mp4?other=1.mp4';
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.woff2': 'font/woff2', '.jpg': 'image/jpeg', '.png': 'image/png', '.svg': 'image/svg+xml' };

const serve = () => new Promise((done) => {
  const srv = http.createServer((req, res) => {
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

(async () => {
  const srv = await serve();
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required', '--mute-audio'] });

  /** `app`: 'new' — сборка умеет звать, 'old' — прежняя, '' — браузер. */
  const open = async (room, { url = '', join = false, app = '' } = {}) => {
    const ctx = await browser.newContext({ viewport: { width: 393, height: 852 }, hasTouch: true });
    if (app) {
      await ctx.addInitScript((kind) => {
        window.__calls = [];
        window.flutter_inappwebview = { callHandler: (name, arg) => {
          window.__calls.push({ name, arg });
          return Promise.resolve(name === 'watchInvite' && kind === 'new' ? true : null);
        } };
      }, app);
    }
    const page = await ctx.newPage();
    const query = '?ny=0&lang=ru' + (url ? '&src=' + encodeURIComponent(url) : '') + (join ? '&join=1' : '');
    await page.goto(HOST + '/watch/room/' + query + '#' + room, { waitUntil: 'domcontentloaded' });
    return page;
  };
  const film = async (room) => {
    const p = await open(room, { url: FILM });
    await p.waitForSelector('#player video', { timeout: 12000 });
    await p.evaluate(() => { const v = document.querySelector('#player video'); v.currentTime = 25; return v.play(); });
    await p.waitForTimeout(1500);
    return p;
  };

  const joinCase = async () => {
    const room = await newRoom();
    const host = await film(room);
    const guest = await open(room, { url: FILM, join: true });
    await guest.waitForSelector('#player video', { timeout: 12000 });
    await guest.waitForTimeout(4500);
    const [a, b] = [await time(host), await time(guest)];
    check('вошёл по зову: у позвавшего фильм идёт дальше', a > 25, a.toFixed(1));
    check('вошёл по зову: встал на ту же секунду', Math.abs(a - b) < 3, `${a.toFixed(1)} и ${b.toFixed(1)}`);
  };
  const emptyCase = async () => {
    const guest = await open(await newRoom(), { url: FILM, join: true });
    await guest.waitForSelector('#player video', { timeout: 12000 });
    check('позвавший вышел: ролик из ссылки включился', (await src(guest)) === FILM);
  };
  /** Вечер кино: оба нажали напоминание в одну минуту. */
  const twoCase = async () => {
    const room = await newRoom();
    const began = Date.now();
    const both = await Promise.all([open(room, { url: FILM, join: true }), open(room, { url: FILM, join: true })]);
    await Promise.all(both.map((p) => p.waitForSelector('#player video', { timeout: 12000 })));
    check('оба пришли разом: фильм есть у обоих', (await src(both[0])) === FILM && (await src(both[1])) === FILM, Date.now() - began + ' мс');
  };
  /** Партнёр в комнате, но ничего не включил: ждать от него нечего. */
  const idleCase = async () => {
    const room = await newRoom();
    const idle = await open(room);
    await idle.waitForTimeout(3000);
    const began = Date.now();
    const guest = await open(room, { url: FILM, join: true });
    await guest.waitForSelector('#player video', { timeout: 12000 });
    const ms = Date.now() - began;
    check('у партнёра пусто — включаем сразу', ms < 3500, ms + ' мс');
    await idle.waitForSelector('#player video', { timeout: 6000 });
    check('ролик доехал и ему', (await src(idle)) === FILM);
  };
  const busyCase = async () => {
    const room = await newRoom();
    const host = await film(room);
    const guest = await open(room, { url: OTHER });
    await guest.waitForSelector('#offer:not([hidden])', { timeout: 12000 });
    check('другой ролик: фильм партнёра не оборван', (await src(host)) === FILM);
    check('другой ролик: вошедший видит его фильм', (await src(guest)) === FILM);
    const fits = await guest.evaluate(() => {
      const r = document.querySelector('#offer').getBoundingClientRect();
      return r.left >= 0 && r.right <= innerWidth && [...document.querySelectorAll('#offer .btn')].every((b) => b.scrollWidth <= b.clientWidth);
    });
    check('вопрос помещается на экране', fits);
    await guest.screenshot({ path: '/tmp/claude-1000/s/801153113000/scratchpad/offer.png' });
    await guest.click('#offerKeep');
    check('«Смотреть это» убирает вопрос', !(await seen(guest, '#offer')) && (await src(host)) === FILM);
    const third = await open(room, { url: OTHER });
    await third.waitForSelector('#offer:not([hidden])', { timeout: 12000 });
    await third.click('#offerSwitch');
    await host.waitForTimeout(1500);
    check('«Включить моё» меняет ролик обоим', (await src(host)) === OTHER && (await src(third)) === OTHER);
  };
  const buttonCase = async () => {
    const room = await newRoom();
    const page = await open(room, { app: 'new' });
    await page.waitForSelector('#invite:not([hidden])', { timeout: 12000 });
    await page.screenshot({ path: '/tmp/claude-1000/s/801153113000/scratchpad/invite.png' });
    await page.click('#invite');
    const calls = await page.evaluate(() => window.__calls.filter((c) => c.name === 'watchInvite' && !c.arg.ask));
    check('«Позвать» уходит в приложение', calls.length === 1);
    await open(room);
    await page.waitForSelector('#invite', { state: 'hidden', timeout: 12000 });
    check('партнёр пришёл — кнопки нет', true);
  };
  const oldCase = async () => {
    const [old, web] = await Promise.all([open(await newRoom(), { app: 'old' }), open(await newRoom())]);
    await old.waitForTimeout(5000);
    check('прежняя сборка: кнопки нет', !(await seen(old, '#invite')));
    check('браузер: кнопки нет', !(await seen(web, '#invite')));
    const gaps = await web.evaluate(() => Object.entries(window.RoomWords.WORDS).flatMap(([key, row]) =>
      ['ru', 'en', 'pt', 'uk', 'zh', 'de', 'fr', 'es', 'it'].filter((l) => !String(row[l] || '').trim()).map((l) => key + ':' + l)));
    check('строки на девяти языках', gaps.length === 0, gaps.join(' '));
  };

  const run = (name, fn) => fn().catch((e) => check(name, false, String(e.message).split('\n')[0]));
  await Promise.all([run('вход по зову', joinCase), run('пустая комната', emptyCase), run('другой ролик', busyCase)]);
  await Promise.all([run('вместе по напоминанию', twoCase), run('партнёр без ролика', idleCase)]);
  await Promise.all([run('кнопка «Позвать»', buttonCase), run('прежние сборки', oldCase)]);

  await browser.close();
  srv.close();
  console.log(ok ? '\nВСЁ ХОРОШО' : '\nЕСТЬ ПРОБЛЕМЫ');
  process.exit(ok ? 0 : 1);
})();
