/* Громкость в совместной ленте во время разговора.
 *
 * Отзыв 06.12.2026: «громкость видео при просмотре регулировать отдельно от
 * громкости звонка, и больше диапазона, чтоб можно было сделать потише».
 * В ленте ролик со звуком включался на 100% (`setVolume(100)` у YouTube) и
 * перекрывал голос. Теперь в колонке звонка кнопка громкости: «Видео» (общий с
 * комнатой уровень `watch-volume`) и «Голос» (усиление собеседника в
 * приложении).
 *
 * Проверяем на роликах VK через заглушку плеера (эхо команд):
 *  1. без разговора кнопки нет; старая сборка без `voiceVolume` — тоже нет;
 *  2. в разговоре кнопка есть, панель открывается с обеими строками;
 *  3. «Видео» шлёт плееру set_volume по квадрату шкалы и запоминается;
 *  4. «Голос» шлёт приложению действие volume.
 *
 * Нужна тестовая пара (~/keys/togetherly-test-pair.txt): лента пускает
 * только участников пары.
 *
 * Запуск: node pocketbase/pb_public/watch/tests/reels-volume.test.js
 */
const { chromium } = require('/home/alelx/.hermes/hermes-agent/node_modules/playwright');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..');
const PORT = 8801;
const PROD = 'https://togetherly.day';
const PAIR = 'r5269c54ac34919';
const FEED = ['vk:-1_456239017_aa11', 'vk:-1_456239018_bb22', 'vk:-1_456239019_cc33', 'vk:-1_456239020_dd44'];

function creds() {
  const t = fs.readFileSync(path.join(process.env.HOME, 'keys/togetherly-test-pair.txt'), 'utf8');
  return [...t.matchAll(/(claude-test-231[ab]@togetherly\.day) \/ (\S+)/g)].map((x) => ({ email: x[1], password: x[2] }));
}
const api = (p, body, token) => fetch(PROD + p, { method: 'POST', headers: Object.assign({ 'Content-Type': 'application/json' }, token ? { Authorization: token } : {}), body: JSON.stringify(body) }).then((r) => r.json());

function serve() {
  return new Promise((resolve) => {
    const srv = http.createServer((req, res) => {
      if (req.url.startsWith('/api/')) {
        const body = [];
        req.on('data', (c) => body.push(c));
        req.on('end', () => {
          const h = { 'content-type': req.headers['content-type'] || 'application/json' };
          if (req.headers.authorization) h.authorization = req.headers.authorization;
          https.request(PROD + req.url, { method: req.method, headers: h }, (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res); }).end(Buffer.concat(body));
        });
        return;
      }
      let p = decodeURIComponent(req.url.split('?')[0].split('#')[0]);
      if (p.endsWith('/')) p += 'index.html';
      const file = path.join(ROOT, p);
      if (!file.startsWith(ROOT) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) { res.writeHead(404); res.end(); return; }
      const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.woff2': 'font/woff2', '.webp': 'image/webp' };
      res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' });
      res.end(fs.readFileSync(file));
    });
    srv.listen(PORT, '127.0.0.1', () => resolve(srv));
  });
}

/** Плеер VK: на `init` отвечает `inited` и `started`, команды возвращает эхом. */
const VK_STUB = `<!doctype html><body style="background:#223"><script>
addEventListener('message', (e) => {
  const m = e.data || {};
  parent.postMessage({ echo: m }, '*');
  if (m.method === 'init') { parent.postMessage({ event: 'inited' }, '*'); parent.postMessage({ event: 'started' }, '*'); }
});
</script></body>`;

let ok = true;
const check = (n, c, x = '') => { console.log((c ? '  ✓ ' : '  ✗ ') + n, x); if (!c) ok = false; };
const shown = (page, sel) => page.evaluate((s) => {
  const el = document.querySelector(s);
  return !!el && !el.closest('[hidden]') && el.getBoundingClientRect().width > 0;
}, sel);

