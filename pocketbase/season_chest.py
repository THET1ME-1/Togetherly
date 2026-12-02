#!/usr/bin/env python3
"""Сезонные сундуки: когда показывать, без обновления приложения.

Сундук целиком лежит записью каталога `chest_<ключ>` (файлы и описание
кладёт upload_badges.py из папки bake_season.py). Эта команда меняет только
даты и включённость — приложение увидит изменение при следующем заходе на
экран сундука.

Запускать НА VPS (API суперюзера снаружи закрыт):
    python3 season_chest.py                          список сундуков и даты
    python3 season_chest.py hw --from 2027-10-10 --until 2027-11-01
    python3 season_chest.py hw --off                 спрятать сейчас
    python3 season_chest.py hw --on                  вернуть
    python3 season_chest.py hw --home on             на главной вместо обычного
    python3 season_chest.py hw --home off            на главной снова обычный

Сезонный фон главной (призрак за стеклом, запись `backdrop_<ключ>`) — тем же
путём с `--kind backdrop`:
    python3 season_chest.py --kind backdrop
    python3 season_chest.py hw --kind backdrop --until 2026-11-01
    python3 season_chest.py hw --kind backdrop --off
Фон приложение видит при следующем открытии (каталог приходит при запуске).

Заставка при запуске (запись `splash_<ключ>`, bake_splash.py) — `--kind splash`:
    python3 season_chest.py hw_key --kind splash --until 2026-11-01
Вне дат заставка не играет и пропадает из выбора в «Оформлении».

Праздничные дни сезона (больше попыток, своя подсказка и утренний пуш) —
файлом, запись остальных полей не трогается:
    python3 season_chest.py winter --days season_days_winter.json
    python3 season_chest.py winter --days /dev/stdin <<< '{}'    снять

Даты — по часам человека, `until` не включая: --until 2026-11-01 значит, что
31 октября сундук ещё есть, 1 ноября его уже нет. Открытия, вещи и всё
выпавшее у людей остаются при любом выключении.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import urllib.request

sys.path.insert(0, "/opt/pocketbase/tools")
from upload_badges import PB, drop_superuser, multipart, send, superuser_token  # noqa: E402

DAY = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def get(path: str, token: str) -> dict:
    req = urllib.request.Request(PB + path, headers={"Authorization": token})
    with urllib.request.urlopen(req) as r:
        return json.load(r)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("key", nargs="?", help="ключ сундука (hw)")
    ap.add_argument("--from", dest="start", help="первый день, ГГГГ-ММ-ДД")
    ap.add_argument("--until", help="день, с которого сундука уже нет, ГГГГ-ММ-ДД")
    ap.add_argument("--forever", action="store_true",
                    help="без даты окончания: идёт всегда, как заставка «Ключ» после сезона (владелец 29.11.2026)")
    ap.add_argument("--on", action="store_true", help="включить")
    ap.add_argument("--off", action="store_true", help="выключить")
    ap.add_argument("--kind", choices=("chest", "backdrop", "splash"), default="chest",
                    help="сундук, фон главной или заставка при запуске")
    ap.add_argument("--home", choices=("on", "off"), help="сундук на главной вместо обычного (только --kind chest)")
    ap.add_argument("--days", metavar="ФАЙЛ",
                    help="праздничные дни сезона из JSON (perDayOn, hintOn, pushOn — season_days.js, "
                         "chest_morning_push.py); файл заменяет эти три поля целиком, пустой {} — снимает")
    args = ap.parse_args()
    days = None
    if args.days:
        days = json.load(open(args.days, encoding="utf-8"))
        for field, by_day in days.items():
            if field not in ("perDayOn", "hintOn", "pushOn") or not isinstance(by_day, dict):
                sys.exit(f"{args.days}: незнакомое поле {field}")
            for d in by_day:
                if not DAY.match(d):
                    sys.exit(f"{args.days}: {field}.{d} — нужен вид ГГГГ-ММ-ДД")
        for d, p in (days.get("pushOn") or {}).items():
            if "ru" not in (p.get("title") or {}) or "ru" not in (p.get("body") or {}):
                sys.exit(f"{args.days}: pushOn.{d} без русского текста")
    for d in (args.start, args.until):
        if d and not DAY.match(d):
            sys.exit(f"дата {d}: нужен вид ГГГГ-ММ-ДД")
    if args.start and args.until and args.start >= args.until:
        sys.exit("--from должен быть раньше --until")

    email, token = superuser_token()
    try:
        if not args.key:
            res = get(f"/api/collections/catalog_items/records?perPage=50&filter=kind%3D'{args.kind}'", token)
            for r in res.get("items", []):
                d = r.get("data") or {}
                extra = f"  набор {d.get('set')}{'  на главной' if d.get('home') else ''}" if args.kind == "chest" else ""
                print(f"{d.get('key'):8} {'вкл ' if r.get('enabled') else 'выкл'}  {d.get('from')} — {d.get('until')}{extra}")
            return
        item = f"/api/collections/catalog_items/records/{args.kind}_{args.key}"
        rec = get(item, token)
        data = rec.get("data") or {}
        if args.start:
            data["from"] = args.start
        if args.until:
            data["until"] = args.until
        if args.forever:
            data["until"] = ""
        if args.home and args.kind == "chest":
            data["home"] = args.home == "on"
        if days is not None:
            for field in ("perDayOn", "hintOn", "pushOn"):
                data.pop(field, None)
                if days.get(field):
                    data[field] = days[field]
        fields = {"data": json.dumps(data, ensure_ascii=False)}
        if args.on or args.off:
            fields["enabled"] = "true" if args.on else "false"
        body, ctype = multipart(fields, [])
        send("PATCH", PB + item, token, body, ctype)
        on = args.on or (not args.off and rec.get("enabled"))
        print(f"{args.key}: {'включён' if on else 'выключен'}, {data.get('from')} — {data.get('until')} (не включая)")
        if data.get("perDayOn"):
            print("праздничные дни:", ", ".join(f"{d} — {n}" for d, n in sorted(data["perDayOn"].items())))
    finally:
        drop_superuser(email)


if __name__ == "__main__":
    main()
