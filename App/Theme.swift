import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// A colour that follows light and dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: Theme.ui(light: light, dark: dark))
    }
}

/// Palette carried over from the spreadsheet: cream canvas, white cards, espresso ink, terracotta accent.
enum Theme {
    static let bg = Color(light: 0xF4ECE2, dark: 0x1D1715)
    static let card = Color(light: 0xFFFFFF, dark: 0x2A221F)
    static let ink = Color(light: 0x3F322E, dark: 0xF3EAE2)
    static let sub = Color(light: 0x8C7F78, dark: 0xB5A79E)
    static let line = Color(light: 0xEFE8DF, dark: 0x3A2F2B)
    static let accent = Color(light: 0xBF6B5A, dark: 0xDD8A76)
    static let good = Color(light: 0x4E8468, dark: 0x8CC5A3)
    static let bad = Color(light: 0xC9463D, dark: 0xF08A7E)
    static let onStatus = Color(light: 0xFFFFFF, dark: 0x1D1715)
    static let left = Color(hex: 0x6FBDB6)

    // The one dark block on each screen that holds the big number: espresso with a warm glow in one corner.
    static let heroTop = Color(light: 0x4D3A33, dark: 0x5C4136)
    static let heroBottom = Color(light: 0x2B201D, dark: 0x33241F)
    static let heroGlow = Color(hex: 0xD67860)
    static let heroStroke = shade(light: UIColor.clear, dark: UIColor.white.withAlphaComponent(0.09))
    static let heroShadow = shade(light: UIColor(red: 0.25, green: 0.20, blue: 0.18, alpha: 0.30),
                                  dark: UIColor.black.withAlphaComponent(0.45))
    static let onHero = Color(hex: 0xF7EFE6)

    // Depth: cards lift off the cream with a soft shadow; in dark mode a hairline does the same job.
    static let shadow = shade(light: UIColor(red: 0.25, green: 0.20, blue: 0.18, alpha: 0.08),
                              dark: UIColor.black.withAlphaComponent(0.30))
    static let cardStroke = shade(light: UIColor.clear, dark: UIColor.white.withAlphaComponent(0.06))

    // The terracotta on buttons runs from a lighter top to a deeper bottom.
    static let accentTop = Color(light: 0xD58470, dark: 0xE89A86)
    static let accentBottom = Color(light: 0xB05E4E, dark: 0xC9735F)
    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accentTop, accentBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static let margin: CGFloat = 20
    static let gap: CGFloat = 14
    static let radius: CGFloat = 22

    static func ui(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { trait in
            let hex = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }

    /// Soft group colour, for fills and chart marks.
    static func color(_ g: MoneyGroup) -> Color {
        switch g {
        case .income: return Color(hex: 0x7FB093)
        case .bills: return Color(hex: 0x7FA6CF)
        case .expenses: return Color(hex: 0xE08E7E)
        case .savings: return Color(hex: 0xE3B45C)
        case .debt: return Color(hex: 0xA994D6)
        }
    }

    /// Stronger group colour, for symbols and text. In dark mode the soft colour already reads well.
    static func deep(_ g: MoneyGroup) -> Color {
        switch g {
        case .income: return Color(light: 0x4E8468, dark: 0x8CC5A3)
        case .bills: return Color(light: 0x4A77A8, dark: 0x9DBDE0)
        case .expenses: return Color(light: 0xB0604F, dark: 0xECA394)
        case .savings: return Color(light: 0x9C7220, dark: 0xEBC578)
        case .debt: return Color(light: 0x6F58A8, dark: 0xBCAAE3)
        }
    }

    /// The two ends of a badge's fill. Fixed in both modes, with a white symbol on top.
    static func coinTop(_ g: MoneyGroup) -> Color {
        switch g {
        case .income: return Color(hex: 0x8FC2A4)
        case .bills: return Color(hex: 0x8DB4DC)
        case .expenses: return Color(hex: 0xEBA08F)
        case .savings: return Color(hex: 0xEDC572)
        case .debt: return Color(hex: 0xB9A6E2)
        }
    }

    static func coinBottom(_ g: MoneyGroup) -> Color {
        switch g {
        case .income: return Color(hex: 0x4E8468)
        case .bills: return Color(hex: 0x4A77A8)
        case .expenses: return Color(hex: 0xB8604E)
        case .savings: return Color(hex: 0xB8862B)
        case .debt: return Color(hex: 0x6F58A8)
        }
    }

    static func coin(_ g: MoneyGroup) -> LinearGradient {
        LinearGradient(colors: [coinTop(g), coinBottom(g)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// A colour with its own transparency in each mode.
    static func shade(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { trait in trait.userInterfaceStyle == .dark ? dark : light })
    }

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .serif) }

    static func uiSerif(_ size: CGFloat, weight: UIFont.Weight = .bold) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.serif) { return UIFont(descriptor: descriptor, size: size) }
        return base
    }
}

