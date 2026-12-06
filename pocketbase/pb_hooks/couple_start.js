/// <reference path="../pb_data/types.d.ts" />
// Начало отношений пары для сервера — перенос `coupleStartDate` из
// приложения (lib/utils/couple_days.dart) строка в строку.
//
// `groups.start_date` — день, когда пара соединилась в приложении, а не
// начало отношений. Считать от него одного нельзя: так веб-профиль показывал
// 113 дней паре, у которой в приложении 282 (06.12.2026). Начало решают
// системный таймер «Дней вместе», день коннекта и годовщина.
//
// Подключать через require(`${__hooks}/couple_start.js`): обработчики
// PocketBase не видят функций своего файла. Тест — couple_start.test.js.

// День календаря «ГГГГ-ММ-ДД» из строки даты: таймер хранит местное время без
// пояса («2026-02-27T01:07:00.000»), коннект — UTC («2026-08-15 19:45:02Z»),
// годовщина — дату. Час отбрасываем: приложение сравнивает дни, а не время.
function dayOf(value) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(value || "").trim());
  return m ? m[1] + "-" + m[2] + "-" + m[3] : "";
}

function systemTimerDay(timers) {
  let list = timers;
  if (typeof list === "string") {
    try { list = JSON.parse(list || "[]"); } catch (_) { list = []; }
  }
  if (!Array.isArray(list)) return "";
  for (let i = 0; i < list.length; i++) {
    const t = list[i] || {};
    if (t.isSystem === true) return dayOf(t.startDate);
  }
  return "";
}

// Клеток календаря от дня [from] до дня [to]; в будущем — 0.
function daysBetween(from, to) {
  const a = Date.parse(from + "T00:00:00Z");
  const b = Date.parse(to + "T00:00:00Z");
  if (isNaN(a) || isNaN(b)) return 0;
  return Math.max(0, Math.round((b - a) / 86400000));
}

// {since: "ГГГГ-ММ-ДД" или "", days} — как `coupleStartDate` + `daysSinceStart`.
function coupleStart(timers, groupStart, anniversary, today) {
  const now = dayOf(today) || new Date().toISOString().slice(0, 10);
  const timer = systemTimerDay(timers);
  const group = dayOf(groupStart);
  const anniv = dayOf(anniversary);
  // Таймер правлен, если его день не совпадает с днём коннекта: человек сам
  // поставил дату. Правленый и не в будущем — ему и верим.
  const edited = timer !== "" && (group === "" || timer !== group);
  let since = "";
  if (edited && timer <= now) {
    since = timer;
  } else {
    const dates = edited ? [timer, group] : [timer, group, anniv];
    for (let i = 0; i < dates.length; i++) {
      if (dates[i] && (since === "" || dates[i] < since)) since = dates[i];
    }
  }
  return { since: since, days: since ? daysBetween(since, now) : 0 };
}

module.exports = { coupleStart, dayOf };
