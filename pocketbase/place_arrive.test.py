#!/usr/bin/env python3
"""Наши точки (TOG-7) на проде, тестовой парой (12.12.2026).

    python3 pocketbase/place_arrive.test.py

Пара и пароль — ~/keys/togetherly-test-pair.txt. B отмечает точку посреди
Атлантики (там ни у кого ничего нет), A пишет свою точку показа места рядом
дважды (вход — две точки подряд), потом далеко. Состояние сервера
(`place_presence`) смотрится по ssh — наружу его не отдаёт ни один маршрут.
Пуш тестовой паре не приходит: живых токенов у неё нет. Всё созданное
убирается, точка A возвращается прежней.
"""
import json
import os
import re
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ.get("BASE", "https://togetherly.day")
SSH = os.environ.get("SSH", "root@86.110.220.22")
ok = True
LAT, LNG = 30.5, -40.5


def check(name, cond, detail=""):
    global ok
    print(("✓ " if cond else "✗ ") + name + (f" — {detail}" if detail and not cond else ""))
    ok = ok and bool(cond)


def api(path, data=None, token=None, method=None):
    req = urllib.request.Request(BASE + path, data=json.dumps(data).encode() if data is not None else None,
                                 method=method,
                                 headers={"Content-Type": "application/json", "User-Agent": "togetherly-test",
                                          **({"Authorization": token} if token else {})})
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def psql(sql):
    cmd = ("cd /opt/hotpath && set -a && . ./env && set +a && docker exec -i supabase-db "
           f"psql \"$HOTPATH_PG_DSN\" -At -c \"{sql}\"")
    return subprocess.run(["ssh", SSH, cmd], capture_output=True, text=True, timeout=60).stdout.strip()


def presence(uid):
    out = psql(f"select state from place_presence where uid = '{uid}'")
    return json.loads(out) if out else {}


def main():
    keys = open(os.path.expanduser("~/keys/togetherly-test-pair.txt"), encoding="utf-8").read()
    (a_mail, pw), (b_mail, _) = re.findall(r"^[AB]: (\S+) / (\S+)", keys, re.M)
    pair = re.search(r"Пара: (\S+)", keys).group(1)
    tok, uid = {}, {}
    for who, mail in (("a", a_mail), ("b", b_mail)):
        st, r = api("/api/collections/users/auth-with-password", {"identity": mail, "password": pw})
        check(f"вход {who}", st == 200, str(r)[:120])
        tok[who], uid[who] = r.get("token"), (r.get("record") or {}).get("id")
    channel = "pair_" + "_".join(sorted([uid["a"], uid["b"]]))
    flt = urllib.parse.quote(f"channel='{channel}' && user_uid='{uid['a']}'")
    psql(f"delete from place_presence where uid = '{uid['a']}'")
    st, r = api(f"/api/collections/live_location/records?filter={flt}", token=tok["a"])
    was = (r.get("items") or [None])[0]

    point_id = "".join(secrets.choice("abcdefghijklmnopqrstuvwxyz0123456789") for _ in range(15))
    st, r = api("/api/collections/pair_points/records", {
        "id": point_id, "group_id": pair, "author_uid": uid["b"], "name": "Тест", "icon": "home",
        "lat": LAT, "lng": LNG, "radius": 200, "who": "both", "notify_arrive": True, "notify_leave": True,
    }, tok["b"])
    check("точку отметили", st == 200, f"{st} {r}")
    st, r = api(f"/api/collections/pair_points/records?filter=" +
                urllib.parse.quote(f"group_id='{pair}'"), token=tok["a"])
    check("второй видит точку", any(i.get("id") == point_id for i in r.get("items") or []), str(r)[:200])

    def point(lat, lng):
        body = {"channel": channel, "user_uid": uid["a"],
                "data": {"lat": lat, "lng": lng, "accuracy": 10, "updatedAt": int(time.time() * 1000)}}
        st, r = api(f"/api/collections/live_location/records?filter={flt}", token=tok["a"])
        cur = (r.get("items") or [None])[0]
        if cur:
            return api(f"/api/collections/live_location/records/{cur['id']}", body, tok["a"], method="PATCH")
        return api("/api/collections/live_location/records", body, tok["a"])

    try:
        point(LAT + 0.0005, LNG + 0.0005)
        time.sleep(2)
        s = presence(uid["a"])
        check("первая точка — ещё не вход", s.get("place_id") == "" and s.get("cand") == point_id, str(s))
        point(LAT + 0.0006, LNG + 0.0005)
        time.sleep(2)
        s = presence(uid["a"])
        check("вторая подряд — вход", s.get("place_id") == point_id, str(s))
        check("пуш о приходе отмечен", "in:" + point_id in (s.get("pushed") or {}), str(s))
        point(LAT + 0.5, LNG + 0.5)
        time.sleep(2)
        s = presence(uid["a"])
        check("ушла — пуш об уходе отмечен", s.get("place_id") == "" and "out:" + point_id in (s.get("pushed") or {}),
              str(s))
    finally:
        api(f"/api/collections/pair_points/records/{point_id}", None, tok["b"], method="DELETE")
        psql(f"delete from place_presence where uid = '{uid['a']}'")
        if was:
            api(f"/api/collections/live_location/records/{was['id']}", {"data": was.get("data")}, tok["a"],
                method="PATCH")
        else:
            st, r = api(f"/api/collections/live_location/records?filter={flt}", token=tok["a"])
            for it in r.get("items") or []:
                api(f"/api/collections/live_location/records/{it['id']}", None, tok["a"], method="DELETE")

    print("ИТОГ:", "все проверки прошли" if ok else "есть провалы")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
