# -*- coding: utf-8 -*-
"""Заводит в `tree_toys` поле `size` — размер игрушки на ёлке (01.12.2026).

Владелец: «сделаешь функцию изменения размера ёлочных игрушек на ёлке,
удобно». Число от 0,7 до 1,6 шагом 0,05, пишет только сервер
(`/api/tree/resize` в `tree.pb.js`, правила записи коллекции закрыты).
У старых записей поле 0 — приложение читает его как обычный размер (1).

Копия коллекции до правки ложится рядом: /opt/pb_backups/tree_toys_collection.before-size-<время>.json.
Идемпотентно. Запуск на сервере:
    PB_URL=http://127.0.0.1:8090 PB_EMAIL=.. PB_PW=.. python3 apply_tree_toy_size_field.py
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request

PB_URL = os.environ.get("PB_URL", "https://togetherly.day").rstrip("/")
PB_EMAIL = os.environ.get("PB_EMAIL", "")
PB_PW = os.environ.get("PB_PW", "")
BACKUP_DIR = os.environ.get("BACKUP_DIR", "/opt/pb_backups")


def api(method, path, token=None, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(PB_URL + path, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read().decode()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        print(f"  !! {method} {path} → {e.code} {e.read().decode()[:300]}")
        raise


def main():
    if not PB_EMAIL or not PB_PW:
        print("нужны PB_EMAIL и PB_PW")
        return 2
    token = api("POST", "/api/collections/_superusers/auth-with-password",
                body={"identity": PB_EMAIL, "password": PB_PW}).get("token", "")
    if not token:
        print("не вышло войти суперюзером")
        return 1
    col = api("GET", "/api/collections/tree_toys", token)
    fields = col.get("fields") or []
    if any(f.get("name") == "size" for f in fields):
        print("  = size уже есть")
        return 0
    if os.path.isdir(BACKUP_DIR):
        path = os.path.join(BACKUP_DIR, time.strftime("tree_toys_collection.before-size-%Y%m%d-%H%M.json"))
        json.dump(col, open(path, "w"), ensure_ascii=False)
        print("  копия:", path)
    fields.append({"name": "size", "type": "number", "required": False})
    api("PATCH", "/api/collections/tree_toys", token, {"fields": fields})
    print("  + size")
    return 0


if __name__ == "__main__":
    sys.exit(main())
