// Подпись входа (17.12.2026). Векторы посчитаны независимо в Python и
// повторены в test/services/auth_signer_test.dart приложения.
// Запуск: node pocketbase/pb_hooks/auth_sign.test.js
const assert = require("assert");
const crypto = require("crypto");
const s = require("./auth_sign.js");

const hmac = (msg, key) => crypto.createHmac("sha256", key).update(msg, "utf8").digest("hex");
const sha = (t) => crypto.createHash("sha256").update(t, "utf8").digest("hex");
const TS = 1797465600000;
const REFRESH = "/api/collections/users/auth-refresh";
const PASSWORD = "/api/collections/users/auth-with-password";
const GOOD_REFRESH = "0c488a54ce2466cd9bc2860c630b7515cf3d3e8e6ad04bc2fc79fcb371e536c4";

let failed = 0;
function check(name, fn) {
  try { fn(); console.log("ok   " + name); }
  catch (e) { failed++; console.log("FAIL " + name + "\n     " + e.message); }
}

check("вектор продления (с токеном) совпадает с Python", () => {
  assert.strictEqual(hmac(s.signMessage(TS, "POST", REFRESH, sha("{}"), sha("Bearer tok123")), "test-key"), GOOD_REFRESH);
});

check("кириллица в теле: подпись как в Python", () => {
  const body = '{"identity":"аня@почта.рф","password":"x"}';
  assert.strictEqual(hmac(s.signMessage(TS, "POST", PASSWORD, sha(body), sha("")), "test-key"),
    "2dc35cd64f2ae3c2fe56ecfd5aa179b643fd118f21675d52ff4804d13dee65fb");
});

const base = { sv: "2", method: "POST", path: REFRESH, bodyHash: sha("{}"), authHash: sha("Bearer tok123"), nowMs: TS + 60000, key: "test-key", hmac };

check("верная подпись — ok", () => assert.strictEqual(s.checkSig({ ...base, ts: String(TS), sig: GOOD_REFRESH }), "ok"));
check("подпись продления к чужому токену — bad", () =>
  assert.strictEqual(s.checkSig({ ...base, ts: String(TS), sig: GOOD_REFRESH, authHash: sha("Bearer other") }), "bad"));
check("другое тело — bad", () =>
  assert.strictEqual(s.checkSig({ ...base, ts: String(TS), sig: GOOD_REFRESH, bodyHash: sha('{"x":1}') }), "bad"));
check("другой путь — bad", () =>
  assert.strictEqual(s.checkSig({ ...base, ts: String(TS), sig: GOOD_REFRESH, path: PASSWORD }), "bad"));
check("старая версия формата — bad", () =>
  assert.strictEqual(s.checkSig({ ...base, sv: "1", ts: String(TS), sig: GOOD_REFRESH }), "bad"));
check("часы на 13 ч позади — stale, на 11 ч впереди — ok", () => {
  assert.strictEqual(s.checkSig({ ...base, ts: String(TS), sig: GOOD_REFRESH, nowMs: TS + 13 * 3600e3 }), "stale");
  assert.strictEqual(s.checkSig({ ...base, ts: String(TS), sig: GOOD_REFRESH, nowMs: TS - 11 * 3600e3 }), "ok");
});
check("без заголовков и без ключа — missing", () => {
  assert.strictEqual(s.checkSig({ ...base, ts: "", sig: "" }), "missing");
  assert.strictEqual(s.checkSig({ ...base, ts: String(TS), sig: GOOD_REFRESH, key: "" }), "missing");
});
check("мусор во времени — bad", () => assert.strictEqual(s.checkSig({ ...base, ts: "abc", sig: GOOD_REFRESH }), "bad"));

check("какие запросы — вход", () => {
  assert.strictEqual(s.authKind("POST", PASSWORD), "password");
  assert.strictEqual(s.authKind("POST", "/api/collections/users/auth-with-oauth2"), "oauth2");
  assert.strictEqual(s.authKind("POST", REFRESH), "refresh");
  assert.strictEqual(s.authKind("POST", "/api/collections/users/records"), "register");
  assert.strictEqual(s.authKind("POST", "/api/google/native"), "google");
  assert.strictEqual(s.authKind("POST", "/api/apple/native"), "apple");
  assert.strictEqual(s.authKind("POST", "/api/restore-key/login"), "restore");
  assert.strictEqual(s.authKind("POST", "/api/auth/partner-reset/complete"), "reset");
  assert.strictEqual(s.authKind("GET", "/api/collections/users/records"), null);
  assert.strictEqual(s.authKind("POST", "/api/collections/memories/records"), null);
});

