// node pocketbase/pb_hooks/gift_hide.test.js
//
// Убрать подарок с полки (11.12.2026, письмо Nesso: «в профиле подарок от
// бывшего партнёра, не желаю его видеть»). Правила маршрута /api/gifts/hide.
const assert = require('assert');
const H = require('./gift_hide.js');

// Номера из запроса: строка через запятую, только номера PocketBase, без
// повторов и не больше предела.
assert.deepStrictEqual(H.parseIds('abc123def456ghi, abc123def456ghi,zzz'), ['abc123def456ghi']);
assert.deepStrictEqual(H.parseIds(''), []);
assert.deepStrictEqual(H.parseIds(null), []);
const many = [];
for (let i = 0; i < H.MAX_IDS + 20; i++) many.push(('g' + String(i).padStart(14, '0')));
assert.strictEqual(H.parseIds(many.join(',')).length, H.MAX_IDS);

const gift = (id, over) => Object.assign(
  { id: id, recipient_uid: 'me', sender_uid: 'ex', state: 'reacted', price: 30, hidden: false },
  over || {});

// Своё прячется, чужое не трогается.
let plan = H.plan([gift('a'), gift('b', { recipient_uid: 'partner' })], 'me', true);
assert.deepStrictEqual(plan.changes, [{ id: 'a', hidden: true }]);
assert.strictEqual(plan.foreign, 1);

// Повтор ничего не меняет: запрос можно слать снова после обрыва связи.
plan = H.plan([gift('a', { hidden: true })], 'me', true);
assert.deepStrictEqual(plan.changes, []);
assert.strictEqual(plan.foreign, 0);

// Неотвеченный подарок прячется так же — только отметкой. Отказ с возвратом
// здесь дал бы петлю: «убрать» и «вернуть» подряд отдали бы дарителю всю
// цену, а подарок остался бы на полке.
plan = H.plan([gift('s', { state: 'sent', price: 40 })], 'me', true);
assert.deepStrictEqual(plan.changes, [{ id: 's', hidden: true }]);

// Вернуть на полку: только снять отметку.
plan = H.plan([gift('a', { hidden: true }), gift('b')], 'me', false);
assert.deepStrictEqual(plan.changes, [{ id: 'a', hidden: false }]);

// Без входа ничего не меняется.
plan = H.plan([gift('a')], '', true);
assert.deepStrictEqual(plan.changes, []);
assert.strictEqual(plan.foreign, 1);

console.log('gift_hide: всё верно');
