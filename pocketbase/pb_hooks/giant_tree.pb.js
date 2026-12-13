/// <reference path="../pb_data/types.d.ts" />

// «Одна ёлка на всех» (12.12.2026): ёлка живёт на сайте игр
// (togetherly-games/tools/votes/tree.py), сюда сайт ходит за тем, что знает
// только база пар.
//
//   GET  /api/giant/box?group=        коробка пары: игрушки обоих, состав, дата
//                                      заведения (вход человека, только своя пара)
//   POST /api/giant/grant    {secret, grant_id, group, tier}   приз паре
//   POST /api/giant/emotion  {secret, grant_id, uid, key}      эмоция человеку
//   POST /api/giant/alive    {secret, groups: [...]}           живы ли пары
//
// Выдачу зовёт розыгрыш на этом же сервере напрямую в 127.0.0.1:8090; через
// Caddy (есть X-Forwarded-For) она закрыта и с секретом. Секрет — файл
// pb_data/.giant_secret.
//
// Призы ложатся каждому участнику пары теми же полями, что у сундука
// (chest.pb.js): `plus` + `plus_platform = giant` (крон возвратов снимает
// только свои платформы), `plus_trial_until` прибавкой к остатку, рамка
// `frame:<id записи>` и эмоция `emo:<ключ>` в `owned_features`, игрушка в
// `owned_toys`. Повтор с тем же grant_id ничего не меняет: отметка
// `giant:<grant_id>` пишется в `owned_features` той же записью, что и приз.
//
// !!! ГРАБЛИ PB JSVM: обработчик не видит функций уровня файла — помощники
// продублированы в каждом.

routerAdd("GET", "/api/giant/box", (e) => {
  const safe = (s, fb) => { try { const v = JSON.parse(s || ""); return v && typeof v === "object" ? v : fb; } catch (_) { return fb; } };
  if (!e.auth) return e.json(401, { ok: false, error: "auth" });
  const group = String(e.request.url.query().get("group") || "");
  // Членство — по составу самой пары: `group_ids` нет в схеме `users`, и
  // JSVM отдаёт его пустым (то же нашёл сайт игр 31.08.2026).
  let g;
  try { g = $app.findRecordById("groups", group); } catch (_) { return e.json(403, { ok: false, error: "not_member" }); }
  const ids = (safe(g.getString("members"), []) || []).filter((x) => typeof x === "string");
  if (ids.indexOf(e.auth.id) === -1) return e.json(403, { ok: false, error: "not_member" });
  if (g.getBool("disbanded")) return e.json(409, { ok: false, error: "disbanded" });

  // Стартовый набор tree.pb.js: у кого коробки ещё нет, тот получит его при
  // первом заходе на ёлку пары — выбирать из него можно уже сейчас.
  const STARTER = { red: 2, blue: 1, gold: 1, mint: 1, tu: 1, cane: 1, flake: 2 };
  const toys = {};
  const members = [];
  for (let i = 0; i < ids.length; i++) {
    let u;
    try { u = $app.findRecordById("users", ids[i]); } catch (_) { continue; }
    members.push({ uid: ids[i], name: u.getString("display_name") || u.getString("name") || "" });
    let owned = safe(u.getString("owned_toys"), {});
    if (!owned._st) {
      const merged = {};
      for (const k in owned) merged[k] = owned[k];
      for (const k in STARTER) merged[k] = (parseInt(merged[k] || 0, 10) || 0) + STARTER[k];
      owned = merged;
    }
    for (const k in owned) {
      if (k.charAt(0) === "_" || k.indexOf("style_") === 0) continue;
      if ((parseInt(owned[k] || 0, 10) || 0) > 0) toys[k] = 1;
    }
  }
  // created_at пишет hotpath строкой даты; пусто — системное `created`.
  let created = 0;
  try { created = Date.parse(String(g.getString("created_at") || g.getString("created")).replace(" ", "T")) || 0; } catch (_) { created = 0; }
  // Пара «в ожидании» — человек и заглушка вместо партнёра: не пара для розыгрыша.
  const real = members.length === 2 && !g.getBool("waiting_mode");
  return e.json(200, { ok: true, toys: Object.keys(toys).sort(), members, created, real });
});

