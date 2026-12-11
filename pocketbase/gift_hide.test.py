#!/usr/bin/env python3
"""Живая проверка «убрать подарок с полки» (11.12.2026) тестовой парой.

А дарит Б подарок за ролик (бесплатный, три в сутки), Б убирает его с полки
и возвращает. Проверяется через публичный домен, то есть и hotpath (чтение
из SQLite), и правило PocketBase:
  - чужой подарок убрать нельзя;
  - скрытое видит только получатель, партнёр не видит ни в списке, ни по номеру;
  - скрытие меняет только отметку: неотвеченный подарок остаётся `sent`;
  - повтор запроса ничего не меняет;
  - «вернуть» показывает подарок партнёру снова.

Запуск с ноутбука: python3 pocketbase/gift_hide.test.py
Пароли — ~/keys/togetherly-test-pair.txt. Подарок остаётся у Б на полке.
"""
import json
import os
import re
import secrets
import string
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ.get("PB_BASE", "https://togetherly.day")
KEYS = os.path.expanduser("~/keys/togetherly-test-pair.txt")
OK, FAIL = [], []


def check(name, cond, detail=""):
    (OK if cond else FAIL).append(name)
    print(("  ✓ " if cond else "  ✗ ") + name + (f" — {detail}" if detail and not cond else ""))


def api(path, data=None, token=None, method=None):
    body = json.dumps(data).encode() if data is not None else None
    req = urllib.request.Request(BASE + path, data=body,
                                 method=method or ("POST" if body else "GET"))
    req.add_header("Content-Type", "application/json")
    req.add_header("User-Agent", "togetherly-live-test")
    if token:
        req.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            raw = r.read().decode()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {"raw": raw[:200]}


def login(email, password):
    code, res = api("/api/collections/users/auth-with-password",
                    {"identity": email, "password": password})
    if code != 200:
        sys.exit(f"не вошёл {email}: {code} {res}")
    return res["token"], res["record"]["id"]


def gifts(token, filt):
    q = urllib.parse.urlencode({"filter": filt, "perPage": 50, "sort": "-created"})
    code, res = api(f"/api/collections/gifts/records?{q}", token=token)
    return code, res.get("items", []), res.get("totalItems", -1)


def main():
    text = open(KEYS, encoding="utf-8").read()
    password = re.search(r"/ (\S+)\s+id", text).group(1)
    group = re.search(r"Пара: (\w+)", text).group(1)
    ta, ua = login("claude-test-231a@togetherly.day", password)
    tb, ub = login("claude-test-231b@togetherly.day", password)

    gift_id = "".join(secrets.choice(string.ascii_lowercase + string.digits) for _ in range(15))
    code, res = api("/api/gifts/send", {"giftId": gift_id, "groupId": group,
                                        "giftKey": "heart", "ad": True}, ta)
    if code != 200 or not res.get("ok"):
        sys.exit(f"подарок не ушёл: {code} {res}")
    print("подарок", gift_id)
    time.sleep(1)

    _, items, _ = gifts(tb, f'recipient_uid = "{ub}" && id = "{gift_id}"')
    check("получатель видит новый подарок", len(items) == 1 and items[0].get("hidden") is False,
          json.dumps(items)[:200])

    code, res = api("/api/gifts/hide", {"ids": gift_id, "hidden": True}, ta)
    check("даритель чужой подарок не убирает", code == 403, f"{code} {res}")

    code, res = api("/api/gifts/hide", {"ids": gift_id, "hidden": True}, tb)
    check("получатель убирает", code == 200 and res.get("changed") == 1, f"{code} {res}")
    code, res = api("/api/gifts/hide", {"ids": gift_id, "hidden": True}, tb)
    check("повтор ничего не меняет", code == 200 and res.get("changed") == 0, f"{code} {res}")

    _, items, _ = gifts(tb, f'recipient_uid = "{ub}" && id = "{gift_id}"')
    check("получатель видит своё скрытое",
          len(items) == 1 and items[0].get("hidden") is True, json.dumps(items)[:200])
    check("неотвеченный подарок остался неотвеченным (без возврата монет)",
          items and items[0].get("state") == "sent", json.dumps(items)[:200])
    q = urllib.parse.urlencode({"filter": f'group_id = "{group}" && recipient_uid = "{ub}" && '
                                          f'state = "sent" && hidden != true && id = "{gift_id}"'})
    _, res = api(f"/api/collections/gifts/records?{q}", token=tb)
    check("листом получения не всплывает", res.get("items") == [], json.dumps(res)[:200])

    _, items, _ = gifts(tb, f'recipient_uid = "{ub}" && hidden != true && id = "{gift_id}"')
    check("фильтр «не скрытые» его отсекает", items == [], json.dumps(items)[:200])

    _, items, _ = gifts(ta, f'group_id = "{group}" && id = "{gift_id}"')
    check("партнёр не видит в списке", items == [], json.dumps(items)[:200])
    code, _ = api(f"/api/collections/gifts/records/{gift_id}", token=ta)
    check("партнёр не открывает по номеру", code == 404, str(code))
    code, _ = api(f"/api/collections/gifts/records/{gift_id}", token=tb)
    check("получатель открывает по номеру", code == 200, str(code))

    code, res = api("/api/gifts/hide", {"ids": gift_id, "hidden": False}, tb)
    check("вернуть на полку", code == 200 and res.get("changed") == 1, f"{code} {res}")
    _, items, _ = gifts(ta, f'group_id = "{group}" && id = "{gift_id}"')
    check("партнёр видит снова", len(items) == 1, json.dumps(items)[:200])

    code, res = api("/api/gifts/hide", {"ids": "мусор,,", "hidden": True}, tb)
    check("мусор в номерах — 400", code == 400, f"{code} {res}")

    print(f"итог: {len(OK)} верно, {len(FAIL)} провалов" + (f" — {FAIL}" if FAIL else ""))
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
