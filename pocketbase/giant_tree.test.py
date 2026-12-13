#!/usr/bin/env python3
"""Живой регресс «Одной ёлки на всех» со стороны PocketBase (giant_tree.pb.js).

Сайт игр спрашивает здесь коробку игрушек пары и выдаёт призы розыгрыша.
Заводит временные аккаунты (`giant-probe-*@example.com`) и пару, убирает за
собой. Гонять на сервере: секрет выдачи лежит там же.
    python3 /opt/pocketbase/tools/giant_tree.test.py
"""
import json
import random
import string
import sys
import time
import urllib.error
import urllib.request

BASE = "https://togetherly.day"
LOCAL = "http://127.0.0.1:8090"
SECRET_FILE = "/opt/pocketbase/pb_data/.giant_secret"
T0 = time.time()
OK, FAIL = [], []


def log(*a):
    print(f"[{time.time() - T0:6.2f}s]", *a, flush=True)


def check(name, cond, detail=""):
    (OK if cond else FAIL).append(name)
    log(("  ✓ " if cond else "  ✗ ") + name + (f" — {detail}" if detail else ""))


def api(path, data=None, token=None, method=None, base=BASE):
    body = json.dumps(data).encode() if data is not None else None
    req = urllib.request.Request(base + path, data=body, method=method or ("POST" if body else "GET"))
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            raw = r.read().decode()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {"raw": raw}


def rnd(n=8):
    return "".join(random.choice(string.ascii_lowercase + string.digits) for _ in range(n))


def signup(tag):
    email = f"giant-probe-{tag}-{rnd(6)}@example.com"
    pwd = "Probe" + rnd(10) + "!"
    st, r = api("/api/collections/users/records", {"email": email, "password": pwd, "passwordConfirm": pwd,
                                                    "display_name": f"Probe {tag}", "name": f"Probe {tag}"})
    if st not in (200, 201):
        log(f"!! регистрация {tag}: {st} {r}")
        sys.exit(1)
    st, auth = api("/api/collections/users/auth-with-password", {"identity": email, "password": pwd})
    return {"uid": auth["record"]["id"], "token": auth["token"]}


def me(who):
    st, r = api(f"/api/collections/users/records/{who['uid']}", None, who["token"])
    return r


