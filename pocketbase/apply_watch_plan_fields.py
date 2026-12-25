# -*- coding: utf-8 -*-
"""Заводит в `watch_history` поля `planned`, `length` и `ord` (TOG-126): список
«Что посмотрим», длина фильма, по которой видно, досмотрели ли его, и место в
очереди.

Правила коллекции не меняются. Перед правкой схема пишется в
/opt/pb_backups. Идемпотентно. Выпущенные сборки полей не знают: положенное в
список у них видно в «Недавних».

Запуск с самого сервера (API суперюзера снаружи закрыт):
PB_URL=http://127.0.0.1:8090 PB_EMAIL=.. PB_PW=.. python3 apply_watch_plan_fields.py
"""
import json
import os
import sys
import time

from apply_gift_hidden_field import BACKUP_DIR, PB_EMAIL, PB_PW, api

COLLECTION = "watch_history"
FIELDS = ({"name": "planned", "type": "bool"}, {"name": "length", "type": "number"},
          {"name": "ord", "type": "number"})


def main():
    if not PB_EMAIL or not PB_PW:
        print("нужны PB_EMAIL и PB_PW")
        return 2
    token = api("POST", "/api/collections/_superusers/auth-with-password",
                body={"identity": PB_EMAIL, "password": PB_PW}).get("token", "")
    if not token:
        print("не вышло войти суперюзером")
        return 1

    col = api("GET", f"/api/collections/{COLLECTION}", token)
    backup = os.path.join(BACKUP_DIR, f"{COLLECTION}_collection.before-plan-{time.strftime('%Y%m%d-%H%M')}.json")
    with open(backup, "w", encoding="utf-8") as f:
        json.dump(col, f, ensure_ascii=False, indent=1)
    print("копия схемы:", backup)

    fields = col.get("fields") or []
    known = {f.get("name") for f in fields}
    new = [dict(f) for f in FIELDS if f["name"] not in known]
    if new:
        api("PATCH", f"/api/collections/{col['id']}", token, {"fields": fields + new})

    # Сверяем по факту: PATCH мог пройти, а поле не встать.
    names = {f.get("name") for f in api("GET", f"/api/collections/{COLLECTION}", token).get("fields") or []}
    ok = all(f["name"] in names for f in FIELDS) and known <= names
    print("проверено: поля на месте" if ok else "НЕ встало, смотри схему")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
