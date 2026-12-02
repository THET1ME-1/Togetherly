// node pocketbase/pb_hooks/season_days.test.js
//
// Праздничные дни зимнего сундука (02.12.2026, владелец согласился с идеей):
// 24, 25 и 31 декабря и 7 января — четвёртая попытка и своя подсказка.
// Дни и подсказки лежат в записи сезона в каталоге (`perDayOn`, `hintOn`).
const assert = require('assert');
const S = require('./season_days.js');

const winter = {
  key: 'winter',
  perDay: 3,
  perDayOn: { '2026-12-24': 4, '2026-12-25': 4, '2026-12-31': 4, '2027-01-07': 4 },
  hint: { ru: 'Новогодние вещи — только до 14 января', en: 'New Year items — only until January 14' },
  hintOn: { '2026-12-25': { ru: 'Рождество: сегодня четвёртая попытка', en: 'Christmas: a 4th try today' } },
};

// Обычный день — попыток как у сезона.
assert.strictEqual(S.perDayFor(winter, '2026-12-20'), 3);
// Праздник — четыре.
assert.strictEqual(S.perDayFor(winter, '2026-12-25'), 4);
assert.strictEqual(S.perDayFor(winter, '2027-01-07'), 4);
// Сезон без числа — три, как было в хуке.
assert.strictEqual(S.perDayFor({}, '2026-12-25'), 3);
assert.strictEqual(S.perDayFor(null, '2026-12-25'), 3);
// Праздник не может урезать попытки ниже обычного.
assert.strictEqual(S.perDayFor({ perDay: 3, perDayOn: { '2026-12-25': 1 } }, '2026-12-25'), 3);
// Мусор в каталоге не ломает счёт.
assert.strictEqual(S.perDayFor({ perDay: 3, perDayOn: { '2026-12-25': 'x' } }, '2026-12-25'), 3);

// Скользящие сутки: вчера + сегодня. Открыл 4 вечером 25-го — 26-го утром
// все три обычные попытки на месте (с прежним «perDay × 2» третья упиралась).
assert.strictEqual(S.limit24h(winter, '2026-12-26'), 7);
assert.strictEqual(S.limit24h(winter, '2026-12-25'), 8);
assert.strictEqual(S.limit24h(winter, '2026-12-20'), 6);
// Переход через год: вчера для 1 января — 31 декабря.
assert.strictEqual(S.limit24h(winter, '2027-01-01'), 7);
assert.strictEqual(S.prevDay('2027-01-01'), '2026-12-31');
assert.strictEqual(S.prevDay('2026-03-01'), '2026-02-28');

// Сезон для приложения на этот день: число попыток и подсказка дня.
const xmas = S.forDay(winter, '2026-12-25');
assert.strictEqual(xmas.perDay, 4);
assert.strictEqual(xmas.hint.ru, 'Рождество: сегодня четвёртая попытка');
// Подсказки дня нет — остаётся сезонная.
const eve = S.forDay(winter, '2026-12-24');
assert.strictEqual(eve.perDay, 4);
assert.strictEqual(eve.hint.ru, 'Новогодние вещи — только до 14 января');
// Запись каталога не меняется: её читают другие запросы.
assert.strictEqual(winter.perDay, 3);
assert.strictEqual(winter.hint.ru, 'Новогодние вещи — только до 14 января');
// Служебные поля приложению не нужны.
assert.strictEqual(xmas.perDayOn, undefined);
assert.strictEqual(xmas.hintOn, undefined);
// Тексты утреннего пуша (chest_morning_push.py) — тоже служебные, ~4 КБ на
// каждый запрос сундука (нашлось живой проверкой 02.12.2026).
assert.strictEqual(S.forDay({ perDay: 3, pushOn: { '2026-12-25': {} } }, '2026-12-25').pushOn, undefined);

console.log('season_days: ok');
