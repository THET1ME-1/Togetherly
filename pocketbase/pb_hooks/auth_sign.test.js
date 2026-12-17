// Подпись входа (шаг 1, 17.12.2026). Векторы посчитаны независимо в Python
// и повторены в test/services/auth_signer_test.dart приложения.
// Запуск: node pocketbase/pb_hooks/auth_sign.test.js
const assert = require("assert");
const crypto = require("crypto");
const { authKind, clientKind, checkSig, signMessage, mergeCounts, WINDOW_MS } = require("./auth_sign.js");

const hmac = (msg, key) => crypto.createHmac("sha256", key).update(msg, "utf8").digest("hex");
const sha = (s) => crypto.createHash("sha256").update(s, "utf8").digest("hex");
const TS = 1797465600000;
const REFRESH = "/api/collections/users/auth-refresh";
const PASSWORD = "/api/collections/users/auth-with-password";

let failed = 0;
function check(name, fn) {
  try { fn(); console.log("ok   " + name); }
  catch (e) { failed++; console.log("FAIL " + name + "\n     " + e.message); }
}

check("вектор продления совпадает с Python", () => {
  assert.strictEqual(hmac(signMessage(TS, "POST", REFRESH, sha("{}")), "test-key"),
    "481d75bd0aef09d6ffa51c825c8e13ecf2ed8fcd85988f56013b69cace652055");
});

check("кириллица в теле: хеш и подпись как в Python", () => {
  const body = '{"identity":"аня@почта.рф","password":"x"}';
  assert.strictEqual(sha(body), "8ed2622e20873d93d17ee48fc79499b222312e3d97e07261416cd3c328e0c24c");
  assert.strictEqual(hmac(signMessage(TS, "POST", PASSWORD, sha(body)), "test-key"),
    "4eebc71230af72e6c0f555e1964418cffef492a03c0786ae97416ce94fcd5cc4");
});

const base = { method: "POST", path: REFRESH, bodyHash: sha("{}"), nowMs: TS + 60000, key: "test-key", hmac };
const good = "481d75bd0aef09d6ffa51c825c8e13ecf2ed8fcd85988f56013b69cace652055";

check("верная подпись — ok", () => {
  assert.strictEqual(checkSig({ ...base, ts: String(TS), sig: good }), "ok");
});
check("подпись от другого тела — bad", () => {
  assert.strictEqual(checkSig({ ...base, ts: String(TS), sig: good, bodyHash: sha('{"x":1}') }), "bad");
});
check("подпись другого пути — bad", () => {
  assert.strictEqual(checkSig({ ...base, ts: String(TS), sig: good, path: PASSWORD }), "bad");
});
check("часы телефона на 13 ч позади — stale", () => {
  assert.strictEqual(checkSig({ ...base, ts: String(TS), sig: good, nowMs: TS + 13 * 3600e3 }), "stale");
  assert.strictEqual(WINDOW_MS, 12 * 3600e3);
});
check("часы на 11 ч впереди — ещё ok", () => {
  assert.strictEqual(checkSig({ ...base, ts: String(TS), sig: good, nowMs: TS - 11 * 3600e3 }), "ok");
});
check("без заголовков — missing", () => {
  assert.strictEqual(checkSig({ ...base, ts: "", sig: "" }), "missing");
});
check("ключа на сервере нет — missing, а не ok", () => {
  assert.strictEqual(checkSig({ ...base, ts: String(TS), sig: good, key: "" }), "missing");
});
check("мусор во времени — bad", () => {
  assert.strictEqual(checkSig({ ...base, ts: "abc", sig: good }), "bad");
});

check("какие запросы — вход", () => {
  assert.strictEqual(authKind("POST", PASSWORD), "password");
  assert.strictEqual(authKind("POST", "/api/collections/users/auth-with-oauth2"), "oauth2");
  assert.strictEqual(authKind("POST", REFRESH), "refresh");
  assert.strictEqual(authKind("POST", "/api/collections/users/records"), "register");
  assert.strictEqual(authKind("POST", "/api/google/native"), "google");
  assert.strictEqual(authKind("POST", "/api/apple/native"), "apple");
  assert.strictEqual(authKind("POST", "/api/restore-key/login"), "restore");
  assert.strictEqual(authKind("GET", "/api/collections/users/records"), null);
  assert.strictEqual(authKind("PATCH", "/api/collections/users/records/abc"), null);
  assert.strictEqual(authKind("POST", "/api/collections/memories/records"), null);
});

check("кто входит", () => {
  assert.strictEqual(clientKind({ "x-tg-app": "android", "user-agent": "Dart/3.10 (dart:io)" }), "app");
  assert.strictEqual(clientKind({ "user-agent": "Dart/3.10 (dart:io)" }), "dart");
  assert.strictEqual(clientKind({ "user-agent": "Mozilla/5.0 (Linux; Android 15)" }), "browser");
  assert.strictEqual(clientKind({ "user-agent": "okhttp/4.12" }), "other");
  assert.strictEqual(clientKind({}), "other");
});

check("слияние счёта дня", () => {
  assert.deepStrictEqual(mergeCounts({ "refresh|dart|missing": 3 }, { "refresh|dart|missing": 2, "password|app|ok": 1 }),
    { "refresh|dart|missing": 5, "password|app|ok": 1 });
  assert.deepStrictEqual(mergeCounts(null, { a: 1 }), { a: 1 });
});

// observe: разбор запроса так, как его видит хук PocketBase.
function fakeReq(o) {
  const h = {};
  for (const k in o.headers || {}) h[k.toLowerCase()] = o.headers[k];
  let reads = 0;
  return {
    req: { method: o.method || "POST", path: o.path, header: (n) => h[n.toLowerCase()] || "", body: () => { reads++; return o.body || ""; } },
    reads: () => reads,
  };
}
function fakeEnv() {
  const counts = {};
  return { counts, env: { key: "test-key", now: TS + 1000, hmac, sha256: sha, inc: (k) => { counts[k] = (counts[k] || 0) + 1; } } };
}

check("observe: подписанное продление — ok и сборка", () => {
  const { req } = fakeReq({ path: REFRESH, body: "{}", headers: { "X-TG-Ts": String(TS), "X-TG-Sig": good, "X-TG-App": "android", "X-TG-Build": "1.46.3+291 github", "User-Agent": "Dart/3.10 (dart:io)" } });
  const { counts, env } = fakeEnv();
  assert.strictEqual(require("./auth_sign.js").observe(req, env), "ok");
  assert.deepStrictEqual(counts, { "refresh|app|ok": 1, "build|1.46.3+291 github": 1 });
});

check("observe: старая сборка без подписи — тело не читается", () => {
  const f = fakeReq({ path: PASSWORD, body: "{}", headers: { "User-Agent": "Dart/3.9 (dart:io)" } });
  const { counts, env } = fakeEnv();
  assert.strictEqual(require("./auth_sign.js").observe(f.req, env), "missing");
  assert.strictEqual(f.reads(), 0);
  assert.deepStrictEqual(counts, { "password|dart|missing": 1 });
});

check("observe: не вход — ничего не считает", () => {
  const { req } = fakeReq({ method: "GET", path: "/api/collections/users/records" });
  const { counts, env } = fakeEnv();
  assert.strictEqual(require("./auth_sign.js").observe(req, env), null);
  assert.deepStrictEqual(counts, {});
});

if (failed) { console.log(failed + " провалов"); process.exit(1); }
console.log("провалов 0");
