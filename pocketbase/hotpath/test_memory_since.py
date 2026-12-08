# -*- coding: utf-8 -*-
"""Награда «Добавь воспоминание»: python3 pocketbase/hotpath/test_memory_since.py

Письмо 08.12.2026 (Herobi, Android 1.46): монета за воспоминание давалась
нажатием, без самого воспоминания — /api/coins/memory-reward проверял только
раз в 20 часов. Теперь хук спрашивает hotpath, есть ли у человека своё
воспоминание с момента прошлой награды. `created_at` в Postgres — текст
вида «2026-12-08 10:25:12.860709Z», и сравнивается строкой: время из JS
(«2026-12-08T10:25:12.860Z») надо привести к тому же виду, иначе «T» больше
пробела, и любая отметка оказывается «позже» всех воспоминаний дня.
"""
import os

источник = open(os.path.join(os.path.dirname(__file__), "hotpath.py"), encoding="utf-8").read()
начало = источник.index("def _pg_text_ts(")
конец = источник.index("@app.get(\"/internal/memory-since\")")
пространство: dict = {}
exec(источник[начало:конец], пространство)
_pg_text_ts = пространство["_pg_text_ts"]

ok = True


def check(name, got, want):
    global ok
    if got != want:
        ok = False
        print("ПРОВАЛ", name, repr(got), "!=", repr(want))
    else:
        print("ок", name)


check("ISO из JS", _pg_text_ts("2026-12-08T10:25:12.860Z"), "2026-12-08 10:25:12.860000Z")
check("без долей", _pg_text_ts("2026-12-08T10:25:12Z"), "2026-12-08 10:25:12.000000Z")
check("с поясом", _pg_text_ts("2026-12-08T13:25:12.000+03:00"), "2026-12-08 10:25:12.000000Z")
check("мусор", _pg_text_ts("вчера"), None)
# Строковое сравнение с форматом базы должно совпадать с хронологией.
check("порядок", _pg_text_ts("2026-12-08T10:25:12.860Z") < "2026-12-08 10:25:13.000001Z", True)
check("порядок 2", _pg_text_ts("2026-12-08T10:25:12.860Z") > "2026-12-08 10:25:12.000001Z", True)

print("ИТОГ:", "всё сошлось" if ok else "есть провалы")
raise SystemExit(0 if ok else 1)
