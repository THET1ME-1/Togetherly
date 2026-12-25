/* Видео партнёра догружается — фильм ждёт (TOG-130, room/waiting.js).
 *
 * Загрузку изображает событие плеера `waiting`, её конец — `playing`: так же
 * их видит страница, а сеть при этом ничего не портит.
 *
 * Запуск: node pocketbase/pb_public/watch/tests/room-waiting.test.js
 */
const { chromium } = require('/home/alelx/.hermes/hermes-agent/node_modules/playwright');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..');
const PORT = Number(process.env.PORT) || 8812;
const HOST = 'http://127.0.0.1:' + PORT;
const PROD = 'https://togetherly.day';
const FILM = PROD + '/watch/tests/clip60.mp4';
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
  const open = async (room, name, url = '') => {
    const page = await (await browser.newContext({ viewport: { width: 393, height: 852 } })).newPage();
    await page.goto(HOST + '/watch/room/?ny=0&lang=ru&name=' + encodeURIComponent(name)
      + (url ? '&src=' + encodeURIComponent(url) : '') + '#' + room, { waitUntil: 'domcontentloaded' });
    return page;
  };
  /** Двое смотрят один фильм с десятой секунды. */
  const pair = async () => {
    const room = await newRoom();
    const a = await open(room, 'Саша', FILM);
    await a.waitForSelector('#player video', { timeout: 12000 });
    await a.evaluate(() => { const v = document.querySelector('#player video'); v.currentTime = 10; return v.play(); });
    await a.waitForTimeout(1000);
    const b = await open(room, 'Аня');
    await b.waitForSelector('#player video', { timeout: 12000 });
    await b.waitForTimeout(3500);
    return [a, b];
  };
  const say = (p, name) => p.evaluate((n) => document.querySelector('#player video').dispatchEvent(new Event(n)), name);
  const paused = (p) => p.evaluate(() => document.querySelector('#player video').paused);

  const waitCase = async () => {
    const [a, b] = await pair();
    await a.waitForTimeout(1200);
    check('идут вместе — точка горит у обоих', await seen(a, '.is-together') && await seen(b, '.is-together'));
    await say(b, 'waiting');
    await a.waitForTimeout(400);
    check('короткую заминку не замечаем', !(await paused(a)) && !(await seen(a, '#hold')));
    await a.waitForTimeout(1500);
    check('у Ани грузится — Саша на паузе', await paused(a));
    check('видно, кого ждём', (await a.textContent('#holdText')) === 'Аня: видео догружается', await a.textContent('#holdText'));
    check('Аня видит, что её ждут', (await b.textContent('#holdText')) === 'Видео догружается, партнёр ждёт');
    check('Аню пауза не задела', !(await paused(b)));
    const inside = await a.evaluate(() => {
      const h = document.querySelector('#hold').getBoundingClientRect(), p = document.querySelector('#player').getBoundingClientRect();
      return h.left >= p.left && h.right <= p.right && h.top >= p.top && h.bottom <= p.bottom;
    });
    check('плашка целиком в кадре', inside);
    await a.screenshot({ path: '/tmp/claude-1000/s/801153113000/scratchpad/hold.png' });
    await a.click('#cinema');
    await a.waitForTimeout(300);
    const clear = await a.evaluate(() => {
      const box = (s) => document.querySelector(s).getBoundingClientRect();
      const h = box('#hold');
      return ['#cinema', '#volumeCin', '#cinChat'].every((s) => { const r = box(s); return h.right <= r.left || h.left >= r.right || h.bottom <= r.top || h.top >= r.bottom; });
    });
    check('в «кино» плашка не накрывает кнопки', clear);
    await a.click('#cinema');
    await a.waitForTimeout(3500);
    check('такт ведущего ожидание не сбивает', await paused(a));
    await say(b, 'playing');
    await a.waitForTimeout(1200);
    check('догрузилось — фильм пошёл сам', !(await paused(a)) && !(await seen(a, '#hold')) && !(await seen(b, '#hold')));
    await a.waitForTimeout(5000);
    const [ta, tb] = [await time(a), await time(b)];
    check('снова секунда в секунду', Math.abs(ta - tb) < 2, `${ta.toFixed(1)} и ${tb.toFixed(1)}`);
  };
  const skipCase = async () => {
    const [a, b] = await pair();
    await say(b, 'waiting');
    await a.waitForSelector('#hold:not([hidden])', { timeout: 5000 });
    await a.click('#holdSkip');
    await a.waitForTimeout(600);
    check('«Смотреть дальше» пускает фильм', !(await paused(a)) && !(await seen(a, '#hold')));
    await say(b, 'playing');
    await a.waitForTimeout(2200);
    await say(b, 'waiting');
    await a.waitForSelector('#hold:not([hidden])', { timeout: 5000 });
    await b.context().close();
    await a.waitForSelector('#hold', { state: 'hidden', timeout: 15000 });
    await a.waitForTimeout(300);
    check('партнёр вышел — не ждём', !(await paused(a)));
  };
  const flakyCase = async () => {
    const [a, b] = await pair();
    let stops = 0;
    const log = [];
    for (let i = 0; i < 6; i++) {
      await say(b, 'waiting');
      // Ждём саму плашку, а не срок: сообщение идёт через боевой канал.
      const t0 = Date.now();
      const held = await a.waitForSelector('#hold:not([hidden])', { timeout: 2600 }).then(() => true, () => false);
      if (held) stops++;
      log.push(held ? Date.now() - t0 : 'нет');
      await say(b, 'playing');
      await a.waitForSelector('#hold', { state: 'hidden', timeout: 5000 });
      await a.waitForTimeout(1900);
    }
    check('плохая сеть: после четырёх остановок не дёргаем', stops === 4, 'остановок ' + stops + ', мс: ' + log.join(' '));
  };
  const pauseCase = async () => {
    const [a, b] = await pair();
    await say(b, 'waiting');
    await a.waitForSelector('#hold:not([hidden])', { timeout: 5000 });
    // Аня сама нажала паузу, пока грузилось: фильм не должен завестись сам.
    await b.evaluate(() => document.querySelector('#player video').pause());
    await a.waitForTimeout(2500);
    check('пауза во время ожидания остаётся паузой', await paused(a) && !(await seen(a, '#hold')));
  };

  const run = (name, fn) => fn().catch((e) => check(name, false, String(e.message).split('\n')[0]));
  await Promise.all([run('ожидание', waitCase), run('дальше', skipCase)]);
  await Promise.all([run('плохая сеть', flakyCase), run('пауза', pauseCase)]);
  await browser.close();
  srv.close();
  console.log(ok ? '\nВСЁ ХОРОШО' : '\nЕСТЬ ПРОБЛЕМЫ');
  process.exit(ok ? 0 : 1);
})();
