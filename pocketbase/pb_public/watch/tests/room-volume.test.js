/* Громкость видео отдельно от громкости звонка.
 *
 * Отзыв 06.12.2026: «если вы сделаете так, что громкость видео при просмотре
 * можно будет регулировать отдельно от громкости звонка, и добавите больше
 * диапазона громкости, чтоб можно было сделать потише». Пока идёт звонок,
 * Android держит телефон в режиме разговора, и кнопки громкости крутят звонок
 * целиком вместе с видео, а нижний шаг у звонка громкий.
 *
 * Теперь в строке под плеером кнопка громкости, в ней два ползунка: «Видео»
 * (меняет громкость самого плеера, у каждой площадки своей командой) и
 * «Голос» (усиление дорожки собеседника в приложении). Шкала видео по
 * квадрату: середина ползунка — четверть громкости, низ шкалы мелкий.
 *
 * Проверяем:
 *  1. свой файл: ползунок меняет `video.volume`, уровень переживает
 *     перезагрузку;
 *  2. VK: плееру уходит `set_volume` (имя из их SDK videoplayer.js), и сразу
 *     после `inited` — без касания ползунка;
 *  3. голос: строка есть только у сборки, которая присылает `voiceVolume`, и
 *     ползунок шлёт приложению действие `volume`;
 *  4. iPhone: громкость встроенного плеера там не меняется, строки видео нет;
 *     звонка нет — нет и кнопки;
 *  6. «Тише, когда говорите»: фильм уходит на треть громкости и плавно
 *     возвращается, переключатель выключает (TOG-124);
 *  5. Google Диск команд не принимает — строки видео нет.
 *
 * Запуск: node pocketbase/pb_public/watch/tests/room-volume.test.js
 */
const { chromium } = require('/home/alelx/.hermes/hermes-agent/node_modules/playwright');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..');           // pb_public
const PORT = 8797;
const PROD = 'https://togetherly.day';
const CLIP = 'https://togetherly.day/watch/tests/clip60.mp4';
const VK = 'https://vk.com/video-1_456239017';
const DRIVE = 'https://drive.google.com/file/d/1AbCdEfGhIjKlMnOp/view';
const IPHONE = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148';

const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.png': 'image/png', '.woff2': 'font/woff2',
  '.jpg': 'image/jpeg', '.svg': 'image/svg+xml',
};

/** Своя копия страницы, а `/api/*` уходит на прод: токен комнаты выдаёт сервер. */
function serve() {
  return new Promise((resolve) => {
    const srv = http.createServer((req, res) => {
      if (req.url.startsWith('/api/')) {
        const body = [];
        req.on('data', (c) => body.push(c));
        req.on('end', () => {
          const up = https.request(PROD + req.url, {
            method: req.method,
            headers: { 'content-type': req.headers['content-type'] || 'application/json' },
          }, (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res); });
          up.end(Buffer.concat(body));
        });
        return;
      }
      let p = decodeURIComponent(req.url.split('?')[0].split('#')[0]);
      if (p.endsWith('/')) p += 'index.html';
      const file = path.join(ROOT, p);
      if (!file.startsWith(ROOT) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
        res.writeHead(404); res.end('нет файла'); return;
      }
      res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream' });
      res.end(fs.readFileSync(file));
    });
    srv.listen(PORT, '127.0.0.1', () => resolve(srv));
  });
}

/** Плеер VK вместо настоящего: на `init` отвечает `inited`, а каждую
 *  команду возвращает родителю эхом — так видно, что ему прислали. */
const VK_STUB = `<!doctype html><body style="background:#000"><script>
addEventListener('message', (e) => {
  const m = e.data || {};
  parent.postMessage({ echo: m }, '*');
  if (m.method === 'init') parent.postMessage({ event: 'inited' }, '*');
});
</script></body>`;

/** Мост приложения: копит вызовы. */
const APP_BRIDGE = () => {
  window.__calls = [];
  window.flutter_inappwebview = {
    callHandler: (name, ...args) => { window.__calls.push({ name, args }); return Promise.resolve(); },
  };
};

