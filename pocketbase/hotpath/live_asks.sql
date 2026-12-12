-- «Попросить» на совместной карте (12.12.2026): партнёр не делится местом,
-- ему уходит просьба. Строка — одна просьба: от кого, в какую пару. Нужна
-- только для ограничения частоты (не чаще раза в 30 минут от каждого) и живёт
-- сутки — старые строки чистит маршрут.
--
-- Откат: DROP TABLE live_asks;
CREATE TABLE IF NOT EXISTS live_asks (
  id        text PRIMARY KEY,
  group_id  text NOT NULL,
  from_uid  text NOT NULL,
  created   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS live_asks_group_created ON live_asks (group_id, created);
