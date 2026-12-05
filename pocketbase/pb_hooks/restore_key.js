/// <reference path="../pb_data/types.d.ts" />
// Помощники ключей восстановления входа для restore_key.pb.js (обработчики
// PocketBase не видят функций своего файла — только подключённые через require).

// Вызов hotpath /internal/restore/<path>.
function call(path, body) {
  const res = $http.send({
    url: "http://127.0.0.1:8120/internal/restore/" + path,
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body || {}),
    timeout: 10,
  });
  return { status: res.statusCode, json: res.json || {} };
}

// Ответ hotpath как есть: 404 (выключено), 400/401 (не принято) или данные.
function pass(e, r) {
  if (r.status !== 200) {
    return e.json(r.status, { ok: false, reason: String((r.json && r.json.message) || "") });
  }
  return e.json(200, r.json);
}

function log(level, message, key, value) {
  try { $app.logger()[level](message, key, value); } catch (_) { /* журнал не должен ронять вход */ }
}

module.exports = { call, pass, log };