/** Эхо из заглушки плеера складывается сюда. */
const ECHO = () => {
  window.__echo = [];
  addEventListener('message', (e) => { if (e.data && e.data.echo) window.__echo.push(e.data.echo); });
};

let ok = true;
const check = (n, c, x = '') => { console.log((c ? '  ✓ ' : '  ✗ ') + n, x); if (!c) ok = false; };

const newRoom = async () => (await (await fetch(PROD + '/api/watch/new', { method: 'POST' })).json()).room;

/** Двигает ползунок так, как это делает палец: значение и событие input. */
const slide = (page, sel, value) => page.evaluate(([s, v]) => {
  const r = document.querySelector(s);
  r.value = String(v);
  r.dispatchEvent(new Event('input', { bubbles: true }));
  r.dispatchEvent(new Event('change', { bubbles: true }));
}, [sel, value]);

const shown = (page, sel) => page.evaluate((s) => {
  const el = document.querySelector(s);
  if (!el) return false;
  const st = getComputedStyle(el);
  const box = el.getBoundingClientRect();
  return !el.closest('[hidden]') && st.display !== 'none' && st.visibility !== 'hidden' && box.width > 0;
}, sel);

async function open(browser, host, src, opts = {}) {
  const ctx = await browser.newContext({
    viewport: { width: 393, height: 852 },
    userAgent: opts.ua,
    hasTouch: !!opts.ua,
  });
  await ctx.route('https://vk.com/video_ext.php*', (r) =>
    r.fulfill({ status: 200, contentType: 'text/html', body: VK_STUB }));
  await ctx.route('https://drive.google.com/**', (r) =>
    r.fulfill({ status: 200, contentType: 'text/html', body: '<body style="background:#111"></body>' }));
  if (opts.app) await ctx.addInitScript(APP_BRIDGE);
  await ctx.addInitScript(ECHO);
  if (opts.level !== undefined) {
    await ctx.addInitScript((l) => { try { localStorage.setItem('watch-volume', String(l)); } catch (_) {} }, opts.level);
  }
  const page = await ctx.newPage();
  const room = opts.room || await newRoom();
  await page.goto(host + '/watch/room/?ny=0' + (src ? '&src=' + encodeURIComponent(src) : '') + '#' + room,
    { waitUntil: 'domcontentloaded' });
  await page.waitForTimeout(opts.wait || 6000);
  return { ctx, page, room };
}

async function fileCase(browser, host) {
  console.log('свой файл');
  const { ctx, page, room } = await open(browser, host, CLIP);
  check('ролик встал', await page.locator('#player video').count() === 1);
  check('кнопка громкости видна', await shown(page, '#volume'));
  await page.click('#volume');
  check('ползунок видео открылся', await shown(page, '#volVideo'));
  check('строки голоса без приложения нет', !(await shown(page, '#volVoice')));

  await slide(page, '#volVideo', 50);
  const v = await page.evaluate(() => document.querySelector('#player video').volume);
  check('середина ползунка — четверть громкости', Math.abs(v - 0.25) < 0.01, 'volume=' + v);
  check('рядом подписано 50%', (await page.textContent('#volVideoValue')).trim() === '50%');

  await slide(page, '#volVideo', 10);
  const low = await page.evaluate(() => document.querySelector('#player video').volume);
  check('внизу шкалы тише системного шага', low > 0 && low <= 0.011, 'volume=' + low);

  // Новый заход в ту же комнату: уровень хранится в браузере.
  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.waitForTimeout(6000);
  const again = await page.evaluate(() => {
    const el = document.querySelector('#player video');
    return el ? el.volume : -1;
  });
  check('уровень пережил перезагрузку', Math.abs(again - 0.01) < 0.002, 'volume=' + again + ' room=' + room);

  // Касание мимо панели закрывает её.
  await page.click('#volume');
  check('панель открыта повторно', await shown(page, '#volVideo'));
  await page.mouse.click(30, 820);
  await page.waitForTimeout(300);
  check('касание мимо закрывает панель', !(await shown(page, '#volVideo')));
  await ctx.close();
}

