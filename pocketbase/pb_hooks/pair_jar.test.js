// node pocketbase/pb_hooks/pair_jar.test.js — капли копилки без сервера.
const assert = require("assert");
const fs = require("fs");
const path = require("path");
let row = {};
const rec = { getString: (k) => String(row[k] ?? ""), getInt: (k) => row[k] || 0, set: (k, v) => { row[k] = v; } };
global.$http = { send: () => ({ json: { record: { members: ["a", "b"] } } }) };
const app = { findFirstRecordByFilter: () => rec, save: () => {} };
global.$app = { ...app, runInTransaction: (f) => f(app) };
const { addDrop } = require("./pair_jar.js");
const reset = () => { row = { drops: "[]", bonus: "{}", last: "{}", day: "", jars_today: 0 }; };

reset();
for (let i = 0; i < 6; i++) addDrop("a", "g", true);
assert.strictEqual(JSON.parse(row.drops).length, 6, "шесть открытий с Плюсом подряд — шесть капель");
reset();
for (let i = 0; i < 6; i++) addDrop("a", "g");
assert.strictEqual(JSON.parse(row.drops).length, 1, "ролики чаще 15 с по-прежнему дают одну каплю");
reset();
for (let i = 0; i < 40; i++) addDrop(i % 2 ? "a" : "b", "g", true);
assert.strictEqual(row.jars_today, 2, "больше двух копилок в день не наполнить");
assert.deepStrictEqual(JSON.parse(row.bonus), { a: 2, b: 2 });
const chest = fs.readFileSync(path.join(__dirname, "chest.pb.js"), "utf8");
assert(chest.includes("jarLib.addDrop(me, groupId, true)"), "сундук кладёт каплю без паузы");
console.log("ok");