routerAdd("POST", "/api/giant/grant", (e) => {
  const safe = (s, fb) => { try { const v = JSON.parse(s || ""); return v && typeof v === "object" ? v : fb; } catch (_) { return fb; } };
  const secret = (() => { try { const b = $os.readFile("/opt/pocketbase/pb_data/.giant_secret"); return (typeof b === "string" ? b : String.fromCharCode.apply(null, b)).trim(); } catch (_) { return ""; } })();
  const body = new DynamicModel({ secret: "", grant_id: "", group: "", tier: "" });
  e.bindBody(body);
  if (e.request.header.get("X-Forwarded-For") || !secret || body.secret !== secret) return e.json(403, { ok: false, error: "forbidden" });
  const TIERS = { forever: 1, month: 1, week: 1, participant: 1 };
  const gid = String(body.grant_id || "");
  if (!TIERS[body.tier] || !/^[A-Za-z0-9_.:-]{4,80}$/.test(gid)) return e.json(400, { ok: false, error: "bad_request" });
  let g;
  try { g = $app.findRecordById("groups", String(body.group || "")); } catch (_) { return e.json(404, { ok: false, error: "no_group" }); }
  const ids = (safe(g.getString("members"), []) || []).filter((x) => typeof x === "string");

  const DAY = 24 * 60 * 60 * 1000;
  const FRAME = "frame:frame_gp_star_rosette";
  const mark = "giant:" + gid;
  const out = [];
  let already = 0;
  try {
    $app.runInTransaction((txApp) => {
      const now = Date.now();
      for (let i = 0; i < ids.length; i++) {
        let u;
        try { u = txApp.findRecordById("users", ids[i]); } catch (_) { continue; }
        const feats = safe(u.getString("owned_features"), []);
        if (feats.indexOf(mark) !== -1) { already++; out.push({ uid: ids[i], got: "already" }); continue; }
        feats.push(mark);
        const plusNow = u.getBool("plus");
        let got = body.tier;
        if (body.tier === "participant") {
          const toys = safe(u.getString("owned_toys"), {});
          toys.bigtree = (parseInt(toys.bigtree || 0, 10) || 0) + 1;
          u.set("owned_toys", JSON.stringify(toys));
        } else if (body.tier === "forever") {
          if (feats.indexOf(FRAME) === -1) feats.push(FRAME);
          if (plusNow) {
            u.set("coins", (u.getInt("coins") || 0) + 1000);
            got = "forever_coins";
          } else {
            u.set("plus", true);
            u.set("plus_platform", "giant");
            u.set("last_plus_grant_ms", now);
          }
        } else if (plusNow) {
          u.set("coins", (u.getInt("coins") || 0) + 300);
          got = body.tier + "_coins";
        } else {
          const from = Math.max(u.getInt("plus_trial_until") || 0, now);
          u.set("plus_trial_until", from + (body.tier === "month" ? 30 : 7) * DAY);
        }
        u.set("owned_features", JSON.stringify(feats));
        txApp.save(u);
        out.push({ uid: ids[i], got });
      }
    });
  } catch (err) {
    $app.logger().error("giant grant failed", "grant", gid, "error", String(err));
    return e.json(500, { ok: false, error: "internal" });
  }
  return e.json(200, { ok: true, already: ids.length > 0 && already === ids.length, members: out });
});

