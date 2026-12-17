"""Распродажа Togetherly+ и подарка в App Store расписанием цен.

Apple умеет цену с датой конца: скидочная точка действует с сегодняшнего дня
до END, а с END снова стоит прежняя. Возвращать руками ничего не надо.

    python3 asc_plus_sale.py [--commit]
"""
import sys
sys.path.insert(0, str(__import__("pathlib").Path(__file__).parent))
import asc
from asc_reprice import IAPS, point_for

END = "2027-01-09"  # последний день скидки — 8 января
SALE = {"USA": 7.49, "DEU": 7.49, "RUS": 675.0}
FULL = {"USA": 10.0, "DEU": 10.0, "RUS": 900.0}


def schedule(pid, iid, tok, dry):
    points = {}
    for kind, table in (("sale", SALE), ("full", FULL)):
        for terr, price in table.items():
            p = point_for(iid, terr, price, tok)
            if not p:
                print(f"{pid}: нет точки {price} для {terr}")
                return False
            points[(kind, terr)] = p
    print(f"{pid}: скидка {SALE} до {END}, потом {FULL}")
    if dry:
        return True

    # Ценам нужны локальные id вида ${price1}
    entries = []
    for i, (kind, terr) in enumerate(points):
        entries.append({
            "type": "inAppPurchasePrices",
            "id": f"${{price{i + 1}}}",
            "attributes": ({"startDate": None, "endDate": END} if kind == "sale"
                           else {"startDate": END, "endDate": None}),
            "relationships": {
                "inAppPurchasePricePoint": {"data": {
                    "type": "inAppPurchasePricePoints", "id": points[(kind, terr)]}},
                "territory": {"data": {"type": "territories", "id": terr}},
            },
        })
    body = {
        "data": {
            "type": "inAppPurchasePriceSchedules",
            "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iid}},
                "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                "manualPrices": {"data": [
                    {"type": "inAppPurchasePrices", "id": e["id"]} for e in entries]},
            },
        },
        "included": entries,
    }
    st, r = asc.call("/v1/inAppPurchasePriceSchedules", "POST", body, tok=tok)
    print(f"   расписание → {st}", "" if st in (200, 201) else asc.errors(r))
    return st in (200, 201)


if __name__ == "__main__":
    dry = "--commit" not in sys.argv
    tok = asc.token()
    ok = all(schedule(pid, iid, tok, dry) for pid, iid in IAPS.items())
    if dry:
        print("\n(сухой прогон — добавь --commit)")
    sys.exit(0 if ok else 1)
