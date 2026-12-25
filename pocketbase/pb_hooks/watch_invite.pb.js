/// <reference path="../pb_data/types.d.ts" />
// watch_invite.pb.js — «партнёр зовёт смотреть вместе» (TOG-123).
//
// До этого зова не было вовсе: включил ролик — и пиши партнёру отдельно,
// чтобы он открыл комнату. Зовёт человек сам: кнопкой в листе «Поделиться»
// или в комнате, вход в комнату пуша не шлёт.
//
//   POST /api/watch/invite {group_id, src, title} — позвать
//   POST /api/watch/invite {group_id, stop: true} — вышел из комнаты
//   GET  /api/watch/active?group_id=              — зовёт ли партнёр сейчас
//
// Зов живёт в $app.store(), как у совместной ленты (reels_invite.pb.js):
// перезапуск его теряет, и это не беда. Пуш уходит и тому, кто сейчас в
// приложении (`force`): приложение спросит листом.
//
// JSVM-грабли: обработчик не видит функций уровня файла — всё внутри.

routerAdd("POST", "/api/watch/invite", (e) => {
  const me = e.auth ? e.auth.id : "";
  if (!me) return e.json(401, { ok: false, error: "no auth" });

  let body = {};
  try { body = e.requestInfo().body || {}; } catch (_) { body = {}; }
  const groupId = String(body.group_id || "").trim();
  let mine = [];
  try { mine = e.auth.getStringSlice("group_ids") || []; } catch (_) { mine = []; }
  if (!groupId || mine.indexOf(groupId) === -1) return e.json(403, { ok: false, error: "not your group" });

  const rule = require(`${__hooks}/watch_invite.js`);
  const key = "watchCall:" + groupId;
  const now = Date.now();

  if (body.stop) {
    const call = $app.store().get(key);
    if (call && call.by === me) { call.stopped = true; $app.store().set(key, call); }
    return e.json(200, { ok: true });
  }

  let group;
  try { group = $app.findRecordById("groups", groupId); } catch (_) {
    return e.json(404, { ok: false, error: "no group" });
  }
  if (group.get("disbanded")) return e.json(200, { ok: true, sent: false, why: "disbanded" });

  const src = rule.srcOf(body.src);
  const title = rule.titleOf(body.title);
  const name = String(e.auth.getString("display_name") || "").trim();
  $app.store().set(key, { by: me, name: name, src: src, title: title, at: now });

  const lastKey = "watchCallAt:" + me;
  if (!rule.mayInvite($app.store().get(lastKey), src, now)) {
    return e.json(200, { ok: true, sent: false, why: "too soon" });
  }
  const push = require(`${__hooks}/apns_push.js`);
  push.notifyGroup(groupId, me,
    (lang) => rule.message(name, title, lang).title,
    (lang) => rule.message(name, title, lang).body, "watch",
    {
      force: true, data: { group: groupId, by: me, name: name, src: src },
      // Кнопка «Смотреть вместе» ведёт в комнату с этим роликом (`push_cover.py`).
      cover: { src: src, group_id: groupId, from_uid: me, from_name: name },
    });
  $app.store().set(lastKey, { at: now, src: src });
  return e.json(200, { ok: true, sent: true });
});

routerAdd("GET", "/api/watch/active", (e) => {
  const me = e.auth ? e.auth.id : "";
  if (!me) return e.json(401, { ok: false, error: "no auth" });
  const groupId = String(e.request.url.query().get("group_id") || "").trim();
  let mine = [];
  try { mine = e.auth.getStringSlice("group_ids") || []; } catch (_) { mine = []; }
  if (!groupId || mine.indexOf(groupId) === -1) return e.json(403, { ok: false, error: "not your group" });

  const rule = require(`${__hooks}/watch_invite.js`);
  const call = $app.store().get("watchCall:" + groupId);
  if (!call || call.by === me || !rule.isActive(call, Date.now())) return e.json(200, { ok: true, active: false });
  return e.json(200, { ok: true, active: true, src: call.src, title: call.title, name: call.name, at: call.at });
});
