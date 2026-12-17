// Подпись входа (шаг 1, 17.12.2026): правила без сети и без PocketBase.
//
// Наши сборки подписывают каждый запрос, выдающий сессию: заголовки
// X-TG-Ts (мс эпохи) и X-TG-Sig = HMAC-SHA256 (hex) от
// «время\nМЕТОД\nпуть\nsha256(тело) hex» ключом TG_SIGN_KEY. Ключ — в
// секретах сборки GitHub и в окружении сервиса, в репозитории его нет:
// форк, собранный из кода, подписи не даст. Пока (шаг 1) сервер только
// считает — auth_sign.pb.js; запрет без подписи — шаг 2, когда старых
// версий почти не останется.
//
// То же правило в приложении — lib/services/network/auth_signer.dart.

// Окно времени: часы телефонов врут, а повтор чужой подписи и так
// привязан к телу запроса (почта и пароль, токен продления).
const WINDOW_MS = 12 * 3600 * 1000;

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
  }
  return null;
}

// Кто входит: наша новая сборка (шлёт X-TG-App), старая сборка Togetherly или
// Wallet (Dart без X-TG-App), браузер (сайты игр и профиля), прочее.
function clientKind(headers) {
  const h = headers || {};
  if (h["x-tg-app"]) return "app";
  const ua = String(h["user-agent"] || "");
  if (ua.indexOf("Dart/") >= 0) return "dart";
  if (ua.indexOf("Mozilla/") >= 0) return "browser";
  return "other";
}

function signMessage(ts, method, path, bodyHash) {
  return ts + "\n" + method + "\n" + path + "\n" + bodyHash;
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
  if (!/^\d{12,14}$/.test(ts)) return "bad";
  if (Math.abs(o.nowMs - Number(ts)) > WINDOW_MS) return "stale";
  const want = String(o.hmac(signMessage(ts, o.method, o.path, o.bodyHash), o.key)).toLowerCase();
  return sameHex(want, sig) ? "ok" : "bad";
}

function mergeCounts(old, add) {
  const out = {};
  for (const k in old || {}) out[k] = old[k];
  for (const k in add || {}) out[k] = (out[k] || 0) + add[k];
  return out;
}

// Разбор одного запроса входа. req: {method, path, header(name), body()},
// env: {key, now, hmac, sha256, inc(counterKey)}. Тело читается только при
// подписи: старые сборки ничего не стоят. Возвращает статус или null (не
// вход).
function observe(req, env) {
  const kind = authKind(req.method, req.path);
  if (!kind) return null;
  const client = clientKind({ "x-tg-app": req.header("X-TG-App"), "user-agent": req.header("User-Agent") });
  const ts = req.header("X-TG-Ts"), sig = req.header("X-TG-Sig");
  const status = ts || sig
    ? checkSig({ ts, sig, method: req.method, path: req.path, bodyHash: env.sha256(req.body()), nowMs: env.now, key: env.key, hmac: env.hmac })
    : "missing";
  env.inc(kind + "|" + client + "|" + status);
  if (client === "app") env.inc("build|" + String(req.header("X-TG-Build") || "?").slice(0, 40));
  return status;
}

module.exports = { authKind, clientKind, checkSig, signMessage, mergeCounts, observe, WINDOW_MS };
