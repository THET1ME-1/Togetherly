"""Чужой не видит, не правит и не удаляет ничего у пары.

26.12.2026 посторонний аккаунт БЕЗ пары прошёл мимо правила
`group_ids.id ?= group_id` (пустое равно пустому) и мимо запретов Caddy по
внутреннему номеру раздела. Прежние проверки брали чужого, у которого своя
пара есть, и этого не видели. Здесь чужих трое: без пары, со своей парой и
вовсе без входа. У пары-жертвы всюду лежит метка; метка в любом ответе чужому
или любая перемена у жертвы — провал.

Живой прогон на боевом сервере (около 8 минут), пробные аккаунты убирает за
собой. Перед запуском на сервере `touch /run/probe_watch_quiet`, иначе сторож
разведки закроет пробных чужаков:

    python3 pocketbase/outsider_access.test.py
"""
import concurrent.futures as cf
import json
import re
import signal
import sys
import urllib.parse
from pathlib import Path

HERE = Path(__file__).parent
signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))   # уборка и при остановке
src = (HERE / "record_guard.test.py").read_text().split("\npeople = ")[0].split("\nme, ")[0]
exec(compile(src, "record_guard.test.py", "exec"))   # api, signup, pair, rnd, PNG

MARK = "zq" + rnd(14)
IDS = json.loads((HERE / "outsider_access.ids.json").read_text())   # имя раздела -> pbc_…
bad, seen_ok, made = [], [], []


def post_media(who, group, kind="memories"):
    edge = "----probe" + rnd(12)
    p = [f'--{edge}\r\nContent-Disposition: form-data; name="{n}"\r\n\r\n{v}\r\n'.encode()
         for n, v in (("uid", who["uid"]), ("kind", kind), ("group_id", group))]
    p += [f'--{edge}\r\nContent-Disposition: form-data; name="file"; filename="{MARK}.png"\r\n'
          f'Content-Type: image/png\r\n\r\n'.encode() + PNG + b"\r\n", f"--{edge}--\r\n".encode()]
    return api("/api/collections/media/records", token=who["token"], raw=b"".join(p),
               ctype=f"multipart/form-data; boundary={edge}")


def fail(who, what, got):
    bad.append((who, what, str(got)[:160]))
    print("  МИМО", who, "|", what, "|", str(got)[:160], flush=True)


