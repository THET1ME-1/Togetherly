#!/usr/bin/env python3
"""Живая проверка корзины воспоминаний тестовой парой (22.12.2026).

А добавляет воспоминание с фото и стирает его, как приложение: сперва файл,
потом запись. Ссылка на файл гаснет, но файл цел и возвращается вместе с
записью. Потом файл стирается насовсем, как это делает ночная уборка.

Запуск с ноутбука: python3 pocketbase/memory_trash.test.py
Пароли — ~/keys/togetherly-test-pair.txt. За собой убирает.
"""
import importlib.util
import os
import re
import subprocess
import sys
import time

spec = importlib.util.spec_from_file_location(
    "live", os.path.join(os.path.dirname(os.path.abspath(__file__)), "chat_attachments.test.py"))
live = importlib.util.module_from_spec(spec)
spec.loader.exec_module(live)
api, check = live.api, live.check
SSH = ["ssh", "-i", os.path.expanduser("~/.ssh/togetherly_vps"), "root@86.110.220.22"]
PY = "/opt/hotpath/venv/bin/python"


def server(cmd):
    res = subprocess.run(SSH + [cmd], capture_output=True, text=True, timeout=90)
    return (res.stdout + res.stderr).strip()


def main():
    text = open(live.KEYS, encoding="utf-8").read()
    password = re.search(r"/ (\S+)\s+id", text).group(1)
    group = re.search(r"Пара: (\w+)", text).group(1)
    ta, ua = live.login("claude-test-231a@togetherly.day", password)
    bucket = "/usr/local/bin/rclone lsf hz:togetherly/pbc_2708086759/"

    media, ref = live.upload(ta, ua, group)
    mem = live.new_id()
    code, res = api("/api/collections/memories/records", {
        "id": mem, "group_id": group, "type": "photo", "author_uid": ua, "author_name": "Тест",
        "created_at": time.strftime("%Y-%m-%d %H:%M:%S.000Z", time.gmtime()), "deleted": False,
        "data": {"type": "photo", "imageUrl": ref, "caption": "проверка корзины"}}, ta)
    check("воспоминание создано", code == 200, f"{code} {res}")

    # Вид файла тут chat_photo: в корзину его ведёт живое воспоминание.
    code, _ = api(f"/api/collections/media/records/{media}", token=ta, method="DELETE")
    check("файл удалён для приложения", code == 204, str(code))
    code, _ = api(f"/api/collections/media/records/{media}", token=ta)
    check("запись файла больше не отдаётся", code == 404, str(code))
    code, _ = api(f"/api/collections/media/records/{media}", token=ta, method="DELETE")
    check("повторное удаление — 404, как раньше", code == 404, str(code))
    code, _ = api(f"/api/collections/memories/records/{mem}", token=ta, method="DELETE")
    check("воспоминание удалено", code == 204, str(code))
    check("сам файл цел", server(bucket + media) != "")
    out = server(f"{PY} /opt/pocketbase/tools/memory_trash.py show --group {group} --id {mem}")
    check("в корзине видно, кто удалил", mem in out and "сам автор" in out and "корзине 1" in out, out)

    out = server(f"{PY} /opt/pocketbase/tools/memory_trash.py restore --group {group} --id {mem} --commit")
    check("вернулись запись и файл", "записей 1 файлов 1" in out, out)
    code, res = api(f"/api/collections/memories/records/{mem}", token=ta)
    check("воспоминание снова читается", code == 200 and (res.get("data") or {}).get("caption") == "проверка корзины", f"{code} {res}")
    code, _ = api(f"/api/collections/media/records/{media}", token=ta)
    check("файл снова отдаётся", code == 200, str(code))

    # Уборка за собой той же функцией, какой стирает ночная уборка.
    api(f"/api/collections/media/records/{media}", token=ta, method="DELETE")
    api(f"/api/collections/memories/records/{mem}", token=ta, method="DELETE")
    server("cd /opt/pocketbase/tools && " + PY + f" -c \"import memory_trash as t; print(t.remove_files('{media}'))\"")
    check("ночная уборка стирает файл из бакета", server(bucket + media) == "")

    # Файл не из воспоминания стирается сразу, мимо корзины.
    other, _ = live.upload(ta, ua, group)
    code, _ = api(f"/api/collections/media/records/{other}", token=ta, method="DELETE")
    time.sleep(2)
    check("прочий файл стёрт сразу", code == 204 and server(bucket + other) == "", str(code))
    print(f"\nОК {len(live.OK)}, провалов {len(live.FAIL)}")
    sys.exit(bool(live.FAIL))


if __name__ == "__main__":
    main()
