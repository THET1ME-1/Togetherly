/* Кнопка «Синхронизировать» в комнате.
 *
 * Владелец 06.12.2026: «надо сделать кнопку синхронизации видео, если есть
 * рассинхрон». Само комната выравнивает время только тактом ведущего, а такт
 * идёт, пока ролик играет: на паузе пара может разойтись и не сойтись.
 *
 * Воспроизводим: оба на паузе, у второго ролик программно уехал на 20 секунд
 * вперёд (перемотка не руками — в комнату она не уходит, как отставший буфер).
 * Первый жмёт «Синхронизировать» — второй обязан встать на его секунду, у
 * обоих в чате строка о выравнивании.
 *
 * Страница — с прода, но room.js, index.html и i18n.js подменяются
 * рабочими копиями: так проверяется код до выкладки.
 *
 * Запуск: node pocketbase/pb_public/watch/tests/room-resync-button.test.js
 *         node …/room-resync-button.test.js prod   — без подмены, после выкладки
 */
const fs = require('fs');
const path = require('path');
const { chromium } = require('/home/alelx/.hermes/hermes-agent/node_modules/playwright');

const HOST = 'https://togetherly.day';
const LOCAL = process.argv[2] !== 'prod';
// Комната пускает только вошедших: тестовая пара 231 и её комната.
const PAIR = 'r5269c54ac34919';
function creds() {
  const t = fs.readFileSync(path.join(process.env.HOME, 'keys/togetherly-test-pair.txt'), 'utf8');
  return [...t.matchAll(/(claude-test-231[ab]@togetherly\.day) \/ (\S+)/g)].map((x) => ({ email: x[1], password: x[2] }));
}
const api = (p, body, token) => fetch(HOST + p, {
  method: 'POST',
  headers: Object.assign({ 'Content-Type': 'application/json' }, token ? { Authorization: token } : {}),
  body: JSON.stringify(body),
}).then((r) => r.json());
const CLIP = 'https://togetherly.day/watch/tests/clip60.mp4';
const WATCH = path.join(__dirname, '..');

let ok = true;
const check = (n, c, x = '') => { console.log((c ? '  ✓ ' : '  ✗ ') + n, x); if (!c) ok = false; };

async function local(ctx) {
  if (!LOCAL) return;
  const files = {
    '/watch/room/room.js': ['room/room.js', 'text/javascript; charset=utf-8'],
    '/watch/room/words.js': ['room/words.js', 'text/javascript; charset=utf-8'],
    '/watch/room/waiting.js': ['room/waiting.js', 'text/javascript; charset=utf-8'],
    '/watch/room/react.js': ['room/react.js', 'text/javascript; charset=utf-8'],
    '/watch/room/finish.js': ['room/finish.js', 'text/javascript; charset=utf-8'],
    '/watch/room/queue.js': ['room/queue.js', 'text/javascript; charset=utf-8'],
    '/watch/room/room.css': ['room/room.css', 'text/css; charset=utf-8'],
    '/watch/room/': ['room/index.html', 'text/html; charset=utf-8'],
    '/watch/room/index.html': ['room/index.html', 'text/html; charset=utf-8'],
    '/watch/i18n.js': ['i18n.js', 'text/javascript; charset=utf-8'],
  };
  await ctx.route(/togetherly\.day\/watch\/(room\/(room\.js|words\.js|waiting\.js|react\.js|finish\.js|queue\.js|room\.css|index\.html)?|i18n\.js)(\?.*)?$/, (route) => {
    const p = new URL(route.request().url()).pathname;
    const f = files[p];
    if (!f) return route.continue();
    route.fulfill({ status: 200, contentType: f[1], body: fs.readFileSync(path.join(WATCH, f[0])) });
  });
}

const at = (page) => page.evaluate(() => {
  const v = document.querySelector('#player video');
  return v ? v.currentTime : -1;
});
const chat = (page) => page.evaluate(() => document.querySelector('#chat').innerText);

(async () => {
  const [ca, cb] = creds();
  const authA = await api('/api/collections/users/auth-with-password', { identity: ca.email, password: ca.password });
  const authB = await api('/api/collections/users/auth-with-password', { identity: cb.email, password: cb.password });
  const ROOM = (await api('/api/watch/room', { groupId: PAIR }, authA.token)).room;
  check('код комнаты пары', !!ROOM, ROOM);

  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required', '--mute-audio'] });
  // VIEW=390x844 — первый зритель с телефона: кнопка обязана поместиться и там.
  const [vw, vh] = (process.env.VIEW || '1200x780').split('x').map(Number);
  const ctxA = await browser.newContext({ viewport: { width: vw, height: vh } });
  const ctxB = await browser.newContext({ viewport: { width: 1200, height: 780 } });
  await local(ctxA); await local(ctxB);
  await ctxA.addInitScript((token) => { window.__togetherlyAuth = { token, name: 'Аня' }; }, authA.token);
  await ctxB.addInitScript((token) => { window.__togetherlyAuth = { token, name: 'Боря' }; }, authB.token);
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  await a.goto(HOST + '/watch/room/?lang=ru&src=' + encodeURIComponent(CLIP) + '#' + ROOM, { waitUntil: 'domcontentloaded' });
  await a.waitForTimeout(5000);
  check('ролик встал у первого', await a.locator('#player video').count() === 1);
  check('кнопка видна у первого', await a.locator('#resync').isVisible());

  await b.goto(HOST + '/watch/room/?lang=ru#' + ROOM, { waitUntil: 'domcontentloaded' });
  await b.waitForTimeout(8000);
  check('ролик доехал до второго', await b.locator('#player video').count() === 1);
  check('кнопка видна у второго', await b.locator('#resync').isVisible());

  // Оба на паузе, первый на 5-й секунде. Перемотка не руками — в комнату не уходит.
  for (const p of [a, b]) await p.evaluate(() => { const v = document.querySelector('#player video'); v.pause(); });
  await a.evaluate(() => { document.querySelector('#player video').currentTime = 5; });
  await a.waitForTimeout(3500);
  await b.evaluate(() => { document.querySelector('#player video').currentTime = 25; });
  await b.waitForTimeout(3500);
  const before = Math.abs((await at(a)) - (await at(b)));
  check('до кнопки разошлись', before > 15, `разница ${before.toFixed(1)} с`);

  if (process.env.SHOT) await a.screenshot({ path: process.env.SHOT });
  await a.locator('#resync').click({ timeout: 5000 });
  await b.waitForTimeout(3500);
  const ta = await at(a), tb = await at(b);
  check('после кнопки второй на секунде первого', Math.abs(ta - tb) <= 1.5, `${ta.toFixed(1)} и ${tb.toFixed(1)}`);
  check('у второго пауза осталась', await b.evaluate(() => document.querySelector('#player video').paused));
  check('у первого строка в чате', /выровнено по вам/.test(await chat(a)));
  check('у второго строка в чате', /выровнено по партнёру/.test(await chat(b)));

  await browser.close();
  console.log(ok ? '\nвсё прошло' : '\nЕСТЬ ОШИБКИ');
  process.exit(ok ? 0 : 1);
})();
