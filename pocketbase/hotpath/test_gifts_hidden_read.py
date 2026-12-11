#!/usr/bin/env python3
"""Подарки, убранные с полки (11.12.2026, письмо Nesso).

Человек убирает из профиля подарки бывшего партнёра. Запись остаётся в базе
(статистика пары и повтор отправки держатся за неё), но с `hidden = true`
её видит только сам получатель: ему нужен список «Скрытые», чтобы вернуть.
Партнёр на любой сборке скрытого не получает.

    python3 test_gifts_hidden_read.py
"""

import json
import sqlite3

from sqlite_read import build_get, build_list, load_fields

провалы = []


def проверить(имя, ok, подробно=""):
    print(("ОК   " if ok else "ПЛОХО") + f" {имя} {'' if ok else подробно}")
    if not ok:
        провалы.append(имя)


db = sqlite3.connect(":memory:")
db.execute("CREATE TABLE _collections (id TEXT, name TEXT, fields TEXT)")
db.execute("INSERT INTO _collections VALUES (?, ?, ?)", ("pbc_1", "gifts", json.dumps([
    {"name": "id", "type": "text"}, {"name": "group_id", "type": "text"},
    {"name": "recipient_uid", "type": "text"}, {"name": "hidden", "type": "bool"},
    {"name": "created", "type": "autodate"},
])))
db.execute("CREATE TABLE gifts (id TEXT, group_id TEXT, recipient_uid TEXT, hidden BOOLEAN, "
           "created TEXT)")
db.executemany("INSERT INTO gifts VALUES (?,?,?,?,?)", [
    ("g1", "pairA", "me", 0, "2026-12-01 10:00:00.000Z"),
    ("g2", "pairA", "me", 1, "2026-12-02 10:00:00.000Z"),
    ("g3", "pairA", "partner", 1, "2026-12-03 10:00:00.000Z"),
    ("g4", "pairA", "me", None, "2026-12-04 10:00:00.000Z"),
])
_, fields = load_fields(db, "gifts")


def список(uid, conds=()):
    sql, args, count_sql, count_args = build_list(
        "gifts", fields, list(conds), frozenset({"pairA"}), "created", 1, 30,
        sortable={"created"}, scope="group", uid=uid)
    got = [r[0] for r in db.execute(sql, args).fetchall()]
    total = db.execute(count_sql, count_args).fetchone()[0]
    return got, total


got, total = список("me")
проверить("получатель видит и свои скрытые", got == ["g1", "g2", "g4"] and total == 3,
          f"{got} {total}")
got, total = список("partner")
проверить("партнёр не видит чужое скрытое", got == ["g1", "g3", "g4"] and total == 3,
          f"{got} {total}")
got, _ = список("")
проверить("без входа скрытого нет", got == ["g1", "g4"], str(got))
got, _ = список("me", [("hidden", "<>", True)])
проверить("фильтр «не скрытые» работает", got == ["g1", "g4"], str(got))


def одна(uid, rid):
    sql, args = build_get("gifts", fields, rid, frozenset({"pairA"}), "group", uid)
    row = db.execute(sql, args).fetchone()
    return row[0] if row else None


проверить("получатель открывает скрытое по номеру", одна("me", "g2") == "g2")
проверить("партнёр не открывает скрытое по номеру", одна("partner", "g2") is None)
проверить("открытое видно всем в паре", одна("partner", "g1") == "g1")

# Коллекция без поля `hidden` (до заведения поля на сервере) читается как раньше.
db.execute("CREATE TABLE old (id TEXT, group_id TEXT, recipient_uid TEXT)")
db.execute("INSERT INTO old VALUES ('o1', 'pairA', 'me')")
sql, args, _, _ = build_list("old", {"id": ("text", False), "group_id": ("text", False),
                                     "recipient_uid": ("text", False)},
                             [], frozenset({"pairA"}), "", 1, 30, sortable=set(),
                             scope="group", uid="partner")
проверить("без поля hidden ничего не прячется",
          [r[0] for r in db.execute(sql, args).fetchall()] == ["o1"])

print(f"итог: провалов {len(провалы)}" + (f" — {провалы}" if провалы else ""))
raise SystemExit(1 if провалы else 0)
