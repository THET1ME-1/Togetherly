#!/usr/bin/env python3
"""Число страниц — в начале ответа списка (01.12.2026).

Сборка 1.45.0 (278) ищет `totalPages` только в первых 256 байтах ответа, а
PocketBase пишет записи первыми и число страниц последним. Запрос каталога с
`||` hotpath не разбирает и отдаёт PocketBase, поэтому у 1.45 полный каталог
не обновлялся ни разу: без Ту, иконок вещей и игрушек. hotpath переставляет
поля ответа PocketBase: сначала page, perPage, totalItems, totalPages, потом
items. Содержимое не меняется, меняется только порядок полей.

    python3 test_list_meta_first.py
"""

import json

from sqlite_read import meta_first

провалы = []


def проверить(имя, ok, подробно=""):
    print(("ОК   " if ok else "ПЛОХО") + f" {имя} {'' if ok else подробно}")
    if not ok:
        провалы.append(имя)


# Ответ PocketBase как есть: записи первыми, число страниц в конце.
items = [
    {"id": "art_cloud_idle_base", "data": {"key": "cloud_idle_base", "note": "],\"page\":9"}},
    {"id": "wear_acorn", "name_ru": "Жёлудь"},
]
pb = (
    '{"items":' + json.dumps(items, ensure_ascii=False, separators=(",", ":"))
    + ',"page":1,"perPage":500,"totalItems":7423,"totalPages":15}'
).encode()

got = meta_first(pb)
проверить("число страниц в первых 256 байтах", b'"totalPages":15' in got[:256], got[:120])
проверить("число страниц стоит до записей", got.index(b'"totalPages"') < got.index(b'"items"'), got[:120])
проверить("содержимое то же", json.loads(got) == json.loads(pb))
проверить("кириллица байт в байт", "Жёлудь".encode() in got)

# Пустой список.
empty = b'{"items":[],"page":3,"perPage":500,"totalItems":0,"totalPages":0}'
проверить("пустой список", json.loads(meta_first(empty)) == json.loads(empty)
          and meta_first(empty).startswith(b'{"page":3'), meta_first(empty))

# skipTotal: PocketBase пишет -1.
skip = b'{"items":[{"id":"a"}],"page":1,"perPage":30,"totalItems":-1,"totalPages":-1}'
проверить("skipTotal", meta_first(skip).startswith(b'{"page":1,"perPage":30,"totalItems":-1,"totalPages":-1,"items":'),
          meta_first(skip))

# Уже правильный порядок, одна запись, ошибка, мусор — без изменений.
for имя, body in [
    ("порядок hotpath", b'{"page":1,"perPage":30,"totalItems":1,"totalPages":1,"items":[{"id":"a"}]}'),
    ("одна запись", b'{"id":"a","items":[1],"page":1}'),
    ("ошибка", b'{"data":{},"message":"Something went wrong.","status":400}'),
    ("не JSON", b'<html>502</html>'),
    ("пусто", b''),
    ("хвост с пробелами", b'{"items":[] , "page":1,"perPage":1,"totalItems":0,"totalPages":0}'),
]:
    проверить(имя, meta_first(body) == body, meta_first(body))

print()
if провалы:
    print("ПРОВАЛЕНО:", ", ".join(провалы))
    raise SystemExit(1)
print("все проверки прошли")
