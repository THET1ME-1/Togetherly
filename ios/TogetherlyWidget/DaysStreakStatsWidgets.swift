import SwiftUI
import WidgetKit
import UIKit

// MARK: - Дни вместе (с 13.12.2026 — две комнатки, как «Чем заняты»)
// Данные: home_widget_service.dart syncDaysCounter / syncTimerAndDays,
// аватары — AvatarService (`days_<группа>_ava_me` уже отражён, `_ava_partner`).
// Раскладка 1:1 с Android `DaysRoomsPainter.kt` и `lib/models/days_rooms.dart`.

/// Подпись для виджета, поставленного до обновления: готовой строки
/// (`days_<группа>_caption`) у него ещё нет. Прежние слова, но без «0 лет
/// уже ❤️» — у пары младше года строка молчит.
private func legacyYearsText(_ totalDays: Int) -> String {
    let years = totalDays / 365
    if years < 1 { return "" }
    return WidgetText.fmt("years_already", "{n} {w} уже ❤️", ["n": years, "w": yearsWord(years)])
}

/// Запас холста причёсок с каждой стороны, доля стороны (512 из 3072).
private let daysHairPad: CGFloat = 512.0 / 3072.0

/// Стена комнатки: горошек и мягкий пол, как у «Чем заняты».
private struct DaysRoomWall: View {
    @Environment(\.widgetRenderingMode) private var mode
    let wall: UInt32
    let u: CGFloat

    var body: some View {
        // Без полного цвета стена и пол — лёгкое стекло, как у «Чем заняты».
        let wallColor = mode == .fullColor ? Color(hex: wall) : Color.white.opacity(0.08)
        let floorColor = mode == .fullColor ? Color(hex: doingFloor(wall)) : Color.white.opacity(0.16)
        ZStack {
            wallColor
            Canvas { context, size in
                let step = 6.2 * u
                var y = 2 * u + step / 2
                while y < size.height {
                    var x = 1.4 * u + step / 2
                    while x < size.width {
                        context.fill(Path(ellipseIn: CGRect(x: x - 0.85 * u, y: y - 0.85 * u, width: 1.7 * u, height: 1.7 * u)), with: .color(floorColor))
                        x += step
                    }
                    y += step
                }
                let floor = CGRect(x: -0.14 * size.width, y: size.height - 11.5 * u, width: size.width * 1.28, height: 22 * u)
                context.fill(Path(ellipseIn: floor), with: .color(floorColor))
            }
        }
    }
}

/// Одна комнатка: стена и то, что в ней стоит, — аватар на полу или фото.
private struct DaysRoom: View {
    let wall: UInt32
    let mine: Bool
    let art: UIImage?
    let photo: UIImage?
    let paper: Color
    let u: CGFloat
    let side: CGFloat

    var body: some View {
        GeometryReader { geo in
            let pad = side * daysHairPad
            ZStack(alignment: mine ? .bottomLeading : .bottomTrailing) {
                DaysRoomWall(wall: wall, u: u)
                if let art = art {
                    // Холст аватара стоит на полу, лицом к стыку; запас под причёску вокруг.
                    Image(uiImage: art)
                        .resizable()
                        .tgFullColorImage()
                        .frame(width: side + 2 * pad, height: side + 2 * pad)
                        .offset(x: mine ? 1 * u - pad : pad - 1 * u, y: pad)
                } else if let photo = photo {
                    let d = min(28 * u, max(12 * u, geo.size.height - 22 * u))
                    Image(uiImage: photo)
                        .resizable()
                        .tgFullColorImage()
                        .scaledToFill()
                        .frame(width: d, height: d)
                        .clipShape(Circle())
                        .padding(0.9 * u)
                        .background(Circle().fill(paper))
                        .overlay(Circle().stroke(doingPen.opacity(0.12), lineWidth: 0.35 * u))
                        .frame(width: geo.size.width, height: geo.size.height)
                        .offset(y: 1.5 * u)
                }
            }
        }
        .clipShape(DoingInnerCorners(radius: 2.6 * u, mine: mine))
    }
}

struct DaysCounterWidgetView: View {
    @Environment(\.widgetRenderingMode) private var mode

    /// Момент записи ленты. Число считается на него, а не на время отрисовки:
    /// запись на полночь система может нарисовать заранее.
    var now: Date = Date()