(async () => {
  const [a] = creds();
  const auth = await api('/api/collections/users/auth-with-password', { identity: a.email, password: a.password });
  const room = (await api('/api/watch/room', { groupId: PAIR }, auth.token)).room;
  const srv = await serve();
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required', '--mute-audio'] });
  const ctx = await browser.newContext({
    viewport: { width: 393, height: 852 }, isMobile: true, hasTouch: true, locale: 'ru-RU',
    userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0 Mobile Safari/537.36',
  });
  await ctx.route('https://vk.com/video_ext.php*', (r) => r.fulfill({ status: 200, contentType: 'text/html', body: VK_STUB }));
  await ctx.addInitScript(({ token, feed }) => {
    window.__togetherlyAuth = { token, name: 'Аня' };
    try { localStorage.setItem('watch-volume', '20'); } catch (_) {}
    window.__calls = [];
    window.__echo = [];
    addEventListener('message', (e) => { if (e.data && e.data.echo) window.__echo.push(e.data.echo); });
    window.flutter_inappwebview = {
      callHandler: async (h, arg) => {
        window.__calls.push({ h, arg });
        return h === 'reelsFeed' ? feed.splice(0, (arg && arg.need) || 8) : null;
      },
    };
  }, { token: auth.token, feed: FEED.slice() });
  const page = await ctx.newPage();
  page.on('pageerror', (e) => console.log('  [ошибка страницы]', e.message));
  await page.goto(`http://127.0.0.1:${PORT}/watch/reels/?feed=vk&name=${encodeURIComponent('Аня')}#${room}`);
  await page.waitForTimeout(9000);

  check('ролик VK играет', await page.evaluate(() => !!document.querySelector('.rl-card.is-cur iframe')));
  // В комнате убавили видео до 20%. Пока приложение не ответило, колонки
  // звонка нет, а с ней и ползунка: лента не должна тихо играть на 4%.
  const before = (await page.evaluate(() => window.__echo)).filter((m) => m.method === 'set_volume');
  check('без ползунка уровень из комнаты не применяется', before.every((m) => m.volume === 1), JSON.stringify(before));

  await page.evaluate(() => window.watchVoiceState({ state: 'off', micOn: true, speakerOn: true }));
  check('без разговора кнопка есть: ролик принимает громкость', await shown(page, '.rl-vol'));
  const applied = (await page.evaluate(() => window.__echo)).filter((m) => m.method === 'set_volume').pop();
  check('колонка появилась — ролик встал на свой уровень', applied && Math.abs(applied.volume - 0.04) < 0.001, JSON.stringify(applied));
  await page.click('.rl-vol');
  check('без разговора строки голоса нет', await shown(page, '.rl-mix__video input') && !(await shown(page, '.rl-mix__voice input')));
  await page.click('.rl-vol');
  await page.evaluate(() => window.watchVoiceState({ state: 'live', micOn: true, speakerOn: true }));
  await page.click('.rl-vol');
  check('старая сборка в разговоре: строки голоса нет', !(await shown(page, '.rl-mix__voice input')));
  await page.click('.rl-vol');

  await page.evaluate(() => window.watchVoiceState({ state: 'live', micOn: true, speakerOn: true, voiceVolume: 1 }));
  check('новая сборка в разговоре: кнопка есть', await shown(page, '.rl-vol'));
  await page.click('.rl-vol');
  check('панель открылась', await shown(page, '.rl-mix'));
  check('строка видео есть', await shown(page, '.rl-mix__video input'));
  check('строка голоса есть', await shown(page, '.rl-mix__voice input'));
  await page.waitForTimeout(400);
  await page.screenshot({ path: path.join(__dirname, '..', '..', '..', '..', 'build', 'reels-volume.png') }).catch(() => {});

  const slide = (sel, v) => page.evaluate(([s, val]) => {
    const r = document.querySelector(s);
    r.value = String(val);
    r.dispatchEvent(new Event('input', { bubbles: true }));
    r.dispatchEvent(new Event('change', { bubbles: true }));
  }, [sel, v]);

  await page.evaluate(() => { window.__echo.length = 0; });
  // Звук ленты мог стоять выключенным (автозапуск без звука): включаем, как
  // это делает человек кнопкой «Включить звук».
  await page.evaluate(() => { const s = document.querySelector('.rl-sound'); if (s && !s.hidden) s.click(); });
  await slide('.rl-mix__video input', 40);
  await page.waitForTimeout(300);
  const sent = (await page.evaluate(() => window.__echo)).filter((m) => m.method === 'set_volume').pop();
  check('плееру ушёл set_volume по квадрату', sent && Math.abs(sent.volume - 0.16) < 0.001, JSON.stringify(sent));
  check('уровень запомнен', await page.evaluate(() => localStorage.getItem('watch-volume')) === '40');

  await slide('.rl-mix__voice input', 60);
  const call = await page.evaluate(() => window.__calls.filter((c) => c.h === 'watchVoice').pop());
  check('приложению ушло volume', call && call.arg.action === 'volume' && Math.abs(call.arg.value - 0.6) < 0.001, JSON.stringify(call && call.arg));

  await page.mouse.click(100, 500);
  await page.waitForTimeout(200);
  check('касание мимо закрывает панель', !(await shown(page, '.rl-mix')));

  await page.evaluate(() => window.watchVoiceState({ state: 'off', micOn: true, speakerOn: true, voiceVolume: 0.6 }));
  await page.click('.rl-vol');
  check('разговор кончился — строка голоса ушла', !(await shown(page, '.rl-mix__voice input')));

  await browser.close();
  srv.close();
  console.log(ok ? '\nВСЁ ХОРОШО' : '\nЕСТЬ ПРОВАЛЫ');
  process.exit(ok ? 0 : 1);
})();
