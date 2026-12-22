// node pocketbase/pb_hooks/chest_balance.test.js
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const { COIN_SHARE, factors, apply } = require("./chest_balance.js");

const near = (a, b, msg) => assert(Math.abs(a - b) < 1e-6, `${msg}: ${a} вместо ${b}`);
const run = (rows) => apply(rows.map((r) => ({ ...r })), (r) => r.kind, (r) => r.weight, (r, w) => { r.weight = w; });
const share = (rows, f) => rows.filter(f).reduce((t, r) => t + r.weight, 0) / rows.reduce((t, r) => t + r.weight, 0);

const before = [
  { key: "coins5", kind: "coins", weight: 600 }, { key: "coins10", kind: "coins", weight: 180 },
  { key: "coins25", kind: "coins", weight: 75 }, { key: "plus", kind: "plus", weight: 0.3 },
  { key: "plus7", kind: "plus_trial", weight: 3 }, { key: "teddy", kind: "gift", weight: 15 },
  { key: "rose", kind: "gift", weight: 8 }, { key: "rings", kind: "gift", weight: 3 },
];
const after = run(before);
const sum = (r) => r.reduce((t, x) => t + x.weight, 0);
near(share(after, (r) => r.kind === "coins"), COIN_SHARE, "монет 15 %");
near(sum(after), sum(before), "сумма таблицы прежняя");
near(after[3].weight, 0.3, "Плюс навсегда не чаще");
near(after[4].weight, 3, "неделя Плюса не чаще");
near(after[5].weight / after[7].weight, 5, "обычное и легендарное в прежнем отношении");
near(after[0].weight / after[1].weight, 600 / 180, "монеты между собой в прежнем отношении");

// Монет уже меньше — не трогаем; вещей нет — тоже.
assert.deepStrictEqual(factors(100, 3, 897), { coins: 1, items: 1 });
assert.deepStrictEqual(factors(997, 3, 0), { coins: 1, items: 1 });

// Оба маршрута сундука зовут этот модуль: показ и розыгрыш не расходятся.
const src = fs.readFileSync(path.join(__dirname, "chest.pb.js"), "utf8");
assert.strictEqual(src.split("chest_balance.js`).apply(").length - 1, 2, "модуль зовут оба маршрута");
console.log("ok");
