#!/usr/bin/env bash
# Ночная копия баз в другую страну и к другому провайдеру (08.12.2026).
#
# Живёт на VPS как /opt/offsite_backup.sh, крон 50 4 * * * — после
# /opt/pb_backup.sh (4:30). До этого обе базы жили только на самом сервере:
# копия PocketBase лежала рядом с базой, Postgres (чат, воспоминания,
# настроения, рисунки — 49 ГБ) не копировался вовсе. Смерть сервера уносила всё.
#
# Куда: бакет Hetzner `hz:togetherly` (Хельсинки), папка `_backups/`.
#   _backups/pb/pb-<время>.db.gpg   — готовая ночная копия PocketBase как есть
#   _backups/pg/pg-<время>.dump.gpg — pg_dump -Fc базы hotpath
# Обе зашифрованы на ПУБЛИЧНЫЙ ключ backup@togetherly.local: секретной части
# нет ни на сервере, ни в бакете. Вскрыть — только с ноутбука:
#   gpg --import ~/keys/togetherly-backup-SECRET.asc
#   rclone cat hz:togetherly/_backups/pg/<файл> | gpg --decrypt > pg.dump
#   pg_restore --list pg.dump | head
#
# Postgres идёт потоком pg_dump → gpg → rclone rcat: на диске сервера не
# появляется ни одного байта выгрузки. Приоритет низкий (nice, ionice), чтобы
# ночные пользователи не заметили.
#
# Хранится 7 последних копий каждой базы: старше 8 суток удаляются, но
# только если свежая копия этой ночи легла целиком.
set -euo pipefail

REMOTE=hz:togetherly/_backups
RECIPIENT=backup@togetherly.local
KEEP_DAYS=8
LOG_TAG=offsite_backup
STAMP=$(date +%Y%m%d-%H%M)

exec 9>/tmp/offsite_backup.lock
flock -n 9 || { logger -t $LOG_TAG "уже идёт — пропуск"; exit 0; }

say() { echo "$(date '+%F %T') $*"; logger -t $LOG_TAG "$*"; }

# Большие потоки неизвестного размера: часть 64 МБ даёт до 640 ГБ на файл.
RCLONE_OPTS=(--s3-chunk-size 64M --s3-upload-concurrency 4 --disable-http2 --retries 5 --low-level-retries 20)

ok_pb=0
ok_pg=0

# 1. PocketBase — свежайшая ночная копия, если она этой ночи.
PB=$(ls -1t /opt/pb_backups/pb-*.db.gpg 2>/dev/null | head -1 || true)
if [ -n "$PB" ] && [ "$(find "$PB" -mmin -180 | wc -l)" = 1 ]; then
  if nice -n 10 rclone copyto "$PB" "$REMOTE/pb/$(basename "$PB")" "${RCLONE_OPTS[@]}"; then
    LOCAL=$(stat -c %s "$PB")
    REMOTE_SIZE=$(rclone size "$REMOTE/pb/$(basename "$PB")" --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["bytes"])')
    if [ "$LOCAL" = "$REMOTE_SIZE" ]; then
      ok_pb=1
      say "PocketBase: $(basename "$PB") ($LOCAL байт) в бакете"
    else
      say "ОШИБКА PocketBase: размер в бакете $REMOTE_SIZE, локально $LOCAL"
    fi
  else
    say "ОШИБКА PocketBase: rclone не залил $(basename "$PB")"
  fi
else
  say "ОШИБКА PocketBase: свежей ночной копии нет (pb_backup.sh не отработал?)"
fi

# 2. Postgres — потоком, без файла на диске.
# База hotpath живёт в контейнере supabase-db (Postgres 17.6), а pg_dump на
# самом сервере 14-й и с 17-м отказывается работать. Выгружаем pg_dump самого
# контейнера; пароль идёт переменной окружения, а не строкой в списке процессов.
DSN=$(grep '^HOTPATH_PG_DSN=' /opt/hotpath/env | cut -d= -f2-)
eval "$(python3 - "$DSN" <<'PY'
import sys, shlex
from urllib.parse import urlparse, unquote
u = urlparse(sys.argv[1])
print(f"PG_USER={shlex.quote(unquote(u.username))}")
print(f"PG_PASS={shlex.quote(unquote(u.password or ''))}")
print(f"PG_DB={shlex.quote(u.path.lstrip('/'))}")
PY
)"
PG_NAME="pg-$STAMP.dump.gpg"
START=$(date +%s)
if nice -n 19 ionice -c3 docker exec -e PGPASSWORD="$PG_PASS" supabase-db \
    pg_dump --format=custom --compress=6 --no-owner -h 127.0.0.1 -U "$PG_USER" -d "$PG_DB" \
    | nice -n 19 gpg --batch --yes --trust-model always --compress-algo none \
        --encrypt --recipient "$RECIPIENT" \
    | nice -n 10 rclone rcat "$REMOTE/pg/$PG_NAME" "${RCLONE_OPTS[@]}"; then
  BYTES=$(rclone size "$REMOTE/pg/$PG_NAME" --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["bytes"])')
  # Пустая или крошечная выгрузка — признак сбоя, а не успеха.
  if [ "${BYTES:-0}" -gt 100000000 ]; then
    ok_pg=1
    say "Postgres: $PG_NAME ($BYTES байт) за $(( $(date +%s) - START )) с"
  else
    say "ОШИБКА Postgres: в бакете всего ${BYTES:-0} байт"
  fi
else
  say "ОШИБКА Postgres: выгрузка оборвалась"
  rclone deletefile "$REMOTE/pg/$PG_NAME" 2>/dev/null || true
fi

# 3. Старые копии — только при свежей целой этой ночи.
[ $ok_pb = 1 ] && rclone delete "$REMOTE/pb" --min-age ${KEEP_DAYS}d --include 'pb-*.db.gpg' || true
[ $ok_pg = 1 ] && rclone delete "$REMOTE/pg" --min-age ${KEEP_DAYS}d --include 'pg-*.dump.gpg' || true

# Отметка для проверки снаружи: время последней удачной копии каждой базы.
[ $ok_pb = 1 ] && date +%s > /opt/pb_backups/.offsite_pb_ok
[ $ok_pg = 1 ] && date +%s > /opt/pb_backups/.offsite_pg_ok

if [ $ok_pb = 1 ] && [ $ok_pg = 1 ]; then
  say "готово"
else
  exit 1
fi
