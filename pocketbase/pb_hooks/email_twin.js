/// Один человек — один аккаунт, как бы ни была написана почта.
///
/// Клавиатура телефона сама ставит первой букве заглавную, поэтому в базе
/// тысячи адресов вида «Anna@gmail.com». Google и Apple отдают почту строчными,
/// PocketBase сравнивает буква в букву, и человек получал второй, пустой
/// аккаунт: «всё пропало» (обращение 23.12.2026: 721 пара двойников, у 190
/// новый пуст, а в старом пара или Плюс). 18.09.2026 то же чинили только для
/// пароля и сброса (`email_case.pb.js`).
///
/// ⛔ Любой новый способ входа ищет аккаунт по почте только через этот модуль.

const lower = (v) => String(v || "").trim().toLowerCase();

/// Все аккаунты с этой почтой без учёта регистра, лучший первым: с парой или
/// Плюсом, затем тот, кем пользовались позже. Индекс — `idx_users_email_lower`.
function twins(app, email) {
  const e = lower(email);
  if (e.indexOf("@") < 1) return [];
  const rows = arrayOf(new DynamicModel({ id: "", full: 0 }));
  app.db()
    .newQuery(
      "SELECT id, (coalesce(plus, 0) = 1 OR coalesce(group_ids, '') NOT IN ('', '[]', 'null')) AS full " +
      "FROM users WHERE lower(email) = {:e} ORDER BY full DESC, updated DESC LIMIT 5",
    )
    .bind({ e: e })
    .all(rows);
  const out = [];
  for (let i = 0; i < rows.length; i++) out.push({ id: String(rows[i].id), full: Number(rows[i].full) === 1 });
  return out;
}

/// Чей это вход, когда почту подтвердил Google, Apple или другой провайдер.
/// `user` — кого нашёл прежний поиск (по привязке или точной почте), может быть
/// пустым. Меняем его, только если он пуст, а у двойника есть пара или Плюс.
function resolve(app, user, email) {
  let list = [];
  try {
    list = twins(app, email);
  } catch (err) {
    app.logger().warn("email-twin: поиск", "err", String(err));
    return user;
  }
  if (!list.length) return user;
  if (!user) return app.findRecordById("users", list[0].id);
  const mine = list.filter((r) => r.id === user.id)[0];
  if (!mine || mine.full || !list[0].full) return user;
  app.logger().warn("email-twin: вход в аккаунт с парой вместо пустого", "uid", list[0].id, "empty", user.id);
  return app.findRecordById("users", list[0].id);
}

/// Чей это вход по паролю: точное совпадение, если пароль к нему подходит,
/// иначе двойник, к которому подходит. Никто не подошёл — как было.
function byPassword(app, user, email, password) {
  if (user && user.validatePassword(password)) return user;
  let list = [];
  try {
    list = twins(app, email);
  } catch (err) {
    app.logger().warn("email-twin: поиск", "err", String(err));
    return user;
  }
  if (!user && list.length === 1) return app.findRecordById("users", list[0].id);
  for (const r of list) {
    if (user && r.id === user.id) continue;
    const twin = app.findRecordById("users", r.id);
    if (twin.validatePassword(password)) return twin;
  }
  return user;
}

/// Провайдер привязан к пустому двойнику — перевесить на настоящий аккаунт.
function moveLink(app, provider, sub, uid) {
  try {
    const link = app.findFirstRecordByFilter(
      "_externalAuths", "provider = {:p} && providerId = {:s}", { p: provider, s: sub });
    if (link.getString("recordRef") === uid) return;
    link.set("recordRef", uid);
    app.save(link);
  } catch (_) {
    // привязки ещё нет (её заведёт вход) или у аккаунта уже есть другая
  }
}

module.exports = { lower, twins, resolve, byPassword, moveLink };
