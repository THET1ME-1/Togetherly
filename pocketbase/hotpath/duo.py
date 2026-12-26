"""Совместимость пары: правила без сети и базы (27.12.2026).

Небо, слова и вопросы живут на странице togetherly.day/fortune. Сервер помнит
даты, раунды «кто из вас» и звёзды и следит, чтобы ответ партнёра нельзя было
подсмотреть до своего.
"""
import re
from datetime import date

from fortune import Отказ

СФЕРЫ = ("sun", "moon", "mercury", "venus", "mars", "saturn")
ВОПРОСОВ_В_РАУНДЕ = 3
ВОПРОСОВ_ДО = 60         # номера вопросов сферы, запас на новые
ЗВЁЗД_В_СФЕРЕ = 3
РАУНДОВ_В_ДЕНЬ_ДО = 60
ГОД_ОТ = 1940
МОЛОЖЕ_НЕ_БЫВАЕТ = 8     # год рождения «в этом году» — это дата знакомства, а не рождения
_ДАТА = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def сфера(v) -> str:
    if v not in СФЕРЫ:
        raise Отказ("bad sphere")
    return v


def вопросы(v) -> list:
    if (not isinstance(v, list) or len(v) != ВОПРОСОВ_В_РАУНДЕ or len(set(map(str, v))) != len(v)
            or not all(type(n) is int and 0 <= n < ВОПРОСОВ_ДО for n in v)):
        raise Отказ("bad questions")
    return v


def дата(v, год: int) -> str:
    v = v if isinstance(v, str) else ""
    try:
        if not _ДАТА.match(v) or not ГОД_ОТ <= date.fromisoformat(v).year <= год - МОЛОЖЕ_НЕ_БЫВАЕТ:
            raise ValueError
    except ValueError:
        raise Отказ("bad date")
    return v


def из_профиля(v, год: int) -> str:
    """Дата профиля, если в неё можно верить: у трёх процентов там год
    знакомства или 1920-й. Такую спросим за столом заново."""
    try:
        return дата(v[:10] if isinstance(v, str) else "", год)
    except Отказ:
        return ""


def даты(люди: list, профили: dict, вписанные: dict, год: int) -> dict:
    """Своя дата важнее той, что вписал партнёр."""
    итог = {}
    for ч in люди:
        своя = из_профиля(профили.get(ч), год)
        итог[ч] = {"d": своя or из_профиля(вписанные.get(ч), год), "own": 1 if своя else 0}
    return итог


def ответ(v, люди: list) -> list:
    if not isinstance(v, list) or len(v) != ВОПРОСОВ_В_РАУНДЕ or not all(isinstance(ч, str) and ч in люди for ч in v):
        raise Отказ("bad answer")
    return v


def совпали(ответы: dict) -> int | None:
    """Сколько раз оба назвали одного и того же. None — ответили не оба."""
    if len(ответы) < 2:
        return None
    а, б = list(ответы.values())[:2]
    return sum(x == y for x, y in zip(а, б))


def прибавить(звёзды: dict, k: str, n: int) -> dict:
    return {**звёзды, k: min(ЗВЁЗД_В_СФЕРЕ, int(звёзды.get(k) or 0) + n)}


def раунд(r: dict, кому: str | None) -> dict:
    """Раунд глазами человека; None — для общего канала пары."""
    ответы = r["answers"]
    готов = len(ответы) >= 2
    return {"id": r["id"], "k": r["k"], "q": r["q"], "uid": r["uid"],
            "a": ответы if готов else {ч: о for ч, о in ответы.items() if ч == кому},
            "in": sorted(ответы), "done": 1 if готов else 0,
            "seen": 1 if кому and r["seen"].get(кому) else 0, "day": r["day"], "at": r["created_ms"]}
