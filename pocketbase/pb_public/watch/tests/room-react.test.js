/* Реакции, место остановки и «Досмотрели» (TOG-126…128).
 *
 *  1. котик летит у обоих и сам исчезает, ряд помещается от 320 точек и в «кино»;
 *  2. приложение узнаёт, докуда досмотрели, и `?at=` продолжает оттуда обоим;
 *  3. фильм кончился: реакции, «В воспоминания», следующий из списка; сохранил
 *     один — у второго кнопка уходит; короткий ролик и одинокий зритель карточки
 *     не видят.
 *
 * Запуск: node pocketbase/pb_public/watch/tests/room-react.test.js
 */
const { chromium } = require('/home/alelx/.hermes/hermes-agent/node_modules/playwright');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..');
const PORT = Number(process.env.PORT) || 8813;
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

const SHOT = '/tmp/claude-1000/s/801153113000/scratchpad/';

(async () => {
  const srv = await serve();
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required', '--mute-audio'] });
  const open = async (room, { url = '', at = 0, w = 393, h = 852 } = {}) => {
    const ctx = await browser.newContext({ viewport: { width: w, height: h }, hasTouch: true });
    await ctx.addInitScript(() => {
      window.__calls = [];
      window.__reply = {};
      window.__togetherlyChrome = 1;
      window.flutter_inappwebview = { callHandler: (name, arg) => {
        window.__calls.push({ name, arg });
        return Promise.resolve(window.__reply[name] === undefined ? null : window.__reply[name]);
      } };
    });
    const page = await ctx.newPage();
    page.on('pageerror', (e) => check('без ошибок на странице', false, e.message));
    await page.goto(HOST + '/watch/room/?ny=0&lang=ru' + (url ? '&src=' + encodeURIComponent(url) : '') + (at ? '&at=' + at : '') + '#' + room,
      { waitUntil: 'domcontentloaded' });
    return page;
  };
  const pair = async (opts) => {
    const room = await newRoom();
    const a = await open(room, { url: FILM, ...opts });
    await a.waitForSelector('#player video', { timeout: 12000 });
    const b = await open(room, opts && opts.w ? { w: opts.w, h: opts.h } : {});
    await b.waitForSelector('#player video', { timeout: 12000 });
    await b.waitForTimeout(1500);
    return [a, b];
  };
  const calls = (p, name) => p.evaluate((n) => window.__calls.filter((c) => c.name === n).map((c) => c.arg), name);
  const fits = (p, sel) => p.evaluate((s) => {
    const r = document.querySelector(s).getBoundingClientRect();
    return r.width > 0 && r.left >= 0 && r.top >= 0 && r.right <= innerWidth && r.bottom <= innerHeight;
  }, sel);

  const reactCase = async () => {
    const [a, b] = await pair();
    await a.click('#react');
    check('ряд реакций открылся и помещается', await fits(a, '#reactBox'));
    check('в ряду двенадцать картинок', await a.evaluate(async () => {
      const all = [...document.querySelectorAll('#reactBox img')];
      await Promise.all(all.map((i) => i.decode()));
      return all.length === 12;
    }));
    await a.click('[data-react="moti_laugh"]');
    await a.waitForTimeout(700);
    await a.click('[data-react="tu_love"]');
    await b.waitForSelector('#fly img', { state: 'attached', timeout: 4000 });
    await a.waitForTimeout(500);
    await a.screenshot({ path: SHOT + 'react.png' });
    const side = (p) => p.evaluate(() => { const f = document.querySelector('#fly'); return parseFloat(f.firstChild.style.left); });
    check('своя летит справа, у партнёра слева', await side(a) > 50 && await side(b) < 50);
    check('ряд не закрылся: можно смеяться дальше', await seen(a, '#reactBox'));
    const over = await a.evaluate(() => {
      const f = document.querySelector('#fly').getBoundingClientRect(), p = document.querySelector('#player').getBoundingClientRect();
      const under = document.elementFromPoint(p.left + p.width / 2, p.top + p.height / 2);
      return Math.abs(f.top - p.top) < 2 && Math.abs(f.bottom - p.bottom) < 2 && !!under.closest('#player');
    });
    check('летят по кадру и не мешают нажимать плеер', over);
    await a.waitForTimeout(3600);
    check('улетели', await a.evaluate(() => document.querySelector('#fly').childElementCount === 0));
    await a.mouse.click(200, 560);
    check('касание мимо закрывает ряд', !(await seen(a, '#reactBox')));
    await a.click('#cinema');
    await a.click('#cinReact');
    check('в «кино» ряд помещается', await fits(a, '#reactBox'));
    await a.screenshot({ path: SHOT + 'react-cin.png' });
  };
  const narrowCase = async () => {
    const p = await open(await newRoom(), { w: 320, h: 568 });
    await p.waitForTimeout(2500);
    await p.click('#react');
    check('320 точек: ряд помещается', await fits(p, '#reactBox'));
    const line = await p.evaluate(() => {
      const r = (s) => document.querySelector(s).getBoundingClientRect();
      return r('#react').right <= r('#message').left && r('#message').width > 120 && r('#send').right <= innerWidth;
    });
    check('320 точек: поле сообщения не сплющено', line);
  };
  const progressCase = async () => {
    const room = await newRoom();
    const a = await open(room, { url: FILM, at: 30 });
    await a.waitForSelector('#player video', { timeout: 12000 });
    await a.waitForTimeout(2500);
    const b = await open(room);
    await b.waitForSelector('#player video', { timeout: 12000 });
    await b.waitForTimeout(3500);
    const [ta, tb] = [await time(a), await time(b)];
    check('продолжили с запомненной секунды', ta >= 30 && ta < 45, ta.toFixed(1));
    check('партнёр встал туда же', Math.abs(ta - tb) < 2.5, tb.toFixed(1));
    check('в начале фильма место не пишем', (await calls(a, 'watchProgress')).length === 0);
    await a.evaluate(() => {
      const v = document.querySelector('#player video');
      Object.defineProperty(v, 'currentTime', { get: () => 4323.4, set: () => {} });
      Object.defineProperty(v, 'duration', { get: () => 7200 });
      v.dispatchEvent(new Event('pause'));
    });
    const told = (await calls(a, 'watchProgress')).pop();
    check('пауза — место ушло приложению', !!told && told.at === 4323 && told.length === 7200 && !told.done && told.url === FILM, JSON.stringify(told));
  };
  const pipCase = async () => {
    const [a, b] = await pair();
    const playing = (p) => p.evaluate(() => !document.querySelector('#player video').paused);
    await a.evaluate(() => document.querySelector('#player video').play());
    await a.waitForTimeout(2200);
    check('приложение знает, что фильм играет', (await calls(a, 'watchPlaying')).pop()?.on === true);
    await a.setViewportSize({ width: 240, height: 135 });
    await a.evaluate(() => window.roomPip(true));
    await a.waitForTimeout(400);
    const only = await a.evaluate(() => {
      const p = document.querySelector('#player').getBoundingClientRect();
      const rest = [...document.querySelectorAll('.top, .side, .source, .composer, #cinChat, #cinReact, #reactBox')].some((e) => e.getBoundingClientRect().width > 0);
      return p.left === 0 && p.top === 0 && Math.round(p.width) === innerWidth && Math.round(p.height) === innerHeight && !rest;
    });
    check('в окошке только кадр, во всю площадь', only);
    await a.evaluate(() => window.roomToggle());
    await b.waitForTimeout(1200);
    check('пауза с окошка — у обоих', !(await playing(a)) && !(await playing(b)));
    await a.waitForTimeout(1200);
    await a.evaluate(() => window.roomToggle());
    await b.waitForTimeout(1200);
    check('«играть» с окошка — у обоих', (await playing(a)) && (await playing(b)));
    await a.setViewportSize({ width: 393, height: 852 });
    await a.evaluate(() => window.roomPip(false));
    check('вернулись — комната на месте', await seen(a, '#message') && await seen(a, '#apply'));
  };
  /** Чужой плеер: место уходит ему командой, как только он поздоровался. */
  const vkCase = async () => {
    const ctx = await browser.newContext({ viewport: { width: 393, height: 852 } });
    await ctx.route('https://vk.com/video_ext.php*', (r) => r.fulfill({ contentType: 'text/html', body: `<script>
      addEventListener('message', (e) => { const m = e.data || {}; parent.postMessage({ echo: m }, '*');
        if (m.method === 'init') parent.postMessage({ event: 'inited', time: 0, duration: 6128 }, '*'); });</script>` }));
    await ctx.addInitScript(() => { window.__echo = []; addEventListener('message', (e) => { if (e.data && e.data.echo) window.__echo.push(e.data.echo); }); });
    const p = await ctx.newPage();
    await p.goto(HOST + '/watch/room/?ny=0&src=' + encodeURIComponent('https://vk.com/video-1_456239017') + '&at=4323#' + await newRoom(), { waitUntil: 'domcontentloaded' });
    await p.waitForFunction(() => window.__echo.some((m) => m.method === 'play'), null, { timeout: 12000 });
    const echo = await p.evaluate(() => window.__echo);
    check('ВК: продолжили с 1:12:03', echo.some((m) => m.method === 'seek' && m.time === 4323), JSON.stringify(echo.map((m) => m.method)));
  };
  const long = (p) => p.evaluate(() => Object.defineProperty(document.querySelector('#player video'), 'duration', { get: () => 5400 }));
  const end = (p) => p.evaluate(() => document.querySelector('#player video').dispatchEvent(new Event('ended')));
  const finishCase = async () => {
    const [a, b] = await pair();
    await a.click('#react');
    for (let i = 0; i < 3; i++) { await a.click('[data-react="moti_laugh"]'); await a.waitForTimeout(220); }
    await b.waitForTimeout(500);
    for (const p of [a, b]) {
      await long(p);
      await p.evaluate(() => {
        window.__reply.watchFinished = { save: true };
        window.__reply.watchSave = { ok: true };
      });
    }
    await a.click('#tabQueue');
    await a.fill('#queueLink', 'https://togetherly.day/watch/tests/clip60.mp4?n=2.mp4');
    await a.click('#queueAdd');
    await a.click('#tabChat');
    await b.waitForTimeout(600);
    await Promise.all([end(a), end(b)]);
    await a.waitForSelector('#finish:not([hidden])', { timeout: 4000 });
    await b.waitForSelector('#finish:not([hidden])', { timeout: 4000 });
    check('карточка помещается', await fits(a, '#finish'));
    check('реакции посчитаны у обоих', (await a.textContent('#finishMoods')).trim() === '3' && (await b.textContent('#finishMoods')).trim() === '3');
    check('общих мест пока нет — строки о них тоже', !(await seen(a, '#finishBoth')));
    check('приложению сказано, что досмотрели', (await calls(a, 'watchProgress')).some((c) => c.done && c.at === 0));
    await a.click('#reactBox', { trial: true, timeout: 500 }).catch(() => {});
    await a.evaluate(() => { document.querySelector('#reactBox').hidden = true; });
    await a.screenshot({ path: SHOT + 'finish.png' });
    await a.click('#finishClose');
    await b.click('#finishClose');
    await b.click('#react');
    await b.click('[data-react="tu_laugh"]');
    await b.click('#react');
    await a.waitForTimeout(4100);
    await Promise.all([end(a), end(b)]);
    await a.waitForSelector('#finishBoth:not([hidden])', { timeout: 4000 });
    check('смеялись оба — место названо обоим', /\d:\d\d/.test(await a.textContent('#finishBothRow')) && await seen(b, '#finishBothRow'));
    await a.screenshot({ path: SHOT + 'finish2.png' });
    await a.click('#finishSave');
    check('в воспоминание уходят и реакции', (await calls(a, 'watchSave')).pop().moods === 'Смешно 4');
    await b.waitForSelector('#finishSave', { state: 'hidden', timeout: 4000 });
    check('сохранил один — у второго кнопки нет', !(await seen(a, '#finishSave')));
    await b.click('#finishNext');
    await a.waitForFunction(() => (document.querySelector('#player video') || {}).src.includes('n=2'), null, { timeout: 5000 });
    check('следующий включился обоим, карточки ушли', !(await seen(a, '#finish')) && !(await seen(b, '#finish')));
  };
  const quietCase = async () => {
    const [a] = await pair();
    await end(a);
    await a.waitForTimeout(500);
    check('короткий ролик: карточки нет', !(await seen(a, '#finish')));
    const [c] = await pair();
    await long(c);
    await end(c);
    await c.waitForTimeout(500);
    check('приложение молчит и реакций нет: пустой карточки нет', !(await seen(c, '#finish')));
    const alone = await open(await newRoom(), { url: FILM });
    await alone.waitForSelector('#player video', { timeout: 12000 });
    await long(alone);
    await end(alone);
    await alone.waitForTimeout(500);
    check('смотрели в одиночку: карточки нет', !(await seen(alone, '#finish')));
  };

  const run = (name, fn) => fn().catch((e) => check(name, false, String(e.message).split('\n')[0]));
  await Promise.all([run('реакции', reactCase), run('узкий экран', narrowCase), run('окошко', pipCase)]);
  await Promise.all([run('место', progressCase), run('досмотрели', finishCase), run('тихо', quietCase), run('ВК', vkCase)]);
  await browser.close();
  srv.close();
  console.log(ok ? '\nВСЁ ХОРОШО' : '\nЕСТЬ ПРОБЛЕМЫ');
  process.exit(ok ? 0 : 1);
})();
