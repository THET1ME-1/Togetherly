#!/usr/bin/env python3
"""Ассеты карты «Где мы»: базовый стиль подложки и контуры суши для глобуса.

    python3 tool/gen_map_assets.py

Стиль берётся с OpenFreeMap (positron) и чистится от того, чего отрисовщик
vector_tile_renderer не умеет или что нам не нужно: растровый рельеф, спрайты,
дорожные щиты. Цвета в файле остаются исходные — приложение перекрашивает
слои по теме в `lib/services/map/map_style.dart`.

Контуры суши — Natural Earth из пакета world-atlas (TopoJSON). Пишутся в
простой бинарный формат, который читает `lib/widgets/map/land_shapes.dart`:

    uint32 ringCount
    повторить ringCount раз:
        uint32 n
        n × (float32 долгота, float32 широта)

Кольца всех полигонов (и внешние, и дыры) идут подряд, заливка evenOdd.
"""
import json
import math
import struct
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'assets' / 'map'

STYLE_URL = 'https://tiles.openfreemap.org/styles/positron'
LAND = {
    'land_110m.bin': ('https://cdn.jsdelivr.net/npm/world-atlas@2/land-110m.json', 0.0),
    'land_50m.bin': ('https://cdn.jsdelivr.net/npm/world-atlas@2/land-50m.json', 0.03),
}
# Щиты рисуются спрайтами, которых у нас нет; ни одной подписи в них нет.
DROP_LAYERS = {'highway-shield-non-us', 'highway-shield-us-interstate', 'road_shield_us'}


