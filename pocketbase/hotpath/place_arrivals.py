"""Наши точки (TOG-7, 12.12.2026): «Аня пришла домой», «Аня ушла с работы».

Точки пара отмечает сама (коллекция `pair_points`): название, значок, место,
зона, чей приход считать, сообщать ли о приходе и об уходе. Пока точек нет —
нет и пушей: ничего не навязывается.

Срабатывает на сервере, на точке показа места, которую телефон и так пишет
раз в 2 минуты: ни нового разрешения на фоновую геопозицию, ни лишнего
расхода батареи. Здесь — чистые правила, без базы:

* вход — две точки подряд внутри зоны (одна точка — дрожание GPS);
* уход — дальше зоны с запасом 150 м, иначе человек у края «уходил» бы и
  «приходил» каждые две минуты;
* по одной точке пуш о приходе и пуш об уходе — не чаще раза в час;
* неточная точка (хуже 100 м) ничего не меняет и счёт не сбивает;
* «чей приход»: `both` — оба, иначе только этот человек;
* о приходе молчим, если второй уже там (`вместе`) — это решает вызывающий.
"""
from __future__ import annotations

import math

ЗАПАС_УХОДА_М = 150
НЕ_ЧАЩЕ_МС = 3_600_000
ТОЧНОСТЬ_М = 100
ЗОНА_МИН_М, ЗОНА_МАКС_М = 50, 1000
ВМЕСТЕ_М = 300
СВЕЖАЯ_МС = 15 * 60_000
# Точке режима покоя (`still`) верим дольше: телефон не шлёт точек, пока
# человек на месте. Дольше 12 часов он мог и разрядиться.
ПОКОЙ_МС = 12 * 3_600_000
# Отметки отправленного старше суток не нужны — чистим, чтобы состояние не росло.
ПАМЯТЬ_МС = 86_400_000


def метры(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Расстояние по дуге большого круга."""
    r = 6_371_008.8
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(min(1.0, math.sqrt(a)))


def точки_из_рядов(ряды) -> list[dict]:
    """Ряды `pair_points` → точки для [решить]. Без места — мимо, зона в
    пределах 50–1000 м."""
    out = []
    for р in ряды:
        lat, lng = р.get("lat"), р.get("lng")
        if not isinstance(lat, (int, float)) or not isinstance(lng, (int, float)):
            continue
        if lat == 0 and lng == 0:
            continue
        радиус = р.get("radius")
        радиус = float(радиус) if isinstance(радиус, (int, float)) and радиус > 0 else 200.0
        out.append({
            "id": str(р.get("id") or ""),
            "name": str(р.get("name") or "").strip(),
            "icon": str(р.get("icon") or "").strip(),
            "lat": float(lat),
            "lng": float(lng),
            "radius": min(ЗОНА_МАКС_М, max(ЗОНА_МИН_М, радиус)),
            "who": str(р.get("who") or "both"),
            "arrive": р.get("notify_arrive") is not False,
            "leave": р.get("notify_leave") is True,
        })
    return out


def решить(состояние: dict, точка: dict, точки: list[dict], uid: str,
           сейчас_мс: int) -> tuple[dict, list[tuple[str, dict]]]:
    """Новое состояние человека [uid] и события `("arrive"|"leave", точка)`.

    Состояние — `{place_id, cand, cand_n, pushed: {"in:<id>"|"out:<id>": мс}}`:
    где человек, какая точка-кандидат на вход и сколько раз подряд он в ней,
    когда о чём уже говорили.
    """
    точность = точка.get("accuracy")
    if isinstance(точность, (int, float)) and точность > ТОЧНОСТЬ_М:
        return состояние, []
    lat, lng = точка.get("lat"), точка.get("lng")
    if not isinstance(lat, (int, float)) or not isinstance(lng, (int, float)):
        return состояние, []

    отправлено = {k: v for k, v in (состояние.get("pushed") or {}).items()
                  if isinstance(v, (int, float)) and сейчас_мс - v < ПАМЯТЬ_МС}
    было = str(состояние.get("place_id") or "")
    по_id = {т["id"]: т for т in точки}
    события: list[tuple[str, dict]] = []

    def можно(ключ: str) -> bool:
        последний = отправлено.get(ключ)
        return последний is None or сейчас_мс - последний >= НЕ_ЧАЩЕ_МС

    def считается(т: dict) -> bool:
        return т["who"] in ("both", uid)

    # Внутри прежней точки (с запасом) — ничего нового.
    if было:
        т = по_id.get(было)
        if т is None:
            было = ""  # точку удалили — просто забываем
        elif метры(lat, lng, т["lat"], т["lng"]) <= т["radius"] + ЗАПАС_УХОДА_М:
            return {"place_id": было, "cand": "", "cand_n": 0, "pushed": отправлено}, []
        else:
            if т["leave"] and считается(т) and можно("out:" + т["id"]):
                события.append(("leave", т))
                отправлено["out:" + т["id"]] = сейчас_мс
            было = ""

    # Ближайшая точка, в зону которой попали.
    внутри, до = None, math.inf
    for т in точки:
        d = метры(lat, lng, т["lat"], т["lng"])
        if d <= т["radius"] and d < до:
            внутри, до = т, d
    if внутри is None:
        return {"place_id": "", "cand": "", "cand_n": 0, "pushed": отправлено}, события

    n = (int(состояние.get("cand_n") or 0) + 1) if состояние.get("cand") == внутри["id"] else 1
    if n < 2:
        return {"place_id": "", "cand": внутри["id"], "cand_n": n, "pushed": отправлено}, события
    if внутри["arrive"] and считается(внутри) and можно("in:" + внутри["id"]):
        события.append(("arrive", внутри))
        отправлено["in:" + внутри["id"]] = сейчас_мс
    return {"place_id": внутри["id"], "cand": "", "cand_n": 0, "pushed": отправлено}, события


def вместе(точка: dict, второй: dict | None, сейчас_мс: int) -> bool:
    """Второй тоже здесь: его точка свежая (15 минут; точка режима покоя —
    12 часов: телефон сам выключил геопозицию, человек на месте) и ближе 300 м."""
    if not второй:
        return False
    when = второй.get("updatedAt")
    срок = ПОКОЙ_МС if второй.get("still") is True else СВЕЖАЯ_МС
    if not isinstance(when, (int, float)) or сейчас_мс - when > срок:
        return False
    try:
        return метры(точка["lat"], точка["lng"], второй["lat"], второй["lng"]) <= ВМЕСТЕ_М
    except (KeyError, TypeError):
        return False