async function vkCase(browser, host) {
  console.log('VK');
  const { ctx, page } = await open(browser, host, VK, { level: 40 });
  const echo = await page.evaluate(() => window.__echo);
  const first = echo.filter((m) => m.method === 'set_volume');
  check('после inited плееру ушла громкость', first.length > 0
    && Math.abs(first[first.length - 1].volume - 0.16) < 0.001, JSON.stringify(first));
  await page.click('#volume');
  check('строка видео у VK есть', await shown(page, '#volVideo'));
  await slide(page, '#volVideo', 70);
  await page.waitForTimeout(300);
  const last = (await page.evaluate(() => window.__echo)).filter((m) => m.method === 'set_volume').pop();
  check('ползунок шлёт set_volume', last && Math.abs(last.volume - 0.49) < 0.001, JSON.stringify(last));
  await ctx.close();
}

async function voiceCase(browser, host) {
  console.log('голос');
  const { ctx, page } = await open(browser, host, CLIP, { app: true });
  // Сборка до этой правки: о громкости голоса ничего не знает.
  await page.evaluate(() => window.watchVoiceState({ state: 'live', micOn: true, speakerOn: true }));
  await page.click('#volume');
  check('старая сборка: строки голоса нет', !(await shown(page, '#volVoice')));
  await page.mouse.click(30, 820);

  await page.evaluate(() => window.watchVoiceState({ state: 'live', micOn: true, speakerOn: true, voiceVolume: 1 }));
  await page.click('#volume');
  check('новая сборка в разговоре: строка голоса есть', await shown(page, '#volVoice'));
  check('голос на 100%', (await page.textContent('#volVoiceValue')).trim() === '100%');
  await slide(page, '#volVoice', 150);
  const call = await page.evaluate(() => window.__calls.filter((c) => c.name === 'watchVoice').pop());
  check('приложению ушло действие volume', call && call.args[0].action === 'volume'
    && Math.abs(call.args[0].value - 1.5) < 0.001, JSON.stringify(call));

  // Разговор кончился: голоса нет, строка уходит.
  await page.evaluate(() => window.watchVoiceState({ state: 'off', micOn: false, speakerOn: true, voiceVolume: 1.5 }));
  await page.waitForTimeout(200);
  check('без разговора строки голоса нет', !(await shown(page, '#volVoice')));
  await ctx.close();
}

async function iphoneCase(browser, host) {
  console.log('iPhone');
  const { ctx, page } = await open(browser, host, VK, { ua: IPHONE, app: true });
  check('без звонка и без громкости плеера кнопки нет', !(await shown(page, '#volume')));
  await page.evaluate(() => window.watchVoiceState({ state: 'live', micOn: true, speakerOn: true, voiceVolume: 1 }));
  await page.waitForTimeout(200);
  check('в разговоре кнопка появляется', await shown(page, '#volume'));
  await page.click('#volume');
  check('строка голоса есть', await shown(page, '#volVoice'));
  check('строки видео нет', !(await shown(page, '#volVideo')));
  await ctx.close();
}

async function driveCase(browser, host) {
  console.log('Google Диск');
  const { ctx, page } = await open(browser, host, DRIVE);
  check('Диск: кнопки громкости нет', !(await shown(page, '#volume')));
  await ctx.close();
}

async function cinemaCase(browser, host) {
  console.log('кино');
  const { ctx, page } = await open(browser, host, CLIP);
  check('вне кино в полосе под плеером громкости нет', !(await shown(page, '#volumeCin')));
  // Пятая иконка в строке под плеером выталкивала «Включить» на свою строку.
  const oneRow = await page.evaluate(() =>
    document.querySelector('#apply').getBoundingClientRect().top === document.querySelector('#pick').getBoundingClientRect().top);
  check('«Включить» в одном ряду с иконками', oneRow);
  await page.click('#cinema');
  await page.waitForTimeout(300);
  check('в кино шапки нет, кнопка в полосе', await shown(page, '#volumeCin') && !(await shown(page, '#volume')));
  await page.click('#volumeCin');
  check('в кино ползунок открывается', await shown(page, '#volVideo'));
  check('кнопка говорит, что панель открыта',
    await page.getAttribute('#volumeCin', 'aria-expanded') === 'true');
  const inside = await page.evaluate(() => {
    const b = document.querySelector('#mixer').getBoundingClientRect();
    return b.left >= 0 && b.top >= 0 && b.right <= innerWidth && b.bottom <= innerHeight;
  });
  check('панель целиком на экране', inside);
  await ctx.close();
}

