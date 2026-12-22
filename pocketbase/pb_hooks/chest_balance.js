// Доля монет в сундуке — не больше 15 % (22.12.2026, владелец: «монеты в
// сундуке сокращу с 50 % до 15 %, вместо них чаще будут вещи»). До этого в
// обычном сундуке монетами было 66 % открытий, в зимнем 39 %: доля уже
// полученных рамок, значков и одежды уходила в «5 монет».
//
// Таблица шансов собирается как прежде, а в конце сумма монет ужимается до
// COIN_SHARE, и освободившееся делят вещи — каждая во столько же раз чаще,
// поэтому редкое остаётся реже обычного. Шанс Плюса не меняется. Модуль общий
// для показа шансов и розыгрыша: проценты на экране совпадают с правдой.

const COIN_SHARE = 0.15;

// Во сколько раз изменить вес монет и вещей. Монет и так мало или вещей для
// этой сборки нет — ничего не меняем.
function factors(coins, plus, items) {
  const total = coins + plus + items;
  const want = total * COIN_SHARE;
  if (!(items > 0) || !(coins > want)) return { coins: 1, items: 1 };
  return { coins: want / coins, items: (total - plus - want) / items };
}

// Пересчитать таблицу на месте: kindOf и get/set — где в строке вид и вес.
function apply(rows, kindOf, get, set) {
  const sum = { coins: 0, plus: 0, items: 0 };
  const group = (r) => {
    const k = kindOf(r);
    return k === "coins" ? "coins" : k === "plus" || k === "plus_trial" ? "plus" : "items";
  };
  for (let i = 0; i < rows.length; i++) sum[group(rows[i])] += get(rows[i]);
  const f = factors(sum.coins, sum.plus, sum.items);
  for (let i = 0; i < rows.length; i++) {
    const g = group(rows[i]);
    if (g !== "plus") set(rows[i], get(rows[i]) * f[g]);
  }
  return rows;
}

module.exports = { COIN_SHARE, factors, apply };
