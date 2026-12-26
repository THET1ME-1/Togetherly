#!/usr/bin/env python3
"""Живая проверка паузы счёта отношений (26.12.2026) тестовой парой.

  - пауза, поставленная одним, видна второму;
  - сборка до пауз правит таймер без поля `pauses` — пауза остаётся;
  - свежая сборка шлёт пустой список — пауза снята.

Запуск с ноутбука: python3 pocketbase/counter_pause.test.py
Таймеры пары возвращаются как были. Пароли — ~/keys/togetherly-test-pair.txt.
"""
import copy
import importlib.util
import os
import re

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("gift_hide_test", os.path.join(here, "gift_hide.test.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
api, login, check = base.api, base.login, base.check

text = open(base.KEYS, encoding="utf-8").read()
password = re.search(r"/ (\S+)\s+id", text).group(1)
group = re.search(r"Пара: (\w+)", text).group(1)
ta, _ = login("claude-test-231a@togetherly.day", password)
tb, _ = login("claude-test-231b@togetherly.day", password)
path = f"/api/collections/groups/records/{group}"


def timers(token):
    return api(path, token=token)[1].get("timers") or []


def system(items):
    return next((t for t in items if t.get("isSystem")), None)


def save(token, items):
    return api(path, {"timers": items}, token, "PATCH")[0]


before = timers(ta)
if system(before) is None:
    before = before + [{"id": "system", "title": "Тест", "startDate": "2026-05-27T00:00:00.000",
                        "isDefault": not before, "emoji": "favorite", "isSystem": True, "isCountdown": False}]
try:
    pause = [{"from": "2026-12-26"}]
    items = copy.deepcopy(before)
    system(items)["pauses"] = pause
    check("пауза сохранилась", save(ta, items) == 200)
    check("второй её видит", system(timers(tb)).get("pauses") == pause)

    old = copy.deepcopy(before)
    system(old).pop("pauses", None)
    system(old)["title"] = "Правка старой сборки"
    check("правка старой сборки принята", save(tb, old) == 200)
    now = system(timers(ta))
    check("пауза цела, правка на месте",
          now.get("pauses") == pause and now["title"] == "Правка старой сборки", str(now))

    off = copy.deepcopy(before)
    system(off)["pauses"] = []
    check("снятие паузы принято", save(tb, off) == 200 and system(timers(ta)).get("pauses") == [])
finally:
    system(before).setdefault("pauses", [])
    save(ta, before)
print(f"{len(base.OK)} прошло, {len(base.FAIL)} нет")
raise SystemExit(1 if base.FAIL else 0)
