#!/usr/bin/env python3
"""Гадание на iPhone настоящим касанием: python3 check.py <udid> <папка снимков>

Стенд (main.dart) отвечает по http://127.0.0.1:8799, касания делает тест Apple из
touch/ по командам в /tmp/tgtouch. Главный вопрос — доходят ли касания до страницы
после рекламы, шторки и сворачивания: комната просмотра в таком же встроенном
браузере теряла их у трети людей."""
import json, os, subprocess, sys, time, urllib.request

U, OUT = sys.argv[1], sys.argv[2]
ONLY_DAY = sys.argv[3:4] == ["day"]  # только раздел «карта дня»
D = "/tmp/tgtouch/"
bad, n, shots = [], 0, 0
START, LIMIT = time.time(), 24 * 60  # машины GitHub медленные, но вечно не ждём


def call(path, body=""):
    r = json.load(urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8799" + path, data=body.encode()), timeout=40))
    if "error" in r:
        raise RuntimeError(r["error"])
    return r["v"]


js = lambda c: call("/js", c)
st = lambda: js("__g.state")


class Dead(BaseException):
    """Рука больше не отвечает: дальше проверять нечем."""


def hand(*a):
    global n
    with open(f"{D}{n}.tmp", "w") as f:
        f.write(" ".join(map(str, a)) + "\n")
    os.rename(f"{D}{n}.tmp", f"{D}{n}.cmd")
    t = time.time()
    while not os.path.exists(f"{D}{n}.done"):
        if time.time() - t > 150:
            raise Dead(f"рука не ответила: {a}")
        time.sleep(.01)
    n += 1
    if time.time() - t > 8:
        print(f"  (медленно: {a[0]} шла {time.time() - t:.0f} с)", flush=True)


def step(name):
    print(f"— {name}, {time.time() - START:.0f} с", flush=True)
    if time.time() - START > LIMIT:
        raise TimeoutError("вышло время прогона")


def shot(name):
    global shots
    shots += 1
    try:
        subprocess.run(["xcrun", "simctl", "io", U, "screenshot", f"{OUT}/{shots:02d}-{name}.png"], capture_output=True, timeout=60)
    except subprocess.TimeoutExpired:  # слабая машина: снимок не повод бросать проверку
        print(f"  снимок «{name}» не вышел", flush=True)


def check(name, ok, detail=""):
    print(("✓ " if ok else "✗ ") + name + (f" — {detail}" if detail != "" else ""), flush=True)
    if not ok:
        bad.append(name)
        shot("НЕ-ПРОШЛО")
    return ok


def wait(code, sec=20, f=js):
    t, sec = time.time(), sec * 3  # запас на медленную машину
    while not f(code):
        if time.time() - t > sec:
            raise TimeoutError(code)
        time.sleep(.05)
    return time.time() - t


def pt(sel=None, x=0, y=0):
    if sel:
        return js(f"(()=>{{const r=document.querySelector({json.dumps(sel)}).getBoundingClientRect();return[r.x+r.width/2,r.y+r.height/2]}})()")
    return js(f"(()=>{{const r=document.getElementById('st').getBoundingClientRect();return[r.x+{x}/390*r.width,r.y+{y}/844*r.height]}})()")


def tap(sel=None, **at):
    hand("tap", *pt(sel, **at))


def drag(x0, y0, x1, y1, v=700):
    hand("drag", *pt(x=x0, y=y0), *pt(x=x1, y=y1), v)


def alive(name, tries=1):
    """Палец на пустом месте стола: страница обязана его увидеть."""
    js("window.__pd=0;window.__pdOn||(window.__pdOn=1,addEventListener('pointerdown',()=>window.__pd++,true));1")
    for _ in range(tries):
        tap(x=30, y=420)
        time.sleep(.25)
    got = js("window.__pd")
    return check(f"касание доходит: {name}", got >= tries, f"{got} из {tries}")


# Что страница увидела от пальца: по этому видно, где именно теряется нажатие.
LOG = """window.__ev=[];window.__evOn||(window.__evOn=1,['pointerdown','pointermove','pointerup','pointercancel','touchend','click','focusin','focusout'].forEach(k=>addEventListener(k,e=>{
  if(k!='pointermove'||!__ev.some(x=>x[0]==k))__ev.push([k,e.target.id||e.target.tagName||'',Math.round(performance.now())])},true)));1"""


def press(sel):
    """Нажать и вернуть события страницы сразу и через две секунды."""
    js(LOG)
    tap(sel)
    a = js("__ev")
    time.sleep(2)
    b = js("__ev")
    print(f"  события {sel}: {b}" + ("" if a == b else f" (сразу было {len(a)})"), flush=True)
    return [e[0] for e in b]


def calm():
    """Стол рисует раз в 80 мс: машина GitHub без видеокарты иначе захлёбывается,
    и нажатие длится десятки секунд. На касания это не влияет."""
    js("window.__raf||(window.__raf=requestAnimationFrame.bind(window),window.requestAnimationFrame=f=>setTimeout(()=>__raf(f),80));1")


def part(name, f):
    """Раздел проверки: сбой в нём не отменяет остальные."""
    step(name)
    try:
        f()
    except Exception as e:
        check(name, False, f"{type(e).__name__} {str(e)[:200]}")


def table(sec=90):
    """С экрана сундука к столу нажатием на вкладку. Вернёт секунды до показа."""
    t = time.time()
    while not (call("/state") or {}).get("ready") and time.time() - t < sec:
        time.sleep(.1)
    if not call("/state")["ready"]:
        print(f"  страница не готова за {sec} с, жму вкладку, как человек: {call('/state')}", flush=True)
    else:
        calm()
    ready = time.time() - t
    time.sleep(1.2)
    # Не открылось — человек нажмёт ещё раз: считаем, со скольких нажатий.
    for n_tap in range(1, 4):
        hand("tap", call("/state").get("w", js("innerWidth") or 390) * .635, call("/state")["top"] + 28)
        t = time.time()
        while not call("/state")["shown"] and time.time() - t < 40:
            time.sleep(.05)
        if call("/state")["shown"]:
            break
        print(f"  нажатие {n_tap}: стол не открылся за 40 с, {call('/state')}, стол: {js('window.__g&&__g.state')}", flush=True)
        shot("вкладка не сработала")
    shown = time.time() - t
    if not check("вкладка «Гадание» открывает стол", call("/state")["shown"], f"нажатий {n_tap}, {shown:.1f} с"):
        raise TimeoutError("стол не показался")
    calm()
    wait("['ask','rest'].includes(__g.state)", 15)
    time.sleep(.8)
    return ready, shown


def cards(first):
    """Смешать (первый камень), вытянуть карту, дождаться стола."""
    if first:
        wait("__g.state=='mix'", 12)
        time.sleep(.4)
        a = js("[...document.querySelectorAll('.slab')].map(e=>e.style.transform).join()")
        drag(90, 640, 300, 740)
        check("карты мешаются пальцем", a != js("[...document.querySelectorAll('.slab')].map(e=>e.style.transform).join()"))
        for _ in range(6):
            if st() != "mix":
                break
            drag(300, 640, 90, 740)
    wait("__g.state=='fan'", 15)
    time.sleep(1.2)
    if first:
        a = js("document.querySelector(\"#fan [data-j='0']\").style.transform")
        drag(300, 775, 150, 775, 500)
        check("веер листается", a != js("document.querySelector(\"#fan [data-j='0']\").style.transform") and st() == "fan", st())
        time.sleep(1)
        shot("веер")
        drag(195, 770, 195, 360, 900)
        time.sleep(.6)
        if not check("карта тянется к шару", st() != "fan", st()):
            tap("#fan [data-j='0']")
    else:
        tap("#fan [data-j='0']")
    wait("!!document.querySelector('#plank.up')", 30)
    time.sleep(.5)
    shot("карта")
    tap("#plank")
    t = time.time()
    while st() != "rest":
        if time.time() - t > 60:
            raise TimeoutError("стол не успокоился: " + st())
        if js("!!document.querySelector('#skAct.up')"):
            time.sleep(.6)
            shot("небо")
            tap("#skGo")
        elif js("!!document.querySelector('#plank.up')"):
            tap("#plank")
        time.sleep(.4)
    time.sleep(1)


def main():
    t = time.time()
    while True:
        try:
            call("/state")
            break
        except Exception:
            if time.time() - t > 90:
                raise
            time.sleep(.5)
    if ONLY_DAY:
        part("карта дня", day)
        print("ИТОГ:", "всё прошло" if not bad else "НЕ ПРОШЛО: " + "; ".join(bad))
        return
    call("/open")
    time.sleep(1.5)
    shot("сундук")
    ready, shown = table()
    print(f"страница готова через {ready + 1.5:.1f} с после входа, стол на экране через {shown:.2f} с после нажатия")
    shot("стол")
    js("window.__er=[];addEventListener('error',e=>__er.push(String(e.message)));addEventListener('unhandledrejection',e=>__er.push(String(e.reason)));1")
    g = js("[innerWidth,innerHeight,document.getElementById('st').getBoundingClientRect().height,devicePixelRatio,scrollY]")
    print("экран страницы", g, "отступы", call("/state")["top"], call("/state")["bottom"])
    alive("первый вход", 5)

    js("window.__mv=0;addEventListener('pointermove',()=>window.__mv++,true);1")
    drag(150, 290, 245, 350, 300)
    check("движение пальца по шару доходит", js("window.__mv") > 2, js("window.__mv"))

    def dice():
        ev = press("#dice")
        time.sleep(1)
        check("кнопка нажимается: кубик пишет вопрос", "click" in ev and js("document.querySelector('#q').value.length") > 0, js("document.querySelector('#q').value"))

    def keyboard():
        ok = False
        for i in range(3):
            press("#q")
            ok = js("document.activeElement.id=='q'")
            if ok:
                break
        v = js("[visualViewport.height,innerHeight,scrollY,document.querySelector('#q').getBoundingClientRect().bottom,document.querySelector('#note').classList.contains('top')?1:0]")
        check("поле вопроса открывается с первого нажатия", ok and i == 0, f"нажатий {i + 1}, {v}")
        shot("клавиатура")
        if ok:
            check("поле видно над клавиатурой", v[4] == 1 and 0 < v[3] < min(v[0], v[1] * .6), str(v))
            js("document.querySelector('#q').value='';1")
            hand("type", "Ping")
            time.sleep(.4)
            check("текст печатается", "ping" in js("document.querySelector('#q').value").lower(), js("document.querySelector('#q').value"))
            tap(x=30, y=130)
            time.sleep(1)
            js("document.activeElement.blur();1")
            time.sleep(1)
        else:
            js("document.querySelector('#q').value='Ping';1")
        check("страница не съехала после клавиатуры", js("scrollY") == 0 and abs(js("innerHeight") - g[1]) < 2, str(js("[scrollY,innerHeight]")))

    part("кубик", dice)
    part("клавиатура", keyboard)
    part("гадание", first_stone)
    part("второй и третий камень", more_stones)
    part("шторка и сворачивание", away)
    part("небо и альбом", sky)
    print("ошибки страницы:", js("__er.slice(0,5)"))
    check("ошибок страницы нет", not js("__er.length"))
    part("возврат", back)
    part("карта дня", day)
    print("ИТОГ:", "всё прошло" if not bad else "НЕ ПРОШЛО: " + "; ".join(bad))


def first_stone():
    tap("#go")
    wait("__g.state=='stone'", 12)
    time.sleep(.8)
    shot("камни")
    tap("[data-k=love]")
    cards(True)
    shot("итог")
    r = js("(()=>{const r=document.querySelector('#plank2').getBoundingClientRect();return[r.top,r.bottom,innerHeight]})()")
    check("кнопки целиком на экране", r[1] <= r[2] + 1, str(r))


def more_stones():
    # второй камень бесплатно, третий за «рекламу»
    tap("#plankA")
    wait("__g.state=='stone'", 8)
    time.sleep(.8)
    check("второй камень без рекламы", call("/state")["ads"] == 0)
    tap("[data-k=day]")
    cards(False)
    tap("#plankA")
    time.sleep(1.5)
    shot("реклама")
    wait("__g.state=='stone'", 20)
    time.sleep(1)
    check("третий камень за один ролик", call("/state")["ads"] == 1)
    if alive("после рекламы", 5):
        tap("[data-k=next]")
        cards(False)
        shot("после рекламы")


def away():
    call("/sheet")
    alive("после шторки приложения", 5)
    hand("home")
    time.sleep(2)
    subprocess.run(["xcrun", "simctl", "launch", U, "com.togetherly.love"], capture_output=True)
    time.sleep(2.5)
    shot("вернулись")
    alive("после сворачивания", 5)


def sky():
    if check("стол свободен для неба", st() == "rest", st()):
        tap("#skyB")
        wait("__g.SKY.s=='idle'", 8)
        time.sleep(.5)
        c = js("__g.SKY.cam")
        drag(100, 260, 300, 420, 500)
        check("небо вертится", c != js("__g.SKY.cam"))
        shot("небо сам")
        tap("#skGo")
        wait("__g.SKY.s=='home'", 8)
        time.sleep(.6)
        tap("#alb")
        time.sleep(1)
        shot("альбом")
        tap("[data-dk]")
        time.sleep(1.2)
        a = js("document.getElementById('album').scrollTop")
        drag(195, 700, 195, 260, 900)
        time.sleep(.6)
        check("альбом листается", js("document.getElementById('album').scrollTop") > a + 60, js("document.getElementById('album').scrollTop"))
        shot("карты колоды")
        js("TG.back()")
        time.sleep(.6)
        js("TG.back()")
        time.sleep(1)


def day():
    """Виджет «Карта дня»: вход сразу к карте, потом нажатие при открытом столе."""
    paper = "!!document.querySelector('.dl')&&!!document.querySelector('#plank.up')"
    menu = "__g.state=='menu'&&!!document.querySelector('#duoM.up')"
    for _ in range(3):
        call("/pop")
        time.sleep(1.2)
    def patient(path):
        """Слабая машина GitHub, пока грузит стол, на запрос отвечает дольше минуты."""
        for i in range(5):
            try:
                return call(path) or {}
            except (TimeoutError, OSError) as e:
                print(f"  стенд молчит ({path}): {e}, {time.time() - START:.0f} с", flush=True)
        raise TimeoutError(path)

    check("первое нажатие открывает новый экран", call("/day") is False)
    t = time.time()
    # Сам — если машина успевает. Страница молчала 25 с — приложение сдаётся, и
    # человек жмёт вкладку: карта обязана открыться и тогда.
    for i in range(4):
        t2 = time.time()
        while not patient("/state").get("shown") and time.time() - t2 < 60:
            time.sleep(.3)
        v = patient("/state")
        if v.get("shown"):
            break
        print(f"  стол не открылся за 60 с, жму вкладку: {v}", flush=True)
        shot("стол не открылся")
        hand("tap", (js("innerWidth") or 390) * .635 if v.get("ready") else 390 * .635, v["top"] + 28)
    check("стол открылся", patient("/state").get("shown"), f"нажатий на вкладку {i}, {time.time() - t:.0f} с")
    calm()
    wait(paper, 40)
    time.sleep(.6)
    shot("карта дня с виджета")
    line = js("document.querySelector('.dl').innerText")
    tap("#plank")
    wait(menu, 12)
    time.sleep(1)
    shot("меню стола")
    w = call("/widget")
    print("  виджету положено:", w)
    check("виджет получил ту же карту", w["line"].split() == line.split() and w["deed"] and w["size"] > 5000 and w["back"] and w["group"] == "stand", str(w))
    alive("меню стола", 3)
    check("второе нажатие берёт открытый экран", call("/day") is True)
    wait(paper, 20)
    shot("карта дня при открытом столе")
    check("карта та же", js("document.querySelector('.dl').innerText") == line)
    tap("#plank")
    wait(menu, 12)
    time.sleep(2)
    check("после «Понятно» карта не открывается снова", bool(js(menu)), st())


def back():
    # со стола на сундук и обратно; потом заходы заново, каждый после рекламы
    tap("#seg [data-t=chest]")
    time.sleep(3.2)
    check("вкладка «Сундук» возвращает сундук", not call("/state")["shown"])
    shot("снова сундук")
    table()
    alive("второй раз на том же экране", 3)
    for i in range(1, 7):
        step(f"заход {i}")
        call("/pop")
        time.sleep(1.6)
        call("/sheet" if i % 2 else "/modal")
        call("/open")
        time.sleep(.6)
        try:
            table()
            alive(f"заход {i} после {'шторки' if i % 2 else 'рекламы'}", 3)
        except Exception as e:
            check(f"заход {i}", False, str(e)[:200])


try:
    main()
except (Exception, Dead) as e:
    print("СТОП", type(e).__name__, str(e)[:400])
    shot("стоп")
    bad.append("стоп")
    try:
        print("состояние", call("/state"), st())
    except Exception as e2:
        print(e2)
finally:
    try:
        hand("quit")
    except (Exception, Dead):
        pass
sys.exit(1 if bad else 0)
