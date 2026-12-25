/// watch_queue.js — правила общей очереди просмотра (TOG-126).
///
/// Отдельным модулем, потому что обработчики JSVM не видят функций уровня
/// файла: хук подключает это через `require`, тест — через node
/// (`node pocketbase/pb_hooks/watch_queue.test.js`).

/// Столько же держит страница (`room/queue.js`).
const LIMIT = 100;
/// Правок в одном запросе: накидали сотню ссылок, и к каждой приехало название.
const MAX_OPS = 200;

/// Одна правка от страницы или null. Чужие схемы в список не пускаем: ссылку
/// потом откроет партнёр.
function clean(raw) {
  const rule = require((typeof __hooks === "string" ? __hooks : __dirname) + "/watch_invite.js");
  const url = rule.srcOf(raw && raw.url);
  if (!url) return null;
  if (raw.drop) return { url: url, drop: true, played: raw.played === true };
  const thumb = rule.srcOf(raw.thumb);
  const ord = Number(raw.ord);
  return {
    url: url,
    title: rule.titleOf(raw.title),
    thumb: /^https:/i.test(thumb) ? thumb : "",
    ord: raw.ord != null && isFinite(ord) ? ord : null,
  };
}

/// Правки из тела запроса: строка JSON, потому что вложенные списки JSVM
/// отдаёт картами Go.
function opsOf(text) {
  let list = [];
  try { list = JSON.parse(String(text || "[]")); } catch (_) { return []; }
  return Array.isArray(list) ? list.slice(0, MAX_OPS).map(clean).filter(Boolean) : [];
}

/// С какой секунды продолжить — как `resumeAt` в приложении.
function resumeAt(seconds, length) {
  const s = Math.round(Number(seconds) || 0), l = Number(length) || 0;
  return s >= 60 && (l <= 0 || s < l - 90) ? s : 0;
}

/// Код комнаты пары: тот же счёт, что в `watch.pb.js`.
function codeOf(digest) {
  const abc = "abcdefghjkmnpqrstuvwxyz23456789";
  let code = "";
  for (let i = 0; i < 8; i++) code += abc[digest.charCodeAt(i) % abc.length];
  return code;
}

module.exports = { LIMIT, MAX_OPS, clean, opsOf, resumeAt, codeOf };
