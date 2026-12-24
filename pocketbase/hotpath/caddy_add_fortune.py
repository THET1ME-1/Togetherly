#!/usr/bin/env python3
"""Маршрут гадания в Caddyfile (24.12.2026).

`/api/fortune` — в hotpath. Блок встаёт перед маршрутом снежков.
Повторный запуск ничего не дублирует, копия прежнего файла — рядом с меткой
времени.

    python3 caddy_add_fortune.py /etc/caddy/Caddyfile
"""

import shutil
import sys
import time

ANCHOR = "\thandle /api/group/snowball {"
BLOCK = """\thandle /api/fortune {
\t\t# Гадание пары — hotpath (24.12.2026).
\t\treverse_proxy 127.0.0.1:8120 {
\t\t\timport hold
\t\t}
\t}

"""


def main(path: str) -> int:
    text = open(path, encoding="utf-8").read()
    if text.count(ANCHOR) < 1:
        print("не нашёл маршрут снежков — вставлять некуда")
        return 1
    if "handle /api/fortune" in text:
        print("маршрут уже есть")
        return 0
    shutil.copy(path, f"{path}.bak-before-fortune-{time.strftime('%Y%m%d-%H%M%S')}")
    text = text.replace(ANCHOR, BLOCK + ANCHOR)
    open(path, "w", encoding="utf-8").write(text)
    print(f"вставлено перед {text.count(ANCHOR)} маршрутами снежков")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
