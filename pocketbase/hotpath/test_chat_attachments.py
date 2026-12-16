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
проверить("«Спрятать» сохраняется",
          valid_attachments({"items": [ФОТО], "spoiler": True}) == {"items": [ФОТО], "spoiler": True})
проверить("«Спрятать» без кадров не нужно",
          valid_attachments({"items": [ФАЙЛ], "spoiler": True}) == {"items": [ФАЙЛ]})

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
проверить("«Спрятать» — без картинки в пуше",
          attachments_cover_photo({"items": [ФОТО], "spoiler": True}) == ""
          and attachments_cover_photo(json.dumps({"items": [ФОТО], "spoiler": True})) == "")
проверить("файлы на удаление — все наши",
          attachments_media_ids([ФОТО, ВИДЕО, ФАЙЛ, ПЕСНЯ]) ==
          ["abc123def456ghi", "abc123def456ghj", "abc123def456ghk", "abc123def456ghl",
           "abc123def456ghm"])
проверить("файлы из объекта колонки", attachments_media_ids({"items": [ФАЙЛ]}) == ["abc123def456ghm"])
проверить("файлы из пустого", attachments_media_ids(None) == [])

# ── «Медиа чата»: счёт по вкладкам и месяцам ──
from chat_attachments import ВКЛАДКИ, media_stats_json, tab_kinds  # noqa: E402

строки_видов = [("photo", 240, 120_000_000), ("video", 8, 300_000_000), ("file", 12, 9_000_000),
                ("song", 5, 0), ("audio", 4, 20_000_000), ("place", 6, 0), ("live", 1, 0)]
строки_месяцев = [("visual", "2026-12", 23, 96_000_000), ("visual", "2026-11", 61, 310_000_000),
                  ("file", "2026-12", 2, 1_000_000)]
счёт = media_stats_json(строки_видов, голосовых=431, месяцы=строки_месяцев)
проверить("вкладка фото и видео складывает оба вида",
          счёт["tabs"]["visual"] == {"n": 248, "bytes": 420_000_000}, str(счёт["tabs"]))
проверить("песни — песни и аудиофайлы", счёт["tabs"]["music"] == {"n": 9, "bytes": 20_000_000})
проверить("места — и живые", счёт["tabs"]["places"]["n"] == 7)
проверить("голосовые", счёт["tabs"]["voice"]["n"] == 431)
проверить("всего байт", счёт["bytes"] == 449_000_000, str(счёт["bytes"]))
проверить("месяцы по вкладке, свежие сверху",
          [m["month"] for m in счёт["months"]["visual"]] == ["2026-12", "2026-11"])
проверить("пустая вкладка — нули", media_stats_json([], 0, [])["tabs"]["file"] == {"n": 0, "bytes": 0})
проверить("виды вкладки", tab_kinds("visual") == ["photo", "video"] and tab_kinds("нет") == [])
проверить("вкладок пять", list(ВКЛАДКИ) == ["visual", "file", "music", "voice", "places"])

# ── стикер (16.12.2026) ──
from chat_attachments import strip_paid_fx

НАШ = {"kind": "sticker", "sid": "love", "fx": "love"}
СВОЙ = {"kind": "sticker", "url": "pb://media/abc123def456ghn/s.webp", "w": 512, "h": 512,
        "mime": "image/webp", "fx": "hello"}
проверить("наш стикер проходит", valid_attachments({"items": [НАШ]}) == {"items": [НАШ]})
проверить("свой стикер проходит", valid_attachments({"items": [СВОЙ]}) == {"items": [СВОЙ]})
проверить("стикер без имени и картинки — отказ",
          valid_attachments({"items": [{"kind": "sticker", "fx": "love"}]}) is None)
проверить("чужая картинка стикера — отказ",
          valid_attachments({"items": [{"kind": "sticker", "url": "https://x/y.webp"}]}) is None)
проверить("имя стикера не латиницей — отказ",
          valid_attachments({"items": [{"kind": "sticker", "sid": "Люблю"}]}) is None)
проверить("стикер с соседом — отказ", valid_attachments({"items": [НАШ, ФОТО]}) is None)
проверить("два стикера — отказ", valid_attachments({"items": [НАШ, НАШ]}) is None)
проверить("у фото поля стикера отбрасываются",
          valid_attachments({"items": [{**ФОТО, "sid": "love", "fx": "love"}]}) == {"items": [ФОТО]})
v = strip_paid_fx(valid_attachments({"items": [dict(НАШ)]}), False)
проверить("платный эффект без Плюса снят", v["items"][0] == {"kind": "sticker", "sid": "love"}, str(v))
v = strip_paid_fx(valid_attachments({"items": [dict(НАШ)]}), True)
проверить("с Плюсом эффект остаётся", v["items"][0].get("fx") == "love", str(v))
v = strip_paid_fx(valid_attachments({"items": [dict(СВОЙ)]}), False)
проверить("бесплатный эффект без Плюса остаётся", v["items"][0].get("fx") == "hello", str(v))
проверить("пуш стикера", attachments_push_text({"items": [НАШ]}, "ru") == "Стикер"
          and attachments_push_text({"items": [НАШ]}, "pt") == "Figurinha")

print(f"итог: провалов {len(провалы)}" + (f" — {провалы}" if провалы else ""))
raise SystemExit(1 if провалы else 0)
