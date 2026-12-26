# -*- coding: utf-8 -*-
"""Паузы счёта отношений в таймерах пары (`groups.timers`, 26.12.2026).

Телефон пишет таймер целиком. Сборки до пауз поля `pauses` не знают: сменил
партнёр на такой сборке название — и пауза пропала бы у обоих. Свежие сборки шлют
поле всегда, пустым тоже, поэтому его отсутствие значит «не знаю», а не «снял».
"""
import json


def _список(x):
    if isinstance(x, str):
        try:
            x = json.loads(x)
        except ValueError:
            return []
    return x if isinstance(x, list) else []


def вернуть_паузы(новые, прежние):
    """Присланные таймеры, где пропущенные паузы взяты с сервера."""
    if not isinstance(новые, list):
        return новые
    паузы = {t["id"]: t["pauses"] for t in _список(прежние)
             if isinstance(t, dict) and t.get("id") and t.get("pauses")}
    return [
        {**t, "pauses": паузы[t["id"]]}
        if isinstance(t, dict) and "pauses" not in t and t.get("id") in паузы else t
        for t in новые
    ]
