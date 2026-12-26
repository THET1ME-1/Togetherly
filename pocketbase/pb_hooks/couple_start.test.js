// Начало отношений на сервере — то же правило, что `coupleStartDate` в
// приложении (lib/utils/couple_days.dart). Запуск: node pocketbase/pb_hooks/couple_start.test.js
const assert = require("assert");
const { coupleStart, counterPauses } = require("./couple_start.js");

const timers = (start) => JSON.stringify([
  { id: "system", isSystem: true, isDefault: true, startDate: start, isCountdown: false },
]);
const TODAY = "2026-12-06";
let failed = 0;
function check(name, fn) {
  try { fn(); console.log("ok   " + name); }
  catch (e) { failed++; console.log("FAIL " + name + "\n     " + e.message); }
}

check("правленый таймер раньше коннекта — от таймера (282 дня, а не 113)", () => {
  const r = coupleStart(timers("2026-02-27T01:07:00.000"), "2026-08-15 19:45:02.252Z", "2026-02-27T01:07:00.000", TODAY);
  assert.deepStrictEqual(r, { since: "2026-02-27", days: 282 });
});

check("таймер не правили — самая ранняя из таймера, коннекта и годовщины", () => {
  const r = coupleStart(timers("2026-08-15T22:45:02.252"), "2026-08-15 19:45:02.252Z", "2025-05-01", TODAY);
  assert.deepStrictEqual(r, { since: "2025-05-01", days: 584 });
});

check("правленый таймер позже коннекта — всё равно таймер (дату поставил человек)", () => {
  const r = coupleStart(timers("2026-10-01T00:00:00.000"), "2026-08-15 19:45:02.252Z", "", TODAY);
  assert.deepStrictEqual(r, { since: "2026-10-01", days: 66 });
});

check("правленый таймер в будущем — ранняя из таймера и коннекта, годовщина не слушается", () => {
  const r = coupleStart(timers("2027-01-01T00:00:00.000"), "2026-08-15 19:45:02.252Z", "2020-01-01", TODAY);
  assert.deepStrictEqual(r, { since: "2026-08-15", days: 113 });
});

check("таймера нет — от коннекта и годовщины", () => {
  const r = coupleStart("[]", "2026-08-15 19:45:02.252Z", "2026-03-08", TODAY);
  assert.deepStrictEqual(r, { since: "2026-03-08", days: 273 });
});

check("системный таймер ищется среди своих", () => {
  const list = JSON.stringify([
    { id: "trip", isSystem: false, startDate: "2027-05-01T00:00:00.000", isCountdown: true },
    { id: "system", isSystem: true, startDate: "2026-01-10T00:00:00.000" },
  ]);
  const r = coupleStart(list, "2026-08-15 19:45:02.252Z", "", TODAY);
  assert.deepStrictEqual(r, { since: "2026-01-10", days: 330 });
});

check("таймеры уже разобраны (массив) — тоже работает", () => {
  const list = [{ id: "system", isSystem: true, startDate: "2026-02-27T01:07:00.000" }];
  const r = coupleStart(list, "2026-08-15 19:45:02.252Z", "", TODAY);
  assert.deepStrictEqual(r, { since: "2026-02-27", days: 282 });
});

check("ничего нет — нет даты и ноль дней", () => {
  assert.deepStrictEqual(coupleStart("", "", "", TODAY), { since: "", days: 0 });
  assert.deepStrictEqual(coupleStart("не json", "", "", TODAY), { since: "", days: 0 });
});

// Пауза в счёте (26.12.2026): числа те же, что в test/models/counter_pause_test.dart.
const paused = (pauses, extra) => JSON.stringify([
  Object.assign({ id: "system", isSystem: true, startDate: "2026-05-27T15:30:00.000", pauses: pauses }, extra || {}),
]);
const daysOn = (pauses, day, extra) => coupleStart(paused(pauses, extra), "", "", day).days;

check("на паузе число стоит, дата начала прежняя", () => {
  const p = [{ from: "2026-12-26" }];
  assert.strictEqual(daysOn(p, "2026-12-25"), 212);
  assert.strictEqual(daysOn(p, "2026-12-26"), 213);
  assert.strictEqual(daysOn(p, "2027-03-01"), 213);
  assert.strictEqual(coupleStart(paused(p), "", "", "2027-03-01").since, "2026-05-27");
});

check("после «Продолжить» счёт идёт дальше", () => {
  const p = [{ from: "2026-12-26", to: "2027-01-05" }];
  assert.strictEqual(daysOn(p, "2027-01-05"), 213);
  assert.strictEqual(daysOn(p, "2027-01-06"), 214);
  assert.strictEqual(daysOn(p.concat([{ from: "2027-01-10" }]), "2027-01-20"), 218);
});

check("обратный отсчёт и мусор паузой не считаются", () => {
  assert.strictEqual(daysOn([{ from: "2026-12-01" }], "2026-12-26", { isCountdown: true }), 213);
  assert.strictEqual(daysOn("не то", "2026-12-26"), 213);
  assert.strictEqual(daysOn([1, null, { from: "x" }], "2026-12-26"), 213);
});

check("паузы для страницы", () => {
  assert.deepStrictEqual(counterPauses(paused([{ from: "2026-12-26" }])), [{ from: "2026-12-26", to: "" }]);
  assert.deepStrictEqual(counterPauses("[]"), []);
});

if (failed) { console.log(failed + " FAIL"); process.exit(1); }
console.log("всё прошло");
