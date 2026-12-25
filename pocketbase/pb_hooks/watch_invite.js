/// watch_invite.js — правила зова в комнату совместного просмотра (TOG-123).
///
/// Отдельным модулем, потому что обработчики JSVM не видят функций уровня
/// файла: хук подключает это через `require`, тест — через node
/// (`node pocketbase/pb_hooks/watch_invite.test.js`).

/// Один и тот же ролик зовём не чаще раза в 3 минуты: двойное нажатие не
/// должно будить партнёра дважды. Другой ролик — новый зов, но не чаще раза
/// в 30 секунд.
const SAME_GAP_MS = 3 * 60 * 1000;
const ANY_GAP_MS = 30 * 1000;

/// Сколько зов живёт: столько на экране «Смотрим» видно, что партнёр ждёт.
const ACTIVE_MS = 3 * 60 * 60 * 1000;

const MAX_SRC = 1000;
const MAX_TITLE = 80;

/// Ссылка на ролик или пустая строка. Чужие схемы (`javascript:`, `pb://`)
/// в пуш и в адрес комнаты партнёра не пускаем.
function srcOf(raw) {
  const s = String(raw || "").trim();
  if (s.length > MAX_SRC || !/^https?:\/\/[^\s<>"']+$/i.test(s)) return "";
  return s;
}

/// Название ролика одной строкой. Режем по символам, а не по половинкам
/// эмодзи: `Array.from` считает пару суррогатов одним знаком.
function titleOf(raw) {
  const s = String(raw || "").replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim();
  const chars = Array.from(s);
  return chars.length > MAX_TITLE ? chars.slice(0, MAX_TITLE - 1).join("").trim() + "…" : s;
}

/// Можно ли звать: [last] — прошлый зов `{at, src}` этого же человека.
function mayInvite(last, src, nowMs) {
  const at = Number(last && last.at);
  if (!isFinite(at) || at <= 0 || at > nowMs) return true;
  const gap = String(last.src || "") === src ? SAME_GAP_MS : ANY_GAP_MS;
  return nowMs - at >= gap;
}

/// Заголовок и текст пуша. Имя не склоняем: «Аня зовёт смотреть вместе».
function message(name, title, lang) {
  const T = require((typeof __hooks === "string" ? __hooks : __dirname) + "/push_texts.js");
  const who = String(name || "").trim() || T.t("partner", lang);
  return { title: T.t("watch_title", lang, { name: who }), body: title || T.t("watch_body", lang) };
}

/// Живой ли зов: [at] — когда звали, [stopped] — позвавший вышел.
function isActive(call, nowMs) {
  if (!call || !call.at || call.stopped) return false;
  const age = Number(nowMs) - Number(call.at);
  return age >= 0 && age < ACTIVE_MS;
}

module.exports = { SAME_GAP_MS, ANY_GAP_MS, ACTIVE_MS, srcOf, titleOf, mayInvite, message, isActive };
