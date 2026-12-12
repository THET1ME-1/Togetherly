#!/usr/bin/env python3
"""«Попросить» на совместной карте на проде, тестовой парой (12.12.2026).

    python3 pocketbase/live_ask.test.py

Пара и пароль — ~/keys/togetherly-test-pair.txt. Пуш тестовой паре не
приходит (живых токенов у неё нет), проверяется маршрут: просьба уходит,
вторая за 30 минут — 429 (и от второго человека пары тоже), чужая пара и без
входа — отказ. Прогон оставляет строку в live_asks: повторный запуск в
течение 30 минут начнётся с 429 — тест это учитывает.
"""
import json
import os
import re
import sys
import urllib.error
import urllib.request

BASE = os.environ.get("BASE", "https://togetherly.day")
ok = True


def check(name, cond, detail=""):
    global ok
    print(("✓ " if cond else "✗ ") + name + (f" — {detail}" if detail and not cond else ""))
    ok = ok and bool(cond)


def api(path, data=None, token=None):
    req = urllib.request.Request(BASE + path, data=json.dumps(data).encode() if data is not None else None,
                                 headers={"Content-Type": "application/json", "User-Agent": "togetherly-test",
                                          **({"Authorization": token} if token else {})})
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def main():
    keys = open(os.path.expanduser("~/keys/togetherly-test-pair.txt"), encoding="utf-8").read()
    (a_mail, pw), (b_mail, _) = re.findall(r"^[AB]: (\S+) / (\S+)", keys, re.M)
    pair = re.search(r"Пара: (\S+)", keys).group(1)
    tok = {}
    for who, mail in (("a", a_mail), ("b", b_mail)):
        st, r = api("/api/collections/users/auth-with-password", {"identity": mail, "password": pw})
        check(f"вход {who}", st == 200, str(r)[:120])
        tok[who] = r.get("token")

    st, r = api("/api/group/live-ask", {"groupId": pair})
    check("без входа — 401", st == 401, f"{st} {r}")
    st, r = api("/api/group/live-ask", {"groupId": "nosuchgroup0000"}, tok["a"])
    check("чужая пара — 403", st == 403, f"{st} {r}")
    st, r = api("/api/group/live-ask", {}, tok["a"])
    check("без пары — 400", st == 400, f"{st} {r}")

    # Предел — на каждого: встречная просьба второго проходит.
    for who in ("a", "b"):
        st, r = api("/api/group/live-ask", {"groupId": pair}, tok[who])
        if st == 429:
            print(f"  ({who} просил меньше 30 минут назад — первая просьба не проверена)")
        else:
            check(f"просьба {who} уходит", st == 200 and r.get("ok") and r.get("id"), f"{st} {r}")
        st, r = api("/api/group/live-ask", {"groupId": pair}, tok[who])
        check(f"вторая от {who} за 30 минут — 429", st == 429, f"{st} {r}")

    print("ИТОГ:", "все проверки прошли" if ok else "есть провалы")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
