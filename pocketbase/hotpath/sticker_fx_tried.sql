-- Первый показ эффекта стикера без Togetherly+ (25.12.2026, владелец: «пусть
-- первый эффект будет бесплатный при первой отправке, а дальше платный»).
-- Строка — человек уже отправил этот эффект бесплатно; `msg_id` — каким
-- сообщением: повтор той же отправки из очереди телефона эффект не теряет.
--
-- Откат: DROP TABLE sticker_fx_tried;
CREATE TABLE IF NOT EXISTS sticker_fx_tried (
  uid     text NOT NULL,
  fx      text NOT NULL,
  msg_id  text NOT NULL,
  at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (uid, fx)
);
