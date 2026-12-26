#!/usr/bin/env python3
"""Вещи аватара виджета «Дни вместе» в каталоге (13.12.2026).

Запись `catalog_items` вида `ava_item`, id `ava_<раздел>_<ключ>` (у цельной и
мужской причёски раздел в id — `hair`: так же выглядит ключ владения
`ava:hair_<ключ>`, по которому продаёт `coins.pb.js`). Приложение читает
каталог при старте (`lib/models/avatar_catalog.dart`): новая вещь, правка
цены или названия и «скрыть» доезжают без сборки.

Запуск с VPS (API суперюзера наружу закрыт):

    python3 upload_ava_items.py --builtin           записи на вшитые платные вещи
    python3 upload_ava_items.py --dir items/f9b7     вещь из папки мастерской
    python3 upload_ava_items.py --remove male:f9b7   убрать запись (вшитая вернётся,
                                                     своя пропадёт из выбора)

Папка вещи:

    item.json   {"slot": "male", "key": "f9b7", "name": {"ru": "…", "en": "…", …},
                 "price": 0, "plus": false, "gift": false, "sort": 15,
                 "hidden": false, "origin": [x, y], "over_hair": false, "z": 3}
    fill.webp   слои: имя файла = имя слоя (у причёски fill/shade/shine/lines,
    shade.webp  у одежды fill/shade/lines или ещё deep/light/buttons, у глаз
    …           bag/white/front/iris/lines, у брови — по форме глаз n1…n11,
                у украшения и рта img (рты видят сборки от 296), у затылка и чёлки — `<пара>_<слой>`: f1_fill…)

Цена вшитых вещей — та, что была в сборке (`--builtin` повторяет её): по этим
записям сервер продаёт и выпущенным сборкам, поэтому их заводят ДО того, как
`coins.pb.js` перестаёт знать цены сам.
"""

from __future__ import annotations

import argparse
import json
import mimetypes
import secrets
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

PB = "http://127.0.0.1:8090"
PB_DIR = "/opt/pocketbase"
PUBLIC = "https://togetherly.day"
FILE_PREFIX = "ava_"
SLOTS = {"front", "back", "whole", "male", "top", "acc", "eye", "brow", "mouth"}

# Вшитые платные вещи и их цены — как в сборке до каталога
# (kAvatarBackPrice, kAvatarTopPrice, kAvatarAccPrice в avatar_look.dart).
BUILTIN_PAID = (
    [("back", k, 40) for k in ("b1", "b3", "b5")]
    + [("top", k, 30) for k in ("stand", "cuff", "hoodvest", "three", "elbow", "wide", "offsh", "hoodie")]
    + [("acc", k, 20) for k in ("glasses", "hoop", "studs", "tongue")]
)


def record_id(slot: str, key: str) -> str:
    return f"ava_{'hair' if slot in ('whole', 'male') else slot}_{key}"


def superuser_token() -> tuple[str, str]:
    email = f"tmp-ava-{secrets.token_hex(3)}@x.local"
    password = secrets.token_hex(16)
    subprocess.run([f"{PB_DIR}/pocketbase", "superuser", "create", email, password],
                   cwd=PB_DIR, check=True, capture_output=True)
    req = urllib.request.Request(f"{PB}/api/collections/_superusers/auth-with-password",
                                 data=json.dumps({"identity": email, "password": password}).encode(),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req) as r:
        return email, json.load(r)["token"]


def drop_superuser(email: str) -> None:
    subprocess.run([f"{PB_DIR}/pocketbase", "superuser", "delete", email], cwd=PB_DIR, check=False, capture_output=True)


def multipart(fields: dict[str, str], files: list[tuple[str, Path]]) -> tuple[bytes, str]:
    boundary = "----ava" + secrets.token_hex(8)
    body = b""
    for k, v in fields.items():
        body += f"--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n".encode()
    for k, path in files:
        ctype = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        body += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"; filename=\"{FILE_PREFIX}{path.name}\"\r\n"
                 f"Content-Type: {ctype}\r\n\r\n").encode() + path.read_bytes() + b"\r\n"
    return body + f"--{boundary}--\r\n".encode(), f"multipart/form-data; boundary={boundary}"


def send(method: str, url: str, token: str, body: bytes = b"", ctype: str = "application/json") -> dict:
    req = urllib.request.Request(url, data=body or None, method=method, headers={"Authorization": token, "Content-Type": ctype})
    with urllib.request.urlopen(req) as r:
        raw = r.read()
        return json.loads(raw) if raw else {}