/** «Тише, когда говорите» (TOG-124): вниз быстро, назад плавно, выключается. */
async function duckCase(browser, host) {
  console.log('тише, когда говорите');
  const { ctx, page } = await open(browser, host, CLIP, { app: true, level: 100 });
  const vol = () => page.evaluate(() => document.querySelector('#player video').volume);
  const talk = async (on, ms) => { await page.evaluate((v) => window.watchTalking(v), on); await page.waitForTimeout(ms); };
  const live = { state: 'live', micOn: true, speakerOn: true, voiceVolume: 1 };

  await page.evaluate((s) => window.watchVoiceState(s), live);
  await page.click('#volume');
  check('сборка без слуха: переключателя нет', !(await shown(page, '#duck')));
  await page.evaluate((s) => window.watchVoiceState(s), { ...live, hearsTalk: true });
  check('в разговоре переключатель есть, сам не включён', await shown(page, '#duck')
    && await page.getAttribute('#duck', 'aria-checked') === 'false');
  await talk(true, 500);
  check('пока не включили — громкость прежняя', Math.abs(await vol() - 1) < 0.001);
  await talk(false, 50);
  await page.click('#duck');
  await page.screenshot({ path: '/tmp/claude-1000/s/801153113000/scratchpad/duck.png' });

  // Ход громкости снимаем целиком: рывков быть не должно.
  const track = await page.evaluate(async () => {
    const v = document.querySelector('#player video');
    const log = [];
    const t = setInterval(() => log.push(v.volume), 25);
    window.watchTalking(true);
    await new Promise((r) => setTimeout(r, 600));
    const low = v.volume;
    window.watchTalking(false);
    await new Promise((r) => setTimeout(r, 1500));
    clearInterval(t);
    return { log, low };
  });
  check('говорят — фильм на трети громкости', Math.abs(track.low - 0.3) < 0.01, 'volume=' + track.low);
  check('замолчали — громкость вернулась', Math.abs(await vol() - 1) < 0.001);
  const back = track.log.slice(track.log.lastIndexOf(track.low));
  const jump = Math.max(...back.slice(1).map((x, i) => Math.abs(x - back[i])));
  check('назад без рывков', back.length > 20 && jump < 0.12, 'шаг ' + jump.toFixed(3));
  check('ползунок стоит на месте', (await page.textContent('#volVideoValue')).trim() === '100%');

  await page.click('#duck');
  await talk(true, 600);
  check('выключили — громкость не трогаем', Math.abs(await vol() - 1) < 0.001);
  await page.click('#duck');
  await page.waitForTimeout(500);
  check('включили посреди речи — приглушилось', Math.abs(await vol() - 0.3) < 0.01);
  await page.evaluate(() => window.watchVoiceState({ state: 'off', voiceVolume: 1, hearsTalk: true }));
  await page.waitForTimeout(1500);
  check('звонок кончился — громкость вернулась', Math.abs(await vol() - 1) < 0.001);
  await ctx.close();
}

(async () => {
  const srv = await serve();
  const host = `http://127.0.0.1:${PORT}`;
  const browser = await chromium.launch({
    args: ['--autoplay-policy=no-user-gesture-required', '--mute-audio'],
  });
  // По две страницы разом: случаи друг от друга не зависят.
  await Promise.all([fileCase(browser, host), vkCase(browser, host)]);
  await Promise.all([voiceCase(browser, host), iphoneCase(browser, host), driveCase(browser, host)]);
  await Promise.all([cinemaCase(browser, host), duckCase(browser, host)]);
  await browser.close();
  srv.close();
  console.log(ok ? '\nВСЁ ХОРОШО' : '\nЕСТЬ ПРОВАЛЫ');
  process.exit(ok ? 0 : 1);
})();
