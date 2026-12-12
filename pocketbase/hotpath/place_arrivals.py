"""«Пришла в наше место» (TOG-7, 12.12.2026): когда партнёр приходит в место
из ваших воспоминаний, второму приходит пуш.

Срабатывает на сервере, на точке, которую телефон и так пишет раз в 2 минуты,
пока включён показ места: ни нового разрешения на фоновую геопозицию, ни
лишнего расхода батареи. Здесь — чистые правила, без базы:

* место — воспоминание с координатами (секретные и запечатанные капсулы — нет:
  пуш виден на экране блокировки);
* «пришла» — ближе 150 м к месту; «ушла» — дальше 300 м: запас против дрожания
  GPS, иначе человек у края места «приходил» бы каждые две минуты;
* по одному месту — не чаще раза в 6 часов;
* неточная точка (точность хуже 100 м) состояние не меняет;
* вы оба на месте (точка второго свежая и рядом) — пуш не нужен.
"""
from __future__ import annotations

import math
from datetime import datetime, timezone

ПРИШЛА_М = 150
УШЛА_М = 300
НЕ_ЧАЩЕ_МС = 6 * 3_600_000
ТОЧНОСТЬ_М = 100
ВМЕСТЕ_М = 300
СВЕЖАЯ_МС = 15 * 60_000
# Отметки отправленного старше этого не нужны — чистим, чтобы состояние не росло.
ПАМЯТЬ_МС = 2 * 86_400_000


def метры(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Расстояние по дуге большого круга."""
    r = 6_371_008.8
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(min(1.0, math.sqrt(a)))


def _мс(значение) -> int | None:
    """Дата из json воспоминания (ISO или миллисекунды) в мс; не разобрали — None."""
    if значение in (None, ""):
        return None
    if isinstance(значение, (int, float)):
        return int(значение)
    try:
        d = datetime.fromisoformat(str(значение).replace("Z", "+00:00"))
    except ValueError:
        return None
    if d.tzinfo is None:
        d = d.replace(tzinfo=timezone.utc)
    return int(d.timestamp() * 1000)


def места_из_воспоминаний(ряды, сейчас_мс: int) -> list[dict]:
    """[ряды] — `(id, data, created_at)` из `memories`. Отдаёт места:
    `{id, lat, lng, title, place}`."""
    out = []
    for номер, data, _ in ряды:
        d = data if isinstance(data, dict) else {}
        lat, lng = d.get("latitude"), d.get("longitude")
        if not isinstance(lat, (int, float)) or not isinstance(lng, (int, float)):
            continue
        if lat == 0 and lng == 0:
            continue
        if d.get("isSecret") is True:
            continue
        if d.get("sealed") is True:
            открыть = _мс(d.get("openAt"))
            if открыть is not None and открыть > сейчас_мс:
                continue
        out.append({
            "id": str(номер),
            "lat": float(lat),
            "lng": float(lng),
            "title": str(d.get("title") or "").strip(),
            "place": str(d.get("locationName") or "").strip(),
        })
    return out


def _ближайшее(места: list[dict], lat: float, lng: float) -> tuple[dict | None, float]:
    лучшее, до = None, math.inf
    for м in места:
        d = метры(lat, lng, м["lat"], м["lng"])
        if d < до:
            лучшее, до = м, d
    return лучшее, до


def решить(состояние: dict, точка: dict, места: list[dict], сейчас_мс: int) -> tuple[dict, dict | None]:
    """Новое состояние человека и место, о котором слать пуш (или None).

    Состояние — `{place_id, pushed: {id места: мс}}`: где человек сейчас и
    когда о каком месте уже говорили.
    """
    точность = точка.get("accuracy")
    if isinstance(точность, (int, float)) and точность > ТОЧНОСТЬ_М:
        return состояние, None
    lat, lng = точка.get("lat"), точка.get("lng")
    if not isinstance(lat, (int, float)) or not isinstance(lng, (int, float)):
        return состояние, None

    было = str(состояние.get("place_id") or "")
    отправлено = {k: v for k, v in (состояние.get("pushed") or {}).items()
                  if isinstance(v, (int, float)) and сейчас_мс - v < ПАМЯТЬ_МС}

    # Ещё в прежнем месте (с запасом) — ничего нового.
    if было:
        прежнее = next((м for м in места if м["id"] == было), None)
        if прежнее and метры(lat, lng, прежнее["lat"], прежнее["lng"]) <= УШЛА_М:
            return {"place_id": было, "pushed": отправлено}, None

    место, до = _ближайшее(места, lat, lng)
    if место is None or до > ПРИШЛА_М:
        return {"place_id": "", "pushed": отправлено}, None

    пуш = None
    последний = отправлено.get(место["id"])
    if последний is None or сейчас_мс - последний >= НЕ_ЧАЩЕ_МС:
        пуш = место
        отправлено[место["id"]] = сейчас_мс
    return {"place_id": место["id"], "pushed": отправлено}, пуш


def вместе(точка: dict, второй: dict | None, сейчас_мс: int) -> bool:
    """Второй тоже здесь: его точка свежая (15 минут) и ближе 300 м."""
    if not второй:
        return False
    when = второй.get("updatedAt")
    if not isinstance(when, (int, float)) or сейчас_мс - when > СВЕЖАЯ_МС:
        return False
    try:
        return метры(точка["lat"], точка["lng"], второй["lat"], второй["lng"]) <= ВМЕСТЕ_М
    except (KeyError, TypeError):
        return False
