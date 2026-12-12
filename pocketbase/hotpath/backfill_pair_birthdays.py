# -*- coding: utf-8 -*-
"""Дописать дни рождения из профилей в живые пары (12.12.2026, обращение 749).

С 15.08.2026 пары заводит hotpath в Postgres, хук birthdays.pb.js на создание
не срабатывал, и у 4350 человек в живых парах дня рождения в паре не было.
С этого дня hotpath дописывает их сам (`_дни_рождения_в_пару`), а этот проход
доливает прошлое. Пишет через /internal/group-write: событие уходит в канал
пары и зеркало обновляется, как при обычной правке.

    python3 backfill_pair_birthdays.py          показать, сколько дописать
    python3 backfill_pair_birthdays.py --apply  дописать
"""
import json
import sqlite3
import sys
import time
import urllib.request

PB_DB = "/opt/pocketbase/pb_data/data.db"
apply = "--apply" in sys.argv

db = sqlite3.connect(f"file:{PB_DB}?mode=ro", uri=True)
rows = db.execute(
    "SELECT g.id, g.member_birthdays, j.value, u.birth_date FROM groups g, json_each(g.members) j "
    "JOIN users u ON u.id = j.value "
    "WHERE (g.disbanded = 0 OR g.disbanded IS NULL) AND u.birth_date != ''").fetchall()

нужно = {}
for gid, карта, uid, дата in rows:
    try:
        карта = json.loads(карта) if карта else {}
    except ValueError:
        карта = {}
    if not isinstance(карта, dict):
        карта = {}
    iso = дата.strip().replace(" ", "T")
    # дописываем только пропущенные: сменённую дату правит хук на профиле
    if uid not in карта:
        нужно.setdefault(gid, {})[uid] = iso

print(f"пар: {len(нужно)}, дней рождения: {sum(len(v) for v in нужно.values())}")
if not apply:
    sys.exit(0)

ok = bad = 0
for i, (gid, набор) in enumerate(нужно.items()):
    тело = json.dumps({"group_id": gid, "map_set": {"member_birthdays": набор}}).encode()
    req = urllib.request.Request("http://127.0.0.1:8120/internal/group-write", data=тело,
                                 headers={"content-type": "application/json"}, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            ok += r.status == 200
    except Exception as e:
        bad += 1
        print("сбой", gid, e)
    if i % 200 == 0:
        print(i, "из", len(нужно))
    time.sleep(0.05)
print(f"готово: {ok}, сбоев: {bad}")