def fetch(url):
    # Уже скачанное (ключ — имя файла) второй раз не качаем
    kept = Path.home() / '.cache' / 'tg-atlas' / url.rsplit('/', 1)[-1]
    if kept.exists():
        return json.loads(kept.read_text())
    req = urllib.request.Request(url, headers={'User-Agent': 'Togetherly-assets/1.0'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read())


def base_style():
    s = fetch(STYLE_URL)
    layers = [l for l in s['layers']
              if l.get('source') in (None, 'openmaptiles') and l['id'] not in DROP_LAYERS]
    return {
        'version': 8,
        'name': 'togetherly-base',
        'sources': {'openmaptiles': {'type': 'vector'}},
        'layers': layers,
    }


def decode_topology(topo):
    sx, sy = topo['transform']['scale']
    tx, ty = topo['transform']['translate']
    arcs = []
    for arc in topo['arcs']:
        x = y = 0
        pts = []
        for dx, dy in arc:
            x += dx
            y += dy
            pts.append((x * sx + tx, y * sy + ty))
        arcs.append(pts)

    def ring(indices):
        out = []
        for i in indices:
            pts = arcs[i] if i >= 0 else list(reversed(arcs[~i]))
            out.extend(pts if not out else pts[1:])
        return out

    rings = []
    geoms = topo['objects']['land']
    geoms = geoms['geometries'] if geoms['type'] == 'GeometryCollection' else [geoms]
    for g in geoms:
        polys = g['arcs'] if g['type'] == 'MultiPolygon' else [g['arcs']]
        for poly in polys:
            for r in poly:
                rings.append(ring(r))
    return rings


def simplify(pts, tol):
    """Дуглас — Пекер в градусах; первая и последняя точки остаются."""
    if tol <= 0 or len(pts) < 5:
        return pts
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        ax, ay = pts[a]
        bx, by = pts[b]
        dx, dy = bx - ax, by - ay
        l2 = dx * dx + dy * dy
        best, idx = 0.0, -1
        for i in range(a + 1, b):
            px, py = pts[i]
            if l2 == 0:
                d = (px - ax) ** 2 + (py - ay) ** 2
            else:
                t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2))
                d = (px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2
            if d > best:
                best, idx = d, i
        if idx >= 0 and best > tol * tol:
            keep[idx] = True
            stack.append((a, idx))
            stack.append((idx, b))
    return [p for p, k in zip(pts, keep) if k]


def write_land(name, url, tol):
    rings = [simplify(r, tol) for r in decode_topology(fetch(url))]
    rings = [r for r in rings if len(r) >= 4]
    buf = bytearray(struct.pack('<I', len(rings)))
    for r in rings:
        buf += struct.pack('<I', len(r))
        for lon, lat in r:
            buf += struct.pack('<ff', lon, lat)
    (OUT / name).write_bytes(bytes(buf))
    print(f'{name}: {len(rings)} колец, {sum(map(len, rings))} точек, {len(buf) // 1024} КБ')


COUNTRIES_URL = 'https://cdn.jsdelivr.net/npm/world-atlas@2/countries-50m.json'
# Коды — ISO 3166-1 alpha-3; у этих номера в наборе нет.
NO_ID = {'Kosovo': 'XKX', 'Somaliland': 'SOM', 'N. Cyprus': 'CYP'}
# Спорное и ничьё не красим ни с кем: в наборе Крым записан за Россией
# (27.12.2026: у приложения люди по обе стороны), точки в нём — «ничьи».
NEUTRAL = '---'
CRIMEA = (34.3, 45.3)
LANGS = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de', 'uk', 'zh']


def inside(ring, x, y):
    odd = False
    for i, (ax, ay) in enumerate(ring):
        bx, by = ring[i - 1]
        if (ay > y) != (by > y) and x < (bx - ax) * (y - ay) / (by - ay) + ax:
            odd = not odd
    return odd


def shoelace(r):
    """Площадь кольца в квадратных градусах, с поправкой на широту."""
    a = sum(r[i - 1][0] * r[i][1] - r[i][0] * r[i - 1][1] for i in range(len(r)))
    return abs(a / 2) * math.cos(math.radians(sum(p[1] for p in r) / len(r)))


def pin_of(ring):
    """Самое просторное место внутри контура: туда встаёт сердечко."""
    # Чукотка и Фиджи лежат по обе стороны линии смены дат: долготы — подряд
    turned = [ring[0]]
    for x, y in ring[1:]:
        last = turned[-1][0]
        turned.append((x - 360 * round((x - last) / 360), y))
    ring = turned
    k = math.cos(math.radians(sum(p[1] for p in ring) / len(ring)))
    r = [(x * k, y) for x, y in ring]
    x0, x1 = min(p[0] for p in r), max(p[0] for p in r)
    y0, y1 = min(p[1] for p in r), max(p[1] for p in r)
    best, far = r[0], -1.0
    for i in range(26):
        for j in range(26):
            x, y = x0 + (x1 - x0) * (i + .5) / 26, y0 + (y1 - y0) * (j + .5) / 26
            if not inside(r, x, y):
                continue
            d = min(edge(x, y, r[n - 1], r[n]) for n in range(len(r)))
            if d > far:
                best, far = (x, y), d
    return (best[0] / k + 180) % 360 - 180, best[1]


def edge(x, y, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    l2 = dx * dx + dy * dy
    t = 0 if l2 == 0 else max(0, min(1, ((x - a[0]) * dx + (y - a[1]) * dy) / l2))
    return math.hypot(a[0] + t * dx - x, a[1] + t * dy - y)


def write_countries(name='countries.bin'):
    """Страны Natural Earth 50m (общественное достояние): счёт и закраска
    стран на «Совместной карте», на телефоне, без отправки точек наружу.

    Упрощаются дуги, а не кольца: общая граница у соседей остаётся одной
    линией. Допуск — по меньшей из двух стран: Молдова крупным силуэтом не
    угловата, а у Канады нет лишних тысяч точек.

        uint32 countryCount
        повторить countryCount раз:
            3 байта ISO alpha-3 (`---` — ничья)
            float32 × 4 — рамка: запад, юг, восток, север
            float32 × 2 — место значка, float32 — размер, градусы
            uint32 ringCount, кольца как у суши
    """
    import pathlib
    iso = {r['numeric']: r['alpha_3']
           for r in json.loads(pathlib.Path('/usr/share/iso-codes/json/iso_3166-1.json').read_text())['3166-1']}
    topo = fetch(COUNTRIES_URL)
    sx, sy = topo['transform']['scale']
    tx, ty = topo['transform']['translate']
    arcs = []
    for arc in topo['arcs']:
        x = y = 0
        pts = []
        for dx, dy in arc:
            x, y = x + dx, y + dy
            pts.append((x * sx + tx, y * sy + ty))
        arcs.append(pts)

    def ring(ids, src):
        out = []
        for i in ids:
            pts = src[i] if i >= 0 else list(reversed(src[~i]))
            out.extend(pts if not out else pts[1:])
        return out

    polys = {}
    for g in topo['objects']['countries']['geometries']:
        code = iso.get(g.get('id')) or NO_ID.get(g['properties']['name'], NEUTRAL)
        for poly in (g['arcs'] if g['type'] == 'MultiPolygon' else [g['arcs']]):
            mine = NEUTRAL if code == 'RUS' and inside(ring(poly[0], arcs), *CRIMEA) else code
            polys.setdefault(mine, []).append(poly)
    size = {c: math.sqrt(max(shoelace(ring(p[0], arcs)) for p in ps)) for c, ps in polys.items()}
    tol = [9.0] * len(arcs)
    for c, ps in polys.items():
        for poly in ps:
            for r in poly:
                for i in r:
                    i = i if i >= 0 else ~i
                    tol[i] = min(tol[i], max(.004, min(.07, size[c] * .009)))
    thin = [simplify(a, t) for a, t in zip(arcs, tol)]

    buf = bytearray(struct.pack('<I', len(polys)))
    total = 0
    for code in sorted(polys):
        rings = [ring(r, thin) for poly in polys[code] for r in poly]
        big = max(rings, key=shoelace)
        # Островки в сотую долю страны на телефоне не видны
        rings = [r for r in rings if len(r) >= 4 and (r is big or shoelace(r) > (size[code] * .012) ** 2)]
        xs, ys = [p[0] for r in rings for p in r], [p[1] for r in rings for p in r]
        buf += code.encode('ascii') + struct.pack('<ffff', min(xs), min(ys), max(xs), max(ys))
        buf += struct.pack('<fff', *pin_of(big), size[code]) + struct.pack('<I', len(rings))
        for r in rings:
            total += len(r)
            buf += struct.pack('<I', len(r)) + b''.join(struct.pack('<ff', *p) for p in r)
    (OUT / name).write_bytes(bytes(buf))
    print(f'{name}: {len(polys)} стран, {total} точек, {len(buf) // 1024} КБ')
    write_country_names([c for c in sorted(polys) if c != NEUTRAL])


def write_country_names(codes, name='country_names.json'):
    """Названия стран на языках приложения (Unicode CLDR через babel)."""
    import pathlib
    from babel import Locale
    a2 = {r['alpha_3']: r['alpha_2']
          for r in json.loads(pathlib.Path('/usr/share/iso-codes/json/iso_3166-1.json').read_text())['3166-1']}
    a2['XKX'] = 'XK'
    # CLDR официальнее, чем говорят люди
    short = {
        'CZE': {'en': 'Czechia'}, 'PSE': {'ru': 'Палестина', 'en': 'Palestine', 'pt': 'Palestina', 'it': 'Palestina',
                'es': 'Palestina', 'fr': 'Palestine', 'de': 'Palästina', 'uk': 'Палестина', 'zh': '巴勒斯坦'},
        'COD': {'ru': 'ДР Конго', 'uk': 'ДР Конго', 'en': 'DR Congo'}, 'COG': {'ru': 'Конго', 'uk': 'Конго', 'en': 'Congo'},
        'KOR': {'ru': 'Южная Корея', 'uk': 'Південна Корея'}, 'PRK': {'ru': 'Северная Корея', 'uk': 'Північна Корея'},
        'HKG': {'ru': 'Гонконг', 'en': 'Hong Kong', 'pt': 'Hong Kong', 'it': 'Hong Kong', 'es': 'Hong Kong',
                'fr': 'Hong Kong', 'de': 'Hongkong', 'uk': 'Гонконг', 'zh': '香港'},
        'MAC': {'ru': 'Макао', 'en': 'Macao', 'pt': 'Macau', 'it': 'Macao', 'es': 'Macao', 'fr': 'Macao',
                'de': 'Macau', 'uk': 'Макао', 'zh': '澳门'},
        'MMR': {'ru': 'Мьянма', 'uk': 'Мʼянма', 'en': 'Myanmar', 'pt': 'Mianmar', 'es': 'Myanmar', 'fr': 'Myanmar',
                'de': 'Myanmar', 'it': 'Myanmar', 'zh': '缅甸'},
        'ARE': {'ru': 'ОАЭ', 'uk': 'ОАЕ', 'en': 'UAE'}, 'USA': {'ru': 'США', 'uk': 'США', 'en': 'USA'},
        'BIH': {'en': 'Bosnia and Herzegovina'},
    }
    out = {}
    for lang in LANGS:
        terr = Locale(lang).territories
        for c in codes:
            out.setdefault(c, []).append(short.get(c, {}).get(lang) or terr[a2[c]])
    (OUT / name).write_text(json.dumps({'langs': LANGS, 'names': out}, ensure_ascii=False, separators=(',', ':')))
    print(f'{name}: {len(out)} стран, {(OUT / name).stat().st_size // 1024} КБ')


def main():
    if '--countries' in sys.argv:
        return write_countries()
    OUT.mkdir(parents=True, exist_ok=True)
    style = base_style()
    (OUT / 'base_style.json').write_text(json.dumps(style, ensure_ascii=False, separators=(',', ':')))
    print(f'base_style.json: {len(style["layers"])} слоёв')
    for name, (url, tol) in LAND.items():
        write_land(name, url, tol)
    write_countries()


if __name__ == '__main__':
    main()
