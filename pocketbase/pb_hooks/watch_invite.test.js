// node pocketbase/pb_hooks/watch_invite.test.js
const assert = require('assert');
const r = require('./watch_invite.js');

// Ссылка: только http(s), без пробелов и кавычек, не длиннее предела.
assert.strictEqual(r.srcOf(' https://youtu.be/abc?t=5 '), 'https://youtu.be/abc?t=5');
assert.strictEqual(r.srcOf('javascript:alert(1)'), '');
assert.strictEqual(r.srcOf('pb://media/x/y.mp4'), '');
assert.strictEqual(r.srcOf('https://a.b/"><script>'), '');
assert.strictEqual(r.srcOf('https://a.b/' + 'x'.repeat(1000)), '');
assert.strictEqual(r.srcOf(null), '');

// Название: одной строкой, эмодзи не рвётся пополам.
assert.strictEqual(r.titleOf('  Кино\n на\tвечер '), 'Кино на вечер');
const long = r.titleOf('😀'.repeat(200));
assert.strictEqual(Array.from(long).length, 80);
assert.ok(long.endsWith('…') && !/[\ud800-\udbff]…$/.test(long));

// Частота: тот же ролик — раз в 3 минуты, другой — раз в 30 секунд.
const now = 1000000000;
assert.ok(r.mayInvite(null, 'a', now));
assert.ok(!r.mayInvite({ at: now - r.SAME_GAP_MS + 1, src: 'a' }, 'a', now));
assert.ok(r.mayInvite({ at: now - r.SAME_GAP_MS, src: 'a' }, 'a', now));
assert.ok(!r.mayInvite({ at: now - r.ANY_GAP_MS + 1, src: 'a' }, 'b', now));
assert.ok(r.mayInvite({ at: now - r.ANY_GAP_MS, src: 'a' }, 'b', now));
assert.ok(r.mayInvite({ at: now + 5000, src: 'a' }, 'a', now), 'часы ушли вперёд — не молчим вечно');

// Живой зов: три часа, пока позвавший не вышел.
assert.ok(r.isActive({ at: now - 1000 }, now));
assert.ok(!r.isActive({ at: now - r.ACTIVE_MS }, now));
assert.ok(!r.isActive({ at: now - 1000, stopped: true }, now));
assert.ok(!r.isActive(null, now));

// Тексты есть на всех языках и без незакрытых подстановок.
for (const lang of ['ru', 'en', 'de', 'fr', 'es', 'it', 'pt', 'zh', 'uk', '']) {
  const m = r.message('Аня', '', lang);
  assert.ok(m.title.includes('Аня') && m.body, lang);
  assert.ok(!/[{}]/.test(m.title + m.body), lang);
}
assert.strictEqual(r.message('Аня', '', 'ru').title, 'Аня зовёт смотреть вместе');
assert.strictEqual(r.message('Аня', 'Кино', 'ru').body, 'Кино');
assert.ok(r.message('', '', 'ru').title.length > 10);

console.log('watch_invite: всё прошло');
