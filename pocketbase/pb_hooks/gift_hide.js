// Убрать подарок с полки и вернуть обратно (11.12.2026, письмо Nesso:
// «в профиле подарок от бывшего партнёра, не желаю его видеть»).
//
// Запись подарка не стирается: на неё опираются статистика пары и повтор
// отправки (`/api/gifts/send` узнаёт повтор по номеру записи и без неё списал
// бы монеты второй раз). Вместо этого `hidden = true`: такую запись видит
// только сам получатель (правило чтения коллекции и hotpath), приложение
// держит её в списке «Скрытые», откуда её можно вернуть.
//
// Маршрут — gift_hide.pb.js, здесь только правила.

// Сколько номеров за один запрос: «убрать все подарки от человека» у давней
// пары — сотни записей.
const MAX_IDS = 500;

// Отправитель подарков из сундука (chest.pb.js): монет за них никто не платил.
const CHEST_SENDER = "chest";

// Номера из строки через запятую: только номера PocketBase, без повторов.
function parseIds(raw) {
  const out = [];
  const seen = {};
  const parts = String(raw || "").split(",");
  for (let i = 0; i < parts.length && out.length < MAX_IDS; i++) {
    const id = parts[i].trim();
    if (!/^[a-z0-9]{15}$/.test(id) || seen[id]) continue;
    seen[id] = true;
    out.push(id);
  }
  return out;
}

// Что поменять в записях `gifts`. Записи — простые объекты с полями
// id, recipient_uid, sender_uid, state, price, hidden.
//
// Чужое не трогается (`foreign` — сколько таких). Повтор запроса ничего не
// меняет. Неотвеченный подарок (`state = sent`) несёт монеты дарителя:
// убрать его — то же, что отказаться, вся цена уходит дарителю, как в
// /api/gifts/decline.
function plan(gifts, uid, hidden) {
  const changes = [];
  let foreign = 0;
  for (let i = 0; i < gifts.length; i++) {
    const g = gifts[i];
    if (!uid || g.recipient_uid !== uid) {
      foreign++;
      continue;
    }
    if (Boolean(g.hidden) === hidden) continue;
    const decline = hidden && g.state === "sent";
    const price = decline ? Math.max(0, Number(g.price) || 0) : 0;
    const payer = decline && price > 0 && g.sender_uid && g.sender_uid !== CHEST_SENDER
      ? g.sender_uid
      : "";
    changes.push({
      id: g.id,
      hidden: hidden,
      decline: decline,
      refund: payer ? price : 0,
      refundTo: payer,
    });
  }
  return { changes: changes, foreign: foreign };
}

module.exports = { MAX_IDS, CHEST_SENDER, parseIds, plan };
