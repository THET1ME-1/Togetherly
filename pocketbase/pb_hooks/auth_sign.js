// Подпись входа (17.12.2026): правила без сети и без PocketBase.
//
// Наши сборки подписывают каждый запрос, выдающий сессию: заголовки
// X-TG-Sv (версия формата, сейчас 2), X-TG-Ts (мс эпохи, по часам сервера —
// приложение поправляет свои по заголовку Date) и X-TG-Sig = HMAC-SHA256
// (hex) ключом TG_SIGN_KEY от
//   «2\nвремя\nМЕТОД\nпуть\nsha256(тело)\nsha256(Authorization)».
// Хеш Authorization привязывает подпись продления к своему токену: тело у
// продления пустое, и без него одна подсмотренная подпись годилась бы любому.
// Ключ — в секретах сборки GitHub и в окружении сервиса, в репозитории его
// нет: форк, собранный из кода, подписи не даст.
//
// Шаг 1 — сервер считает (auth_sign.pb.js). Шаг 2 — запрет без подписи по
// видам входа, файлом /opt/pocketbase/auth_sign.enforce (слова через
// пробел: password oauth2 register google apple restore); продление
// (refresh) под запрет не идёт никогда: выпущенные сборки на 401/403 при
// продлении выходят из аккаунта, а сессию форк без входа всё равно не
// получит. Шаг 3 — аттестация Google и Apple (auth_attest.js).
//
// То же правило в приложении — lib/services/network/auth_signer.dart.

const SIG_VERSION = "2";
// Окно времени: часы телефонов врут, приложение их поправляет по серверу,
// но первый вход после установки идёт ещё по своим.
const WINDOW_MS = 12 * 3600 * 1000;

const KINDS = ["password", "oauth2", "refresh", "register", "google", "apple", "restore", "reset"];

function authKind(method, path) {
  if (method !== "POST") return null;
  switch (path) {
    case "/api/collections/users/auth-with-password": return "password";
    case "/api/collections/users/auth-with-oauth2": return "oauth2";
    case "/api/collections/users/auth-refresh": return "refresh";
    case "/api/collections/users/records": return "register";
    case "/api/google/native": return "google";
    case "/api/apple/native": return "apple";
    case "/api/restore-key/login": return "restore";
    // Сброс пароля партнёром: новый пароль и сразу сессия.
    case "/api/auth/partner-reset/complete": return "reset";
  }
  return null;
}

// Наши сайты, которые входят прямо из браузера: клуб и комната
// (togetherly.day, edge), профиль, игры. Ключа на странице не спрятать, поэтому
// их пропускает Origin. Его подделает и форк — счёт «site» отдельный, чтобы
// такой обход был виден.
const SITE_ORIGINS = [
  "https://togetherly.day",
  "https://togetherly.duckdns.org",
  "https://edge.togetherly.day",
  "https://profile.togetherly.day",
  "https://games.togetherly.day",
];
// Что сайт умеет сам: вход паролем, через сети и регистрация (клуб).
const SITE_KINDS = ["password", "oauth2", "register"];

// Кто входит. Наши приложения шлют X-TG-App: android, ios, wallet-android…
// Без него: Dart — старые сборки Togetherly, браузер с нашим Origin — сайт,
// прочий браузер, прочее.
function clientKind(headers) {
  const h = headers || {};
  const app = String(h["x-tg-app"] || "");
  if (app) return app.indexOf("wallet") === 0 ? "wallet" : "app";
  const ua = String(h["user-agent"] || "");
  if (ua.indexOf("Dart/") >= 0) return "dart";
  if (ua.indexOf("Mozilla/") >= 0) {
    return SITE_ORIGINS.indexOf(String(h["origin"] || "")) >= 0 ? "site" : "browser";
  }
  return "other";
}

function signMessage(ts, method, path, bodyHash, authHash) {
  return SIG_VERSION + "\n" + ts + "\n" + method + "\n" + path + "\n" + bodyHash + "\n" + authHash;
}

