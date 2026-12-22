#!/usr/bin/env python3
"""Корзина воспоминаний: удаление, показ, возврат и уборка по сроку.

Нужен пустой Postgres (НЕ прод) и asyncpg:
    docker run --rm -d --name trash-test -e POSTGRES_PASSWORD=x -p 127.0.0.1:55432:5432 postgres:17
    TEST_PG_DSN=postgres://postgres:x@127.0.0.1:55432/postgres python3 tools/test_memory_trash.py
"""
import argparse
import asyncio
import json
import os
import re
import sys
import tempfile

import asyncpg

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import memory_trash as t  # noqa: E402

fails = []


def check(name, ok, detail=""):
    print(("ОК   " if ok else "ПЛОХО") + f" {name} {'' if ok else detail}")
    if not ok:
        fails.append(name)


def hotpath_sql():
    src = open(os.path.join(HERE, "../hotpath/hotpath.py"), encoding="utf-8").read()
    return eval(re.search(r"СТЕРЕТЬ_ВОСПОМИНАНИЕ = (\(.*?\n\))", src, re.S).group(1))


async def main():
    dsn = os.environ["TEST_PG_DSN"]
    assert "127.0.0.1" in dsn or "localhost" in dsn, "только локальный Postgres"
    pg = await asyncpg.connect(dsn)
    await pg.execute("DROP TABLE IF EXISTS memories, memories_trash, groups, chat_messages")
    await pg.execute("""CREATE TABLE memories (id text PRIMARY KEY, author_avatar text NOT NULL DEFAULT '',
        author_name text NOT NULL DEFAULT '', author_uid text NOT NULL DEFAULT '', created_at text NOT NULL DEFAULT '',
        data jsonb, deleted boolean NOT NULL DEFAULT false, edited_at text NOT NULL DEFAULT '',
        group_id text NOT NULL DEFAULT '', is_pinned boolean NOT NULL DEFAULT false, type text NOT NULL DEFAULT '',
        updated text NOT NULL DEFAULT '', tz text NOT NULL DEFAULT '', added_at text NOT NULL DEFAULT '');
        CREATE TABLE groups (id text PRIMARY KEY, memories_count float8, updated text);
        CREATE TABLE chat_messages (group_id text, attachments jsonb, deleted boolean DEFAULT false)""")
    await pg.execute(open(os.path.join(HERE, "../hotpath/memories_trash.sql"), encoding="utf-8").read())
    await pg.execute("INSERT INTO groups VALUES ('g1', 3, '')")
    main_id, extra_id = "a" * 15, "b" * 15
    data = {"caption": "Тёплый «вечер»\n", "imageUrl": f"pb://media/{main_id}/1.webp",
            "imageUrls": [f"pb://media/{main_id}/1.webp", f"pb://media/{extra_id}/2.webp"]}
    for mid, author in (("m1", "u1"), ("m2", "u1"), ("m3", "u2")):
        await pg.execute("INSERT INTO memories (id, author_uid, group_id, data, type, updated) "
                         "VALUES ($1, $2, 'g1', $3::jsonb, 'photo', 'old')", mid, author, json.dumps(data))
    before = await pg.fetchrow("SELECT * FROM memories WHERE id = 'm1'")

    t.LITE = os.path.join(tempfile.mkdtemp(), "data.db")
    lite = t.lite_db()
    lite.executescript("""CREATE TABLE media (file TEXT, group_id TEXT, id TEXT PRIMARY KEY, kind TEXT, uid TEXT, src TEXT DEFAULT '');
        CREATE TABLE users (id TEXT PRIMARY KEY); INSERT INTO users VALUES ('u1'), ('u2');""")
    lite.execute("INSERT INTO media_trash VALUES (?, 'u1', 'g1', 'memories', '', '1.webp', 'u1', '2026-12-22T10:00:00')", (main_id,))
    lite.commit()

    sql = hotpath_sql()
    row = await pg.fetchrow(sql, "m1", ["g1"], "u2", "Dart/3.13")
    check("удаление вернуло запись целиком", row == before, row)
    check("записи больше нет", not await pg.fetchval("SELECT 1 FROM memories WHERE id = 'm1'"))
    tr = await pg.fetchrow("SELECT * FROM memories_trash")
    check("в корзине видно, кто удалил", tr["deleted_by"] == "u2" and tr["author_uid"] == "u1" and tr["client"] == "Dart/3.13")
    check("чужая пара не удаляется", await pg.fetchrow(sql, "m2", ["g2"], "u9", "") is None
          and await pg.fetchval("SELECT count(*) FROM memories_trash") == 1)

    args = argparse.Namespace(group="g1", author=None, id=None, commit=False)
    await t.show(pg, lite, args)
    await t.restore(pg, lite, args)
    check("проба ничего не вернула", not await pg.fetchval("SELECT 1 FROM memories WHERE id = 'm1'"))
    args.commit = True
    await t.restore(pg, lite, args)
    after = await pg.fetchrow("SELECT * FROM memories WHERE id = 'm1'")
    check("запись вернулась как была", after and {k: v for k, v in after.items() if k != "updated"}
          == {k: v for k, v in before.items() if k != "updated"}, after)
    check("updated сдвинут, телефоны догрузят", after and after["updated"] > "2026")
    check("счётчик вырос", await pg.fetchval("SELECT memories_count FROM groups") == 4)
    check("файл снова в media", lite.execute("SELECT file FROM media WHERE id = ?", (main_id,)).fetchone() == ("1.webp",))
    check("корзина пуста", await pg.fetchval("SELECT count(*) FROM memories_trash") == 0
          and not lite.execute("SELECT 1 FROM media_trash").fetchone())

    # Уборка: старое, свежее, от удалённого аккаунта и с отказом хранилища.
    for mid in ("m1", "m2", "m3"):
        await pg.fetchrow(sql, mid, ["g1"], "u1", "")
    await pg.execute("UPDATE memories_trash SET deleted_at = now() - interval '31 days' WHERE id = 'm1'")
    await pg.execute("UPDATE memories_trash SET author_uid = 'ushel' WHERE id = 'm3'")
    fresh = t.now_pb().replace(" ", "T")
    for i, uid, at in (("old", "u1", "2026-01-01T00:00:00"), ("fresh", "u1", fresh), ("left", "ushel", fresh),
                       ("stuck", "u1", "2026-01-01T00:00:00"), (main_id, "u1", "2026-01-01T00:00:00")):
        lite.execute("INSERT INTO media_trash VALUES (?, ?, 'g1', 'memories', '', 'f', 'u1', ?)", (i, uid, at))
    lite.commit()
    # Остатки альбома m1: лишнее фото, фото из чата и фото живой записи m4.
    chat_id, other_id = "c" * 15, "d" * 15
    await pg.execute("UPDATE memories_trash SET record = jsonb_set(record, '{data,imageUrls}', $1::jsonb) WHERE id = 'm1'",
                     json.dumps([f"pb://media/{i}/x.webp" for i in (main_id, extra_id, chat_id, other_id)]))
    await pg.execute("INSERT INTO chat_messages VALUES ('g1', $1::jsonb)", json.dumps({"items": [{"url": f"pb://media/{chat_id}/x.webp"}]}))
    await pg.execute("INSERT INTO memories (id, author_uid, group_id, data) VALUES ('m4', 'u1', 'g1', $1::jsonb)",
                     json.dumps({"imageUrl": f"pb://media/{other_id}/x.webp"}))
    lite.execute("DELETE FROM media WHERE id = ?", (main_id,))
    lite.executemany("INSERT INTO media (file, group_id, id, kind, uid) VALUES ('x.webp', 'g1', ?, 'memories', 'u1')",
                     [(extra_id,), (chat_id,), (other_id,)])
    lite.commit()
    removed = []
    t.remove_files = lambda rid: removed.append(rid) or rid != "stuck"
    await t.purge(pg, lite, argparse.Namespace(days=30, group=None, id=None, commit=False))
    check("проба уборки ничего не стёрла", not removed and await pg.fetchval("SELECT count(*) FROM memories_trash") == 3)
    await t.purge(pg, lite, argparse.Namespace(days=30, group=None, id=None, commit=True))
    left = {r[0] for r in await pg.fetch("SELECT id FROM memories_trash")}
    check("осталась только свежая запись", left == {"m2"}, left)
    check("стёрлось лишнее фото альбома и всё просроченное",
          sorted(removed) == sorted(["left", "old", "stuck", main_id, extra_id]), removed)
    left = {r[0] for r in lite.execute("SELECT id FROM media")}
    check("фото из чата и живой записи целы", left == {chat_id, other_id}, left)
    left = {r[0] for r in lite.execute("SELECT id FROM media_trash")}
    check("нестёртый файл ждёт следующей ночи", left == {"fresh", "stuck"}, left)
    await t.purge(pg, lite, argparse.Namespace(days=30, group="g1", id=["m2"], commit=True))
    check("по просьбе стирается сразу", await pg.fetchval("SELECT count(*) FROM memories_trash") == 0)
    await pg.close()
    print("ПРОВАЛОВ", len(fails))
    sys.exit(bool(fails))


if __name__ == "__main__":
    asyncio.run(main())