routerAdd("POST", "/api/giant/emotion", (e) => {
  const safe = (s, fb) => { try { const v = JSON.parse(s || ""); return v && typeof v === "object" ? v : fb; } catch (_) { return fb; } };
  const secret = (() => { try { const b = $os.readFile("/opt/pocketbase/pb_data/.giant_secret"); return (typeof b === "string" ? b : String.fromCharCode.apply(null, b)).trim(); } catch (_) { return ""; } })();
  const body = new DynamicModel({ secret: "", grant_id: "", uid: "", key: "", group: "" });
  e.bindBody(body);
  if (e.request.header.get("X-Forwarded-For") || !secret || body.secret !== secret) return e.json(403, { ok: false, error: "forbidden" });
  // Семь эмоций «Одной ёлки» (мастерская, emotions_ny.js).
  const KEYS = { wish: 1, flake: 1, sparkler: 1, grr: 1, awk: 1, cute: 1, squirrel: 1 };
  const gid = String(body.grant_id || "");
  if (!KEYS[body.key] || !/^[A-Za-z0-9_.:-]{4,80}$/.test(gid)) return e.json(400, { ok: false, error: "bad_request" });
  const uid = String(body.uid || "");
  // Письмо победителю обещает «обе будут у вас обоих»: с парой эмоция
  // уходит всем её участникам. Без пары (старый вызов) — одному выбравшему.
  // Пара распалась или человек из неё вышел — эмоция всё равно его, одному:
  // иначе выдача повторялась бы до конца января и не прошла ни разу.
  let ids = [uid];
  if (body.group) {
    let members = [];
    try {
      const g = $app.findRecordById("groups", String(body.group));
      members = (safe(g.getString("members"), []) || []).filter((x) => typeof x === "string");
    } catch (_) { members = []; }
    if (members.indexOf(uid) !== -1) ids = members;
  }
  const mark = "giant:" + gid;
  let already = 0;
  try {
    $app.runInTransaction((txApp) => {
      for (let i = 0; i < ids.length; i++) {
        let u;
        try { u = txApp.findRecordById("users", ids[i]); } catch (_) { if (ids[i] === uid) throw new Error("no_user"); continue; }
        const feats = safe(u.getString("owned_features"), []);
        if (feats.indexOf(mark) !== -1) { already++; continue; }
        feats.push(mark);
        if (feats.indexOf("emo:" + body.key) === -1) feats.push("emo:" + body.key);
        u.set("owned_features", JSON.stringify(feats));
        txApp.save(u);
      }
    });
  } catch (err) {
    return e.json(404, { ok: false, error: "no_user" });
  }
  return e.json(200, { ok: true, already: already === ids.length });
});

routerAdd("POST", "/api/giant/alive", (e) => {
  const safe = (s, fb) => { try { const v = JSON.parse(s || ""); return v && typeof v === "object" ? v : fb; } catch (_) { return fb; } };
  const secret = (() => { try { const b = $os.readFile("/opt/pocketbase/pb_data/.giant_secret"); return (typeof b === "string" ? b : String.fromCharCode.apply(null, b)).trim(); } catch (_) { return ""; } })();
  const body = e.requestInfo().body || {};
  if (e.request.header.get("X-Forwarded-For") || !secret || String(body.secret || "") !== secret) return e.json(403, { ok: false, error: "forbidden" });
  const list = (Array.isArray(body.groups) ? body.groups : []).slice(0, 20000);
  const res = {};
  for (let i = 0; i < list.length; i++) {
    const id = String(list[i] || "");
    let g = null;
    try { g = $app.findRecordById("groups", id); } catch (_) { g = null; }
    if (!g || g.getBool("disbanded") || g.getBool("waiting_mode")) { res[id] = { alive: false }; continue; }
    const ids = (safe(g.getString("members"), []) || []).filter((x) => typeof x === "string");
    let live = 0;
    for (let j = 0; j < ids.length; j++) {
      try { $app.findRecordById("users", ids[j]); live++; } catch (_) {}
    }
    res[id] = { alive: ids.length === 2 && live === 2, members: ids };
  }
  return e.json(200, { ok: true, groups: res });
});
