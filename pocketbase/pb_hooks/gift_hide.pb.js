/// POST /api/gifts/hide {ids: "id1,id2,…", hidden: true|false}
///
/// Убрать подарки со своей полки или вернуть их (11.12.2026). Правила —
/// gift_hide.js, тест — `node pocketbase/pb_hooks/gift_hide.test.js`.
/// Менять можно только подарки, где ты получатель. Ответ:
/// {ok, changed, foreign}; повтор того же запроса отвечает `changed: 0`.
///
/// Обработчик PocketBase исполняется в изолированном пуле и не видит
/// функций уровня файла: модуль берётся через require внутри.
routerAdd("POST", "/api/gifts/hide", (e) => {
  const H = require(`${__hooks}/gift_hide.js`);
  const body = new DynamicModel({ ids: "", hidden: true });
  e.bindBody(body);
  const ids = H.parseIds(body.ids);
  const hidden = body.hidden !== false;
  if (!ids.length) return e.json(400, { ok: false, error: "gift_not_found" });

  let out = { s: 500, b: { ok: false, error: "internal" } };
  try {
    $app.runInTransaction((txApp) => {
      let records = [];
      try { records = txApp.findRecordsByIds("gifts", ids); } catch (_) { records = []; }
      if (!records.length) {
        out = { s: 404, b: { ok: false, error: "gift_not_found" } };
        return;
      }
      const byId = {};
      const plain = records.map((r) => {
        byId[r.id] = r;
        return {
          id: r.id,
          recipient_uid: r.getString("recipient_uid"),
          sender_uid: r.getString("sender_uid"),
          state: r.getString("state"),
          price: r.getInt("price"),
          hidden: r.getBool("hidden"),
        };
      });
      const p = H.plan(plain, e.auth.id, hidden);
      if (p.foreign === plain.length) {
        out = { s: 403, b: { ok: false, error: "not_recipient" } };
        return;
      }
      const now = Date.now();
      for (const c of p.changes) {
        const rec = byId[c.id];
        rec.set("hidden", c.hidden);
        if (c.decline) {
          rec.set("state", "declined");
          rec.set("reacted_at", now);
          rec.set("refund", c.refund);
        }
        txApp.save(rec);
        if (c.refundTo && c.refund > 0) {
          try {
            const sender = txApp.findRecordById("users", c.refundTo);
            sender.set("coins", (sender.getInt("coins") || 0) + c.refund);
            txApp.save(sender);
          } catch (_) {}
        }
      }
      out = { s: 200, b: { ok: true, changed: p.changes.length, foreign: p.foreign } };
    });
  } catch (err) {
    try { $app.logger().error("gifts/hide: " + String(err)); } catch (_) {}
    out = { s: 500, b: { ok: false, error: "internal" } };
  }
  return e.json(out.s, out.b);
}, $apis.requireAuth());
