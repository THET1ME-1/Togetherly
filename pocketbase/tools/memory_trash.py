#!/usr/bin/env python3
"""Корзина воспоминаний: посмотреть, кто удалил, вернуть, стереть старое.

Удалённое в приложении воспоминание 30 дней лежит на сервере: запись — в
`memories_trash` (Postgres, пишет hotpath), строка файла — в `media_trash`
(SQLite PocketBase, пишет хук media_guard), сам файл остаётся в бакете.
Повод — обращение 789 (22.12.2026): 39 записей пропали, фото вернуть было
нечем. Срок назван в политике конфиденциальности, менять их вместе.

    memory_trash.py show    --group ID [--author UID]
    memory_trash.py restore --group ID [--author UID] [--id ID ...] [--commit]
    memory_trash.py purge   [--days 30] [--commit]      крон, раз в сутки
    memory_trash.py purge   --group ID [--id ID ...] --commit   сразу, по просьбе человека

Из альбома приложение стирает только первое фото, прочие оставались в бакете
навсегда. Уборка забирает и их, если файл не держит чат или другая запись.

Без --commit ничего не меняет. Тексты и фото не печатает.
Запуск: /opt/hotpath/venv/bin/python, адрес базы — в /opt/hotpath/env.
"""
import argparse
import asyncio
import json
import os
import re
import sqlite3
import subprocess
import sys
import time

import asyncpg

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[1:1] = ["/opt/hotpath", os.path.join(HERE, "../hotpath")]
from chat_attachments import ФАЙЛЫ_В_ВОСПОМИНАНИЯХ, ФАЙЛ_В_ЧАТЕ  # noqa: E402

LITE = os.environ.get("PB_SQLITE", "/opt/pocketbase/pb_data/data.db")
ENV = "/opt/hotpath/env"
BUCKET = os.environ.get("TRASH_BUCKET", "hz:togetherly/pbc_2708086759")
RCLONE = "/usr/local/bin/rclone"
DAYS = 30
REF = re.compile(r"pb://media/([a-z0-9]{15})/")

CREATE_LITE = (
    "CREATE TABLE IF NOT EXISTS media_trash (id TEXT PRIMARY KEY NOT NULL, uid TEXT NOT NULL, "
    "group_id TEXT NOT NULL, kind TEXT NOT NULL, src TEXT NOT NULL, file TEXT NOT NULL, "
    "deleted_by TEXT NOT NULL, deleted_at TEXT NOT NULL)"
)
RESTORE_MEMORY = (
    "INSERT INTO memories SELECT (jsonb_populate_record(NULL::memories, "
    "record || jsonb_build_object('updated', $3::text, 'deleted', false))).* "
    "FROM memories_trash WHERE id = $1 AND deleted_at = $2 ON CONFLICT (id) DO NOTHING RETURNING id"
)


def dsn():
    if os.environ.get("HOTPATH_PG_DSN"):
        return os.environ["HOTPATH_PG_DSN"]
    for line in open(ENV, encoding="utf-8"):
        if line.startswith("HOTPATH_PG_DSN="):
            return line.split("=", 1)[1].strip().strip("'\"")
    raise SystemExit("нет HOTPATH_PG_DSN")


def lite_db():
    db = sqlite3.connect(LITE, timeout=30)
    db.execute(CREATE_LITE)
    db.commit()
    return db


def now_pb():
    t = time.time()
    return time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(t)) + f".{int(t * 1000) % 1000:03d}Z"


def remove_files(rid):
    """Стереть папку записи в бакете. False — не вышло, повторим завтра."""
    res = subprocess.run([RCLONE, "delete", f"{BUCKET}/{rid}", "--retries", "3"],
                         capture_output=True, text=True, timeout=180)
    return res.returncode == 0 or "not found" in res.stderr.lower()


async def rows_of(pg, a):
    sql = "SELECT id, author_uid, deleted_by, deleted_at, client, record FROM memories_trash WHERE group_id = $1"
    args = [a.group]
    if a.author:
        args.append(a.author)
        sql += f" AND author_uid = ${len(args)}"
    if getattr(a, "id", None):
        args.append(a.id)
        sql += f" AND id = ANY(${len(args)}::text[])"
    return await pg.fetch(sql + " ORDER BY deleted_at", *args)


async def show(pg, lite, a):
    rows = await rows_of(pg, a)
    for r in rows:
        refs = set(REF.findall(json.dumps(json.loads(r["record"]).get("data"))))
        kept = sum(bool(lite.execute("SELECT 1 FROM media_trash WHERE id = ?", (i,)).fetchone()) for i in refs)
        who = "сам автор" if r["deleted_by"] == r["author_uid"] else "партнёр " + r["deleted_by"]
        print(f"{r['deleted_at']:%Y-%m-%d %H:%M:%S}  {r['id']}  удалил {who}  файлов в корзине {kept}  {r['client'][:40]}")
    print("всего", len(rows))


