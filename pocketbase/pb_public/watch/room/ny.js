/* Новогоднее оформление комнаты (30.11.2026). Класс `ny` на <html> ставится
 * сразу, до первой отрисовки (скрипт в <head>), с 1 декабря по 15 января по
 * часам телефона — как тема «Новый год» в приложении. `?ny=1` включает его в
 * любой день (проверка), `?ny=0` выключает. Снег и гирлянда добавляются,
 * когда страница разобрана. Цвета и раскладку держит ny.css. */
(function () {
  function season(now) {
    var m = now.getMonth(), d = now.getDate();
    return m === 11 || (m === 0 && d <= 15);
  }
  var force = /[?&]ny=([01])\b/.exec(location.search);
  var on = force ? force[1] === '1' : season(new Date());
  if (!on) return;
  var root = document.documentElement;
  root.classList.add('ny');

  // Строка состояния телефона в цвет фона комнаты.
  function paintBar() {
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.content = root.dataset.theme === 'light' ? '#FCF0EF' : '#16203A';
  }
  paintBar();
  new MutationObserver(paintBar).observe(root, { attributes: true, attributeFilter: ['data-theme'] });

  var still = window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches;

  // Хлопья в три глубины, числа — из снегопада темы в приложении
  // (lib/models/snow_fall.dart): радиус, скорость в точках за секунду, яркость.
  var DEPTHS = [
    { share: 0.41, r0: 1.1, r1: 1.7, alpha: 0.55, v0: 16, v1: 24 },
    { share: 0.36, r0: 2.0, r1: 2.9, alpha: 0.8, v0: 28, v1: 38 },
    { share: 0.23, r0: 3.4, r1: 4.6, alpha: 0.95, v0: 42, v1: 56 },
  ];

  function snow(box, count) {
    var layer = document.createElement('div');
    layer.className = 'ny-snow';
    layer.setAttribute('aria-hidden', 'true');
    box.insertBefore(layer, box.firstChild);
    var flakes = [];
    for (var i = 0; i < count; i++) {
      var u = i / count;
      var d = u < DEPTHS[0].share ? DEPTHS[0] : u < DEPTHS[0].share + DEPTHS[1].share ? DEPTHS[1] : DEPTHS[2];
      var r = d.r0 + Math.random() * (d.r1 - d.r0);
      var el = document.createElement('i');
      el.style.width = el.style.height = (r * 2).toFixed(1) + 'px';
      el.style.opacity = d.alpha;
      layer.appendChild(el);
      flakes.push({
        el: el,
        x: Math.random(),
        speed: d.v0 + Math.random() * (d.v1 - d.v0),
        sway: 6 + Math.random() * 10,
        phase: Math.random(),
        anim: null,
      });
    }
    // Путь каждого хлопка: сверху за край, вниз за край, с покачиванием.
    // Ведёт браузер (transform), страница в это время ничего не считает.
    function lay() {
      var w = layer.clientWidth, h = layer.clientHeight;
      if (!w || !h) return;
      flakes.forEach(function (f) {
        if (f.anim) f.anim.cancel();
        var x = f.x * w, span = h + 20, ms = span / f.speed * 1000, steps = [];
        for (var k = 0; k <= 8; k++) {
          var t = k / 8;
          var dx = f.sway * Math.sin(2 * Math.PI * (t * 2 + f.phase));
          steps.push({ transform: 'translate3d(' + (x + dx).toFixed(1) + 'px,' + (t * span - 10).toFixed(1) + 'px,0)' });
        }
        if (still) {
          f.el.style.transform = 'translate3d(' + x.toFixed(1) + 'px,' + (f.phase * h).toFixed(1) + 'px,0)';
          return;
        }
        f.anim = f.el.animate(steps, { duration: ms, iterations: Infinity, delay: -f.phase * ms, easing: 'linear' });
      });
    }
    lay();
    if (window.ResizeObserver) {
      var last = '';
      new ResizeObserver(function () {
        var size = layer.clientWidth + 'x' + layer.clientHeight;
        if (size !== last) { last = size; lay(); }
      }).observe(layer);
    }
  }

  function dress() {
    var top = document.querySelector('.top--room');
    if (top) {
      var g = document.createElement('div');
      g.className = 'ny-garland';
      g.setAttribute('aria-hidden', 'true');
      g.innerHTML = '<i></i><i></i>';
      top.appendChild(g);
    }
    if (still) return; // без анимаций снег не идёт, как в приложении
    var body = document.body, side = document.querySelector('.room-body .side');
    var phone = Math.min(innerWidth, innerHeight) < 600;
    if (body) snow(body, phone ? 28 : 56);
    if (side) snow(side, phone ? 16 : 24);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', dress);
  else dress();
})();
