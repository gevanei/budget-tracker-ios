import Foundation

/// Reading an amount someone typed.
enum Typed {
    /// Nothing in a household budget is bigger than this. A longer number is a slip of the thumb, and one past
    /// what the phone can hold would stop the file from saving.
    static let most = 999_999_999.0

    /// The number in "1,234.50", "$12", "-40" or, on a phone set to a region that writes it so, "12,50".
    /// Nil when there is no number in it.
    static func number(_ raw: String, decimalComma: Bool = Locale.current.decimalSeparator == ",") -> Double? {
        var s = raw.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: "\u{2212}", with: "-")
        if decimalComma && !s.contains("."), let comma = s.lastIndex(of: ",") {
            // Three digits after the comma is a thousands separator the app wrote itself; anything else is cents.
            if s.distance(from: comma, to: s.endIndex) != 4 { s.replaceSubrange(comma...comma, with: ".") }
        }
        s = s.replacingOccurrences(of: ",", with: "")
        guard s.contains(where: { $0.isNumber }), !s.contains(where: { $0.isLetter }), let v = Double(s), v.isFinite else { return nil }
        return min(most, max(-most, v))
    }

    /// Rounded to whole cents.
    static func cents(_ v: Double) -> Double { (v * 100).rounded() / 100 }
}