def main():
    secret = open(SECRET_FILE).read().strip()
    her, him, other = signup("ona"), signup("on"), signup("chuzhoy")
    log(f"она={her['uid']} он={him['uid']} чужой={other['uid']}")
    pair = ""
    try:
        log("=== 0. пара ===")
        st, res = api("/api/waiting/create", {"name": "Он", "returnDate": "2027-05-15 00:00:00.000Z"}, her["token"])
        pair = (res or {}).get("pairId", "")
        if not pair:
            log(f"!! пара не создалась: {st} {res}")
            sys.exit(1)
        api("/api/waiting/claim", {"code": res.get("code", "")}, him["token"])
        api("/api/waiting/approve", {"groupId": pair, "approve": True}, her["token"])
        for who in (her, him):
            st, a = api("/api/collections/users/auth-refresh", {}, who["token"])
            who["token"] = a.get("token", who["token"])

        log("=== 1. коробка пары ===")
        st, b = api(f"/api/giant/box?group={pair}", None, her["token"])
        check("коробка отвечает", st == 200 and b.get("ok"), f"{st} {b}")
        check("без коробки у обоих — стартовый набор", set(b.get("toys") or []) >= {"red", "blue", "gold", "mint", "tu", "cane", "flake"}, str(b.get("toys")))
        check("служебные ключи не отдаются", not any(k.startswith("_") for k in b.get("toys") or []), str(b.get("toys")))
        check("оба участника и имена", sorted(m["uid"] for m in b.get("members") or []) == sorted([her["uid"], him["uid"]]), str(b.get("members")))
        check("дата заведения пары", isinstance(b.get("created"), int) and b["created"] > 1.7e12, str(b.get("created")))
        st, _ = api(f"/api/giant/box?group={pair}", None, other["token"])
        check("чужому коробка закрыта", st == 403, str(st))
        st, _ = api(f"/api/giant/box?group={pair}")
        check("без входа коробки нет", st in (401, 403), str(st))

        log("=== 2. выдача: защита ===")
        st, r = api("/api/giant/grant", {"secret": "nope", "grant_id": "t-" + rnd(), "group": pair, "tier": "week"}, base=LOCAL)
        check("без секрета не выдаётся", st == 403, f"{st} {r}")
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": "t-" + rnd(), "group": pair, "tier": "week"})
        check("снаружи выдача закрыта даже с секретом", st in (403, 404), f"{st} {r}")
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": "t-" + rnd(), "group": pair, "tier": "gold"}, base=LOCAL)
        check("неизвестный приз — 400", st == 400, f"{st} {r}")

        log("=== 3. неделя Плюса, повтор, прибавка к сроку ===")
        gid = "t-week-" + rnd()
        t = int(time.time() * 1000)
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": gid, "group": pair, "tier": "week"}, base=LOCAL)
        check("неделя выдана", st == 200 and r.get("ok"), f"{st} {r}")
        u1, u2 = me(her), me(him)
        day = 24 * 3600 * 1000
        for name, u in (("ей", u1), ("ему", u2)):
            until = u.get("plus_trial_until") or 0
            check(f"срок {name} — неделя от сейчас", abs(until - (t + 7 * day)) < 60000, str(until - t))
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": gid, "group": pair, "tier": "week"}, base=LOCAL)
        check("повтор с тем же номером ничего не прибавляет", st == 200 and r.get("already") and me(her).get("plus_trial_until") == u1.get("plus_trial_until"), f"{st} {r}")
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": "t-month-" + rnd(), "group": pair, "tier": "month"}, base=LOCAL)
        check("месяц прибавляется к остатку", abs((me(her).get("plus_trial_until") or 0) - (u1.get("plus_trial_until") + 30 * day)) < 60000, f"{st} {r}")

        log("=== 4. участнику — игрушка ===")
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": "t-part-" + rnd(), "group": pair, "tier": "participant"}, base=LOCAL)
        st2, b2 = api(f"/api/giant/box?group={pair}", None, him["token"])
        check("игрушка «С главной ёлки» в коробке", st == 200 and "bigtree" in (b2.get("toys") or []), f"{st} {r} {b2.get('toys')}")

        log("=== 5. Плюс навсегда и рамка ===")
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": "t-top-" + rnd(), "group": pair, "tier": "forever"}, base=LOCAL)
        u = me(her)
        check("Плюс навсегда", st == 200 and u.get("plus") is True and u.get("plus_platform") == "giant", f"{st} {r} {u.get('plus')} {u.get('plus_platform')}")
        feats = json.loads(u.get("owned_features") or "[]") if isinstance(u.get("owned_features"), str) else (u.get("owned_features") or [])
        check("рамка «Звезда главной ёлки»", "frame:frame_gp_star_rosette" in feats, str(feats))
        coins0 = me(him).get("coins") or 0
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": "t-week2-" + rnd(), "group": pair, "tier": "week"}, base=LOCAL)
        check("с Плюсом навсегда вместо срока 300 монет", (me(him).get("coins") or 0) == coins0 + 300, f"{st} {r}")
        st, r = api("/api/giant/grant", {"secret": secret, "grant_id": "t-top2-" + rnd(), "group": pair, "tier": "forever"}, base=LOCAL)
        check("первое место у пары с Плюсом у обоих — 1000 монет", (me(him).get("coins") or 0) == coins0 + 1300, f"{st} {r}")

        log("=== 6. эмоция ===")
        st, r = api("/api/giant/emotion", {"secret": secret, "grant_id": "t-emo-" + rnd(), "uid": her["uid"], "key": "squirrel"}, base=LOCAL)
        u = me(her)
        feats = json.loads(u.get("owned_features") or "[]") if isinstance(u.get("owned_features"), str) else (u.get("owned_features") or [])
        check("эмоция легла во владение", st == 200 and "emo:squirrel" in feats, f"{st} {r} {feats}")
        st, r = api("/api/giant/emotion", {"secret": secret, "grant_id": "t-emo-" + rnd(), "uid": her["uid"], "key": "ahegao"}, base=LOCAL)
        check("чужой ключ эмоции — 400", st == 400, f"{st} {r}")
        # письмо обещает «обе будут у вас обоих»
        st, r = api("/api/giant/emotion", {"secret": secret, "grant_id": "t-emo-" + rnd(), "uid": him["uid"], "key": "wish", "group": pair}, base=LOCAL)
        fh = lambda w: (lambda u: json.loads(u.get("owned_features") or "[]") if isinstance(u.get("owned_features"), str) else (u.get("owned_features") or []))(me(w))
        check("эмоция с парой — обоим", st == 200 and "emo:wish" in fh(her) and "emo:wish" in fh(him), f"{st} {r}")
        st, r = api("/api/giant/emotion", {"secret": secret, "grant_id": "t-emo-" + rnd(), "uid": other["uid"], "key": "cute", "group": pair}, base=LOCAL)
        check("не из этой пары — только ему, паре ничего", st == 200 and "emo:cute" in fh(other) and "emo:cute" not in fh(her), f"{st} {r}")
        st, r = api("/api/giant/emotion", {"secret": secret, "grant_id": "t-emo-" + rnd(), "uid": her["uid"], "key": "flake", "group": "nopenopenope123"}, base=LOCAL)
        check("пары уже нет — эмоция всё равно выбравшему", st == 200 and "emo:flake" in fh(her) and "emo:flake" not in fh(him), f"{st} {r}")

        log("=== 7. живость пар перед розыгрышем ===")
        st, r = api("/api/giant/alive", {"secret": secret, "groups": [pair, "nopenopenope123"]}, base=LOCAL)
        alive = (r or {}).get("groups") or {}
        check("живая пара — жива, несуществующая — нет", st == 200 and alive.get(pair, {}).get("alive") and not alive.get("nopenopenope123", {}).get("alive"), f"{st} {r}")
    finally:
        log("=== уборка ===")
        if pair:
            api(f"/api/collections/groups/records/{pair}", None, her["token"], method="DELETE")
        codes = [api(f"/api/collections/users/records/{w['uid']}", None, w["token"], method="DELETE")[0] for w in (her, him, other)]
        check("тестовые аккаунты убраны", all(c in (204, 404) for c in codes), str(codes))

    log(f"ИТОГ: {len(OK)} прошло, {len(FAIL)} упало")
    if FAIL:
        for f in FAIL:
            log("  ✗", f)
        sys.exit(1)


if __name__ == "__main__":
    main()
