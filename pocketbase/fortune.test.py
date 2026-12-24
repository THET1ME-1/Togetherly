#!/usr/bin/env python3
"""Гадание на проде, тестовой парой (24.12.2026).

    python3 pocketbase/fortune.test.py

Пара и пароль — ~/keys/togetherly-test-pair.txt, оба аккаунта должны быть в
/opt/hotpath/fortune_list.json. Строки прогона остаются у тестовой пары.
"""
import json
import os
import re
import secrets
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
    tok, uid = {}, {}
    for who, mail in (("a", a_mail), ("b", b_mail)):
        st, r = api("/api/collections/users/auth-with-password", {"identity": mail, "password": pw})
        check(f"вход {who}", st == 200, str(r)[:120])
        tok[who], uid[who] = r.get("token"), (r.get("record") or {}).get("id")

    def go(who, **d):
        return api("/api/fortune", {"groupId": pair, "tz": 180, **d}, tok[who])

    st, r = api("/api/fortune", {"groupId": pair, "op": "state"})
    check("без входа — 401", st == 401, f"{st} {r}")
    st, r = go("a", op="state")
    check("состояние", st == 200 and r.get("on") is True and isinstance(r.get("items"), list), f"{st} {str(r)[:200]}")
    before = len(r.get("sky") or [])
    first = not any(s[3] == r.get("day") for s in r.get("sky") or [])
    st, r = api("/api/fortune", {"groupId": "r" + "0" * 14, "op": "state"}, tok["a"])
    check("чужая пара — 403", st == 403, f"{st} {r}")

    rid = "r" + secrets.token_hex(7)
    st, r = go("a", op="ask", id=rid, ask="  Проверка   связи? ", k="love", card={"id": "cat", "r": True},
               star={"ra": 60.5, "de": 20, "m": 3.2}, deck={"n": 1}, got=["cat"])
    it = r.get("item") or {}
    check("вопрос записан", st == 200 and it.get("ask") == "Проверка связи?" and it.get("s") == ["love"], f"{st} {r}")
    check("карта моя и вверх ногами", (it.get("c") or [{}])[0] == {"id": "cat", "w": uid["a"], "k": "love", "r": 1}, str(it.get("c")))
    check("первая за день звезда отмечена верно", (it.get("st") or [{}])[0].get("f") == (1 if first else 0), str(it.get("st")))
    st, r = go("a", op="ask", id=rid, ask="Другое", k="day", card={"id": "sun"}, star={})
    check("повтор того же номера — то же гадание", st == 200 and r.get("again") and r["item"]["ask"] == "Проверка связи?", f"{st} {r}")
    st, r = go("a", op="ask", id="r" + secrets.token_hex(7), ask="", k="rune", card={"id": "sun"}, star={})
    check("неизвестный камень — 400", st == 400, f"{st} {r}")

    st, r = go("a", op="card", id=rid, card={"id": "sun"})
    check("ответить самому себе нельзя", st == 400, f"{st} {r}")
    st, r = go("b", op="card", id=rid, card={"id": "sun"}, got=["sun"])
    check("второй вытянул карту", st == 200 and len(r["item"]["c"]) == 2 and r["item"]["c"][1]["w"] == uid["b"], f"{st} {r}")
    st, r = go("b", op="card", id=rid, card={"id": "moon"})
    check("вторую карту не подменить", st == 200 and r["item"]["c"][1]["id"] == "sun" and len(r["item"]["c"]) == 2, f"{st} {r}")
    st, r = go("a", op="stone", id=rid, k="wish", card={"id": "key"}, star={"ra": 1, "de": 2, "m": 3})
    check("ещё камень: карта и звезда рядом", st == 200 and r["item"]["s"] == ["love", "wish"] and len(r["item"]["st"]) == 2 and r["item"]["st"][1]["f"] == 0, f"{st} {r}")
    st, r = go("a", op="stone", id=rid, k="wish", card={"id": "key"}, star={})
    check("тот же камень дважды не ложится", st == 200 and r.get("again") and len(r["item"]["c"]) == 3, f"{st} {r}")
    st, r = go("b", op="mark", id=rid, mark=1, note="Сбылось в тесте")
    check("отметку ставит любой из пары", st == 200 and r["item"]["mark"] == 1 and r["item"]["note"] == "Сбылось в тесте", f"{st} {r}")
    st, r = go("b", op="mark", id=rid, photo="https://evil/x.jpg")
    check("чужая ссылка вместо фото — 400", st == 400, f"{st} {r}")
    st, r = go("a", op="set", back="b_koi.webp")
    check("рубашка общая", st == 200 and r.get("back") == "b_koi.webp", f"{st} {r}")
    st, r = go("a", op="set", table="ny")
    check("стол не затирает рубашку", st == 200 and r.get("back") == "b_koi.webp" and r.get("table") == "ny", f"{st} {r}")

    st, r = go("b", op="state")
    check("у второго всё то же", st == 200 and r["items"][0]["id"] == rid and r["items"][0]["mark"] == 1, f"{st} {str(r)[:200]}")
    check("на небе прибавилась строка", len(r["sky"]) == before + 1 and r["sky"][-1][0] == rid and len(r["sky"][-1][1]) == 2, str(r["sky"][-1:]))
    check("альбом общий", {"cat", "sun"} <= set((r.get("pair") or {}).get("got") or []), str(r.get("pair")))
    check("колода помнит", (r["pair"] or {}).get("deck") == {"n": 1}, str(r["pair"]))
    st, r = go("b", op="get", id=rid)
    check("гадание по номеру", st == 200 and r["item"]["id"] == rid, f"{st} {r}")
    st, r = go("a", op="state")
    check("партнёр уже видел гадание — его можно звать", r.get("can") is True, str(r.get("can")))
    st, r = go("a", op="call", id=rid)
    check("позвать партнёра", st == 200 and "pushed" in r and r.get("can") is not False, f"{st} {r}")
    go("a", op="set", back="", table="")
    print("ИТОГ:", "всё прошло" if ok else "ЕСТЬ ОШИБКИ")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
