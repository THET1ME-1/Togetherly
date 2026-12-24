#!/usr/bin/env python3
"""Маршрут гадания в Caddyfile (24.12.2026).

`/api/fortune` — в hotpath, перед маршрутом снежков. `/fortune/*` — страница
гадания статикой: папки версий не меняются, поэтому кэш навсегда.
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

PAGE = """\thandle /fortune/* {
\t\t# Страница гадания: папка версии не меняется никогда (24.12.2026).
\t\troot * /opt/pocketbase/pb_public
\t\t@ver path /fortune/v*
\t\theader @ver Cache-Control "public, max-age=31536000, immutable"
\t\tfile_server
\t}

"""


def main(path: str) -> int:
    text = open(path, encoding="utf-8").read()
    if text.count(ANCHOR) < 1:
        print("не нашёл маршрут снежков — вставлять некуда")
        return 1
    нужно = [b for b in (BLOCK, PAGE) if b.split("{")[0].strip() + " {" not in text]
    if not нужно:
        print("маршруты уже есть")
        return 0
    shutil.copy(path, f"{path}.bak-before-fortune-{time.strftime('%Y%m%d-%H%M%S')}")
    text = text.replace(ANCHOR, "".join(нужно) + ANCHOR)
    open(path, "w", encoding="utf-8").write(text)
    print(f"вставлено перед {text.count(ANCHOR)} маршрутами снежков")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
