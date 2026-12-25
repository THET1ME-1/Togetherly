#!/usr/bin/env python3
"""Первый эффект стикера бесплатно, дальше — с Togetherly+ (25.12.2026).

Запуск: python3 pocketbase/hotpath/test_sticker_fx_tried.py
"""
import asyncio
import sys
import unittest
from pathlib import Path

ЗДЕСЬ = Path(__file__).parent
sys.path.insert(0, str(ЗДЕСЬ))
import chat_attachments as ca  # noqa: E402

источник = (ЗДЕСЬ / "hotpath.py").read_text(encoding="utf-8")
начало = источник.index("async def _первый_эффект(")
конец = источник.index("\n\n\ndef _lite_user(", начало)


class БазаВПамяти:
    """Два запроса функции: вставка без замены и чтение сообщения."""

    def __init__(self):
        self.строки = {}

    async def execute(self, sql, uid, fx, msg):
        assert "ON CONFLICT (uid, fx) DO NOTHING" in sql
        self.строки.setdefault((uid, fx), msg)

    async def fetchval(self, sql, uid, fx):
        assert "SELECT msg_id FROM sticker_fx_tried" in sql
        return self.строки.get((uid, fx))


class ПервыйЭффект(unittest.TestCase):
    def setUp(self):
        self.pg = БазаВПамяти()
        self.плюс = False
        self.среда = {
            "pg": self.pg, "asyncio": asyncio, "log": None,
            "БЕСПЛАТНЫЕ_ЭФФЕКТЫ": ca.БЕСПЛАТНЫЕ_ЭФФЕКТЫ, "strip_paid_fx": ca.strip_paid_fx,
            "asyncpg": type("A", (), {"PostgresError": ZeroDivisionError}),
            "_user_has_plus": lambda uid: self.плюс,
        }
        exec(источник[начало:конец], self.среда)

    def отправить(self, fx, msg, новое=True, uid="u1"):
        v = ca.valid_attachments({"items": [{"kind": "sticker", "sid": fx, "fx": fx}]})
        asyncio.run(self.среда["_платный_эффект_стикера"](v, uid, msg, новое))
        self.раз = v["items"][0].get("once")
        return v["items"][0].get("fx")

    def test_первый_раз_с_эффектом_второй_без(self):
        self.assertEqual(self.отправить("love", "m1"), "love")
        self.assertIsNone(self.отправить("love", "m2"))

    def test_у_каждого_стикера_свой_первый_раз(self):
        self.отправить("love", "m1")
        self.assertEqual(self.отправить("kiss", "m2"), "kiss")

    def test_у_каждого_человека_свой_первый_раз(self):
        self.отправить("love", "m1")
        self.assertEqual(self.отправить("love", "m2", uid="u2"), "love")

    def test_повтор_той_же_отправки_эффект_не_теряет(self):
        self.отправить("love", "m1")
        self.assertEqual(self.отправить("love", "m1"), "love")
        self.assertEqual(self.отправить("love", "m1", новое=False), "love")

    def test_правкой_старого_сообщения_эффект_не_взять(self):
        self.assertIsNone(self.отправить("love", "m1", новое=False))
        self.assertEqual(self.pg.строки, {})

    def test_бесплатный_эффект_помечен_разовым(self):
        self.отправить("love", "m1")
        self.assertEqual(self.раз, 1)
        self.отправить("love", "m1", новое=False)
        self.assertEqual(self.раз, 1)
        self.отправить("love", "m2")
        self.assertIsNone(self.раз)
        self.отправить("hello", "m3")
        self.assertIsNone(self.раз)
        self.плюс = True
        self.отправить("kiss", "m4")
        self.assertIsNone(self.раз)

    def test_пометку_телефону_не_верим(self):
        v = ca.valid_attachments({"items": [{"kind": "sticker", "sid": "love", "fx": "love", "once": 1}]})
        self.assertNotIn("once", v["items"][0])

    def test_с_плюсом_первый_раз_не_тратится(self):
        self.плюс = True
        self.assertEqual(self.отправить("love", "m1"), "love")
        self.assertEqual(self.отправить("love", "m2"), "love")
        self.assertEqual(self.pg.строки, {})

    def test_бесплатные_не_считаются(self):
        self.assertEqual(self.отправить("hello", "m1"), "hello")
        self.assertEqual(self.отправить("hello", "m2"), "hello")
        self.assertEqual(self.pg.строки, {})


if __name__ == "__main__":
    unittest.main()
