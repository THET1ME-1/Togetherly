/// Предел на подбор кодов приглашения (27.12.2026).
///
/// Посторонний за ночь перебрал 420 тысяч кодов по 40 в секунду и вошёл к 96
/// людям: живых кодов 787 тысяч из миллиарда шестизначных, каждый четырёхтысячный
/// подходит. До этого дня приём не ограничивал ничего. Обычный человек ошибается
/// раз-два; самое большое за двое суток — 16.
///
/// Счётчики живут в `$app.store()` (память процесса): после перезапуска
/// PocketBase окно начинается заново, база не трогается. Чистая часть — под
/// `node pocketbase/pb_hooks/invite_limit.test.js`.
const WINDOW = 10 * 60 * 1000, DAY = 24 * 60 * 60 * 1000;
const PER_USER = 12;   // неверных кодов у одного человека за окно
const PER_IP = 60;     // с одного адреса: за мобильным оператором сидят многие
const ALARM = 120;     // неверных со всех сразу; обычно меньше десяти за окно
const NEW_USER = 2;    // столько ошибок у нового аккаунта, пока идёт перебор
const YOUNG = DAY;
const PAIRS_DAY = 6;   // новых пар у одного человека за сутки

function parse(v) {
  try { const o = JSON.parse(v || "{}"); return o && typeof o === "object" ? o : {}; } catch (_) { return {}; }
}
function count(s, k, now) { const o = parse(s.get(k)); return o.t > now - WINDOW ? o.n || 0 : 0; }
function add(s, k, now) {
  s.up(k, (old) => { const o = parse(old); return JSON.stringify(o.t > now - WINDOW ? { t: o.t, n: (o.n || 0) + 1 } : { t: now, n: 1 }); });
}
function pairs(s, uid, now) {
  const o = parse(s.get("invlim:p:" + uid)), out = {};
  for (const g in o) if (o[g] > now - DAY) out[g] = o[g];
  return out;
}

/** Почему код сейчас не принимаем: user, ip, alarm, pairs. null — принимаем. */
function closed(s, { uid, ip, now, ageMs }) {
  const mine = count(s, "invlim:u:" + uid, now);
  if (mine >= PER_USER) return "user";
  // Адрес бывает общим (оператор, наш прокси): из-за чужого перебора первую
  // попытку не отнимаем ни у кого, а давних не трогаем вовсе.
  if (ageMs < YOUNG && mine >= 1 && ip && count(s, "invlim:i:" + ip, now) >= PER_IP) return "ip";
  if (ageMs < YOUNG && mine >= NEW_USER && count(s, "invlim:all", now) >= ALARM) return "alarm";
  if (Object.keys(pairs(s, uid, now)).length >= PAIRS_DAY) return "pairs";
  return null;
}
/** Кода нет: считаем. */
function wrong(s, { uid, ip, now }) {
  add(s, "invlim:u:" + uid, now);
  if (ip) add(s, "invlim:i:" + ip, now);
  add(s, "invlim:all", now);
}
/** Вошёл в пару. */
function paired(s, { uid, pair, now }) {
  const o = pairs(s, uid, now);
  if (o[pair]) return;
  o[pair] = now;
  s.up("invlim:p:" + uid, () => JSON.stringify(o));
}

/** То же для хука: `gate()` — тело отказа 429 или null, `miss(e)`, `done(e, pair)`. */
function jsvm(e) {
  const store = $app.store(), s = { get: (k) => store.get(k), up: (k, f) => store.setFunc(k, f) };
  const who = () => {
    let ageMs = DAY * 365, ip = "";
    try { ageMs = Date.now() - Date.parse(e.auth.getString("created").replace(" ", "T")); } catch (_) {}
    try { ip = String(e.realIP() || ""); } catch (_) {}
    return { uid: e.auth.id, ip: ip, now: Date.now(), ageMs: isNaN(ageMs) ? DAY * 365 : ageMs };
  };
  return {
    gate() {
      let why = null;
      try { why = closed(s, who()); } catch (_) { return null; }
      if (!why) return null;
      try {
        // В журнал — первый отказ и каждый сотый: при переборе их десятки в секунду.
        let n = 0;
        store.setFunc("invlim:g:" + e.auth.id, (old) => { n = (old || 0) + 1; return n; });
        if (n === 1 || n % 100 === 0) $app.logger().warn("invite limit", "why", why, "uid", e.auth.id, "n", n);
      } catch (_) {}
      return ({ success: false, message: why === "pairs" ? "Слишком много новых пар за день. Попробуйте завтра" : "Слишком много неверных кодов. Подождите 10 минут" });
    },
    miss() { try { wrong(s, who()); } catch (_) {} },
    done(pair) { try { paired(s, { uid: e.auth.id, pair: String(pair), now: Date.now() }); } catch (_) {} },
  };
}

module.exports = { WINDOW, PER_USER, PER_IP, ALARM, NEW_USER, PAIRS_DAY, closed, wrong, paired, jsvm };