/// SF Symbols for the usual budget lines, with a safe fallback for anything else.
enum Icons {
    private static let exact: [String: String] = [
        "groceries": "cart.fill", "dining out": "fork.knife", "gas & transport": "fuelpump.fill", "shopping": "bag.fill",
        "personal care": "sparkles", "entertainment": "ticket.fill", "household": "sofa.fill",
        "health & medical": "cross.case.fill", "pets": "pawprint.fill", "gifts": "gift.fill", "travel": "airplane",
        "education": "graduationcap.fill", "kids": "teddybear.fill", "miscellaneous": "tag.fill",
        "rent / mortgage": "house.fill", "electricity": "bolt.fill", "water & trash": "drop.fill", "internet": "wifi",
        "phone": "iphone", "car insurance": "car.fill", "renters insurance": "key.fill",
        "health insurance": "heart.text.square.fill", "subscriptions": "play.rectangle.fill", "gym": "dumbbell.fill",
        "childcare": "figure.and.child.holdinghands", "other bills": "doc.text.fill", "side hustle": "briefcase.fill",
        "bonus": "star.fill", "interest & dividends": "chart.line.uptrend.xyaxis", "other income": "banknote.fill",
        "emergency fund": "lifepreserver.fill", "vacation fund": "airplane", "retirement / investing": "chart.line.uptrend.xyaxis",
        "new car fund": "car.fill", "holiday fund": "gift.fill", "home down payment": "house.fill",
        "student loan": "graduationcap.fill", "car loan": "car.fill", "personal loan": "building.columns.fill",
        "other debt": "creditcard.fill",
    ]

    private static let keywords: [(String, String)] = [
        ("stream", "play.rectangle.fill"), ("video", "play.rectangle.fill"), ("tv", "play.rectangle.fill"),
        ("music", "music.note"), ("cloud", "icloud.fill"), ("storage", "externaldrive.fill"), ("member", "person.crop.circle.fill"),
        ("news", "newspaper.fill"), ("game", "gamecontroller.fill"), ("app", "app.fill"),
        ("paycheck", "banknote.fill"), ("salary", "banknote.fill"), ("pay", "banknote.fill"), ("rent", "house.fill"),
        ("mortgage", "house.fill"), ("insurance", "shield.fill"), ("loan", "building.columns.fill"),
        ("card", "creditcard.fill"), ("invest", "chart.line.uptrend.xyaxis"), ("retire", "chart.line.uptrend.xyaxis"),
        ("vacation", "airplane"), ("travel", "airplane"), ("car", "car.fill"), ("gas", "fuelpump.fill"),
        ("food", "fork.knife"), ("grocer", "cart.fill"), ("electric", "bolt.fill"), ("water", "drop.fill"),
        ("phone", "iphone"), ("internet", "wifi"), ("gym", "dumbbell.fill"), ("pet", "pawprint.fill"),
        ("gift", "gift.fill"), ("kid", "teddybear.fill"), ("school", "graduationcap.fill"), ("fund", "target"),
    ]

    static func group(_ g: MoneyGroup) -> String {
        switch g {
        case .income: return "arrow.down.left"
        case .bills: return "doc.text.fill"
        case .expenses: return "bag.fill"
        case .savings: return "target"
        case .debt: return "creditcard.fill"
        }
    }