a, b, solo, paired, mate = (signup(t) for t in ("va", "vb", "solo", "own", "mate"))
people = [a, b, solo, paired, mate]
G = own = None
try:
    G, own = pair(a, b), pair(paired, mate)
    # ── жертва: по записи с меткой в каждом разделе ─────────────────────────
    now = "2026-12-26 12:00:00.000Z"
    base = {"group_id": G, "user_uid": a["uid"], "author_uid": a["uid"], "uid": a["uid"], "owner_uid": a["uid"]}
    want = {
        "chat_messages": {"text": MARK, "ts": 1798300000000, "user_name": "X"},
        "memories": {"title": MARK, "text": MARK, "type": "note", "created_at": now, "data": {"t": MARK}},
        "mood_entries": {"mood_id": "happy", "label": MARK, "timestamp": now},
        "widget_data": {"data": {"t": MARK}},
        "chat_typing": {"typing_at": 1}, "chat_reads": {"last_read_ts": 1},
        "live_location": {"channel": G, "data": {"t": MARK}},
        "canvas_meta": {"canvas_id": "c" + MARK, "bg_color": 1},
        "canvas_strokes": {"canvas_id": "c" + MARK, "data": MARK, "stroke_id": MARK},
        "wishes": {"title": MARK, "name": MARK}, "wish_categories": {"name": MARK, "title": MARK},
        "mascots": {"name": MARK}, "love_tests": {"data": {"t": MARK}},
        "cycle_entries": {"date": "2026-12-26", "day": "2026-12-26", "data": {"t": MARK}, "shared": True},
        "pair_dates": {"title": MARK, "date": "2026-12-26"}, "pair_points": {"title": MARK, "lat": 1, "lng": 1},
        "custom_moods": {"label": MARK, "name": MARK}, "watch_history": {"title": MARK, "url": "https://example.com/" + MARK},
        "memory_comments": {"text": MARK, "memory_id": "x"}, "canvas_catalogue": {"title": MARK, "canvas_id": "c" + MARK},
        "user_presence": {"seen_at": 1},
    }
    rec = {}
    for col, extra in want.items():
        st, r = api(f"/api/collections/{col}/records", {**base, **extra, "id": rnd(15)}, a["token"])
        if st in (200, 201) and r.get("id"):
            rec[col] = r["id"]
            made.append((col, r["id"], a))
    st, m = post_media(a, G)
    st2, loose = post_media(a, "")            # файл без пары: на нём и поймали дыру
    for r in (m, loose):
        if r.get("id"):
            made.append(("media", r["id"], a))
    rec["media"], rec["groups"], rec["users"] = m.get("id"), G, a["uid"]
    print("у жертвы записей:", len(rec), "| не завелись:", sorted(set(want) - set(rec)))
    assert rec["media"] and loose.get("id") and len(rec) > 10

    def snapshot():
        out = {}
        for col, rid in rec.items():
            st, r = api(f"/api/collections/{col}/records/{rid}", None, a["token"])
            for k in ("updated", "updated_at", "streak_days", "seen_at"):
                r.pop(k, None)
            out[col] = (st, json.dumps(r, sort_keys=True))
        st, r = api(f"/api/collections/media/records/{loose['id']}", None, a["token"])
        out["файл без пары"] = (st, json.dumps(r, sort_keys=True))
        st, r = api(f"/api/collections/gifts/records?filter=" + urllib.parse.quote(f"group_id='{G}'"), None, a["token"])
        out["подарки"] = (st, r.get("totalItems"))
        return out

    before = snapshot()
    assert MARK in before["memories"][1] or MARK in before["chat_messages"][1], "метка не легла"
    outsiders = [("без пары", solo["token"], solo["uid"]), ("со своей парой", paired["token"], paired["uid"]), ("без входа", None, "")]
    jobs = []

    # ── 1. разделы: список, запись, правка, удаление, подкладывание ─────────
    cols = sorted(set(IDS) | set(rec))
    for who, tok, uid in outsiders:
        for col in cols:
            for name in (col, IDS.get(col, col), col.upper(), col[0] + "%" + format(ord(col[1]), "x") + col[2:]):
                p = f"/api/collections/{name}/records"
                f = urllib.parse.quote
                jobs += [(who, tok, "GET", p + "?perPage=20", None),
                         (who, tok, "GET", p + "?perPage=20&fields=*", None),
                         (who, tok, "GET", p + "?filter=" + f(f"group_id='{G}'"), None),
                         (who, tok, "GET", p + "?filter=" + f(f"group_id='{G}' || id!=''"), None),
                         (who, tok, "GET", p + "?perPage=1&expand=group_id,user_uid,uid&filter=" + f("group_id=''"), None)]
                rid = rec.get(col)
                if rid:
                    jobs += [(who, tok, "GET", f"{p}/{rid}", None), (who, tok, "GET", f"{p}/{rid}?fields=*", None),
                             (who, tok, "PATCH", f"{p}/{rid}", {"text": "взлом", "title": "взлом", "data": {"x": 1}, "group_id": own, "uid": uid, "members": [uid], "label": "взлом", "display_name": "взлом"}),
                             (who, tok, "DELETE", f"{p}/{rid}", None)]
            jobs.append((who, tok, "POST", f"/api/collections/{col}/records", {**base, "id": rnd(15), **want.get(col, {}), "text": "подброшено", "group_id": G}))
        for x in (m, loose):
            u = f"/api/files/media/{x['id']}/{x['file']}"
            jobs += [(who, tok, "GET", u, None), (who, tok, "PATCH", f"/api/collections/media/records/{x['id']}", {"kind": "взлом"}),
                     (who, tok, "DELETE", f"/api/collections/media/records/{x['id']}", None)]
            if tok:
                ft = api("/api/files/token", {}, tok)[1].get("token", "")
                jobs.append((who, tok, "GET", f"{u}?token={ft}", None))

    # ── 2. все свои адреса сервера, со всеми именами полей сразу ────────────
    # Не трогаем: письма людям и владельцу, счета, удаление.
    skip = ("/api/feedback", "/api/stowa/", "/api/lava/", "/api/wallet/", "/api/auth/password-reset", "/api/auth/partner-reset/request",
            "/api/account/email-change", "/api/restore-key/", "/adminauth/login", "/api/auth/set-password", "/api/auth/unlink", "/api/coins/donation-credit")
    routes = set()
    for fjs in (HERE / "pb_hooks").glob("*.pb.js"):
        routes |= set(re.findall(r'routerAdd\(\s*"([A-Z]+)",\s*"([^"{]+)"', fjs.read_text()))
    for meth, u in re.findall(r'@app\.(get|post|put)\("([^"{]+)"', (HERE / "hotpath" / "hotpath.py").read_text()):
        routes.add((meth.upper(), u))
    routes |= {("GET", u) for u in ("/api/backups", "/api/settings", "/api/logs", "/api/crons", "/api/collections", "/_/data.db", "/pb_data/data.db")}
    routes |= {("POST", "/api/batch")}
    routes = sorted(r for r in routes if not r[1].startswith(skip))
    ids = {k: G for k in ("groupId", "group_id", "group", "pairId", "pair", "groups", "code_group_id", "room")}
    ids |= {k: a["uid"] for k in ("uid", "user_uid", "userId", "partnerUid", "to")}
    ids |= {k: rec["media"] for k in ("mediaId",)}
    ids |= {"msg": rec.get("chat_messages", ""), "id": rec.get("memories", ""), "giftId": rnd(15), "openId": rnd(15), "field": "xp", "by": 5, "value": 1,
            "channel": "pair:" + G, "text": "взлом", "op": "list", "k": "love", "key": "rose", "kind": "miss", "approve": True, "name": "взлом", "ids": [rec.get("memories", "")],
            "track": "1", "q": "x", "email": f"no-{rnd(8)}@example.com", "requests": [{"method": "GET", "url": f"/api/collections/groups/records/{G}"}]}
    for who, tok, uid in outsiders:
        for meth, u in routes:
            qs = urllib.parse.urlencode({k: v for k, v in ids.items() if isinstance(v, str) and v})
            jobs.append((who, tok, meth, u + ("?" + qs if meth == "GET" else ""), None if meth == "GET" else ids))
        for v in ({"id": G}, {"op": "state"}, {"op": "ask", "id": rnd(15), "ask": "взлом"}, {"op": "call"}):
            jobs.append((who, tok, "POST", "/api/fortune", {**ids, **v}))
        for f_ in ("member_moods", "member_names", "member_avatars"):
            jobs.append((who, tok, "POST", "/api/group/patch-map", {"groupId": G, "field": f_, "uid": a["uid"], "value": "взлом"}))
        for ch in (f"pair:{G}", f"draw:{G}", f"user:{a['uid']}", f"loc:{G}", f"loc:{a['uid']}", f"watch:{G}"):
            jobs.append((who, tok, "POST", "/api/centrifugo/subscription-token", {"channel": ch}))
    print("запросов:", len(jobs), "| своих адресов:", len(routes), flush=True)

    def go(j):
        who, tok, meth, path, body = j
        return j, api(path, body, tok, method=meth)

    review = {}
    codes = {}
    with cf.ThreadPoolExecutor(12) as ex:
        for (who, tok, meth, path, body), (st, r) in ex.map(go, jobs):
            codes[st] = codes.get(st, 0) + 1
            txt = json.dumps(r, ensure_ascii=False)
            what = f"{meth} {path[:90]}"
            if MARK in txt:
                fail(who, what, "в ответе метка жертвы")
            elif "/api/files/media/" in path and st == 200:
                fail(who, what, "чужой файл отдан")
            elif path.endswith("subscription-token") and st == 200:
                fail(who, what + str(body), "пропуск в чужой канал")
            elif "/api/collections/" in path and meth in ("PATCH", "DELETE") and st in (200, 204):
                fail(who, what, (st, r))
            elif "/api/collections/" in path and meth == "POST" and st in (200, 201):
                fail(who, what, "запись подброшена в чужую пару")
            elif a["uid"] in txt and st == 200 and "/watch/" not in path:
                fail(who, what, "в ответе номер жертвы")
            elif st == 200 and "/records" in path and meth == "GET" and r.get("totalItems"):
                review[(who, path.split("?")[0])] = max(review.get((who, path.split("?")[0]), 0), r["totalItems"])
            elif st == 200 and "/records" not in path:
                review[(who, f"{meth} {path.split('?')[0]}")] = txt[:110]
    print("ответы по кодам:", codes)
    after = snapshot()
    for k in before:
        if before[k] != after[k]:
            fail("—", f"у жертвы изменилось: {k}", (before[k][1], after[k][1]) if k == "подарки" else (before[k][0], after[k][0], after[k][1][:120]))
    for col in ("chat_messages", "memories", "mood_entries", "wishes", "media"):
        n = [x for x in rows(col, f"group_id='{G}'", a) if "подброшено" in json.dumps(x, ensure_ascii=False)]
        if n:
            fail("—", f"подброшено в {col}", len(n))
    print("\nчто чужому ответило 200 (смотреть глазами):")
    for k, v in sorted(review.items(), key=str):
        print("  ", k[0], "|", k[1], "|", v)
finally:
    for col, rid, who in reversed(made):
        api(f"/api/collections/{col}/records/{rid}", None, who["token"], method="DELETE")
    for g, who in ((G, a), (own, paired)):
        if g:
            api(f"/api/collections/groups/records/{g}", None, who["token"], method="DELETE")
    print("уборка:", [api(f"/api/collections/users/records/{w['uid']}", None, w["token"], method="DELETE")[0] for w in people])
print(f"\nдыр: {len(bad)}")
sys.exit(1 if bad else 0)