def exists(item_id: str, token: str) -> bool:
    try:
        send("GET", f"{PB}/api/collections/catalog_items/records/{item_id}", token)
        return True
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return False
        raise


def put(item_id: str, fields: dict[str, str], files: list[tuple[str, Path]], token: str) -> dict:
    url = f"{PB}/api/collections/catalog_items/records"
    if exists(item_id, token):
        if files:
            # старые файлы целиком долой, иначе запись копит прошлые версии слоёв
            body, ctype = multipart({"files": ""}, [])
            send("PATCH", f"{url}/{item_id}", token, body, ctype)
        body, ctype = multipart(fields, files)
        return send("PATCH", f"{url}/{item_id}", token, body, ctype)
    body, ctype = multipart({**fields, "id": item_id}, files)
    return send("POST", url, token, body, ctype)


def base_fields(spec: dict, data: dict) -> dict[str, str]:
    names = spec.get("name") or {}
    return {
        "kind": "ava_item",
        "name_ru": names.get("ru", spec["key"]),
        "name_en": names.get("en", spec["key"]),
        "is_free": "false" if int(spec.get("price", 0)) > 0 else "true",
        "price": str(max(0, int(spec.get("price", 0)))),
        # поле записи; порядок в разделе приложение берёт из data.sort, а без
        # него оставляет порядок вшитой вещи
        "sort": "500",
        "min_app": "",
        "enabled": "true",
        "data": json.dumps(data, ensure_ascii=False),
    }


def upload_builtin(token: str) -> None:
    for slot, key, price in BUILTIN_PAID:
        item_id = record_id(slot, key)
        put(item_id, base_fields({"key": key, "price": price}, {"slot": slot, "key": key}), [], token)
        print(f"{item_id}: цена {price}")


def upload_dir(folder: Path, token: str) -> None:
    spec = json.loads((folder / "item.json").read_text(encoding="utf-8"))
    slot, key = spec["slot"], spec["key"]
    if slot not in SLOTS:
        sys.exit(f"незнакомый раздел {slot}")
    layers = sorted(p for p in folder.iterdir() if p.suffix.lower() in (".webp", ".png"))
    data = {k: spec[k] for k in ("slot", "key", "name", "plus", "gift", "sort", "hidden", "origin", "over_hair", "z") if k in spec}
    item_id = record_id(slot, key)
    rec = put(item_id, base_fields(spec, data), [("files", p) for p in layers], token)
    stored = rec.get("files") or []
    if len(stored) != len(layers):
        sys.exit(f"залилось {len(stored)} файлов из {len(layers)}")
    # PocketBase дописывает к имени файла хвост — слой узнаём по началу имени
    # с нашей приставкой: имя короче трёх букв (n1) он меняет по-своему.
    urls = {}
    for p in layers:
        name = next((s for s in stored if s.startswith(f"{FILE_PREFIX}{p.stem}_")), None)
        if name is None:
            sys.exit(f"не нашёл залитый файл слоя {p.name}")
        urls[p.stem] = f"{PUBLIC}/api/files/catalog_items/{item_id}/{name}"
    data["layers"] = urls
    body, ctype = multipart({"data": json.dumps(data, ensure_ascii=False)}, [])
    send("PATCH", f"{PB}/api/collections/catalog_items/records/{item_id}", token, body, ctype)
    print(f"{item_id}: слоёв {len(urls)}, цена {spec.get('price', 0)}")


def remove(spec: str, token: str) -> None:
    slot, key = spec.split(":", 1)
    item_id = record_id(slot, key)
    if not exists(item_id, token):
        print(f"{item_id}: записи нет")
        return
    send("DELETE", f"{PB}/api/collections/catalog_items/records/{item_id}", token)
    print(f"{item_id}: убрана")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--builtin", action="store_true", help="записи на вшитые платные вещи с прежними ценами")
    ap.add_argument("--dir", nargs="*", default=[], help="папки вещей (item.json + слои)")
    ap.add_argument("--remove", nargs="*", default=[], help="раздел:ключ — убрать запись")
    args = ap.parse_args()
    email, token = superuser_token()
    try:
        if args.builtin:
            upload_builtin(token)
        for d in args.dir:
            upload_dir(Path(d), token)
        for r in args.remove:
            remove(r, token)
    finally:
        drop_superuser(email)
        print("временный суперюзер удалён")


if __name__ == "__main__":
    main()
