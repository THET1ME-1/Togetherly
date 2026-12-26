"""Гадание пары: правила без сети и базы (24.12.2026).

Страница togetherly.day/fortune рисует стол, карты и небо и сама складывает
ответ. Серверу остаётся записать, что случилось, раздать это обоим и не дать
записать лишнего. Здесь проверки и сборка записи, маршрут — в hotpath.py.
"""
import json
import re
from datetime import datetime, timedelta, timezone

КАМНИ = ("love", "day", "next", "wish")
ВОПРОС_ДО = 70
ЗАПИСЬ_ДО = 80
КАРТ_ДО = 8          # четыре камня, по карте на камень, и запас
В_ДЕНЬ_ДО = 200      # пара столько не нагадает, а скрипт упрётся
_ИМЯ = re.compile(r"^[a-z0-9_]{1,24}$")
_ФАЙЛ = re.compile(r"^[a-z0-9_]{1,40}\.webp$")
_НОМЕР = re.compile(r"^[a-z0-9]{10,20}$")
_ФОТО = re.compile(r"^pb://media/[a-z0-9]{10,20}/[A-Za-z0-9_.\-]{1,160}$")


class Отказ(Exception):
    """Запрос не принят: текст уходит приложению."""


def номер(v) -> str:
    v = str(v or "")
    if not _НОМЕР.match(v):
        raise Отказ("bad id")
    return v


def вопрос(v) -> str:
    return re.sub(r"\s+", " ", str(v or "")).strip()[:ВОПРОС_ДО]


def камень(v) -> str:
    if v not in КАМНИ:
        raise Отказ("bad stone")
    return v


def карта(v, uid: str, k: str) -> dict:
    """Карту выбирает страница: колода с памятью живёт у неё. Набор карт
    растёт без сервера, поэтому проверяется вид имени, а не список."""
    if not isinstance(v, dict) or not _ИМЯ.match(str(v.get("id") or "")):
        raise Отказ("bad card")
    return {"id": v["id"], "w": uid, "k": k, **({"r": 1} if v.get("r") else {})}


def _число(v, a, b) -> float:
    try:
        v = float(v)
    except (TypeError, ValueError):
        raise Отказ("bad star")
    if not a <= v <= b:
        raise Отказ("bad star")
    return round(v, 4)


def звезда(v, первая: bool) -> dict:
    """Место одиночной звезды присылает страница: она знает, где на небе
    свободно. Оно хранится и у первой за день: если созвездия месяца уже
    собраны, звезда встанет туда."""
    v = v if isinstance(v, dict) else {}
    return {"f": 1 if первая else 0, "ra": _число(v.get("ra", 0), -360, 360),
            "de": _число(v.get("de", 0), -90, 90), "m": _число(v.get("m", 3.5), -2, 6)}


def день(пояс_мин, сейчас: datetime | None = None) -> str:
    """Календарный день спросившего: смещение его часов в минутах."""
    try:
        м = max(-14 * 60, min(14 * 60, int(пояс_мин)))
    except (TypeError, ValueError):
        м = 0
    return ((сейчас or datetime.now(timezone.utc)) + timedelta(minutes=м)).date().isoformat()


def колода(v) -> str | None:
    """Память колоды — как прислала страница, но не больше 4 КБ."""
    if not isinstance(v, dict):
        return None
    s = json.dumps(v, ensure_ascii=False, separators=(",", ":"))
    return s if len(s) <= 4096 else None


def настройка(v) -> str | None:
    v = str(v if v is not None else "")
    return v if v == "" or _ФАЙЛ.match(v) or _ИМЯ.match(v) else None


def фото(v) -> str:
    v = str(v or "")
    if v and not _ФОТО.match(v):
        raise Отказ("bad photo")
    return v


def запись(row) -> dict:
    """Строка базы → то, что видит страница."""
    def j(v):
        return json.loads(v) if isinstance(v, str) else (v or [])
    return {"id": row["id"], "uid": row["uid"], "ask": row["ask"], "s": j(row["stones"]), "c": j(row["cards"]),
            "st": j(row["stars"]), "day": row["day"].isoformat() if hasattr(row["day"], "isoformat") else str(row["day"]),
            "mark": row["mark"], "note": row["note"], "photo": row["photo"],
            "at": int(row["created"].timestamp() * 1000)}


def коротко(row, uid: str) -> list:
    """Гадание для счёта карт за всё время: день, отметка, карты [кто, моя ли, камень]."""
    карты = json.loads(row["cards"]) if isinstance(row["cards"], str) else (row["cards"] or [])
    return [row["day"].isoformat() if hasattr(row["day"], "isoformat") else str(row["day"]), row["mark"],
            [[к.get("id") or "", 1 if к.get("w") == uid else 0, к.get("k") or ""] for к in карты]]


def допущен(список: dict, uid: str) -> bool:
    """Кому гадание открыто: всем (`all`) или людям из списка (`uids`)."""
    return bool(список.get("all")) or uid in (список.get("uids") or [])
