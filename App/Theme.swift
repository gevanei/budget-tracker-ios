import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// A colour that follows light and dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { trait in
            let hex = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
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
    static let gold = Color(hex: 0xF3C969)
    static let left = Color(hex: 0x6FBDB6)

    static func color(_ g: MoneyGroup) -> Color {
        switch g {
        case .income: return Color(hex: 0x7FB093)
        case .bills: return Color(hex: 0x7FA6CF)
        case .expenses: return Color(hex: 0xE08E7E)
        case .savings: return Color(hex: 0xE3B45C)
        case .debt: return Color(hex: 0xA994D6)
        }
    }

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .serif) }
}

enum Fmt {
    static func money(_ v: Double, cents: Bool = false) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.locale = Locale(identifier: "en_US")
        f.minimumFractionDigits = cents ? 2 : 0
        f.maximumFractionDigits = cents ? 2 : 0
        return f.string(from: NSNumber(value: v)) ?? "$0"
    }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                         "November", "December"]

    static func when(_ day: Int, today: Int) -> String {
        let diff = day - today
        if diff == 0 { return "today" }
        if diff == 1 { return "tomorrow" }
        if diff == -1 { return "yesterday" }
        if diff > 1 && diff <= 6 {
            let f = DateFormatter()
            f.dateFormat = "EEE"
            return f.string(from: Day.date(day))
        }
        let t = Day.ymd(day)
        return "\(months[t.m - 1].prefix(3)) \(t.d)"
    }

    static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}
