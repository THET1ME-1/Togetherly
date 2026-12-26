#!/usr/bin/env python3
"""Правила гадания: python3 pocketbase/hotpath/test_fortune.py"""
import json
import unittest
from datetime import date, datetime, timezone

import fortune as f


class T(unittest.TestCase):
    def test_вопрос_чистится_и_режется(self):
        self.assertEqual(f.вопрос("  Помиримся \n сегодня? "), "Помиримся сегодня?")
        self.assertEqual(len(f.вопрос("а" * 500)), f.ВОПРОС_ДО)
        self.assertEqual(f.вопрос(None), "")

    def test_камень_только_свой(self):
        self.assertEqual(f.камень("love"), "love")
        for v in ("rune", "", None, 5):
            with self.assertRaises(f.Отказ):
                f.камень(v)

    def test_карта_чья_и_под_какой_камень(self):
        self.assertEqual(f.карта({"id": "cat", "r": True, "w": "чужой"}, "u1", "love"),
                         {"id": "cat", "w": "u1", "k": "love", "r": 1})
        self.assertNotIn("r", f.карта({"id": "cat"}, "u1", "love"))
        for v in (None, {}, {"id": "../x"}, {"id": "a" * 40}, "cat"):
            with self.assertRaises(f.Отказ):
                f.карта(v, "u1", "love")

    def test_звезда_в_пределах_неба(self):
        self.assertEqual(f.звезда({"ra": 12.34567, "de": -5, "m": 3}, True), {"f": 1, "ra": 12.3457, "de": -5.0, "m": 3.0})
        self.assertEqual(f.звезда(None, False)["f"], 0)
        for v in ({"de": 120}, {"ra": "nan?"}, {"m": 99}):
            with self.assertRaises(f.Отказ):
                f.звезда(v, True)
        with self.assertRaises(f.Отказ):
            f.звезда({"ra": float("nan")}, True)

    def test_день_по_часам_человека(self):
        полночь = datetime(2026, 12, 24, 22, 30, tzinfo=timezone.utc)
        self.assertEqual(f.день(180, полночь), "2026-12-25")
        self.assertEqual(f.день(-300, полночь), "2026-12-24")
        self.assertEqual(f.день("мусор", полночь), "2026-12-24")
        self.assertEqual(f.день(10 ** 9, полночь), "2026-12-25")

    def test_колода_и_настройки(self):
        self.assertEqual(json.loads(f.колода({"n": 3})), {"n": 3})
        self.assertIsNone(f.колода({"x": "а" * 5000}))
        self.assertIsNone(f.колода([1]))
        self.assertEqual(f.настройка("b_ny.webp"), "b_ny.webp")
        self.assertEqual(f.настройка("ny"), "ny")
        self.assertEqual(f.настройка(""), "")
        self.assertIsNone(f.настройка("http://x/y.webp"))

    def test_фото_только_своё_хранилище(self):
        self.assertEqual(f.фото(""), "")
        self.assertTrue(f.фото("pb://media/r0123456789abcd/snap_1.jpg"))
        for v in ("https://x/y.jpg", "pb://media/../../etc", "javascript:1"):
            with self.assertRaises(f.Отказ):
                f.фото(v)

    def test_запись_из_строки(self):
        r = f.запись({"id": "r1", "uid": "u", "ask": "?", "stones": '["love"]', "cards": '[{"id":"cat"}]', "stars": [],
                      "day": date(2026, 12, 24), "mark": 1, "note": "", "photo": "",
                      "created": datetime(2026, 12, 24, tzinfo=timezone.utc)})
        self.assertEqual((r["s"], r["c"], r["st"], r["day"]), (["love"], [{"id": "cat"}], [], "2026-12-24"))

    def test_коротко_для_счёта_карт(self):
        r = f.коротко({"day": date(2026, 12, 24), "mark": 1,
                       "cards": '[{"id":"cat","w":"u","k":"love","r":1},{"id":"sun","w":"p","k":"love"},{"id":"moon","w":"u"}]'}, "u")
        self.assertEqual(r, ["2026-12-24", 1, [["cat", 1, "love"], ["sun", 0, "love"], ["moon", 1, ""]]])

    def test_допуск(self):
        self.assertFalse(f.допущен({}, "u"))
        self.assertTrue(f.допущен({"uids": ["u"]}, "u"))
        self.assertTrue(f.допущен({"all": True}, "кто угодно"))


if __name__ == "__main__":
    unittest.main()
