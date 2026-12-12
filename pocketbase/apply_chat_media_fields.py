# -*- coding: utf-8 -*-
"""Скрепка в чате (12.12.2026): потолок файла `media` и пределы вложений.

1. `media.file.maxSize` → 2 ГБ. Это потолок, а не предел людям: сколько
   можно отправить, решает hotpath по `app_config.chat_media` (сейчас 200 МБ),
   и меняется это без сборки. До этого стояло 50 МБ, и видео больше минуты в
   1080p не влезало.
2. `app_config.chat_media` (json) — `{"file_mb": 200, "video_min": 10}`,
   если поля ещё нет.

Перед правкой схемы пишутся копии в /opt/pb_backups. Идемпотентно.
Запуск с сервера временным суперпользователем:
PB_URL=http://127.0.0.1:8090 PB_EMAIL=.. PB_PW=.. python3 apply_chat_media_fields.py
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
MEDIA_MAX = 2 * 1024 * 1024 * 1024
DEFAULT_LIMITS = {"file_mb": 200, "video_min": 10}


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


def backup(col: dict, name: str) -> None:
    stamp = time.strftime("%Y%m%d-%H%M")
    path = os.path.join(BACKUP_DIR, f"{name}_collection.before-chat-media-{stamp}.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(col, f, ensure_ascii=False, indent=1)
    print("копия схемы:", path)


def main():
    if not PB_EMAIL or not PB_PW:
        print("нужны PB_EMAIL и PB_PW")
        return 2
    token = api("POST", "/api/collections/_superusers/auth-with-password",
                body={"identity": PB_EMAIL, "password": PB_PW}).get("token", "")
    if not token:
        print("не вышло войти суперюзером")
        return 1

    media = api("GET", "/api/collections/media", token)
    backup(media, "media")
    fields = media.get("fields") or []
    for f in fields:
        if f.get("name") == "file" and f.get("type") == "file":
            f["maxSize"] = max(int(f.get("maxSize") or 0), MEDIA_MAX)
    api("PATCH", f"/api/collections/{media['id']}", token, {"fields": fields})

    cfg = api("GET", "/api/collections/app_config", token)
    backup(cfg, "app_config")
    cfg_fields = cfg.get("fields") or []
    if not any(f.get("name") == "chat_media" for f in cfg_fields):
        cfg_fields.append({"name": "chat_media", "type": "json", "maxSize": 2000})
        api("PATCH", f"/api/collections/{cfg['id']}", token, {"fields": cfg_fields})
        print("поле chat_media заведено")
    rows = api("GET", "/api/collections/app_config/records?perPage=5", token).get("items") or []
    for row in rows:
        if not row.get("chat_media"):
            api("PATCH", f"/api/collections/app_config/records/{row['id']}", token,
                {"chat_media": DEFAULT_LIMITS})
            print("пределы записаны в", row["id"])

    again = api("GET", "/api/collections/media", token)
    size = next((f.get("maxSize") for f in again.get("fields") or [] if f.get("name") == "file"), 0)
    rows = api("GET", "/api/collections/app_config/records?perPage=5", token).get("items") or []
    ok = size >= MEDIA_MAX and rows and all(r.get("chat_media") for r in rows)
    print(f"media.file.maxSize = {size}; chat_media = {[r.get('chat_media') for r in rows]}")
    print("проверено" if ok else "НЕ встало")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