    static func symbol(for name: String, group: MoneyGroup) -> String {
        let key = name.lowercased().trimmingCharacters(in: .whitespaces)
        var candidate = exact[key]
        if candidate == nil {
            for (word, symbol) in keywords where key.contains(word) {
                candidate = symbol
                break
            }
        }
        if let candidate, UIImage(systemName: candidate) != nil { return candidate }
        switch group {
        case .income: return "banknote.fill"
        case .bills: return "doc.text.fill"
        case .expenses: return "tag.fill"
        case .savings: return "target"
        case .debt: return "creditcard.fill"
        }
    }
}

enum Fmt {
    private static func grouped(_ whole: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: whole)) ?? "0"
    }

    static func money(_ v: Double, cents: Bool = false) -> String {
        cents ? dollars(v) + self.cents(v) : (v < -0.5 ? "-$" : "$") + grouped(abs(v).rounded())
    }

    /// The whole-dollar part, such as "$1,116" for 1116.95.
    static func dollars(_ v: Double) -> String {
        let r = (abs(v) * 100).rounded() / 100
        return (v < -0.005 ? "-$" : "$") + grouped(r.rounded(.down))
    }

    /// The cents part, such as ".95" for 1116.95.
    static func cents(_ v: Double) -> String {
        let r = (abs(v) * 100).rounded() / 100
        let c = Int(((r - r.rounded(.down)) * 100).rounded())
        return String(format: ".%02d", min(99, max(0, c)))
    }

    /// A typed-in amount with thousands separators and no dollar sign, such as "2,946.11" or "3,000".
    static func plain(_ v: Double) -> String {
        let r = (abs(v) * 100).rounded() / 100
        let whole = grouped(r.rounded(.down))
        let text = r == r.rounded(.down) ? whole : whole + cents(r)
        return v < -0.005 ? "-" + text : text
    }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                         "November", "December"]

    static func when(_ day: Int, today: Int) -> String {
        let diff = day - today
        if diff == 0 { return "today" }
        if diff == 1 { return "tomorrow" }
        if diff == -1 { return "yesterday" }
        if diff > 1 && diff <= 6 { return weekday(day, style: "EEEE") }
        let t = Day.ymd(day)
        return "\(months[t.m - 1].prefix(3)) \(t.d)"
    }

    /// Heading for a day in the activity list: "Today", "Yesterday" or "Wed, Dec 10".
    static func dayHeader(_ day: Int, today: Int) -> String {
        if day == today { return "Today" }
        if day == today - 1 { return "Yesterday" }
        let t = Day.ymd(day)
        return "\(weekday(day, style: "EEE")), \(months[t.m - 1].prefix(3)) \(t.d)"
    }

    private static func weekday(_ day: Int, style: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = style
        return f.string(from: Day.date(day))
    }

    static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    /// A short amount for chart axes: "$950", "$27k".
    static func short(_ v: Double) -> String {
        let a = abs(v)
        if a >= 1000 { return (v < 0 ? "-$" : "$") + String(format: a >= 10000 ? "%.0fk" : "%.1fk", a / 1000).replacingOccurrences(of: ".0k", with: "k") }
        return money(v)
    }

    /// The month a number of months after a day, such as "Mar 2030".
    static func monthYear(after day: Int, months: Int) -> String {
        let t = Day.ymd(day)
        let index = t.y * 12 + (t.m - 1) + months
        let y = Engine.floorDiv(index, 12)
        let m = index - y * 12
        return "\(Self.months[m].prefix(3)) \(y)"
    }

    /// "Dec 15", with the year added only when it is not this year.
    static func monthDay(_ day: Int) -> String {
        let t = Day.ymd(day)
        let short = "\(months[t.m - 1].prefix(3)) \(t.d)"
        return t.y == Day.ymd(Day.today()).y ? short : "\(short), \(t.y)"
    }

    /// "1st", "22nd", "15th".
    static func ordinal(_ n: Int) -> String {
        if (11...13).contains(n % 100) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }

    static func shortDate(_ day: Int) -> String {
        let t = Day.ymd(day)
        return "\(months[t.m - 1].prefix(3)) \(t.d), \(t.y)"
    }
}
