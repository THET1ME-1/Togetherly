#!/usr/bin/env python3
"""Живая проверка вложений чата (скрепка, 12.12.2026) тестовой парой.

А загружает картинку в `media`, шлёт сообщение со вложением, Б его читает;
чужая ссылка на файл — 400; удаление сообщения уносит файл с сервера.

Запуск с ноутбука: python3 pocketbase/chat_attachments.test.py
Пароли — ~/keys/togetherly-test-pair.txt. За собой убирает.
"""
import base64
import json
import os
import re
import secrets
import string
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

BASE = os.environ.get("PB_BASE", "https://togetherly.day")
KEYS = os.path.expanduser("~/keys/togetherly-test-pair.txt")
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGA"
    "hKmMIQAAAABJRU5ErkJggg==")
OK, FAIL = [], []


def check(name, cond, detail=""):
    (OK if cond else FAIL).append(name)
    print(("  ✓ " if cond else "  ✗ ") + name + (f" — {detail}" if detail and not cond else ""))


def api(path, data=None, token=None, method=None):
    body = json.dumps(data).encode() if data is not None else None
    req = urllib.request.Request(BASE + path, data=body, method=method or ("POST" if body else "GET"))
    req.add_header("Content-Type", "application/json")
    req.add_header("User-Agent", "togetherly-live-test")
    if token:
        req.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            raw = r.read().decode()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {"raw": raw[:200]}


def upload(token, uid, group):
    boundary = uuid.uuid4().hex
    parts = []
    for k, v in (("uid", uid), ("group_id", group), ("kind", "chat_photo")):
        parts.append(f"--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n".encode())
    parts.append(f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; "
                 f"filename=\"p.png\"\r\nContent-Type: image/png\r\n\r\n".encode() + PNG + b"\r\n")
    parts.append(f"--{boundary}--\r\n".encode())
    req = urllib.request.Request(BASE + "/api/collections/media/records", data=b"".join(parts), method="POST")
    req.add_header("Content-Type", f"multipart/form-data; boundary={boundary}")
    req.add_header("Authorization", token)
    req.add_header("User-Agent", "togetherly-live-test")
    with urllib.request.urlopen(req, timeout=25) as r:
        rec = json.loads(r.read().decode())
    return rec["id"], f"pb://media/{rec['id']}/{rec['file']}"


def login(email, password):
    code, res = api("/api/collections/users/auth-with-password", {"identity": email, "password": password})
    if code != 200:
        sys.exit(f"не вошёл {email}: {code}")
    return res["token"], res["record"]["id"]


def new_id():
    return "".join(secrets.choice(string.ascii_lowercase + string.digits) for _ in range(15))