async def restore(pg, lite, a):
    rows = await rows_of(pg, a)
    print("вернуть записей:", len(rows), "" if a.commit else "(проба, без --commit)")
    if not a.commit:
        return
    done = files = 0
    for r in rows:
        refs = set(REF.findall(json.dumps(json.loads(r["record"]).get("data"))))
        for i in refs:
            files += lite.execute(
                "INSERT OR IGNORE INTO media (id, uid, group_id, kind, src, file) "
                "SELECT id, uid, group_id, kind, src, file FROM media_trash WHERE id = ?", (i,)).rowcount
            lite.execute("DELETE FROM media_trash WHERE id = ?", (i,))
        lite.commit()
        async with pg.transaction():
            if await pg.fetchval(RESTORE_MEMORY, r["id"], r["deleted_at"], now_pb()):
                done += 1
                await pg.execute("UPDATE groups SET memories_count = COALESCE(memories_count, 0) + 1, "
                                 "updated = $2 WHERE id = $1", a.group, now_pb())
            await pg.execute("DELETE FROM memories_trash WHERE id = $1 AND deleted_at = $2",
                             r["id"], r["deleted_at"])
    print("вернулось записей", done, "файлов", files)


async def album_leftovers(pg, lite, rows):
    """Файлы удалённых записей, которые ещё лежат в media и никому не нужны."""
    out = []
    for r in rows:
        for i in set(REF.findall(json.dumps(json.loads(r["record"]).get("data")))):
            own = lite.execute("SELECT 1 FROM media WHERE id = ? AND kind IN ('memories', 'memory')", (i,)).fetchone()
            if not own or i in out:
                continue
            if await pg.fetch(ФАЙЛЫ_В_ВОСПОМИНАНИЯХ, r["group_id"], [i]):
                continue
            if await pg.fetchval(ФАЙЛ_В_ЧАТЕ, r["group_id"], i):
                continue
            out.append(i)
    return out


async def purge(pg, lite, a):
    if a.group:
        rows = await pg.fetch(
            "SELECT id, group_id, deleted_at, record FROM memories_trash "
            "WHERE group_id = $1 AND ($2::text[] IS NULL OR id = ANY($2))", a.group, a.id or None)
        refs = {i for r in rows for i in REF.findall(json.dumps(json.loads(r["record"]).get("data")))}
        ids = [i for i in refs if lite.execute("SELECT 1 FROM media_trash WHERE id = ?", (i,)).fetchone()]
    else:
        edge = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(time.time() - a.days * 86400))
        # Аккаунт удалён — его корзина не ждёт срока.
        ids = [r[0] for r in lite.execute(
            "SELECT id FROM media_trash WHERE deleted_at < ? OR NOT EXISTS "
            "(SELECT 1 FROM users u WHERE u.id = media_trash.uid)", (edge,))]
        authors = [r[0] for r in await pg.fetch("SELECT DISTINCT author_uid FROM memories_trash")]
        gone = [u for u in authors if not lite.execute("SELECT 1 FROM users WHERE id = ?", (u,)).fetchone()]
        rows = await pg.fetch(
            "SELECT id, group_id, deleted_at, record FROM memories_trash "
            "WHERE deleted_at < now() - make_interval(days => $1) OR author_uid = ANY($2::text[])", a.days, gone)
    extra = await album_leftovers(pg, lite, rows)
    print(time.strftime("%F %T"), "к удалению записей", len(rows), "файлов", len(ids), "остатков альбомов", len(extra),
          "" if a.commit else "(проба)")
    if not a.commit:
        return
    # Остаток альбома уходит через ту же корзину: не стёрся файл — повторим
    # следующей ночью, строка не потеряется.
    for i in extra:
        lite.execute(
            "INSERT OR REPLACE INTO media_trash (id, uid, group_id, kind, src, file, deleted_by, deleted_at) "
            "SELECT id, uid, group_id, kind, src, file, 'purge', '2000-01-01' FROM media WHERE id = ?", (i,))
        lite.execute("DELETE FROM media WHERE id = ?", (i,))
    lite.commit()
    failed = 0
    for i in ids + extra:
        # Файл вернули руками — строка в корзине лишняя, сам файл живой.
        alive = lite.execute("SELECT 1 FROM media WHERE id = ?", (i,)).fetchone()
        if not alive and not remove_files(i):
            failed += 1
            continue
        lite.execute("DELETE FROM media_trash WHERE id = ?", (i,))
        lite.commit()
    for r in rows:
        await pg.execute("DELETE FROM memories_trash WHERE id = $1 AND deleted_at = $2", r["id"], r["deleted_at"])
    if failed:
        print("не стёрлись файлы:", failed)


async def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    for name in ("show", "restore"):
        s = sub.add_parser(name)
        s.add_argument("--group", required=True)
        s.add_argument("--author")
        s.add_argument("--id", nargs="*")
        s.add_argument("--commit", action="store_true")
    s = sub.add_parser("purge")
    s.add_argument("--days", type=int, default=DAYS)
    s.add_argument("--group")
    s.add_argument("--id", nargs="*")
    s.add_argument("--commit", action="store_true")
    a = p.parse_args()
    lite = lite_db()
    pg = await asyncpg.connect(dsn())
    try:
        await {"show": show, "restore": restore, "purge": purge}[a.cmd](pg, lite, a)
    finally:
        await pg.close()
        lite.close()


if __name__ == "__main__":
    asyncio.run(main())
