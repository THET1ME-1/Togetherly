// node pocketbase/pb_hooks/invite_limit.test.js
const assert = require("node:assert"), m = require("./invite_limit.js");
const mem = () => { const d = {}; return { get: (k) => d[k], up: (k, f) => (d[k] = f(d[k])) }; };
const T0 = 1_800_000_000_000, MIN = 60000, wrong = (s, o) => m.wrong(s, { uid: "u", ip: "1", now: T0, ...o }), ask = (s, o) => m.closed(s, { uid: "u", ip: "1", now: T0, ageMs: 9e12, ...o });
let n = 0; const t = (name, f) => { f(); n++; console.log("✓", name); };
t("человек ошибся несколько раз и вводит дальше", () => { const s = mem(); for (let i = 0; i < m.PER_USER - 1; i++) wrong(s); assert.equal(ask(s), null); });
t("после предела — отказ, через окно снова можно", () => { const s = mem(); for (let i = 0; i < m.PER_USER; i++) wrong(s); assert.equal(ask(s), "user"); assert.equal(ask(s, { now: T0 + m.WINDOW + MIN }), null); });
t("чужая ошибка другому не мешает", () => { const s = mem(); for (let i = 0; i < m.PER_USER; i++) wrong(s); assert.equal(ask(s, { uid: "v", ip: "2" }), null); });
t("много аккаунтов с одного адреса", () => { const s = mem(); for (let i = 0; i < m.PER_IP; i++) wrong(s, { uid: "a" + i }); wrong(s, { uid: "z" }); assert.equal(ask(s, { uid: "z", ageMs: MIN }), "ip"); assert.equal(ask(s, { uid: "z" }), null); assert.equal(ask(s, { uid: "z", ip: "2", ageMs: MIN }), null); assert.equal(ask(s, { uid: "первый", ageMs: MIN }), null); });
t("перебор с разных адресов: новым аккаунтам хватает двух ошибок, давним не мешаем", () => { const s = mem(); for (let i = 0; i < m.ALARM; i++) wrong(s, { uid: "a" + i, ip: "x" + i }); wrong(s, { uid: "new", ip: "q" }); assert.equal(ask(s, { uid: "new", ip: "q", ageMs: MIN }), null); wrong(s, { uid: "new", ip: "q" }); assert.equal(ask(s, { uid: "new", ip: "q", ageMs: MIN }), "alarm"); wrong(s, { uid: "old", ip: "r" }); wrong(s, { uid: "old", ip: "r" }); assert.equal(ask(s, { uid: "old", ip: "r" }), null); });
t("новых пар за сутки не больше предела, повтор той же пары не считается", () => { const s = mem(); for (let i = 0; i < m.PAIRS_DAY; i++) { assert.equal(ask(s), null); m.paired(s, { uid: "u", pair: "g" + i, now: T0 }); m.paired(s, { uid: "u", pair: "g" + i, now: T0 }); } assert.equal(ask(s), "pairs"); assert.equal(ask(s, { now: T0 + 25 * 60 * MIN }), null); });
t("битая запись счётчика не роняет приём", () => { const s = { get: () => "мусор", up: () => {} }; assert.equal(ask(s), null); });
console.log("всего", n);
