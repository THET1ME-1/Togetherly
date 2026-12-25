// Правила очереди просмотра: node pocketbase/pb_hooks/watch_queue.test.js
const assert = require("assert");
const q = require("./watch_queue.js");

assert.strictEqual(q.clean({ url: "javascript:alert(1)" }), null);
assert.strictEqual(q.clean(null), null);
assert.deepStrictEqual(q.clean({ url: "https://youtu.be/abc", ord: 5, title: " а\n б ", thumb: "http://x/y.jpg" }),
  { url: "https://youtu.be/abc", title: "а б", thumb: "", ord: 5 });
assert.strictEqual(q.clean({ url: "https://a.b/c", ord: null }).ord, null, "без места — в конец, а не в начало");
assert.strictEqual(q.clean({ url: "https://a.b/c", ord: "x" }).ord, null);
assert.deepStrictEqual(q.clean({ url: "https://a.b/c", drop: true, played: true }), { url: "https://a.b/c", drop: true, played: true });

assert.deepStrictEqual(q.opsOf("не json"), []);
assert.deepStrictEqual(q.opsOf('{"url":"https://a.b"}'), []);
assert.strictEqual(q.opsOf(JSON.stringify(Array(500).fill({ url: "https://a.b/c" }))).length, q.MAX_OPS);

assert.strictEqual(q.resumeAt(59, 0), 0);
assert.strictEqual(q.resumeAt(600, 0), 600);
assert.strictEqual(q.resumeAt(600, 680), 0, "титры — сначала");
assert.match(q.codeOf("0123456789abcdef"), /^[efghjkuvwxyz2345]{8}$/);

console.log("watch_queue: всё прошло");
