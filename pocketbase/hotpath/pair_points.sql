-- Наши точки (TOG-7, 12.12.2026): места, которые пара отмечает сама — дом,
-- работа, учёба. Один приходит — второму «Аня пришла: Дом» (`place_arrivals`).
-- Коллекция живёт только в Postgres, форма записи — как у остальных
-- коллекций hotpath (created/updated текстом в формате PocketBase).
--
-- who: 'both' — считать приходы обоих, иначе uid того, чьи приходы считать.
-- Откат: DROP TABLE pair_points;
CREATE TABLE IF NOT EXISTS pair_points (
  id             text PRIMARY KEY,
  group_id       text NOT NULL DEFAULT '',
  author_uid     text NOT NULL DEFAULT '',
  name           text NOT NULL DEFAULT '',
  icon           text NOT NULL DEFAULT '',
  lat            double precision NOT NULL DEFAULT 0,
  lng            double precision NOT NULL DEFAULT 0,
  radius         double precision NOT NULL DEFAULT 200,
  who            text NOT NULL DEFAULT 'both',
  notify_arrive  boolean NOT NULL DEFAULT true,
  notify_leave   boolean NOT NULL DEFAULT false,
  created        text NOT NULL DEFAULT '',
  updated        text NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_pair_points_group_updated ON pair_points (group_id, updated);
