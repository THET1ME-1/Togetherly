#!/usr/bin/env python3
"""«Пришла в наше место» (TOG-7) на проде, тестовой парой (12.12.2026).

    python3 pocketbase/place_arrive.test.py

Пара и пароль — ~/keys/togetherly-test-pair.txt. Тест заводит у пары
воспоминание с местом посреди Атлантики (точно ничьё), пишет точку A рядом
и смотрит состояние сервера (`place_presence` — по ssh, наружу его не
отдаёт ни один маршрут). Пуш тестовой паре не приходит: у неё нет живых
токенов. Всё созданное убирается в конце, точка A возвращается прежней.
"""
import json
import os
import re
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.request

BASE = os.environ.get("BASE", "https://togetherly.day")
SSH = os.environ.get("SSH", "root@86.110.220.22")
ok = True

# Посреди Атлантики: ни у кого из людей тут нет воспоминаний.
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


def presence(uid):
    sql = f"select state from place_presence where uid = '{uid}'"
    cmd = ("cd /opt/hotpath && set -a && . ./env && set +a && docker exec -i supabase-db "
           f"psql \"$HOTPATH_PG_DSN\" -At -c \"{sql}\"")
    out = subprocess.run(["ssh", SSH, cmd], capture_output=True, text=True, timeout=60).stdout.strip()
    return json.loads(out) if out else None


def drop_presence(uid):
    sql = f"delete from place_presence where uid = '{uid}'"
    cmd = ("cd /opt/hotpath && set -a && . ./env && set +a && docker exec -i supabase-db "
           f"psql \"$HOTPATH_PG_DSN\" -At -c \"{sql}\"")
    subprocess.run(["ssh", SSH, cmd], capture_output=True, text=True, timeout=60)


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
    drop_presence(uid["a"])

    # Прежняя точка A — вернуть её в конце.
    st, r = api(f"/api/collections/live_location/records?filter=" +
                urllib.request.quote(f"channel='{channel}' && user_uid='{uid['a']}'"), token=tok["a"])
    was = (r.get("items") or [None])[0]

    mem_id = "".join(secrets.choice("abcdefghijklmnopqrstuvwxyz0123456789") for _ in range(15))
    st, r = api("/api/collections/memories/records", {
        # Автор — тот, кто заводит (B): чужим автором сервер запись не примет.
        "id": mem_id, "group_id": pair, "type": "location", "author_uid": uid["b"], "author_name": "B",
        "created_at": time.strftime("%Y-%m-%d %H:%M:%S.000Z", time.gmtime()), "deleted": False,
        "data": {"latitude": LAT, "longitude": LNG, "title": "Тест места", "locationName": "Атлантика"},
    }, tok["b"])
    check("воспоминание с местом заведено", st == 200, f"{st} {r}")

    def point(lat, lng):
        body = {"channel": channel, "user_uid": uid["a"],
                "data": {"lat": lat, "lng": lng, "accuracy": 10, "updatedAt": int(time.time() * 1000)}}
        st, r = api(f"/api/collections/live_location/records?filter=" +
                    urllib.request.quote(f"channel='{channel}' && user_uid='{uid['a']}'"), token=tok["a"])
        cur = (r.get("items") or [None])[0]
        if cur:
            return api(f"/api/collections/live_location/records/{cur['id']}", body, tok["a"], method="PATCH")
        return api("/api/collections/live_location/records", body, tok["a"])

    try:
        st, r = point(LAT + 0.0005, LNG + 0.0005)
        check("точка рядом с местом записана", st == 200, f"{st} {r}")
        time.sleep(3)
        s = presence(uid["a"]) or {}
        check("сервер видит A в месте", s.get("place_id") == mem_id, str(s))
        check("пуш о месте отмечен", mem_id in (s.get("pushed") or {}), str(s))
        st, r = point(LAT + 0.5, LNG + 0.5)
        time.sleep(3)
        s = presence(uid["a"]) or {}
        check("ушла — место пустое", s.get("place_id") == "", str(s))
    finally:
        api(f"/api/collections/memories/records/{mem_id}", None, tok["b"], method="DELETE")
        drop_presence(uid["a"])
        if was:
            api(f"/api/collections/live_location/records/{was['id']}",
                {"data": was.get("data")}, tok["a"], method="PATCH")
        else:
            st, r = api(f"/api/collections/live_location/records?filter=" +
                        urllib.request.quote(f"channel='{channel}' && user_uid='{uid['a']}'"), token=tok["a"])
            for it in r.get("items") or []:
                api(f"/api/collections/live_location/records/{it['id']}", None, tok["a"], method="DELETE")

    print("ИТОГ:", "все проверки прошли" if ok else "есть провалы")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
