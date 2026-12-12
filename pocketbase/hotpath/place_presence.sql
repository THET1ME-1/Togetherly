-- «Пришла в наше место» (TOG-7, 12.12.2026): где человек сейчас (в каком
-- месте из воспоминаний пары) и когда о каком месте уже уходил пуш —
-- `place_arrivals.решить`. Строка на человека, правится при каждой его
-- точке на карте (раз в 2 минуты, пока включён показ места).
--
-- Откат: DROP TABLE place_presence;
CREATE TABLE IF NOT EXISTS place_presence (
  uid       text PRIMARY KEY,
  group_id  text NOT NULL,
  state     jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated   timestamptz NOT NULL DEFAULT now()
);
