/// <reference path="../pb_data/types.d.ts" />

// Файл, который держит живое сообщение чата, не удаляется (скрепка,
// 12.12.2026). «В воспоминания» из просмотра кладёт в запись воспоминания ту
// же ссылку `pb://media/<id>/…`, что лежит во вложении, и удаление такого
// воспоминания стирало бы фото и в чате. Обратную сторону (удаление
// сообщения при живом воспоминании) стережёт hotpath (`_убрать_файлы_чата`).
//
// Спрашиваем hotpath (`/internal/media-in-chat`, Postgres). Не ответил за
// 2 с — удаляем, как раньше: зависший hotpath не должен держать удаления.
onRecordDeleteRequest((e) => {
  let isSuper = false;
  try {
    isSuper = !!(e.auth && e.auth.collection() && e.auth.collection().name === "_superusers");
  } catch (_) {
    isSuper = false;
  }
  if (!isSuper) {
    let used = false;
    try {
      const res = $http.send({
        url: "http://127.0.0.1:8120/internal/media-in-chat",
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ id: e.record.id, group: e.record.getString("group_id") }),
        timeout: 2,
      });
      used = res.statusCode === 200 && res.json && res.json.used === true;
    } catch (_) {
      used = false;
    }
    if (used) throw new BadRequestError("file is still used in the chat");
  }
  e.next();
}, "media");
