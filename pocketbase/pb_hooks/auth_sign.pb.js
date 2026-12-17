/// <reference path="../pb_data/types.d.ts" />

// Подпись входа (17.12.2026). Правила и обвязка — auth_sign.js, тест —
// auth_sign.test.js.
//
// Счёт: onRecordAuthRequest срабатывает на каждую выданную сессию (пароль,
// OAuth2, продление, свои входы через $apis.recordAuthResponse), регистрация
// — onRecordCreateRequest. Счёт копится в $app.store и раз в 10 минут
// дописывается в pb_data/auth_sign/<день UTC>.json.
//
// Запрет (шаг 2) — по файлу /opt/pocketbase/auth_sign.enforce, ДО выдачи
// сессии: здесь пароль, OAuth2 и регистрация, в своих маршрутах (Google,
// Apple, ключ восстановления) — первой строкой обработчика. Без файла ничего
// не отклоняется. Продление под запрет не идёт никогда.
//
// Общей прослойки (routerUse) нет нарочно: она гоняла бы через JS каждый
// запрос сервера.

onRecordAuthRequest((e) => {
  require(`${__hooks}/auth_sign.js`).count(e);
  return e.next();
}, "users");

onRecordAuthWithPasswordRequest((e) => {
  require(`${__hooks}/auth_sign.js`).gate(e);
  return e.next();
}, "users");

onRecordAuthWithOAuth2Request((e) => {
  require(`${__hooks}/auth_sign.js`).gate(e);
  return e.next();
}, "users");

onRecordCreateRequest((e) => {
  const s = require(`${__hooks}/auth_sign.js`);
  s.gate(e);
  s.count(e);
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
