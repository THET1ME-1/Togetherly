#!/usr/bin/env python3
"""Живая проверка загрузки частями (скрепка, 12.12.2026) тестовой парой.

13 МБ кусками по 4 МБ с «обрывом» после первого: телефон спрашивает, сколько
дошло, шлёт кусок мимо — получает 409 с правильным смещением, продолжает,
собирает. Скачанный обратно файл сверяется байт в байт, потом удаляется.

Запуск с ноутбука: python3 pocketbase/chunk_upload.test.py
"""
import hashlib
import json
import os
import re
import sys
import urllib.error
import urllib.request

BASE = os.environ.get("PB_BASE", "https://togetherly.day")
KEYS = os.path.expanduser("~/keys/togetherly-test-pair.txt")
OK, FAIL = [], []


def check(name, cond, detail=""):
    (OK if cond else FAIL).append(name)
    print(("  ✓ " if cond else "  ✗ ") + name + (f" — {detail}" if detail and not cond else ""))


def call(path, data=None, token=None, method=None, raw: bytes | None = None):
    body = raw if raw is not None else (json.dumps(data).encode() if data is not None else None)
    req = urllib.request.Request(BASE + path, data=body,
                                 method=method or ("POST" if body is not None else "GET"))
    req.add_header("Content-Type", "application/octet-stream" if raw is not None else "application/json")
    req.add_header("User-Agent", "togetherly-live-test")
    if token:
        req.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            out = r.read()
            try:
                return r.status, json.loads(out.decode() or "{}")
            except (ValueError, UnicodeDecodeError):
                return r.status, out
    except urllib.error.HTTPError as e:
        out = e.read().decode()
        try:
            return e.code, json.loads(out)
        except ValueError:
            return e.code, {"raw": out[:200]}


def main():
    text = open(KEYS, encoding="utf-8").read()
    password = re.search(r"/ (\S+)\s+id", text).group(1)
    group = re.search(r"Пара: (\w+)", text).group(1)
    code, res = call("/api/collections/users/auth-with-password",
                     {"identity": "claude-test-231a@togetherly.day", "password": password})
    token = res["token"]

    code, limits = call("/api/chat/limits", token=token)
    check("пределы отдаются", code == 200 and limits.get("file_mb", 0) > 0, str(limits))

    data = os.urandom(13 * 1024 * 1024 + 777)
    code, res = call("/api/upload/start", {"name": "проба.bin", "size": len(data),
                                           "mime": "application/octet-stream",
                                           "groupId": group, "kind": "chat_file"}, token)
    check("загрузка начата", code == 200 and res.get("id"), str(res))
    uid, chunk = res["id"], res["chunk"]

    code, res = call(f"/api/upload/{uid}?offset=0", token=token, method="PUT", raw=data[:chunk])
    check("первый кусок принят", code == 200 and res.get("received") == chunk, str(res))

    # «Обрыв»: спрашиваем, сколько дошло.
    code, res = call(f"/api/upload/{uid}", token=token)
    check("после обрыва сервер помнит, сколько дошло", res.get("received") == chunk, str(res))
    code, res = call(f"/api/upload/{uid}?offset={chunk * 2}", token=token, method="PUT",
                     raw=data[chunk * 2:chunk * 3])
    check("кусок мимо — 409 с правильным смещением", code == 409 and res.get("received") == chunk,
          f"{code} {res}")

    off = chunk
    while off < len(data):
        code, res = call(f"/api/upload/{uid}?offset={off}", token=token, method="PUT",
                         raw=data[off:off + chunk])
        if code != 200:
            check("продолжение", False, f"{code} {res}")
            return 1
        off = res["received"]
    code, res = call(f"/api/upload/{uid}/finish", token=token, method="POST", data={})
    ref = res.get("ref", "")
    check("файл собран и лежит в media", code == 200 and ref.startswith("pb://media/"), f"{code} {res}")

    m = re.match(r"pb://media/([a-z0-9]{15})/(.+)$", ref)
    code, tok = call("/api/files/token", token=token, method="POST", data={})
    req = urllib.request.Request(f"{BASE}/api/files/media/{m.group(1)}/{m.group(2)}?token={tok['token']}")
    req.add_header("User-Agent", "togetherly-live-test")
    with urllib.request.urlopen(req, timeout=300) as r:
        back = r.read()
    check("скачанный файл совпадает байт в байт",
          hashlib.sha256(back).hexdigest() == hashlib.sha256(data).hexdigest(),
          f"{len(back)} против {len(data)}")

    code, _ = call(f"/api/collections/media/records/{m.group(1)}", token=token, method="DELETE")
    check("проба убрана", code == 204, str(code))
    print(f"итог: {len(OK)} верно, {len(FAIL)} провалов" + (f" — {FAIL}" if FAIL else ""))
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
