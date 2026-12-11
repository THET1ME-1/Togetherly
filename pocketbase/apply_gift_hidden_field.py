# -*- coding: utf-8 -*-
"""Заводит в `gifts` поле `hidden` и прячет такие записи от всех, кроме
получателя (11.12.2026, «убрать подарок бывшего партнёра с полки»).

Ставит отметку маршрут `/api/gifts/hide` (pb_hooks/gift_hide.pb.js). Правило
чтения то же, что в hotpath (`sqlite_read._hide_from_others`): скрытую запись
видит только её получатель, ему она нужна для списка «Скрытые». Перед правкой
схема коллекции пишется в /opt/pb_backups. Идемпотентно.

Запуск с самого сервера (API суперюзера снаружи закрыт):
PB_URL=http://127.0.0.1:8090 PB_EMAIL=.. PB_PW=.. python3 apply_gift_hidden_field.py
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request

PB_URL = os.environ.get("PB_URL", "http://127.0.0.1:8090").rstrip("/")
PB_EMAIL = os.environ.get("PB_EMAIL", "")
PB_PW = os.environ.get("PB_PW", "")
BACKUP_DIR = os.environ.get("BACKUP_DIR", "/opt/pb_backups")

COLLECTION = "gifts"
FIELD = {"name": "hidden", "type": "bool"}
PAIR_RULE = '@request.auth.id != "" && @request.auth.group_ids.id ?= group_id'
HIDE_RULE = '(hidden = false || recipient_uid = @request.auth.id)'


def api(method, path, token=None, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(PB_URL + path, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read().decode()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        print(f"  !! {method} {path} → {e.code} {e.read().decode()[:300]}")
        raise


def with_hide(rule):
    """Правило пары плюс «скрытое — только получателю». Чужое правило не
    трогаем: если оно уже не то, что мы знаем, лучше остановиться."""
    rule = (rule or "").strip()
    if HIDE_RULE in rule:
        return rule
    if rule != PAIR_RULE:
        raise SystemExit(f"правило не то, что ожидалось: {rule!r}")
    return f"{PAIR_RULE} && {HIDE_RULE}"


def main():
    if not PB_EMAIL or not PB_PW:
        print("нужны PB_EMAIL и PB_PW")
        return 2

    auth = api("POST", "/api/collections/_superusers/auth-with-password",
               body={"identity": PB_EMAIL, "password": PB_PW})
    token = auth.get("token", "")
    if not token:
        print("не вышло войти суперюзером")
        return 1

    col = api("GET", f"/api/collections/{COLLECTION}", token)
    stamp = time.strftime("%Y%m%d-%H%M")
    backup = os.path.join(BACKUP_DIR, f"gifts_collection.before-hidden-{stamp}.json")
    with open(backup, "w", encoding="utf-8") as f:
        json.dump(col, f, ensure_ascii=False, indent=1)
    print("копия схемы:", backup)

    fields = col.get("fields") or []
    if not any(f.get("name") == FIELD["name"] for f in fields):
        fields.append(dict(FIELD))
        print("добавляю поле hidden")
    patch = {
        "fields": fields,
        "listRule": with_hide(col.get("listRule")),
        "viewRule": with_hide(col.get("viewRule")),
    }
    api("PATCH", f"/api/collections/{col['id']}", token, patch)

    # Сверяем по факту: PATCH мог пройти, а поле или правило не встать.
    again = api("GET", f"/api/collections/{COLLECTION}", token)
    ok = (any(f.get("name") == "hidden" for f in again.get("fields") or [])
          and HIDE_RULE in (again.get("listRule") or "")
          and HIDE_RULE in (again.get("viewRule") or ""))
    print("проверено: поле и правила на месте" if ok else "НЕ встало, смотри схему")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