def main():
    text = open(KEYS, encoding="utf-8").read()
    password = re.search(r"/ (\S+)\s+id", text).group(1)
    group = re.search(r"Пара: (\w+)", text).group(1)
    ta, ua = login("claude-test-231a@togetherly.day", password)
    tb, _ = login("claude-test-231b@togetherly.day", password)

    media_id, ref = upload(ta, ua, group)
    msg_id = new_id()
    att = {"items": [{"kind": "photo", "url": ref, "thumb": ref, "w": 1, "h": 1, "size": len(PNG),
                      "blur": "AA=="}], "auto": True}
    code, res = api("/api/collections/chat_messages/records", {
        "id": msg_id, "group_id": group, "user_uid": ua, "user_name": "Тест",
        "text": "Фото", "ts": int(time.time() * 1000), "attachments": att}, ta)
    check("сообщение со вложением создано", code == 200, f"{code} {res}")
    check("вложение вернулось как есть", res.get("attachments") == att, json.dumps(res.get("attachments")))

    q = urllib.parse.urlencode({"filter": f'id = "{msg_id}"'})
    code, res = api(f"/api/collections/chat_messages/records?{q}", token=tb)
    items = res.get("items") or []
    check("партнёр читает вложение", code == 200 and items and items[0].get("attachments") == att,
          json.dumps(items)[:300])

    bad = {"items": [{"kind": "photo", "url": "https://evil.example/x.jpg"}]}
    code, _ = api("/api/collections/chat_messages/records", {
        "id": new_id(), "group_id": group, "user_uid": ua, "user_name": "Тест",
        "text": "x", "ts": int(time.time() * 1000), "attachments": bad}, ta)
    check("чужая ссылка на файл — 400", code == 400, str(code))

    code, _ = api(f"/api/collections/chat_messages/records/{msg_id}",
                  {"attachments": {"items": []}}, tb, method="PATCH")
    check("партнёр вложения не правит", code == 403, str(code))

    code, res = api(f"/api/collections/chat_messages/records/{msg_id}",
                    {"deleted": True, "text": ""}, ta, method="PATCH")
    check("удаление прошло", code == 200 and res.get("attachments") is None, f"{code} {res}")
    time.sleep(2)
    code, _ = api(f"/api/collections/media/records/{media_id}", token=ta)
    check("файл вложения удалён с сервера", code == 404, str(code))

    api(f"/api/collections/chat_messages/records/{msg_id}", token=ta, method="DELETE")

    # «В воспоминания» из просмотра: запись держит тот же файл, и удаление
    # сообщения его не стирает.
    media2, ref2 = upload(ta, ua, group)
    msg2 = new_id()
    api("/api/collections/chat_messages/records", {
        "id": msg2, "group_id": group, "user_uid": ua, "user_name": "Тест", "text": "Фото",
        "ts": int(time.time() * 1000),
        "attachments": {"items": [{"kind": "photo", "url": ref2, "w": 1, "h": 1}], "auto": True}}, ta)
    mem_id = new_id()
    code, res = api("/api/collections/memories/records", {
        "id": mem_id, "group_id": group, "type": "photo", "author_uid": ua, "author_name": "Тест",
        "created_at": time.strftime("%Y-%m-%d %H:%M:%S.000Z", time.gmtime()), "deleted": False,
        "data": {"type": "photo", "imageUrl": ref2}}, ta)
    check("воспоминание с файлом из чата создано", code == 200, f"{code} {res}")
    # Автор правит подпись: заглушка «Фото» уходит, auto снимается.
    item2 = {"kind": "photo", "url": ref2, "w": 1, "h": 1}
    code, res = api(f"/api/collections/chat_messages/records/{msg2}", {
        "text": "Море", "edited_ts": int(time.time() * 1000),
        "attachments": {"items": [item2], "auto": False}}, ta, method="PATCH")
    check("автор правит подпись к вложению", code == 200 and res.get("text") == "Море"
          and not (res.get("attachments") or {}).get("auto"), f"{code} {res}")

    # Удаление воспоминания пытается стереть свой файл — пока его держит
    # сообщение, сервер не даёт.
    code, _ = api(f"/api/collections/media/records/{media2}", token=ta, method="DELETE")
    check("файл, который держит сообщение чата, не удаляется", code == 400, str(code))
    code, _ = api(f"/api/collections/media/records/{media2}", token=ta)
    check("файл на месте", code == 200, str(code))

    code, _ = api(f"/api/collections/chat_messages/records/{msg2}", {"deleted": True, "text": ""}, ta, method="PATCH")
    time.sleep(2)
    code, _ = api(f"/api/collections/media/records/{media2}", token=ta)
    check("файл, который держит воспоминание, остался", code == 200, str(code))

    # Живое место: «Остановить» — автор меняет срок в сообщении.
    live_id = new_id()
    now = int(time.time() * 1000)
    live = {"kind": "live", "lat": 47.0, "lng": 28.8, "until": now + 3600_000}
    api("/api/collections/chat_messages/records", {
        "id": live_id, "group_id": group, "user_uid": ua, "user_name": "Тест", "text": "Делюсь, где я",
        "ts": now, "attachments": {"items": [live], "auto": True}}, ta)
    code, res = api(f"/api/collections/chat_messages/records/{live_id}", {
        "attachments": {"items": [dict(live, until=now)], "auto": True}}, ta, method="PATCH")
    items = ((res.get("attachments") or {}).get("items") or [{}])
    check("«Остановить» правит срок живого места", code == 200 and items[0].get("until") == now, f"{code} {res}")
    api(f"/api/collections/chat_messages/records/{live_id}", token=ta, method="DELETE")
    api(f"/api/collections/chat_messages/records/{msg2}", token=ta, method="DELETE")
    api(f"/api/collections/memories/records/{mem_id}", token=ta, method="DELETE")
    api(f"/api/collections/media/records/{media2}", token=ta, method="DELETE")
    print(f"итог: {len(OK)} верно, {len(FAIL)} провалов" + (f" — {FAIL}" if FAIL else ""))
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
