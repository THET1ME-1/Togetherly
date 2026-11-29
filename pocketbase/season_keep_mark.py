# Отметка «заходил в приложение в сезон» в профиле (`users.season_keep`,
# строка через запятую). По ней после сезона остаются сезонная тема и заставка
# (`lib/models/season_marks.dart`). Владелец 29.11.2026: новогодние тема и
# заставка остаются у тех, кто заходил в приложение в декабре.
#
#   python3 season_keep_mark.py field                       завести поле (один раз)
#   python3 season_keep_mark.py mark ny2026 --from 2026-12-01 --until 2027-01-01 [--dry-run]
#
# Кто заходил: любой из следов за окно [from, until) по UTC — отметка «в сети»
# (`user_presence.seen_at`, её пишут все сборки), события аналитики
# (`/opt/app_stats/stats.db`, человек по хешу с солью), сообщения в чате,
# «Скучаю», отметки настроения. Будущее время с кривых часов телефона
# отбрасывается (не позже «сейчас + 10 минут»).
#
# Пишет прямо в SQLite PocketBase пачками: правило хука и время `updated` не
# нужны, а сто тысяч запросов через API шли бы долго. Повтор ничего не портит:
# у кого отметка уже стоит, тот не трогается. На VPS лежит рядом с
# upload_badges.py (/opt/pocketbase/tools), крон раз в час весь декабрь.
import argparse
import datetime as dt
import hashlib
import json
import sqlite3
import subprocess
import sys
import time
import urllib.request

from upload_badges import PB, drop_superuser, superuser_token

DB = "/opt/pocketbase/pb_data/data.db"
STATS = "/opt/app_stats/stats.db"
SALT = "/opt/app_stats/.salt"
FIELD = {"name": "season_keep", "type": "text", "max": 400}


def add_field() -> None:
    email, token = superuser_token()
    try:
        req = urllib.request.Request(f"{PB}/api/collections/users", headers={"Authorization": token})
        with urllib.request.urlopen(req) as r:
            col = json.load(r)
        fields = col.get("fields") or []
        if any(f.get("name") == FIELD["name"] for f in fields):
            print("поле season_keep уже есть")
            return
        body = json.dumps({"fields": fields + [FIELD]}).encode()
        req = urllib.request.Request(f"{PB}/api/collections/users", data=body, method="PATCH",
                                     headers={"Authorization": token, "Content-Type": "application/json"})
        with urllib.request.urlopen(req) as r:
            json.load(r)
        print("поле season_keep заведено")
    finally:
        drop_superuser(email)


def pg(sql: str) -> list[str]:
    out = subprocess.run(["docker", "exec", "-i", "supabase-db", "psql", "-U", "postgres", "-d", "togetherly", "-At"],
                         input=sql, capture_output=True, text=True, check=True).stdout
    return [line.strip() for line in out.splitlines() if line.strip()]


def visitors(start: dt.datetime, end: dt.datetime) -> set[str]:
    now_cap = min(end, dt.datetime.now(dt.timezone.utc) + dt.timedelta(minutes=10))
    a_ms, b_ms = int(start.timestamp() * 1000), int(now_cap.timestamp() * 1000)
    a_iso, b_iso = start.isoformat(), now_cap.isoformat()
    uids = set(pg(f"""
        select user_uid from user_presence where seen_at >= {a_ms} and seen_at < {b_ms}
        union select user_uid from chat_messages where ts >= {a_ms} and ts < {b_ms}
        union select user_uid from miss_you_events where created >= '{a_iso}' and created < '{b_iso}'
        union select user_uid from mood_entries where timestamp >= '{start.date().isoformat()}' and timestamp < '{now_cap.date().isoformat()}T23:59:59';
    """))
    # аналитика: хеш человека — sha256(соль + uid)[:16], как в stats_collector.py
    salt = open(SALT, "rb").read().strip()
    st = sqlite3.connect(f"file:{STATS}?mode=ro", uri=True)
    hashes = {h for (h,) in st.execute("select distinct uid_hash from events where ts >= ? and ts < ?",
                                       (int(start.timestamp()), int(now_cap.timestamp())))}
    st.close()
    if hashes:
        db = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
        for (uid,) in db.execute("select id from users"):
            if hashlib.sha256(salt + uid.encode()).hexdigest()[:16] in hashes:
                uids.add(uid)
        db.close()
    return {u for u in uids if u}


def mark(key: str, start: dt.datetime, end: dt.datetime, dry: bool) -> None:
    t0 = time.time()
    seen = visitors(start, end)
    db = sqlite3.connect(DB, timeout=30)
    db.execute("pragma busy_timeout = 30000")
    have = {uid: (keep or "") for uid, keep in db.execute("select id, coalesce(season_keep, '') from users")}
    todo = [uid for uid in seen if uid in have and key not in have[uid].split(",")]
    print(f"{key}: заходили {len(seen)}, в users {sum(1 for u in seen if u in have)}, новых отметок {len(todo)}"
          f"{' (пробный прогон)' if dry else ''}")
    if not dry:
        for i in range(0, len(todo), 500):
            batch = todo[i:i + 500]
            with db:
                db.executemany("update users set season_keep = ? where id = ?",
                               [(",".join(x for x in [have[u], key] if x), u) for u in batch])
    db.close()
    print(f"готово за {time.time() - t0:.1f} с")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("what", choices=("field", "mark"))
    ap.add_argument("key", nargs="?", help="отметка: ny2026")
    ap.add_argument("--from", dest="start", help="начало окна, ГГГГ-ММ-ДД (UTC)")
    ap.add_argument("--until", help="конец окна, не включая, ГГГГ-ММ-ДД (UTC)")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    if a.what == "field":
        add_field()
        return
    if not (a.key and a.start and a.until):
        sys.exit("нужны отметка, --from и --until")
    utc = dt.timezone.utc
    start = dt.datetime.fromisoformat(a.start).replace(tzinfo=utc)
    end = dt.datetime.fromisoformat(a.until).replace(tzinfo=utc)
    mark(a.key, start, end, a.dry_run)


if __name__ == "__main__":
    main()
