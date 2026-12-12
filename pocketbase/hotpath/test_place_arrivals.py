#!/usr/bin/env python3
"""Наши точки (TOG-7): «Аня пришла домой» — правила срабатывания.

    python3 pocketbase/hotpath/test_place_arrivals.py
"""
import unittest

import place_arrivals as pa

СЕЙЧАС = 1_797_100_000_000
МИН = 60_000

ДОМ = {"id": "p1", "name": "Дом", "icon": "home", "lat": 47.0105, "lng": 28.8638, "radius": 200,
       "who": "both", "arrive": True, "leave": False}
РАБОТА = {"id": "p2", "name": "Работа", "icon": "work", "lat": 47.0300, "lng": 28.8300, "radius": 100,
          "who": "anya", "arrive": True, "leave": True}


def точка(lat, lng, acc=10.0):
    return {"lat": lat, "lng": lng, "accuracy": acc}


ДОМА = точка(47.0106, 28.8639)
ДАЛЕКО = точка(47.06, 28.95)


def шаги(uid, точки, места, начало=СЕЙЧАС, шаг=2 * МИН, сост=None):
    сост = dict(сост or {})
    все = []
    for i, т in enumerate(точки):
        сост, события = pa.решить(сост, т, места, uid, начало + i * шаг)
        все.append(события)
    return сост, все


class Точки(unittest.TestCase):
    def test_из_рядов(self):
        ряды = [
            {"id": "p1", "name": "Дом", "icon": "home", "lat": 47.0, "lng": 28.8, "radius": 200,
             "who": "both", "notify_arrive": True, "notify_leave": False},
            {"id": "p2", "name": "", "icon": "", "lat": 0, "lng": 0, "radius": 200},
            {"id": "p3", "name": "Х", "lat": None, "lng": 1, "radius": 200},
            {"id": "p4", "name": "Огромная", "lat": 47.0, "lng": 28.8, "radius": 99999,
             "notify_arrive": False, "notify_leave": False},
        ]
        т = pa.точки_из_рядов(ряды)
        self.assertEqual([x["id"] for x in т], ["p1", "p4"])
        self.assertEqual(т[1]["radius"], 1000)  # зона не больше километра


class Приход(unittest.TestCase):
    def test_вход_по_двум_точкам_подряд(self):
        сост, события = шаги("anya", [ДОМА, ДОМА], [ДОМ])
        self.assertEqual(события[0], [])
        self.assertEqual(события[1], [("arrive", ДОМ)])
        self.assertEqual(сост["place_id"], "p1")

    def test_одна_точка_внутри_и_ушла_не_вход(self):
        _, события = шаги("anya", [ДОМА, ДАЛЕКО, ДОМА], [ДОМ])
        self.assertEqual(события, [[], [], []])

    def test_пока_внутри_молчит(self):
        _, события = шаги("anya", [ДОМА] * 5, [ДОМ])
        self.assertEqual(sum(len(e) for e in события), 1)

    def test_не_чаще_раза_в_час(self):
        сост, _ = шаги("anya", [ДОМА, ДОМА, ДАЛЕКО], [ДОМ])
        сост, события = шаги("anya", [ДОМА, ДОМА], [ДОМ], начало=СЕЙЧАС + 30 * МИН, сост=сост)
        self.assertEqual(события[1], [])
        сост, _ = шаги("anya", [ДАЛЕКО], [ДОМ], начало=СЕЙЧАС + 40 * МИН, сост=сост)
        _, события = шаги("anya", [ДОМА, ДОМА], [ДОМ], начало=СЕЙЧАС + 90 * МИН, сост=сост)
        self.assertEqual(события[1], [("arrive", ДОМ)])

    def test_чей_приход(self):
        # «Работа» — только приходы Ани: мой приход туда не считается.
        у_работы = точка(47.0301, 28.8301)
        _, мои = шаги("me", [у_работы, у_работы], [РАБОТА])
        self.assertEqual(мои[1], [])
        _, её = шаги("anya", [у_работы, у_работы], [РАБОТА])
        self.assertEqual(её[1], [("arrive", РАБОТА)])

    def test_приход_выключен(self):
        тихий = dict(ДОМ, arrive=False)
        _, события = шаги("anya", [ДОМА, ДОМА], [тихий])
        self.assertEqual(события[1], [])

    def test_неточная_точка_не_считается(self):
        _, события = шаги("anya", [ДОМА, точка(47.0106, 28.8639, acc=500), ДОМА], [ДОМ])
        # Неточная не сбивает счёт, но и не засчитывается: вход — на третьей.
        self.assertEqual(события, [[], [], [("arrive", ДОМ)]])


class Уход(unittest.TestCase):
    def test_уход_с_запасом(self):
        у_работы = точка(47.0301, 28.8301)
        рядом = точка(47.0314, 28.8301)  # ~145 м: за зоной 100, но в запасе +150
        сост, _ = шаги("anya", [у_работы, у_работы], [РАБОТА])
        сост, события = шаги("anya", [рядом], [РАБОТА], начало=СЕЙЧАС + 10 * МИН, сост=сост)
        self.assertEqual(события[0], [])
        self.assertEqual(сост["place_id"], "p2")
        сост, события = шаги("anya", [ДАЛЕКО], [РАБОТА], начало=СЕЙЧАС + 12 * МИН, сост=сост)
        self.assertEqual(события[0], [("leave", РАБОТА)])
        self.assertEqual(сост["place_id"], "")

    def test_уход_выключен_молчит(self):
        сост, _ = шаги("anya", [ДОМА, ДОМА], [ДОМ])
        сост, события = шаги("anya", [ДАЛЕКО], [ДОМ], начало=СЕЙЧАС + 10 * МИН, сост=сост)
        self.assertEqual(события[0], [])
        self.assertEqual(сост["place_id"], "")

    def test_точку_удалили_пока_внутри(self):
        сост, _ = шаги("anya", [ДОМА, ДОМА], [ДОМ])
        сост, события = шаги("anya", [ДОМА], [], начало=СЕЙЧАС + 10 * МИН, сост=сост)
        self.assertEqual(события[0], [])
        self.assertEqual(сост["place_id"], "")


class Вместе(unittest.TestCase):
    def test_оба_рядом(self):
        self.assertTrue(pa.вместе(ДОМА, {"lat": 47.0108, "lng": 28.8641, "updatedAt": СЕЙЧАС}, СЕЙЧАС + МИН))

    def test_точка_второго_старая(self):
        self.assertFalse(pa.вместе(ДОМА, {"lat": 47.0108, "lng": 28.8641, "updatedAt": СЕЙЧАС - 60 * МИН}, СЕЙЧАС))

    def test_второй_в_покое_три_часа_всё_ещё_там(self):
        # Режим покоя: телефон второго выключил геопозицию — он дома, точка
        # старая, но правдивая.
        второй = {"lat": 47.0108, "lng": 28.8641, "updatedAt": СЕЙЧАС - 180 * МИН,
                  "still": True, "since": СЕЙЧАС - 190 * МИН}
        self.assertTrue(pa.вместе(ДОМА, второй, СЕЙЧАС))

    def test_покой_старше_12_часов_не_верим(self):
        второй = {"lat": 47.0108, "lng": 28.8641, "updatedAt": СЕЙЧАС - 13 * 60 * МИН,
                  "still": True, "since": СЕЙЧАС - 14 * 60 * МИН}
        self.assertFalse(pa.вместе(ДОМА, второй, СЕЙЧАС))


if __name__ == "__main__":
    unittest.main()
