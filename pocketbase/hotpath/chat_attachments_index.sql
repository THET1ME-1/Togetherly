-- Сообщения со вложениями по паре и времени: «Медиа чата» листает их
-- страницами, счёт идёт только по ним. Частичный — строк со вложениями мало.
-- Гонять отдельно от транзакции (CONCURRENTLY).
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_chat_messages_attachments
  ON chat_messages (group_id, ts) WHERE attachments IS NOT NULL;