    var body: some View {
        let s = Store()
        let theme = WidgetTheme()
        let g = s.latestGroup("days_counter_latest_group")
        // Дни считаем сами от метки начала, как «Вместе» и экран блокировки.
        // Готовое число пишет только живое приложение. Метки нет (данные от
        // сборки постарше) или это обратный отсчёт — берём число.
        let startMs = s.int("days_\(g)_start_ms")
        let count = startMs > 0
            ? daysSince(startMs: startMs, frozenMs: s.int("days_\(g)_frozen_ms"), now: now)
            : s.int("days_\(g)_count")
        let since = s.stringOrNil("days_\(g)_since") ?? s.string("days_\(g)_start_date")
        // Подпись лет собирает приложение (`days_<группа>_caption`): у
        // расширения нет ни языков, ни календарных границ лет.
        let caption = s.stringOrNil("days_\(g)_caption") ?? legacyYearsText(count)
        let paper = theme.isDark ? doingPaperDark : doingPaper

        // Цвет комнаток — тот же, что в «Чем заняты», без него — роли темы.
        let myWall = doingHex(s.string("doing_\(g)_my_wall")) ?? doingHex(s.string("wtheme_primaryContainer")) ?? 0xE9DDFF
        let partnerWall = doingHex(s.string("doing_\(g)_partner_wall")) ?? doingHex(s.string("wtheme_tertiaryContainer")) ?? 0xFFD9E2

        let usePhotos = s.bool01("days_\(g)_use_photos")
        let myPhoto = usePhotos ? s.uiImage("days_\(g)_my_avatar_path", maxSide: WidgetImage.avatar) : nil
        let partnerPhoto = usePhotos ? s.uiImage("days_\(g)_partner_avatar_path", maxSide: WidgetImage.avatar) : nil
        let withPhotos = myPhoto != nil && partnerPhoto != nil
        let meArt = withPhotos ? nil : s.uiImage("days_\(g)_ava_me", maxSide: 640)
        let partnerArt = withPhotos ? nil : s.uiImage("days_\(g)_ava_partner", maxSide: 640)

        // Аватаров ещё нет (приложение не открывали после обновления) —
        // прежний рисунок пары по полу, я слева.
        let myGender = s.string("days_\(g)_my_gender", "male")
        let partnerGender = s.string("days_\(g)_partner_gender", "female")
        let fallback = !withPhotos && (meArt == nil || partnerArt == nil)
        let coupleName: String = {
            if myGender == "female" && partnerGender == "female" { return "widget_couple_ff" }
            if myGender == "male" && partnerGender == "male" { return "widget_couple_mm" }
            return "widget_couple_mf"
        }()
        let flip = myGender == "female" && partnerGender == "male"

        GeometryReader { geo in
            // Единица — сотая доля ширины, как на Android и в приложении.
            let u = geo.size.width / 100
            let side = min(43 * u, 0.81 * geo.size.height)
            ZStack {
                HStack(spacing: 1.1 * u) {
                    DaysRoom(wall: myWall, mine: true, art: fallback ? nil : meArt, photo: withPhotos ? myPhoto : nil, paper: paper, u: u, side: side)
                    DaysRoom(wall: partnerWall, mine: false, art: fallback ? nil : partnerArt, photo: withPhotos ? partnerPhoto : nil, paper: paper, u: u, side: side)
                }
                if fallback {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Image(coupleName)
                            .resizable()
                            .tgFullColorImage()
                            .scaledToFit()
                            .frame(width: geo.size.width)
                            .scaleEffect(x: flip ? -1 : 1, y: 1)
                    }
                }
                VStack(spacing: 0) {
                    if !caption.isEmpty { daysChip(caption, paper: paper, u: u) }
                    Spacer(minLength: 0)
                    if !since.isEmpty { daysChip(since, paper: paper, u: u) }
                }
                .padding(.vertical, 2.2 * u)
                disc(count: count, paper: paper, u: u)
            }
        }
        .tgContainerBackground(paper)
        .widgetURL(URL(string: "loveapp://home"))
    }

    private func daysChip(_ text: String, paper: Color, u: CGFloat) -> some View {
        DoingChip(paper: paper, u: u) {
            Text(text)
                .font(.system(size: 3.05 * u, weight: .bold))
                .foregroundColor(doingPen)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 2.6 * u)
        }
        .frame(maxWidth: 60 * u)
        .fixedSize()
    }

    /// Кружок на стыке: сердце, число и слово «дня».
    private func disc(count: Int, paper: Color, u: CGFloat) -> some View {
        let r = 9.5 * u
        return ZStack {
            Circle().fill(mode == .fullColor ? paper : Color.white.opacity(0.22))
            Circle().stroke(doingPen.opacity(mode == .fullColor ? 0.12 : 0), lineWidth: 0.35 * u)
            VStack(spacing: 0.2 * u) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 3 * u))
                    .foregroundColor(doingHeart)
                Text("\(count)")
                    .font(.system(size: 5.8 * u, weight: .heavy, design: .rounded))
                    .foregroundColor(doingPen)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .frame(maxWidth: 2 * r - 3.2 * u)
                    .widgetAccentable()
                Text(daysWord(count))
                    .font(.system(size: 2.5 * u, weight: .bold))
                    .foregroundColor(doingPen)
            }
        }
        .frame(width: 2 * r, height: 2 * r)
    }
}

