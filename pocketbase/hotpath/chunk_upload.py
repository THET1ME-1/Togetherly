"""Загрузка больших вложений чата частями (скрепка, 12.12.2026).

Видео и файлы бывают по сотне мегабайт, а мобильная сеть рвётся. Телефон
шлёт файл кусками по [CHUNK]; после обрыва спрашивает, сколько дошло, и
продолжает с этого места, а не с нуля. Когда дошло всё, hotpath сам кладёт
собранный файл в `media` PocketBase токеном человека (маршруты — в
hotpath.py, здесь — склад частей без сети).

Части лежат в `<папка>/<номер>.part`, описание — в `<номер>.json`.
Брошенные старше суток убирает [ChunkStore.cleanup].
"""

import json
import os
import re
import secrets
import time
from dataclasses import dataclass

CHUNK = 4 * 1024 * 1024
ВИДЫ = {"chat_photo", "chat_video", "chat_file", "chat_audio", "chat_thumb"}
_НОМЕР = re.compile(r"^[a-z0-9]{24}$")


class UploadError(Exception):
    def __init__(self, status: int, message: str, received: int | None = None):
        super().__init__(message)
        self.status = status
        self.message = message
        self.received = received


@dataclass
class Assembled:
    path: str
    name: str
    mime: str
    kind: str
    group_id: str
    size: int


def _чистое_имя(name: str) -> str:
    """Имя файла без путей и управляющих символов, не длиннее 120."""
    base = os.path.basename(str(name or "").replace("\\", "/")).strip()
    base = re.sub(r"[\x00-\x1f/]", "", base)
    return (base or "file")[:120]


class ChunkStore:
    # Столько незаконченных загрузок разом держит один человек: альбом из
    # десяти больших видео плюс запас.
    ACTIVE_MAX = 12

    def __init__(self, folder: str, clock=time.time):
        self.folder = folder
        self.clock = clock
        os.makedirs(folder, exist_ok=True)

    def _paths(self, номер: str) -> tuple[str, str]:
        if not _НОМЕР.match(номер or ""):
            raise UploadError(404, "upload not found")
        return (os.path.join(self.folder, номер + ".part"),
                os.path.join(self.folder, номер + ".json"))

    def _meta(self, uid: str, номер: str) -> dict:
        part, meta = self._paths(номер)
        try:
            with open(meta, encoding="utf-8") as f:
                m = json.load(f)
        except (OSError, ValueError):
            raise UploadError(404, "upload not found")
        if m.get("uid") != uid:
            # Чужую загрузку не видно вовсе, как и в PocketBase.
            raise UploadError(404, "upload not found")
        return m

    def _received(self, номер: str) -> int:
        part, _ = self._paths(номер)
        try:
            return os.path.getsize(part)
        except OSError:
            return 0

    def _active(self, uid: str) -> int:
        n = 0
        for name in os.listdir(self.folder):
            if not name.endswith(".json"):
                continue
            try:
                with open(os.path.join(self.folder, name), encoding="utf-8") as f:
                    if json.load(f).get("uid") == uid:
                        n += 1
            except (OSError, ValueError):
                continue
        return n

    def start(self, uid: str, groups: frozenset, *, name: str, size: int, mime: str,
              group_id: str, kind: str, max_bytes: int) -> str:
        if kind not in ВИДЫ:
            raise UploadError(400, "unknown kind")
        if not isinstance(size, int) or size <= 0:
            raise UploadError(400, "empty file")
        if size > max_bytes:
            raise UploadError(413, "file too large")
        if group_id not in groups:
            raise UploadError(403, "not in this pair")
        if self._active(uid) >= self.ACTIVE_MAX:
            raise UploadError(429, "too many uploads")
        номер = secrets.token_hex(12)
        part, meta = self._paths(номер)
        open(part, "wb").close()
        with open(meta, "w", encoding="utf-8") as f:
            json.dump({"uid": uid, "group_id": group_id, "name": _чистое_имя(name),
                       "mime": str(mime or "")[:120], "kind": kind, "size": size,
                       "created": self.clock()}, f)
        return номер

    def status(self, uid: str, номер: str) -> int:
        self._meta(uid, номер)
        return self._received(номер)

    def put(self, uid: str, номер: str, offset: int, data: bytes) -> int:
        """Дописать кусок с [offset]. Повтор уже дошедшего куска — не ошибка
        (ответ на прошлый запрос мог потеряться). Иное смещение — 409 с тем,
        сколько дошло."""
        m = self._meta(uid, номер)
        received = self._received(номер)
        if offset + len(data) <= received and offset < received:
            return received
        if offset != received:
            raise UploadError(409, "wrong offset", received=received)
        if received + len(data) > m["size"]:
            raise UploadError(413, "more than declared", received=received)
        part, _ = self._paths(номер)
        with open(part, "ab") as f:
            f.write(data)
        return received + len(data)

    def finish(self, uid: str, номер: str) -> Assembled:
        m = self._meta(uid, номер)
        received = self._received(номер)
        if received != m["size"]:
            raise UploadError(409, "upload incomplete", received=received)
        part, _ = self._paths(номер)
        return Assembled(path=part, name=m["name"], mime=m["mime"], kind=m["kind"],
                         group_id=m["group_id"], size=m["size"])

    def drop(self, номер: str) -> None:
        for p in self._paths(номер):
            try:
                os.remove(p)
            except OSError:
                pass

    def cleanup(self, older_than_s: float) -> int:
        """Убрать брошенные загрузки старше [older_than_s]. Сколько убрано."""
        n = 0
        граница = self.clock() - older_than_s
        for name in os.listdir(self.folder):
            if not name.endswith(".json"):
                continue
            номер = name[:-5]
            try:
                with open(os.path.join(self.folder, name), encoding="utf-8") as f:
                    created = float(json.load(f).get("created") or 0)
            except (OSError, ValueError):
                created = 0
            if created < граница:
                self.drop(номер)
                n += 1
        return n
