/// <reference path="../pb_data/types.d.ts" />

// Подпись входа, шаг 1 (17.12.2026): сервер только СЧИТАЕТ, кто входит с
// подписью наших сборок, а кто без неё (старые версии, Wallet, сайты,
// форки). Никого не отклоняет: любая ошибка здесь проглатывается, вход идёт
// дальше. Правила — auth_sign.js, тест — auth_sign.test.js.
//
// onRecordAuthRequest срабатывает на каждую выданную сессию: пароль, OAuth2,
// продление и свои входы через $apis.recordAuthResponse (Google, Apple,
// ключ восстановления). Регистрация — onRecordCreateRequest. Общей
// прослойки (routerUse) нет нарочно: она гоняла бы через JS каждый запрос.
//
// Счёт копится в памяти ($app.store, атомарно) и раз в 10 минут дописывается
// в pb_data/auth_sign/<день UTC>.json. Перезапуск теряет несброшенное — до
// 10 минут счёта, для решения о шаге 2 это неважно.

onRecordAuthRequest((e) => {
  try {
    const s = require(`${__hooks}/auth_sign.js`);
    // У событий записи запрос лежит в requestEvent: e.request там пуст
    // (проверено на PocketBase 0.39.11).
    const r = (e.requestEvent || e).request;
    s.observe(
      { method: r.method, path: r.url.path, header: (n) => r.header.get(n), body: () => readerToString(r.body) },
      {
        key: $os.getenv("TG_SIGN_KEY") || "",
        now: Date.now(),
        hmac: (m, k) => $security.hs256(m, k),
        sha256: (t) => $security.sha256(t),
        inc: (k) => $app.store().setFunc("authsign:" + k, (old) => (old || 0) + 1),
      },
    );
  } catch (err) {
    console.log("auth_sign: " + err);
  }
  return e.next();
}, "users");

onRecordCreateRequest((e) => {
  try {
    const s = require(`${__hooks}/auth_sign.js`);
    const r = (e.requestEvent || e).request;
    s.observe(
      { method: r.method, path: r.url.path, header: (n) => r.header.get(n), body: () => readerToString(r.body) },
      {
        key: $os.getenv("TG_SIGN_KEY") || "",
        now: Date.now(),
        hmac: (m, k) => $security.hs256(m, k),
        sha256: (t) => $security.sha256(t),
        inc: (k) => $app.store().setFunc("authsign:" + k, (old) => (old || 0) + 1),
      },
    );
  } catch (err) {
    console.log("auth_sign: " + err);
  }
  return e.next();
}, "users");

cronAdd("auth_sign_flush", "*/10 * * * *", () => {
  try {
    const s = require(`${__hooks}/auth_sign.js`);
    const store = $app.store();
    const all = store.getAll();
    const add = {};
    let any = false;
    for (const k in all) {
      if (k.indexOf("authsign:") !== 0) continue;
      // Забрать и обнулить одним шагом: вход посреди сброса не потеряется.
      let v = 0;
      store.setFunc(k, (old) => { v = old || 0; return 0; });
      if (v) { add[k.slice(9)] = v; any = true; }
    }
    if (!any) return;
    const dir = $app.dataDir() + "/auth_sign";
    $os.mkdirAll(dir, 0o755);
    const path = dir + "/" + new Date().toISOString().slice(0, 10) + ".json";
    let old = {};
    try { old = JSON.parse(toString($os.readFile(path))); } catch (_) {}
    $os.writeFile(path, JSON.stringify(s.mergeCounts(old, add)), 0o644);
  } catch (err) {
    console.log("auth_sign flush: " + err);
  }
});