struct DaysCounterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DaysCounterWidgetProvider", provider: RefreshProvider()) { entry in
            DaysCounterWidgetView(now: entry.date).unredacted()
        }
        .configurationDisplayName("Дней вместе")
        .description("Сколько дней вы вместе.")
        // Комнатки — широкий виджет, как «Чем заняты»; маленький и большой
        // остались для тех, кто уже поставил их на стол.
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Огонёк пары / серия (дизайн 1:1 с Android streak_widget.xml)

private func pluralDays(_ n: Int) -> String { daysWord(n) }

private func streakAlive(lastDate: String) -> Bool {
    guard !lastDate.isEmpty else { return false }
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.timeZone = TimeZone.current
    guard let last = f.date(from: lastDate) else { return false }
    let cal = Calendar.current
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: last),
                                  to: cal.startOfDay(for: Date())).day ?? 99
    return days == 0 || days == 1 // сегодня или вчера
}

struct StreakWidgetView: View {
    var body: some View {
        let s = Store()
        let stored = s.int("streak_days")
        let record = s.int("streak_record")
        let alive = streakAlive(lastDate: s.string("streak_last_date"))
        let days = alive ? stored : 0
        let warm = alive && days > 0

        let sub: String = {
            if !warm { return WidgetText.get("streak_come", "Зайдите вдвоём сегодня") }
            if record > days {
                return WidgetText.fmt("streak_record", "Рекорд: {n} {w}", ["n": record, "w": pluralDays(record)])
            }
            if days >= 7 { return WidgetText.get("streak_keep", "Так держать! 🔥") }
            return WidgetText.get("streak_daily", "Заходите каждый день")
        }()

        let gradient = warm
            ? LinearGradient(colors: [Color(hex: 0xFFB23E), Color(hex: 0xFF6A3D), Color(hex: 0xF9417B)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
            : LinearGradient(colors: [Color(hex: 0x7E8AA0), Color(hex: 0x5E6A7E), Color(hex: 0x454F61)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)

        ZStack {
            // Декоративный большой огонёк справа
            HStack {
                Spacer()
                StreakFlame(warm: warm)
                    .frame(width: 120, height: 120)
                    .opacity(0.16)
                    .padding(.trailing, -18)
            }

            HStack(spacing: 12) {
                StreakFlame(warm: warm).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 1) {
                    Text(WidgetText.get("streak_caps", "СЕРИЯ ВМЕСТЕ"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color.white.opacity(0.9))
                        .lineLimit(1)
                    Text("\(days)")
                        .font(.system(size: 46, weight: .bold))
                        .widgetAccentable()
                        .foregroundColor(.white)
                        .minimumScaleFactor(20.0 / 46.0)
                        .lineLimit(1)
                    Text(WidgetText.fmt("in_a_row", "{w} подряд", ["w": pluralDays(days)]))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color.white.opacity(0.95))
                        .lineLimit(1)
                    Text(sub)
                        .font(.system(size: 10))
                        .foregroundColor(Color.white.opacity(0.7))
                        .lineLimit(1)
                        .padding(.top, 3)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .androidCard(
            gradient: gradient,
            stroke: Color.white.opacity(warm ? 0.2 : 0.13),
            corner: 24
        )
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StreakWidgetProvider", provider: RefreshProvider()) { _ in
            StreakWidgetView().unredacted()
        }
        .configurationDisplayName("Огонёк пары")
        .description("Сколько дней подряд вы заходите вместе.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Статистика отношений (дизайн 1:1 с relationship_stats_widget.xml)
// 2×2 сетка градиентных карточек.

private struct StatCard: View {
    let value: Int
    let label: String
    let symbol: String
    let iconColor: Color
    let gradStart: Color
    let gradEnd: Color
    var scale: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                // Подложка под значок только в обычном режиме: в тонированном
                // она станет белым кружком поверх самого значка.
                TgSurface(Color.white)
                    .frame(width: 32 * scale, height: 32 * scale)
                    .clipShape(Circle())
                Image(systemName: symbol)
                    .font(.system(size: 16 * scale))
                    .foregroundColor(iconColor)
                    .widgetAccentable()
            }
            Text("\(value)")
                .font(.system(size: 22 * scale, weight: .bold))
                .foregroundColor(Color(hex: 0x212121))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 8 * scale)
            Text(label)
                .font(.system(size: 10 * scale))
                .foregroundColor(Color(hex: 0x757575))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12 * scale)
        .tgGradientBlock(colors: [gradStart, gradEnd], radius: 16 * scale)
    }
}

struct RelationshipStatsWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let s = Store()
        let g = s.latestGroup("stats_latest_group")
        let days = s.int("stats_\(g)_days")
        let memories = s.int("stats_\(g)_memories")
        let drawings = s.int("stats_\(g)_drawings")
        let missYou = s.int("stats_\(g)_miss_you")
        // Высокий вариант (квадрат 4×4) — крупнее карточки/цифры.
        let k: CGFloat = family == .systemLarge ? 1.6 : 1.0

        VStack(spacing: 8 * k) {
            HStack(spacing: 8 * k) {
                StatCard(value: days, label: s.string("stats_\(g)_days_label", "дней"),
                         symbol: "calendar", iconColor: Color(hex: 0xE91E63),
                         gradStart: Color(hex: 0xFCE4EC), gradEnd: Color(hex: 0xF8BBD0), scale: k)
                StatCard(value: memories, label: s.string("stats_\(g)_memories_label", "моментов"),
                         symbol: "photo.fill", iconColor: Color(hex: 0x2196F3),
                         gradStart: Color(hex: 0xE3F2FD), gradEnd: Color(hex: 0xBBDEFB), scale: k)
            }
            HStack(spacing: 8 * k) {
                StatCard(value: drawings, label: s.string("stats_\(g)_drawings_label", "рисунков"),
                         symbol: "paintbrush.fill", iconColor: Color(hex: 0xFFA000),
                         gradStart: Color(hex: 0xFFF8E1), gradEnd: Color(hex: 0xFFECB3), scale: k)
                StatCard(value: missYou, label: s.string("stats_\(g)_miss_you_label", "скучаю"),
                         symbol: "heart.fill", iconColor: Color(hex: 0x9C27B0),
                         gradStart: Color(hex: 0xF3E5F5), gradEnd: Color(hex: 0xE1BEE7), scale: k)
            }
        }
        .padding(8 * k)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .statsContainerBackground()
    }
}

struct RelationshipStatsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RelationshipStatsWidgetProvider", provider: RefreshProvider()) { _ in
            RelationshipStatsWidgetView().unredacted()
        }
        .configurationDisplayName("Статистика отношений")
        .description("Дни, моменты, рисунки и «я скучаю».")
        // Высокий вариант (квадрат 4×4) — карточки 2×2 становятся крупными.
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - Хелперы фона

private extension View {
    /// Белая карточка с розовой рамкой 3pt (Days, widget_bg_pink_border).
    @ViewBuilder
    func pinkBorderCard() -> some View {
        self
            .tgContainerBackground(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color(hex: 0xFFD1DC), lineWidth: 3)
            )
    }

    /// Белый фон со скруглением 20pt (Stats, stats_widget_bg).
    @ViewBuilder
    func statsContainerBackground() -> some View {
        self.tgContainerBackground(Color.white)
    }
}
