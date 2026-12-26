#!/usr/bin/env python3
"""Совместимость на проде, тестовой парой (27.12.2026): python3 pocketbase/duo.test.py
Строки прогона остаются у тестовой пары, дата рождения А возвращается."""
import importlib.util, os, re, secrets, sys

s = importlib.util.spec_from_file_location("f", os.path.join(os.path.dirname(os.path.abspath(__file__)), "fortune.test.py"))
f = importlib.util.module_from_spec(s); s.loader.exec_module(f)
check, api = f.check, f.api

keys = open(os.path.expanduser("~/keys/togetherly-test-pair.txt"), encoding="utf-8").read()
(am, pw), (bm, _) = re.findall(r"^[AB]: (\S+) / (\S+)", keys, re.M); pair = re.search(r"Пара: (\S+)", keys).group(1); tok, uid, rec = {}, {}, {}
for w, m in (("a", am), ("b", bm)):
    st, r = api("/api/collections/users/auth-with-password", {"identity": m, "password": pw}); check(f"вход {w}", st == 200, str(r)[:120]); tok[w], rec[w] = r.get("token"), r.get("record") or {}; uid[w] = rec[w].get("id")
go = lambda w, **d: api("/api/fortune", {"groupId": pair, "tz": 180, **d}, tok[w])
A, B = uid["a"], uid["b"]

go("a", op="here", at=0); go("b", op="here", at=0)
st, r = go("a", op="here"); check("за столом один", st == 200 and r.get("her") is False, f"{st} {r}")
st, r = go("b", op="here"); check("второй сел — первый виден", r.get("her") is True, r)
st, r = go("a", op="here"); check("первый видит второго", r.get("her") is True, r)
go("b", op="here", at=0); st, r = go("a", op="here"); check("ушёл — место пусто", r.get("her") is False, r)

st, r = go("a", op="duo"); check("состояние", st == 200 and set(r["dates"]) == {A, B} and isinstance(r["rounds"], list), f"{st} {str(r)[:200]}")
for k in {x["k"] for x in r["rounds"] if not x["done"]}:      # хвосты прошлых прогонов
    x = next(q for q in r["rounds"] if q["k"] == k and not q["done"])
    for w in "ab": go(w, op="duo_answer", id=x["id"], a=[A, A, A])
st, r = go("a", op="duo"); won = r["won"].get("moon", 0)
st, r = go("a", op="duo_date", who=A, date="2020-01-01"); check("дата «в этом году» — 400", st == 400, f"{st} {r}")
st, r = go("a", op="duo_date", who="r" + "0" * 14, date="2007-12-02"); check("чужому дату не вписать — 400", st == 400, f"{st} {r}")
was = rec["a"].get("birth_date") or ""
st, r = go("a", op="duo_date", who=A, date="2007-12-02"); check("своя дата — в профиль", st == 200 and r["dates"][A] == {"d": "2007-12-02", "own": 1}, f"{st} {str(r)[:200]}")
st, r = go("a", op="duo_date", who=B, date="2008-01-28"); check("дата партнёра вписана или своя важнее", st == 200 and r["dates"][B]["d"], f"{st} {str(r)[:200]}")

i, j = "r" + secrets.token_hex(7), "r" + secrets.token_hex(7)
st, r = go("a", op="duo_round", id=i, k="moon", q=[4, 1, 2]); check("раунд начат", st == 200 and r["round"]["id"] == i, f"{st} {r}")
st, r = go("b", op="duo_round", id=j, k="moon", q=[0, 3, 5]); check("второй попал в тот же раунд", r["round"]["id"] == i and r["round"]["q"] == [4, 1, 2], r)
st, r = go("a", op="duo_answer", id=i, a=[A, B, A]); check("мой ответ принят", st == 200 and r["round"]["a"] == {A: [A, B, A]} and not r["round"]["done"], f"{st} {r}")
st, r = go("b", op="duo"); x = next(q for q in r["rounds"] if q["id"] == i); check("⛔ ответ партнёра не подсмотреть", x["a"] == {} and x["in"] == [A], x)
st, r = go("a", op="duo_answer", id=i, a=[B, B, B]); check("переответить нельзя", r["round"]["a"][A] == [A, B, A], r)
st, r = go("b", op="duo_answer", id=i, a=["r" + "0" * 14, A, A]); check("назвать третьего — 400", st == 400, f"{st} {r}")
st, r = go("b", op="duo_answer", id=i, a=[A, A, A]); check("сошлись в двух, звёзды прибавились", r["round"]["done"] == 1 and len(r["round"]["a"]) == 2 and r["won"]["moon"] == min(3, won + 2), r)
st, r = go("a", op="duo_seen", id=i); check("сверка просмотрена", r["round"]["seen"] == 1, r)
st, r = go("b", op="duo"); x = next(q for q in r["rounds"] if q["id"] == i); check("у второго ещё не смотрена", x["seen"] == 0 and x["done"] == 1, x)
check("заданные вопросы помнятся", {1, 2, 4} <= set(r["used"]["moon"]), r["used"])
st, r = go("a", op="duo_call", id=i); check("позвать", st == 200 and "pushed" in r, f"{st} {r}")
st, r = go("a", op="duo_xxx", id=i); check("неизвестное дело — 400", st == 400, f"{st} {r}")
st, r = go("a", op="day_open"); check("карта дня открыта мной", st == 200 and A in r["who"] and r["day"], f"{st} {r}")
st, r = go("a", op="day_open"); check("второй раз не двоится", r["who"].count(A) == 1, r)
st, r = go("b", op="state"); check("второй видит, что я открыл", A in r["card"]["who"], r.get("card"))
st, r = go("a", op="state"); check("карты на месте", st == 200 and r.get("on") is True, st)
import json, urllib.request
q = urllib.request.Request(f.BASE + f"/api/collections/users/records/{A}", method="PATCH", data=json.dumps({"birth_date": was}).encode(), headers={"Content-Type": "application/json", "Authorization": tok["a"], "User-Agent": "togetherly-test"}); urllib.request.urlopen(q, timeout=30)
print("ИТОГ:", "всё прошло" if f.ok else "ЕСТЬ ОШИБКИ"); sys.exit(0 if f.ok else 1)
