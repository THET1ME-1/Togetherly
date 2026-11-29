// Эталон геометрии ёлки для test/models/xmas_tree_geometry_test.dart: те же
// точки, ответы из генератора мастерской (xmas_tree3d.js) как есть.
const fs = require('fs'), vm = require('vm');
const src = fs.readFileSync(process.argv[2], 'utf8');
vm.runInThisContext(src + '\n;globalThis.__x = {xt3CanHang, x3anchor, x3hangPoint, x3cam, X3_YAW};');
const { xt3CanHang, x3anchor, x3hangPoint, x3cam, X3_YAW } = globalThis.__x;
const old = JSON.parse(fs.readFileSync(process.argv[3], 'utf8'));
const cam = x3cam(X3_YAW);
const out = old.map(({ kind, x, y }) => {
  const anchor = x3anchor(kind, x, y);
  const h = anchor ? x3hangPoint(kind, { x, y }, cam) : null;
  return { kind, x, y, can: xt3CanHang(kind, x, y), anchor,
    hang: h ? { sx: h.s[0], sy: h.s[1], z: h.s[2], vis: h.vis, tier: h.tier } : null };
});
fs.writeFileSync(process.argv[4], JSON.stringify(out));
const changed = out.filter((c, i) => JSON.stringify(c.hang) !== JSON.stringify(old[i].hang)).length;
const canChanged = out.filter((c, i) => c.can !== old[i].can).length;
console.log('точек', out.length, 'подвес сменился у', changed, '«можно ли» сменилось у', canChanged);