check("кто входит", () => {
  assert.strictEqual(s.clientKind({ "x-tg-app": "android" }), "app");
  assert.strictEqual(s.clientKind({ "x-tg-app": "wallet-android" }), "wallet");
  assert.strictEqual(s.clientKind({ "user-agent": "Dart/3.10 (dart:io)" }), "dart");
  assert.strictEqual(s.clientKind({ "user-agent": "Mozilla/5.0" }), "browser");
  assert.strictEqual(s.clientKind({ "user-agent": "Mozilla/5.0", origin: "https://profile.togetherly.day" }), "site");
  assert.strictEqual(s.clientKind({ "user-agent": "Mozilla/5.0", origin: "https://togetherly.day.evil.ru" }), "browser");
  // Наш Origin без браузера — не сайт.
  assert.strictEqual(s.clientKind({ "user-agent": "Dart/3.10", origin: "https://togetherly.day" }), "dart");
  assert.strictEqual(s.clientKind({}), "other");
});
check("observe: вход с сайта — свой счёт", () => {
  const { req } = fakeReq({ path: PASSWORD, body: "{}", headers: { "User-Agent": "Mozilla/5.0", Origin: "https://games.togetherly.day" } });
  const { counts, env } = fakeEnv();
  assert.strictEqual(s.observe(req, env), "missing");
  assert.deepStrictEqual(counts, { "password|site|missing": 1 });
});

function fakeReq(o) {
  const h = {};
  for (const k in o.headers || {}) h[k.toLowerCase()] = o.headers[k];
  let reads = 0;
  return { req: { method: o.method || "POST", path: o.path, header: (n) => h[n.toLowerCase()] || "", body: () => { reads++; return o.body || ""; } }, reads: () => reads };
}
function fakeEnv() {
  const counts = {};
  return { counts, env: { key: "test-key", now: TS + 1000, hmac, sha256: sha, inc: (k) => { counts[k] = (counts[k] || 0) + 1; } } };
}
const signed = { "X-TG-Sv": "2", "X-TG-Ts": String(TS), "X-TG-Sig": GOOD_REFRESH, "X-TG-App": "android", "X-TG-Build": "1.46.3+291 github", Authorization: "Bearer tok123" };

check("observe: подписанное продление — ok и сборка", () => {
  const { req } = fakeReq({ path: REFRESH, body: "{}", headers: signed });
  const { counts, env } = fakeEnv();
  assert.strictEqual(s.observe(req, env), "ok");
  assert.deepStrictEqual(counts, { "refresh|app|ok": 1, "build|1.46.3+291 github": 1 });
});
check("observe: старая сборка — тело не читается", () => {
  const f = fakeReq({ path: PASSWORD, body: "{}", headers: { "User-Agent": "Dart/3.9 (dart:io)" } });
  const { counts, env } = fakeEnv();
  assert.strictEqual(s.observe(f.req, env), "missing");
  assert.strictEqual(f.reads(), 0);
  assert.deepStrictEqual(counts, { "password|dart|missing": 1 });
});
check("observe: сессия с незнакомого пути — отдельным счётом", () => {
  const { req } = fakeReq({ path: "/api/auth/set-password" });
  const { counts, env } = fakeEnv();
  assert.strictEqual(s.observe(req, env), null);
  assert.deepStrictEqual(counts, { "unknown|/api/auth/set-password": 1 });
});

check("запрет: только известные виды и никогда продление", () => {
  assert.deepStrictEqual(s.parseEnforced(" password refresh  google\nmagic "), { password: true, google: true });
  assert.deepStrictEqual(s.parseEnforced(""), {});
});
check("запрет: что отклоняется", () => {
  const en = s.parseEnforced("password register");
  assert.strictEqual(s.decide({ kind: "password", status: "missing" }, en), "missing");
  assert.strictEqual(s.decide({ kind: "password", status: "bad" }, en), "bad");
  assert.strictEqual(s.decide({ kind: "password", status: "ok" }, en), null);
  assert.strictEqual(s.decide({ kind: "google", status: "missing" }, en), null);
  assert.strictEqual(s.decide({ kind: "refresh", status: "missing" }, s.parseEnforced("refresh")), null);
  assert.strictEqual(s.decide(null, en), null);
});
check("запрет: сайт пропускается в своём, чужой браузер — нет", () => {
  const en = s.parseEnforced("password oauth2 register restore");
  assert.strictEqual(s.decide({ kind: "password", client: "site", status: "missing" }, en), null);
  assert.strictEqual(s.decide({ kind: "oauth2", client: "site", status: "missing" }, en), null);
  assert.strictEqual(s.decide({ kind: "register", client: "site", status: "missing" }, en), null);
  assert.strictEqual(s.decide({ kind: "restore", client: "site", status: "missing" }, en), "missing");
  assert.strictEqual(s.decide({ kind: "password", client: "browser", status: "missing" }, en), "missing");
});
check("текст отказа на языке телефона", () => {
  assert.strictEqual(s.updateText("ru-RU,ru;q=0.9"), "Обновите Togetherly, чтобы войти");
  assert.strictEqual(s.updateText("xx"), "Update Togetherly to sign in");
});
check("слияние счёта дня", () => {
  assert.deepStrictEqual(s.mergeCounts({ a: 3 }, { a: 2, b: 1 }), { a: 5, b: 1 });
  assert.deepStrictEqual(s.mergeCounts(null, { a: 1 }), { a: 1 });
});

if (failed) { console.log(failed + " провалов"); process.exit(1); }
console.log("провалов 0");
