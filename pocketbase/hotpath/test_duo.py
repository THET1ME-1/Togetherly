#!/usr/bin/env python3
"""Правила совместимости: python3 pocketbase/hotpath/test_duo.py"""
import unittest

import duo as d
from fortune import Отказ


class T(unittest.TestCase):
    def test_сфера_и_вопросы(self):
        self.assertEqual(d.сфера("moon"), "moon")
        self.assertEqual(d.вопросы([3, 0, 5]), [3, 0, 5])
        for v in ("pluto", None, 3):
            with self.assertRaises(Отказ):
                d.сфера(v)
        for v in ([1, 1, 2], [0, 1], [0, 1, 99], ["0", 1, 2], None, [True, 1, 2]):
            with self.assertRaises(Отказ):
                d.вопросы(v)

    def test_дата_рождения(self):
        self.assertEqual(d.дата("2007-12-02", 2026), "2007-12-02")
        self.assertEqual(d.дата("2004-02-29", 2026), "2004-02-29")
        for v in ("2007-02-29", "2020-01-01", "1920-01-01", "07-12-02", "", None, "2007-12-02x"):
            with self.assertRaises(Отказ):
                d.дата(v, 2026)

    def test_дата_из_профиля_годится_только_правдоподобная(self):
        self.assertEqual(d.из_профиля("2007-12-02 00:00:00.000Z", 2026), "2007-12-02")
        self.assertEqual(d.из_профиля("2024-05-01 00:00:00.000Z", 2026), "")
        for v in ("", None, {"_seconds": 1}, "мусор"):
            self.assertEqual(d.из_профиля(v, 2026), "")

    def test_профиль_важнее_вписанной_партнёром(self):
        self.assertEqual(d.даты(["a", "b"], {"a": "2007-12-02 00:00:00Z"}, {"a": "2001-01-01", "b": "2008-01-28"}, 2026),
                         {"a": {"d": "2007-12-02", "own": 1}, "b": {"d": "2008-01-28", "own": 0}})
        self.assertEqual(d.даты(["a", "b"], {}, {}, 2026)["b"], {"d": "", "own": 0})

    def test_ответ_называет_кого_то_из_двоих(self):
        self.assertEqual(d.ответ(["a", "b", "a"], ["a", "b"]), ["a", "b", "a"])
        for v in (["a", "b"], ["a", "b", "c"], None, ["a", "b", 1]):
            with self.assertRaises(Отказ):
                d.ответ(v, ["a", "b"])

    def test_совпадения_и_звёзды(self):
        a = {"a": ["a", "b", "a"], "b": ["a", "a", "a"]}
        self.assertEqual(d.совпали(a), 2)
        self.assertIsNone(d.совпали({"a": ["a", "b", "a"]}))
        self.assertEqual(d.прибавить({"sun": 2}, "sun", 3), {"sun": 3})
        self.assertEqual(d.прибавить({}, "moon", 1), {"moon": 1})
        self.assertEqual(d.прибавить({"sun": 2}, "moon", 0), {"sun": 2, "moon": 0})

    def test_чужие_ответы_не_видны_пока_не_ответил_сам(self):
        r = {"id": "r1", "k": "sun", "q": [0, 1, 2], "uid": "a", "answers": {"a": ["a", "b", "a"]}, "seen": {}, "day": "2026-12-27", "created_ms": 5}
        self.assertEqual(d.раунд(r, "b"), {"id": "r1", "k": "sun", "q": [0, 1, 2], "uid": "a", "a": {}, "in": ["a"], "done": 0, "seen": 0, "day": "2026-12-27", "at": 5})
        self.assertEqual(d.раунд(r, "a")["a"], {"a": ["a", "b", "a"]})
        r["answers"]["b"] = ["a", "a", "a"]; r["seen"] = {"a": 1}
        x = d.раунд(r, "a")
        self.assertEqual((x["done"], x["seen"], set(x["a"])), (1, 1, {"a", "b"}))
        # событие уходит в общий канал: без ответов, пока раунд не закончен
        r["answers"].pop("b")
        self.assertEqual(d.раунд(r, None)["a"], {})


if __name__ == "__main__":
    unittest.main()