// Сравнение без раннего выхода: время ответа не подсказывает, сколько
// символов подписи совпало.
function sameHex(a, b) {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

// 'ok' | 'bad' | 'stale' | 'missing'. hmac(message, key) → hex — снаружи:
// в PocketBase это $security.hs256, в тесте — crypto Node.
function checkSig(o) {
  const ts = String(o.ts || ""), sig = String(o.sig || "").toLowerCase();
  if (!ts || !sig || !o.key) return "missing";
  if (String(o.sv || "") !== SIG_VERSION) return "bad";
  if (!/^\d{12,14}$/.test(ts)) return "bad";
  if (Math.abs(o.nowMs - Number(ts)) > WINDOW_MS) return "stale";
  const want = String(o.hmac(signMessage(ts, o.method, o.path, o.bodyHash, o.authHash), o.key)).toLowerCase();
  return sameHex(want, sig) ? "ok" : "bad";
}

function mergeCounts(old, add) {
  const out = {};
  for (const k in old || {}) out[k] = old[k];
  for (const k in add || {}) out[k] = (out[k] || 0) + add[k];
  return out;
}

// Разбор запроса. req: {method, path, header(name), body()}, env: {key, now,
// hmac, sha256}. Тело читается только при подписи: старые сборки ничего не
// стоят. null — не вход.
function judge(req, env) {
  const kind = authKind(req.method, req.path);
  if (!kind) return null;
  const client = clientKind({
    "x-tg-app": req.header("X-TG-App"), "user-agent": req.header("User-Agent"), origin: req.header("Origin"),
  });
  const ts = req.header("X-TG-Ts"), sig = req.header("X-TG-Sig");
  const status = ts || sig
    ? checkSig({
      sv: req.header("X-TG-Sv"), ts, sig, method: req.method, path: req.path,
      bodyHash: env.sha256(req.body()), authHash: env.sha256(req.header("Authorization") || ""),
      nowMs: env.now, key: env.key, hmac: env.hmac,
    })
    : "missing";
  return { kind, client, status };
}

// Счёт выданной сессии (onRecordAuthRequest срабатывает на ЛЮБУЮ): вход с
// незнакомого пути — отдельным счётом, его надо добавить в список.
function observe(req, env) {
  const j = judge(req, env);
  if (!j) {
    env.inc("unknown|" + String(req.path || "?").slice(0, 60));
    return null;
  }
  env.inc(j.kind + "|" + j.client + "|" + j.status);
  if (j.client === "app" || j.client === "wallet") env.inc("build|" + String(req.header("X-TG-Build") || "?").slice(0, 40));
  return j.status;
}

// Включённые виды запрета из текста файла: только известные, без refresh.
function parseEnforced(text) {
  const out = {};
  String(text || "").split(/\s+/).forEach((w) => {
    if (w && w !== "refresh" && KINDS.indexOf(w) >= 0) out[w] = true;
  });
  return out;
}

// Отклонять ли вход: вид под запретом и подпись не «ok». null — пропустить.
// Сайт пропускается всегда в том, что он умеет сам.
function decide(j, enforced) {
  if (!j || j.kind === "refresh" || !enforced[j.kind]) return null;
  if (j.client === "site" && SITE_KINDS.indexOf(j.kind) >= 0) return null;
  return j.status === "ok" ? null : j.status;
}

// Текст отказа: выпущенные сборки покажут его внутри «Ошибка входа: …»,
// новые — свой экран «Обновите приложение».
const UPDATE_TEXT = {
  ru: "Обновите Togetherly, чтобы войти",
  uk: "Оновіть Togetherly, щоб увійти",
  en: "Update Togetherly to sign in",
  de: "Aktualisiere Togetherly, um dich anzumelden",
  fr: "Mettez à jour Togetherly pour vous connecter",
  es: "Actualiza Togetherly para iniciar sesión",
  it: "Aggiorna Togetherly per accedere",
  pt: "Atualize o Togetherly para entrar",
  zh: "请更新 Togetherly 后登录",
};
function updateText(acceptLanguage) {
  const lang = String(acceptLanguage || "").toLowerCase().slice(0, 2);
  return UPDATE_TEXT[lang] || UPDATE_TEXT.en;
}

// ── Обвязка PocketBase (JSVM): зовётся только из хуков, в Node не нужна ──

// У событий записи запрос лежит в requestEvent (e.request там пуст,
// PocketBase 0.39.11); у маршрутов — в самом e.
function jsvmReq(e) {
  const r = (e.requestEvent || e).request;
  return { method: r.method, path: r.url.path, header: (n) => r.header.get(n), body: () => readerToString(r.body) };
}

function jsvmEnv() {
  return {
    key: $os.getenv("TG_SIGN_KEY") || "",
    now: Date.now(),
    hmac: (m, k) => $security.hs256(m, k),
    sha256: (t) => $security.sha256(t),
    inc: (k) => $app.store().setFunc("authsign:" + k, (old) => (old || 0) + 1),
  };
}

function jsvmEnforced() {
  try {
    return parseEnforced(toString($os.readFile($app.dataDir() + "/../auth_sign.enforce")));
  } catch (_) {
    return {};
  }
}

// Счёт выданной сессии. Ошибка здесь не мешает входу.
function count(e) {
  try { observe(jsvmReq(e), jsvmEnv()); } catch (err) { console.log("auth_sign: " + err); }
}

// Запрет (шаг 2): бросает 426 с «Обновите Togetherly», если вид входа под
// запретом, а подписи нет или она неверна. Файла запрета нет — ничего не
// делает и ничего не читает. Звать ДО выдачи сессии и до создания записи.
function gate(e) {
  let why = null, j = null, req = null, env = null;
  try {
    const enforced = jsvmEnforced();
    if (!Object.keys(enforced).length) return;
    req = jsvmReq(e);
    env = jsvmEnv();
    j = judge(req, env);
    why = decide(j, enforced);
  } catch (err) {
    // Сломалась сама проверка — не отрезаем людей из-за своей ошибки.
    console.log("auth_sign gate: " + err);
    return;
  }
  if (!why) return;
  env.inc(j.kind + "|" + j.client + "|" + why + "|rejected");
  throw new ApiError(426, updateText(req.header("Accept-Language")), { code: { code: "tg_update_required", message: why } });
}

module.exports = {
  authKind, clientKind, checkSig, signMessage, mergeCounts, judge, observe,
  parseEnforced, decide, updateText, WINDOW_MS, SIG_VERSION, KINDS, SITE_ORIGINS,
  count, gate,
};
