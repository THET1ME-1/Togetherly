# Новогодняя заставка `splash_ny_gust`: только тестерам или всем.
#   python3 splash_ny_switch.py tester   — выключена, в наборе winter, без даты начала:
#                                           её грузят только телефоны тестеров из
#                                           .season_preview.json (сборки с 1.45.0 (273)
#                                           догружают записи набора даже выключенными),
#                                           и играет она сразу;
#   python3 splash_ny_switch.py all [ДАТА] — включена всем, с 1 декабря (или с ДАТЫ) и без конца.
# Просьба владельца 29.11.2026: «Ты мне её включи только». season_items.py
# заставки не трогает (только frame, badge, gift, wear), поэтому переключение — здесь.
# Лежит рядом с upload_badges.py (/opt/pocketbase/tools) и берёт его вход.
import json
import sys
import urllib.request

from upload_badges import PB, drop_superuser, multipart, superuser_token

ID = "splash_ny_gust"


def main() -> None:
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode not in ("tester", "all"):
        sys.exit("режим: tester или all")
    email, token = superuser_token()
    try:
        url = f"{PB}/api/collections/catalog_items/records/{ID}"
        with urllib.request.urlopen(urllib.request.Request(url, headers={"Authorization": token})) as r:
            row = json.load(r)
        data = row["data"] if isinstance(row["data"], dict) else json.loads(row["data"])
        data["set"] = "winter"
        # После сезона (с 16 января) — только тем, кто заходил в декабре:
        # отметку ny2026 ставит season_keep_mark.py. Сборки до этой правила не
        # знают и показывают заставку по датам.
        data["keep"] = "ny2026"
        data["keep_from"] = "2027-01-16"
        # Встаёт у всех сама один раз (LaunchSplashService.autoSelect), владелец
        # 29.11.2026: «у всех 1 декабря автоматически… обратно само не встанет».
        data["auto"] = True
        # Дата начала — вторым словом (`all 2026-11-30`): владелец 30.11.2026
        # велел включить всем в тот же день, не дожидаясь декабря.
        data["from"] = "" if mode == "tester" else (sys.argv[2] if len(sys.argv) > 2 else "2026-12-01")
        if mode == "all":
            # конца нет: после сезона заставку держит отметка, а не дата
            data["until"] = ""
        body, ctype = multipart({"enabled": "false" if mode == "tester" else "true",
                                 "data": json.dumps(data, ensure_ascii=False)}, [])
        req = urllib.request.Request(url, data=body, method="PATCH",
                                     headers={"Authorization": token, "Content-Type": ctype})
        with urllib.request.urlopen(req) as r:
            out = json.load(r)
        got = out["data"] if isinstance(out["data"], dict) else json.loads(out["data"])
        print(f"{ID}: {mode}, enabled={out['enabled']}, from={got.get('from')!r}, until={got.get('until')!r}, "
              f"set={got.get('set')}, keep={got.get('keep')} с {got.get('keep_from')}")
    finally:
        drop_superuser(email)


if __name__ == "__main__":
    main()
