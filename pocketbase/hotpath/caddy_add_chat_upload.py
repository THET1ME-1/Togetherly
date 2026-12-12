#!/usr/bin/env python3
"""Маршруты вложений чата в Caddyfile (скрепка, 12.12.2026).

`/api/upload/*` — загрузка частями в hotpath: кусок до 4 МБ (предел тела 6 МБ
с запасом на заголовки), сборка кладёт файл в PocketBase и может идти
минуты, отсюда длинный таймаут ответа. `/api/chat/limits` — пределы.
Блоки встают перед маршрутом снежков. Повторный запуск ничего не дублирует,
копия прежнего файла — рядом с меткой времени.

    python3 caddy_add_chat_upload.py /etc/caddy/Caddyfile
"""

import shutil
import sys
import time

ANCHOR = "\thandle /api/group/snowball {"
BLOCK = """\thandle /api/upload/* {
\t\t# Вложения чата частями — hotpath (12.12.2026, caddy_add_chat_upload.py).
\t\trequest_body {
\t\t\tmax_size 6MB
\t\t}
\t\treverse_proxy 127.0.0.1:8120 {
\t\t\timport hold
\t\t\ttransport http {
\t\t\t\tresponse_header_timeout 900s
\t\t\t}
\t\t}
\t}

\thandle /api/chat/limits {
\t\treverse_proxy 127.0.0.1:8120 {
\t\t\timport hold
\t\t}
\t}

"""


def main(path: str) -> int:
    text = open(path, encoding="utf-8").read()
    if "handle /api/upload/*" in text:
        print("маршруты уже есть")
        return 0
    if text.count(ANCHOR) < 1:
        print("не нашёл маршрут снежков — вставлять некуда")
        return 1
    shutil.copy(path, f"{path}.bak-before-chat-upload-{time.strftime('%Y%m%d-%H%M%S')}")
    text = text.replace(ANCHOR, BLOCK + ANCHOR)
    open(path, "w", encoding="utf-8").write(text)
    print(f"вставлено перед {text.count(ANCHOR)} маршрутами снежков")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
