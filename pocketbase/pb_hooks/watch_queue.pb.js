/// <reference path="../pb_data/types.d.ts" />
// watch_queue.pb.js — очередь просмотра со страницы комнаты (TOG-126).
//
// Новые сборки пишут очередь сами, мостом `watchQueue`. Уже выпущенные и
// браузер моста не знают, и без этого маршрута список пропадал бы, как только
// оба вышли из комнаты.
//
//   POST /api/watch/queue {room}       — очередь пары
//   POST /api/watch/queue {room, ops}  — правки, `ops` строкой JSON
//
// Пару узнаём по коду комнаты среди своих групп вошедшего. У открытой комнаты
// пары нет, хранить нечего: 403.
//
// JSVM-грабли: обработчик не видит функций уровня файла — всё внутри.

routerAdd("POST", "/api/watch/queue", (e) => {
  const auth = e.auth;
  if (!auth) return e.json(401, { ok: false, error: "no auth" });
  const secret = $os.getenv("CENTRIFUGO_TOKEN_HMAC");
  if (!secret) return e.json(500, { ok: false, error: "not_configured" });
  const rule = require(`${__hooks}/watch_queue.js`);

  let body = {};
  try { body = e.requestInfo().body || {}; } catch (_) { body = {}; }
  const room = String(body.room || "").toLowerCase();
  if (!/^[a-z0-9]{8}$/.test(room)) return e.json(403, { ok: false, error: "not_pair_room" });

  let groupId = "";
  const look = (id) => { if (!groupId && rule.codeOf($security.hs256(String(id), secret)) === room) groupId = String(id); };
  let mine = [];
  try { mine = auth.getStringSlice("group_ids") || []; } catch (_) { mine = []; }
  for (let i = 0; i < mine.length; i++) look(mine[i]);
  // `group_ids` догоняет состав с задержкой: свежая пара могла не доехать.
  if (!groupId) {
    try {
      const rows = $app.findRecordsByFilter("groups", "members ~ {:u}", "", 50, 0, { u: auth.id });
      for (let i = 0; i < rows.length; i++) look(rows[i].id);
    } catch (_) {}
  }
  if (!groupId) return e.json(403, { ok: false, error: "not_member" });

  const planned = () => $app.findRecordsByFilter("watch_history", "group_id = {:g} && planned = true", "ord,url",
    rule.LIMIT, 0, { g: groupId });

  if (body.ops === undefined || body.ops === null) {
    const items = planned().map((r) => ({
      url: r.getString("url"), title: r.getString("title"), thumb: r.getString("thumb"), ord: r.getFloat("ord"),
      at: rule.resumeAt(r.getFloat("seconds"), r.getFloat("length")),
    }));
    return e.json(200, { ok: true, items: items });
  }

  const find = (url) => {
    try { return $app.findFirstRecordByFilter("watch_history", "group_id = {:g} && url = {:u}", { g: groupId, u: url }); } catch (_) { return null; }
  };
  let left = rule.LIMIT - planned().length;
  let failed = 0;
  const ops = rule.opsOf(body.ops);
  for (let i = 0; i < ops.length; i++) {
    const op = ops[i];
    const write = () => {
      let row = find(op.url);
      if (op.drop) {
        if (!row || !row.getBool("planned")) return;
        // Включённый и начатый остаётся в «Недавних», остальное стирается.
        if (op.played || row.getFloat("seconds") > 0) { row.set("planned", false); $app.save(row); }
        else $app.delete(row);
        left++;
        return;
      }
      const fresh = !row || !row.getBool("planned");
      if (fresh && left <= 0) { failed++; return; }
      if (!row) {
        row = new Record($app.findCollectionByNameOrId("watch_history"));
        row.set("group_id", groupId);
        row.set("url", op.url);
        row.set("added_by", auth.id);
        row.set("seconds", 0);
      }
      row.set("planned", true);
      if (op.ord !== null) row.set("ord", op.ord);
      else if (fresh) row.set("ord", Date.now() / 1000);
      if (op.title) row.set("title", op.title);
      if (op.thumb) row.set("thumb", op.thumb);
      $app.save(row);
      if (fresh) left--;
    };
    // Второй заход: ту же ссылку в эту секунду мог завести партнёр, и
    // уникальный индекс отбил нашу запись.
    try { write(); } catch (_) {
      try { write(); } catch (err) {
        failed++;
        $app.logger().warn("watch queue: правка не легла", "group", groupId, "error", String(err));
      }
    }
  }
  return e.json(200, { ok: failed === 0, failed: failed });
});
