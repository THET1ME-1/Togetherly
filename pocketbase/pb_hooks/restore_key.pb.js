/// <reference path="../pb_data/types.d.ts" />
//
// Ключи восстановления входа (Restore Credentials, Android, требование Google Play
// с 01.04.2027). Человек меняет телефон и переносит данные — приложение входит в
// его аккаунт само. Проверку подписи и хранение ключей делает hotpath
// (`/internal/restore/*`, restore_keys.py); здесь публичные ручки и выдача
// обычного токена PocketBase, как у входа через Apple (`apple_native.pb.js`).
//
// Выключатель без выпуска: /opt/hotpath/restore.off — hotpath отвечает 404, и
// ручки входа отвечают 404; приложение молча живёт как без ключей.

routerAdd("POST", "/api/restore-key/register-options", (e) => {
  const rk = require(`${__hooks}/restore_key.js`);
  const user = e.auth;
  return rk.pass(e, rk.call("reg-options", {
    uid: user.id,
    email: user.getString("email"),
    name: user.getString("name") || user.getString("displayName"),
  }));
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/restore-key/register", (e) => {
  const rk = require(`${__hooks}/restore_key.js`);
  const body = e.requestInfo().body || {};
  const r = rk.call("reg-finish", { uid: e.auth.id, response: String(body.response || "") });
  if (r.status === 200) {
    rk.log("info", "ключ восстановления создан", "uid", e.auth.id);
  }
  return rk.pass(e, r);
}, $apis.requireAuth("users"));

// Параметры входа без входа: не чаще 30 в минуту с одного адреса. За одним
// адресом мобильного оператора бывают тысячи людей, а спрашивают только
// телефоны без приветствия (новая установка), так что 30 хватает с запасом.
routerAdd("POST", "/api/restore-key/login-options", (e) => {
  const rk = require(`${__hooks}/restore_key.js`);
  const minute = Math.floor(Date.now() / 60000);
  const key = "restore_opts:" + e.realIP() + ":" + minute;
  const used = ($app.store().get(key) || 0) + 1;
  $app.store().set(key, used);
  if (used > 30) return e.json(429, { ok: false, reason: "too many" });
  return rk.pass(e, rk.call("login-options", {}));
});

routerAdd("POST", "/api/restore-key/login", (e) => {
  // Подпись входа: запрет без подписи (auth_sign.js).
  require(`${__hooks}/auth_sign.js`).gate(e);
  const rk = require(`${__hooks}/restore_key.js`);
  const body = e.requestInfo().body || {};
  const r = rk.call("login-finish", { response: String(body.response || "") });
  if (r.status !== 200) {
    rk.log("warn", "вход ключом восстановления: отказ", "reason", String(r.json.message || r.status));
    return rk.pass(e, r);
  }
  let user;
  try {
    user = $app.findRecordById("users", String(r.json.uid || ""));
  } catch (_) {
    return e.json(401, { ok: false, reason: "no user" });
  }
  rk.log("info", "вход ключом восстановления", "uid", user.id);
  return $apis.recordAuthResponse(e, user, "restore", null);
});

// Жив ли ключ с этого телефона: после смены пароля сервер гасит ключи, и
// телефону надо узнать, что пора завести новый.
routerAdd("POST", "/api/restore-key/status", (e) => {
  const rk = require(`${__hooks}/restore_key.js`);
  const body = e.requestInfo().body || {};
  return rk.pass(e, rk.call("status", { uid: e.auth.id, credId: String(body.credId || "") }));
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/restore-key/revoke", (e) => {
  const rk = require(`${__hooks}/restore_key.js`);
  const body = e.requestInfo().body || {};
  const r = rk.call("revoke", { uid: e.auth.id, credId: body.credId ? String(body.credId) : null });
  return e.json(r.status === 200 ? 200 : 502, r.json);
}, $apis.requireAuth("users"));

// Сброс или смена пароля и «выйти на всех устройствах» меняют tokenKey — все
// ключи восстановления аккаунта гаснут вместе со старыми сеансами.
onRecordAfterUpdateSuccess((e) => {
  try {
    const rk = require(`${__hooks}/restore_key.js`);
    const was = e.record.original();
    if (was.getString("tokenKey") !== e.record.getString("tokenKey") ||
        was.getString("password") !== e.record.getString("password")) {
      rk.call("revoke", { uid: e.record.id });
    }
  } catch (err) {
    try { $app.logger().warn("ключи восстановления: отзыв при смене пароля не прошёл", "err", String(err)); } catch (_) {}
  }
  e.next();
}, "users");

onRecordAfterDeleteSuccess((e) => {
  try {
    const rk = require(`${__hooks}/restore_key.js`);
    rk.call("revoke", { uid: e.record.id });
  } catch (err) {
    try { $app.logger().warn("ключи восстановления: отзыв при удалении аккаунта не прошёл", "err", String(err)); } catch (_) {}
  }
  e.next();
}, "users");
