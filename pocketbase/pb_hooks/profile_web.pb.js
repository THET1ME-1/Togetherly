/// Профиль пары для сайта profile.togetherly.day.
///
/// Одним ответом отдаёт всё, что показывает страница: имена участников,
/// дату начала, счётчики, достижения и марки. Собирать это на клиенте из
/// нескольких запросов нельзя — правило `users` отдаёт человеку только его
/// собственную запись, а состав пары лежит в скрытом поле `group_ids`.
///
/// Грабли, уже стоившие разбора (см. CLAUDE.md проекта):
///  * обработчик исполняется в изолированном пуле и НЕ видит функций уровня
///    файла — всё инлайном;
///  * json- и relation-поля читать `getStringSlice`/`getString`, никогда `get()`;
///  * отказ, отданный через `e.json`, в `_logs` не попадает — писать причину
///    самому через `$app.logger().warn`.
routerAdd("GET", "/api/profile/web", (e) => {
  const uid = e.auth ? e.auth.id : "";
  if (!uid) {
    $app.logger().warn("profile_web deny", "reason", "no auth");
    return e.json(401, { error: "auth required" });
  }

  const deny = (code, why) => {
    $app.logger().warn("profile_web deny", "uid", uid, "reason", why);
    return e.json(code, { error: why });
  };

  let me;
  try { me = $app.findRecordById("users", uid); }
  catch (_) { return deny(404, "no user"); }

  // group_ids — relation, поэтому только getStringSlice
  const groups = me.getStringSlice("group_ids") || [];
  if (!groups.length) return e.json(200, { pair: null, stamps: {}, achievements: [] });

  let g = null;
  for (let i = 0; i < groups.length; i++) {
    try {
      const cand = $app.findRecordById("groups", groups[i]);
      if (cand.getBool("disbanded")) continue;
      g = cand;
      break;
    } catch (_) { /* группа могла быть удалена — идём дальше */ }
  }
  if (!g) return e.json(200, { pair: null, stamps: {}, achievements: [] });

  // Имена участников. Чужую запись `users` правило не отдаёт даже участнику
  // пары, поэтому читаем их сервером и наружу пускаем только имя.
  const members = g.getStringSlice("members") || [];
  const names = [];
  for (let i = 0; i < members.length && i < 2; i++) {
    let nm = "", av = "";
    try {
      const u = $app.findRecordById("users", members[i]);
      nm = u.getString("display_name") || u.getString("name") || "";
      // Аватар бывает двух видов: внешняя ссылка у входа через сервисы и
      // pb://media/<id>/<файл> у своих. Второй — защищённый файл, ссылку к
      // нему собирает клиент со своим файловым токеном.
      av = u.getString("avatar_url") || "";
    } catch (_) { nm = ""; }
    names.push({ uid: members[i], name: nm, avatar: av, me: members[i] === uid });
  }
  // Свой профиль всегда первым: страница читается от себя.
  names.sort((a, b) => (b.me ? 1 : 0) - (a.me ? 1 : 0));

  // Дни вместе — по правилу приложения (`coupleStartDate`): системный таймер
  // «Дней вместе», день коннекта и годовщина. От одного `start_date` (дня, когда
  // пара соединилась) сайт показывал 113 дней при 282 в приложении (06.12.2026).
  const { coupleStart } = require(`${__hooks}/couple_start.js`);
  const start = coupleStart(
    g.getString("timers"),
    g.getString("start_date") || g.getString("created") || "",
    g.getString("anniversary_date"),
    new Date().toISOString().slice(0, 10));
  const startStr = start.since;
  const days = start.days;

  // Достижений на сервере НЕТ ВОВСЕ, и колонки под них в `groups` тоже нет:
  // это чистая функция от счётчиков пары, приложение считает их на устройстве
  // (см. `lib/services/achievement_service.dart`). Сайт делает то же самое по
  // своей копии каталога — сервер отдаёт только счётчики.

  // Марки. Коллекции ещё нет — пустой объект вместо отказа: страница
  // рисует каталог сезона и пустые гнёзда, а не ошибку.
  const stamps = {};
  let stampsTotal = 0;
  try {
    const rows = $app.findRecordsByFilter(
      "stamps", "group_id = {:g}", "-created", 200, 0, { g: g.id });
    for (let i = 0; i < rows.length; i++) {
      const r = rows[i];
      stamps[r.getString("stamp_id")] = {
        status: r.getString("status") || "mint",
        date: r.getString("cancel_date") || "",
        note: r.getString("note") || "",
      };
      stampsTotal++;
    }
  } catch (_) { /* коллекции нет — это штатно до её заведения */ }

  return e.json(200, {
    pair: {
      id: g.id,
      slug: g.getString("public_slug") || "",
      names: names,
      since: startStr,
      days: days,
      messages: g.getInt("messages_count"),
      memories: g.getInt("memories_count"),
      drawings: g.getInt("drawings_count"),
      streak: g.getInt("streak_days"),
    },
    stamps: stamps,
    stamps_total: stampsTotal,
  });
}, $apis.requireAuth());
