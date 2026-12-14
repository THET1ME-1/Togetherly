#!/usr/bin/env python3
"""Разбор писем lava о продаже: старый вид и вид с 12.12.2026.

С 12.12.2026 lava пишет «Покупатель: почта Стоимость: RUB 900» вместо
«почта купил ваш продукт», и сторож писем перестал выдавать Плюс
(письмо Эмилии 14.12.2026). Запуск: python3 pocketbase/test_lava_mail_parse.py
"""
import importlib.util
import os
import pathlib
import unittest

os.environ.setdefault("LAVA_IMAP_PASS", "test")
_PATH = pathlib.Path(__file__).with_name("lava_mail_watch.py")
_SPEC = importlib.util.spec_from_file_location("lava_mail_watch", _PATH)
watch = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(watch)

NEW = (
    "Успешная продажа продукта Деньги уже зачислены на ваш баланс. "
    "Подробнее о продаже: Продукт: Togetherly+ — полный доступ "
    "Тариф: Togetherly+ — полный доступ Покупатель: buyer.one@mail.ru "
    "Стоимость: RUB 900 Посмотреть детали и статистику можно в разделе "
    "«Продажи». Команда lava.top support@lava.top"
)
OLD = (
    "Успешная продажа! ivan@mail.ru купил ваш продукт Togetherly+ — полный "
    "доступ. На ваш баланс поступила сумма RUB 900. support@lava.top"
)


class ParseSaleTest(unittest.TestCase):
    def test_new_letter(self):
        self.assertEqual(watch.parse_sale(NEW), ("buyer.one@mail.ru", "Togetherly+ — полный доступ"))
        self.assertEqual(watch.parse_money(NEW), ("RUB", "900"))

    def test_new_letter_is_plus(self):
        _, product = watch.parse_sale(NEW)
        self.assertTrue(watch.is_plus(product))

    def test_new_letter_with_line_breaks(self):
        text = NEW.replace(" Покупатель:", "\nПокупатель:\n").replace(" Стоимость:", "\nСтоимость:")
        self.assertEqual(watch.parse_sale(text)[0], "buyer.one@mail.ru")

    def test_old_letter_still_works(self):
        self.assertEqual(watch.parse_sale(OLD), ("ivan@mail.ru", "Togetherly+ — полный доступ"))
        self.assertEqual(watch.parse_money(OLD), ("RUB", "900"))

    def test_footer_address_is_not_buyer(self):
        self.assertNotEqual(watch.parse_sale(NEW)[0], "support@lava.top")


if __name__ == "__main__":
    unittest.main()
