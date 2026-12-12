#!/usr/bin/env python3
"""Загрузка больших вложений чата частями (скрепка, 12.12.2026).

Файл приходит кусками по 4 МБ, после обрыва телефон спрашивает, сколько
дошло, и продолжает с этого места. Здесь — логика без сети.

    python3 test_chunk_upload.py
"""

import os
import shutil
import tempfile

from chunk_upload import CHUNK, ChunkStore, UploadError

провалы = []


def проверить(имя, ok, подробно=""):
    print(("ОК   " if ok else "ПЛОХО") + f" {имя} {'' if ok else подробно}")
    if not ok:
        провалы.append(имя)


def код(f):
    try:
        f()
    except UploadError as e:
        return e.status
    return 200


папка = tempfile.mkdtemp()
часы = [1000.0]
склад = ChunkStore(папка, clock=lambda: часы[0])
МБ = 1024 * 1024
данные = os.urandom(CHUNK * 2 + 12345)

номер = склад.start("me", frozenset({"pairA"}), name="Море.mov", size=len(данные),
                    mime="video/quicktime", group_id="pairA", kind="chat_video", max_bytes=200 * МБ)
проверить("номер загрузки выдан", isinstance(номер, str) and len(номер) >= 16)
проверить("сначала дошло ноль", склад.status("me", номер) == 0)

проверить("первая часть", склад.put("me", номер, 0, данные[:CHUNK]) == CHUNK)
проверить("повтор той же части — без изменений",
          склад.put("me", номер, 0, данные[:CHUNK]) == CHUNK)
проверить("часть мимо смещения — 409", код(lambda: склад.put("me", номер, CHUNK * 2, данные[:10])) == 409)
try:
    склад.put("me", номер, CHUNK * 2, данные[:10])
except UploadError as e:
    проверить("409 говорит, сколько дошло", e.received == CHUNK, str(e.received))
проверить("чужой не дописывает — 404", код(lambda: склад.put("other", номер, CHUNK, данные[:10])) == 404)
проверить("недогруженный не собирается — 409", код(lambda: склад.finish("me", номер)) == 409)

# Обрыв: телефон перезапустился и спрашивает, сколько дошло.
дошло = склад.status("me", номер)
склад.put("me", номер, дошло, данные[дошло:дошло + CHUNK])
склад.put("me", номер, CHUNK * 2, данные[CHUNK * 2:])
проверить("больше заявленного — 413",
          код(lambda: склад.put("me", номер, len(данные), b"x")) == 413)
итог = склад.finish("me", номер)
проверить("собранный файл байт в байт", open(итог.path, "rb").read() == данные)
проверить("сборка помнит пару, вид и имя",
          (итог.group_id, итог.kind, итог.name, итог.mime) ==
          ("pairA", "chat_video", "Море.mov", "video/quicktime"))
склад.drop(номер)
проверить("после сборки следов нет", os.listdir(папка) == [], str(os.listdir(папка)))

# Начало загрузки.
проверить("чужая пара — 403", код(lambda: склад.start(
    "me", frozenset({"pairA"}), name="x", size=10, mime="", group_id="pairB",
    kind="chat_file", max_bytes=МБ)) == 403)
проверить("больше предела — 413", код(lambda: склад.start(
    "me", frozenset({"pairA"}), name="x", size=МБ + 1, mime="", group_id="pairA",
    kind="chat_file", max_bytes=МБ)) == 413)
проверить("незнакомый вид — 400", код(lambda: склад.start(
    "me", frozenset({"pairA"}), name="x", size=10, mime="", group_id="pairA",
    kind="avatar", max_bytes=МБ)) == 400)
проверить("пустой файл — 400", код(lambda: склад.start(
    "me", frozenset({"pairA"}), name="x", size=0, mime="", group_id="pairA",
    kind="chat_file", max_bytes=МБ)) == 400)
опасное = склад.start("me", frozenset({"pairA"}), name="../../etc/passwd", size=10, mime="",
                      group_id="pairA", kind="chat_file", max_bytes=МБ)
склад.put("me", опасное, 0, b"0123456789")
проверить("имя файла без путей", "/" not in склад.finish("me", опасное).name)
склад.drop(опасное)

# Уборка брошенных.
старый = склад.start("me", frozenset({"pairA"}), name="x", size=10, mime="", group_id="pairA",
                     kind="chat_file", max_bytes=МБ)
склад.put("me", старый, 0, b"01234")
часы[0] += 25 * 3600
проверить("брошенные старше суток убираются", склад.cleanup(24 * 3600) == 1)
проверить("после уборки пусто", os.listdir(папка) == [])
проверить("убранную не продолжить — 404", код(lambda: склад.status("me", старый)) == 404)

# Сколько загрузок разом держит один человек.
for _ in range(ChunkStore.ACTIVE_MAX):
    склад.start("me", frozenset({"pairA"}), name="x", size=10, mime="", group_id="pairA",
                kind="chat_file", max_bytes=МБ)
проверить("лишняя одновременная — 429", код(lambda: склад.start(
    "me", frozenset({"pairA"}), name="x", size=10, mime="", group_id="pairA",
    kind="chat_file", max_bytes=МБ)) == 429)

shutil.rmtree(папка)
print(f"итог: провалов {len(провалы)}" + (f" — {провалы}" if провалы else ""))
raise SystemExit(1 if провалы else 0)
