# -*- coding: utf-8 -*-
"""Живой тест очереди просмотра на проде (тестовая пара): python3 pocketbase/watch_queue.test.py

Заводит свои строки с адресом example.com/tg-queue-… и убирает их за собой.
Зов партнёра здесь не шлётся: тест не будит телефоны.
"""
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ.get("BASE", "https://togetherly.day")
PAIR = os.environ.get("PAIR") or os.path.expanduser("~/keys/togetherly-test-pair.txt")
MARK = f"https://example.com/tg-queue-{int(time.time())}/"
bad = 0


def account(letter):
    for line in open(PAIR, encoding="utf-8"):
        if line.startswith(letter + ":"):
            parts = line.split()
            return parts[1], parts[3]
    raise SystemExit("нет учётки " + letter)


def call(method, path, body=None, token=None):
    req = urllib.request.Request(BASE + path, method=method, data=None if body is None else json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json", "User-Agent": "togetherly-queue-test"})
    if token:
        req.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def check(ok, what, extra=""):
    global bad
    print(("ok   " if ok else "FAIL ") + what, extra if not ok else "")
    bad += not ok


def login(letter):
    mail, word = account(letter)
    code, d = call("POST", "/api/collections/users/auth-with-password", {"identity": mail, "password": word})
    assert code == 200, code
    return d["token"]


def main():
    ta, tb = login("A"), login("B")
    group = re.search(r"Пара: (\w+)", open(PAIR, encoding="utf-8").read()).group(1)
    room = call("POST", "/api/watch/room", {"groupId": group}, ta)[1]["room"]
    queue = lambda token, ops=None, where=room: call(
        "POST", "/api/watch/queue", {"room": where, **({"ops": json.dumps(ops)} if ops is not None else {})}, token)
    ours = lambda token: [i for i in queue(token)[1].get("items", []) if i["url"].startswith(MARK)]
    names = lambda token: "".join(i["title"] for i in ours(token))
    row = lambda n: next(iter(call("GET", "/api/collections/watch_history/records?" + urllib.parse.urlencode(
        {"filter": f'group_id = "{group}" && url = "{MARK}{n}"'}), None, ta)[1]["items"]), None)

    check(queue(None)[0] == 401, "без входа не пускает")
    check(queue(ta, where="aaaaaaaa")[0] == 403, "чужая комната — 403")
    check(queue(ta, where="abcdefghjk")[0] == 403, "открытая комната ничего не хранит")
    # Зов: обе ручки отвечают, пуш при этом не уходит.
    code, d = call("GET", "/api/watch/active?group_id=" + group, None, tb)
    check(code == 200 and d.get("active") is False, "никто не зовёт", d)
    code, d = call("POST", "/api/watch/invite", {"group_id": group, "stop": True}, ta)
    check(code == 200 and d.get("ok") is True, "«вышел из комнаты» принято", d)
    check(call("POST", "/api/watch/invite", {"group_id": "chuzhaya", "stop": True}, ta)[0] == 403, "в чужую пару не позвать")
    try:
        far = time.time() + 1000
        code, d = queue(ta, [{"url": MARK + str(n), "title": str(n), "ord": far + n} for n in (1, 2, 3)] + [{"url": "javascript:1"}])
        check(code == 200 and d["ok"], "накидали три", d)
        check(names(tb) == "123", "партнёр видит их по порядку", names(tb))
        queue(tb, [{"url": MARK + "3", "title": "3", "ord": far + 1.5}])
        check(names(ta) == "132", "партнёр переставил", names(ta))
        queue(ta, [{"url": MARK + "3", "ord": far + 1.5}])
        check(names(ta) == "132", "пустое название прежнего не стирает", names(ta))

        r = row(1)
        check(bool(r) and r.get("planned") is True and r.get("ord") == far + 1, "приложение читает новые поля", r)
        code, d = call("GET", "/api/collections/watch_history/records?" + urllib.parse.urlencode(
            {"perPage": 100, "filter": f"group_id = '{group}' && planned = true"}), None, ta)
        got = [i["url"] for i in d.get("items", [])]
        check(code == 200 and MARK + "1" in got and all(i["planned"] for i in d["items"]), "запрос очереди из приложения", d)
        code, d = call("PATCH", f"/api/collections/watch_history/records/{r['id']}", {"ord": far + 9}, ta)
        check(code == 200 and names(tb) == "321", "приложение переставило, страница видит", names(tb))

        queue(ta, [{"url": MARK + "2", "drop": True}])
        check(names(tb) == "31" and row(2) is None, "убрали — строки нет", names(tb))
        queue(ta, [{"url": MARK + "3", "drop": True, "played": True}])
        check(names(tb) == "1" and (row(3) or {}).get("planned") is False, "включили — осталось в «Недавних»", row(3))
        call("PATCH", f"/api/collections/watch_history/records/{r['id']}", {"seconds": 600, "length": 3000}, ta)
        check(ours(tb)[0]["at"] == 600, "помнит, где остановились", ours(tb))
        queue(tb, [{"url": MARK + "1", "drop": True}])
        check(names(ta) == "" and (row(1) or {}).get("seconds") == 600, "начатый убрали — место остановки цело", row(1))
    finally:
        for n in (1, 2, 3):
            r = row(n)
            if r:
                call("DELETE", f"/api/collections/watch_history/records/{r['id']}", None, ta)
        check(not any(row(n) for n in (1, 2, 3)), "за собой убрано")
    print("ВСЁ ХОРОШО" if not bad else f"ЕСТЬ ПРОБЛЕМЫ: {bad}")
    sys.exit(bool(bad))


main()
