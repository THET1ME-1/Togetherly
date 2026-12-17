"""Распродажа Togetherly+ и подарка в Google Play: снизить цену и вернуть.

Скидочные предложения Play не годятся: плагин покупок их не выбирает, и
старые сборки платили бы полную цену. Поэтому на время акции меняется сама
цена во всех регионах, а прежние цены лежат в снимке и возвращаются из него
один в один.

Работает и на ноутбуке, и на сервере (там нет google-auth, токен подписывается
через PyJWT, как в play_refunds.py).

    python3 plus_sale.py start 25 [--commit]   снимок цен и скидка 25 %
    python3 plus_sale.py restore [--commit]    вернуть цены из снимка
    python3 plus_sale.py show                  текущие цены по регионам
"""

import copy
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

PKG = "com.togetherly.love"
BASE = f"https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PKG}"
PRODUCTS = ("togetherly_plus", "togetherly_plus_gift")
KEYS = (
    os.environ.get("PLAY_KEY", ""),
    str(Path.home() / "keys" / "togetherly-play-access.json"),
    "/opt/play-service-account.json",
)
SNAPSHOT = Path(os.environ.get(
    "PLUS_SALE_SNAPSHOT", Path(__file__).parent / "plus_sale_snapshot.json"))

# Валюты без копеек: цена в них только целая.
WHOLE = {"JPY", "KRW", "VND", "IDR", "CLP", "COP", "HUF", "KZT", "UGX", "TZS",
         "PYG", "ISK", "XOF", "XAF", "RWF", "MMK", "LKR", "IQD", "KES", "NGN"}


# Токен сервисного аккаунта
def token():
    import jwt

    path = next(p for p in KEYS if p and Path(p).exists())
    key = json.load(open(path))
    now = int(time.time())
    assertion = jwt.encode(
        {"iss": key["client_email"],
         "scope": "https://www.googleapis.com/auth/androidpublisher",
         "aud": "https://oauth2.googleapis.com/token", "iat": now, "exp": now + 600},
        key["private_key"], algorithm="RS256")
    body = urllib.parse.urlencode({
        "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
        "assertion": assertion}).encode()
    with urllib.request.urlopen(urllib.request.Request(
            "https://oauth2.googleapis.com/token", data=body), timeout=30) as res:
        return json.load(res)["access_token"]


def call(path, tok, method="GET", body=None):
    req = urllib.request.Request(
        BASE + path, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": "Bearer " + tok,
                 "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as res:
            raw = res.read().decode()
            return res.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()[:600]


# Деньги Play: units + nanos ↔ Decimal
def money(price):
    return Decimal(int(price.get("units", 0) or 0)) + \
        Decimal(int(price.get("nanos", 0) or 0)) / Decimal(10 ** 9)


def put_money(price, value):
    units = int(value)
    nanos = int(((value - units) * 10 ** 9).to_integral_value(ROUND_HALF_UP))
    price["units"] = str(units)
    if nanos:
        price["nanos"] = nanos
    else:
        price.pop("nanos", None)


def sale_price(value, currency, percent):
    raw = value * (Decimal(100 - percent) / Decimal(100))
    # Крупные суммы до десятков: 4120 ₸ вместо 4118 ₸
    if raw >= 1000:
        return (raw / 10).quantize(Decimal("1"), ROUND_HALF_UP) * 10
    if currency in WHOLE or raw >= 100:
        return raw.quantize(Decimal("1"), ROUND_HALF_UP)
    return raw.quantize(Decimal("0.01"), ROUND_HALF_UP)


def regions(product):
    for opt in product.get("purchaseOptions", []):
        for cfg in opt.get("regionalPricingAndAvailabilityConfigs", []):
            if cfg.get("price"):
                yield opt.get("purchaseOptionId"), cfg


def save(product, tok):
    st, res = call("/oneTimeProducts:batchUpdate", tok, "POST", {
        "requests": [{
            "oneTimeProduct": product,
            "updateMask": "purchaseOptions",
            "regionsVersion": product.get("regionsVersion", {"version": "2025/03"}),
            "allowMissing": False,
        }],
    })
    if st != 200:
        print("   отказ Play:", st, str(res)[:400])
        return False
    return True


def fetch(pid, tok):
    st, product = call(f"/oneTimeProducts/{pid}", tok)
    if st != 200:
        raise SystemExit(f"{pid}: не прочитать товар — {st} {product}")
    return product


# start: снимок и скидка
def start(percent, commit):
    tok = token()
    if SNAPSHOT.exists():
        raise SystemExit(f"снимок {SNAPSHOT} уже есть: акция идёт, сначала restore")
    products = {pid: fetch(pid, tok) for pid in PRODUCTS}
    if commit:
        SNAPSHOT.write_text(json.dumps(
            {"taken": time.strftime("%Y-%m-%d %H:%M:%S"), "percent": percent,
             "products": products}, ensure_ascii=False, indent=1))
        print("снимок цен:", SNAPSHOT)

    for pid, original in products.items():
        product = copy.deepcopy(original)
        shown = 0
        for opt_id, cfg in regions(product):
            p = cfg["price"]
            old = money(p)
            new = sale_price(old, p.get("currencyCode"), percent)
            put_money(p, new)
            if cfg["regionCode"] in ("RU", "US", "DE", "BY", "KZ", "UA", "MD") :
                print(f"   {pid}/{opt_id} {cfg['regionCode']}: {old} → {new} {p['currencyCode']}")
                shown += 1
        total = sum(1 for _ in regions(product))
        print(f"{pid}: скидка {percent} % в {total} регионах")
        if commit and not save(product, tok):
            raise SystemExit(1)
    if not commit:
        print("\nсухой прогон — добавь --commit")


# restore: прежние цены из снимка
def restore(commit):
    tok = token()
    snap = json.loads(SNAPSHOT.read_text())
    for pid, saved in snap["products"].items():
        live = fetch(pid, tok)
        live["purchaseOptions"] = saved["purchaseOptions"]
        print(f"{pid}: возвращаю цены от {snap['taken']}")
        if commit and not save(live, tok):
            raise SystemExit(1)
    if commit:
        SNAPSHOT.rename(SNAPSHOT.with_suffix(".done.json"))
        print("готово, снимок отложен в", SNAPSHOT.with_suffix(".done.json"))
    else:
        print("\nсухой прогон — добавь --commit")


def show():
    tok = token()
    for pid in PRODUCTS:
        for opt_id, cfg in regions(fetch(pid, tok)):
            if cfg["regionCode"] in ("RU", "US", "DE", "BY", "KZ", "UA", "MD", "FR"):
                print(pid, opt_id, cfg["regionCode"], money(cfg["price"]), cfg["price"]["currencyCode"])


if __name__ == "__main__":
    args = sys.argv[1:]
    commit = "--commit" in args
    if args and args[0] == "start":
        start(int(args[1]), commit)
    elif args and args[0] == "restore":
        restore(commit)
    else:
        show()
