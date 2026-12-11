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
assert.deepStrictEqual(plan.changes, [{ id: 'a', hidden: true, decline: false, refund: 0, refundTo: '' }]);
assert.strictEqual(plan.foreign, 1);

// Повтор ничего не меняет: запрос можно слать снова после обрыва связи.
plan = H.plan([gift('a', { hidden: true })], 'me', true);
assert.deepStrictEqual(plan.changes, []);
assert.strictEqual(plan.foreign, 0);

// Неотвеченный подарок несёт монеты дарителя: убрать его — то же, что
// отказаться, вся цена уходит дарителю.
plan = H.plan([gift('s', { state: 'sent', price: 40 })], 'me', true);
assert.deepStrictEqual(plan.changes, [{ id: 's', hidden: true, decline: true, refund: 40, refundTo: 'ex' }]);

// Подарок из сундука и подарок за ролик: возвращать некому и нечего.
plan = H.plan([gift('c', { state: 'sent', sender_uid: 'chest', price: 0 })], 'me', true);
assert.deepStrictEqual(plan.changes, [{ id: 'c', hidden: true, decline: true, refund: 0, refundTo: '' }]);
plan = H.plan([gift('d', { state: 'sent', price: 0 })], 'me', true);
assert.deepStrictEqual(plan.changes, [{ id: 'd', hidden: true, decline: true, refund: 0, refundTo: '' }]);

// Вернуть на полку: только снять отметку, состояние не трогается.
plan = H.plan([gift('a', { hidden: true }), gift('b')], 'me', false);
assert.deepStrictEqual(plan.changes, [{ id: 'a', hidden: false, decline: false, refund: 0, refundTo: '' }]);

// Без входа ничего не меняется.
plan = H.plan([gift('a')], '', true);
assert.deepStrictEqual(plan.changes, []);
assert.strictEqual(plan.foreign, 1);

console.log('gift_hide: всё верно');
