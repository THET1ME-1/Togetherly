#!/usr/bin/env python3
"""Вложения сообщений чата (скрепка, 12.12.2026): проверка, текст пуша,
файлы на удаление.

    python3 test_chat_attachments.py
"""

import json

from chat_attachments import (attachments_cover_photo, attachments_media_ids,
                              attachments_push_text, valid_attachments)

провалы = []


def проверить(имя, ok, подробно=""):
    print(("ОК   " if ok else "ПЛОХО") + f" {имя} {'' if ok else подробно}")
    if not ok:
        провалы.append(имя)


ФОТО = {"kind": "photo", "url": "pb://media/abc123def456ghi/p.webp",
        "thumb": "pb://media/abc123def456ghj/t.webp", "w": 2560, "h": 1920, "size": 512000,
        "blur": "A" * 100}
ВИДЕО = {"kind": "video", "url": "pb://media/abc123def456ghk/v.mp4",
         "thumb": "pb://media/abc123def456ghl/t.webp", "ms": 18000}
ФАЙЛ = {"kind": "file", "url": "pb://media/abc123def456ghm/a.pdf", "name": "Билеты.pdf",
        "size": 240000}
ПЕСНЯ = {"kind": "song", "title": "Пока мы горим", "artist": "Сансара",
         "preview": "https://audio/x.m4a", "cover": "https://i/c.jpg"}
МЕСТО = {"kind": "place", "lat": 47.02, "lng": 28.83, "title": "Кофейня у парка"}

# ── проверка ──
v = valid_attachments({"items": [ФОТО, ВИДЕО], "auto": True})
проверить("правильный альбом проходит", v == {"items": [ФОТО, ВИДЕО], "auto": True}, str(v))
проверить("строка JSON тоже", valid_attachments(json.dumps({"items": [ФАЙЛ]})) == {"items": [ФАЙЛ]})
проверить("пусто — пустой список", valid_attachments(None) == {"items": []})
проверить("пустой список", valid_attachments({"items": []}) == {"items": []})
проверить("незнакомый вид — отказ", valid_attachments({"items": [{"kind": "hologram"}]}) is None)
проверить("одиннадцать плиток — отказ",
          valid_attachments({"items": [ФОТО] * 11}) is None)
проверить("десять плиток — можно", valid_attachments({"items": [ФОТО] * 10}) is not None)
проверить("ссылка не на наш файл — отказ",
          valid_attachments({"items": [dict(ФОТО, url="https://evil/x.jpg")]}) is None)
проверить("у песни внешние ссылки можно",
          valid_attachments({"items": [ПЕСНЯ]}) == {"items": [ПЕСНЯ]})
проверить("длинная строка — отказ",
          valid_attachments({"items": [dict(ФАЙЛ, name="я" * 3000)]}) is None)
проверить("размытое превью больше 4 КБ — отказ",
          valid_attachments({"items": [dict(ФОТО, blur="A" * 5000)]}) is None)
проверить("лишние ключи отбрасываются",
          valid_attachments({"items": [dict(МЕСТО, hack=1)]}) == {"items": [МЕСТО]})
проверить("мусор — отказ", valid_attachments("{не json") is None)

# ── текст пуша без подписи ──
проверить("пуш: фото", attachments_push_text([ФОТО], "ru") == "Фото")
проверить("пуш: альбом", attachments_push_text([ФОТО, ВИДЕО, ФОТО], "ru") == "Альбом · 3")
проверить("пуш: видео по-английски", attachments_push_text([ВИДЕО], "en") == "Video")
проверить("пуш: файл", attachments_push_text([ФАЙЛ], "ru") == "Файл: Билеты.pdf")
проверить("пуш: песня", attachments_push_text([ПЕСНЯ], "ru") == "Песня: Пока мы горим — Сансара")
проверить("пуш: место", attachments_push_text([МЕСТО], "ru") == "Место: Кофейня у парка")
проверить("пуш: незнакомый язык — русский, как у всех пушей",
          attachments_push_text([ФОТО], "xx") == "Фото")

# ── обложка и файлы ──
проверить("обложка — миниатюра первого кадра",
          attachments_cover_photo([ФАЙЛ, ФОТО]) == ФОТО["thumb"])
проверить("без кадров обложки нет", attachments_cover_photo([ФАЙЛ]) == "")
проверить("файлы на удаление — все наши",
          attachments_media_ids([ФОТО, ВИДЕО, ФАЙЛ, ПЕСНЯ]) ==
          ["abc123def456ghi", "abc123def456ghj", "abc123def456ghk", "abc123def456ghl",
           "abc123def456ghm"])
проверить("файлы из объекта колонки", attachments_media_ids({"items": [ФАЙЛ]}) == ["abc123def456ghm"])
проверить("файлы из пустого", attachments_media_ids(None) == [])

print(f"итог: провалов {len(провалы)}" + (f" — {провалы}" if провалы else ""))
raise SystemExit(1 if провалы else 0)
