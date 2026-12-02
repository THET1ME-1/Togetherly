// Праздничные дни сезонного сундука (02.12.2026): в отдельные дни у сезона
// больше попыток и своя подсказка под карточкой. Дни лежат в записи сезона
// каталога (`catalog_items`, kind = chest), код под каждый праздник не нужен:
//
//   perDayOn  {"2026-12-25": 4, ...}   попыток в этот день (не меньше обычного)
//   hintOn    {"2026-12-25": {ru, en, ...}}   подсказка этого дня
//
// День — день человека по его часам, как везде в chest.pb.js. Приложение
// число попыток и подсказку берёт из ответа сервера, поэтому праздник
// работает и в выпущенных сборках.

// Попыток в день у сезона: число из `perDayOn` на этот день, если оно больше
// обычного, иначе `perDay` сезона, иначе 3.
function perDayFor(season, day) {
  const base = season && season.perDay > 0 ? season.perDay : 3;
  const on = season && season.perDayOn ? season.perDayOn[day] : 0;
  return typeof on === "number" && on > base ? on : base;
}

// Предыдущий день строкой ГГГГ-ММ-ДД.
function prevDay(day) {
  const t = new Date(day + "T00:00:00Z").getTime() - 24 * 60 * 60 * 1000;
  return new Date(t).toISOString().slice(0, 10);
}

// Предел открытий за скользящие сутки: вчерашние попытки плюс сегодняшние.
// Раньше было «perDay × 2», и после праздника с четырьмя попытками третья
// утренняя упиралась бы в предел.
function limit24h(season, day) {
  return perDayFor(season, day) + perDayFor(season, prevDay(day));
}

// Сезон, каким его видит приложение в этот день: число попыток и подсказка
// дня, без служебных полей (`pushOn` — тексты утреннего пуша, их читает
// chest_morning_push.py прямо из базы). Запись каталога не меняется.
function forDay(season, day) {
  const out = Object.assign({}, season, { perDay: perDayFor(season, day) });
  const hint = season && season.hintOn ? season.hintOn[day] : null;
  if (hint && typeof hint === "object") out.hint = hint;
  delete out.perDayOn;
  delete out.hintOn;
  delete out.pushOn;
  return out;
}

module.exports = { perDayFor, prevDay, limit24h, forDay };
