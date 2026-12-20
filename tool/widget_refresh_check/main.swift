// Проверка плана таймлайна виджетов iPhone (`widgetRefreshPlan` из
// ios/TogetherlyWidget/TogetherlyWidgetBundle.swift).
//
// Функцию CI вырезает из файла по меткам `refresh-plan begin/end` и
// собирает вместе с этим файлом: в самом файле виджета WidgetKit, на macOS
// без симулятора он не собирается.
//
// Сторожит письмо 20.12.2026: число «дней вместе» не менялось до открытия
// приложения, потому что таймлайн кончался через час, а новый iPhone просил
// часами позже.

import Foundation

var failures = 0

func check(_ ok: Bool, _ what: String) {
    if ok {
        print("ok    \(what)")
    } else {
        print("FAIL  \(what)")
        failures += 1
    }
}

func calendarIn(_ zone: String) -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: zone)!
    return cal
}

func date(_ text: String, _ cal: Calendar) -> Date {
    let f = DateFormatter()
    f.calendar = cal
    f.timeZone = cal.timeZone
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: text)!
}

func midnights(_ plan: (dates: [Date], reloadAt: Date), _ cal: Calendar) -> [Date] {
    plan.dates.filter { cal.startOfDay(for: $0) == $0 }
}

// Вечер: полночи трёх следующих дней уже в таймлайне.
do {
    let cal = calendarIn("Europe/Kyiv")
    let now = date("2026-12-19 22:10", cal)
    let plan = widgetRefreshPlan(now: now, calendar: cal)
    check(midnights(plan, cal) == [
        date("2026-12-20 00:00", cal),
        date("2026-12-21 00:00", cal),
        date("2026-12-22 00:00", cal),
    ], "вечером заложены полночи 20, 21 и 22 декабря")
    check(plan.dates.first == now, "первая точка — сейчас")
    check(plan.reloadAt == date("2026-12-19 22:55", cal), "новый таймлайн просим через 45 минут")
    check(plan.dates == plan.dates.sorted(), "точки по порядку")
    check(Set(plan.dates).count == plan.dates.count, "точки не повторяются")
}

// Без пяти полночь: полночь своя точка, а не четверть часа после.
do {
    let cal = calendarIn("Asia/Almaty")
    let now = date("2026-12-19 23:55", cal)
    let plan = widgetRefreshPlan(now: now, calendar: cal)
    check(plan.dates.contains(date("2026-12-20 00:00", cal)), "полночь сразу после 23:55 — своя точка")
    check(plan.dates.count == 7, "четыре четверти часа и три полночи")
}

// Ровно полночь: сегодняшняя не повторяется, впереди три следующие.
do {
    let cal = calendarIn("Europe/Moscow")
    let now = date("2026-12-20 00:00", cal)
    let plan = widgetRefreshPlan(now: now, calendar: cal)
    check(midnights(plan, cal) == [
        now,
        date("2026-12-21 00:00", cal),
        date("2026-12-22 00:00", cal),
        date("2026-12-23 00:00", cal),
    ], "в полночь: сейчас и ещё три полночи")
}

// Перевод часов: полночь считается по календарю, а не прибавлением 24 часов.
do {
    let cal = calendarIn("Europe/Kyiv")
    let now = date("2027-03-27 21:00", cal)
    let plan = widgetRefreshPlan(now: now, calendar: cal)
    check(midnights(plan, cal) == [
        date("2027-03-28 00:00", cal),
        date("2027-03-29 00:00", cal),
        date("2027-03-30 00:00", cal),
    ], "через ночь перевода часов полночи на месте")
}

if failures > 0 {
    print("\(failures) проверок не прошло")
    exit(1)
}
print("план таймлайна виджетов: всё верно")
