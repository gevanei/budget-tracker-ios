import Foundation

/// One line read from a bank download.
struct BankRow: Identifiable, Equatable {
    let id: Int               // position in the file
    let day: Int?
    let description: String   // tidied up
    let amount: Double?       // + money in, − money out
    let key: String           // first two words, used to remember the merchant
}

struct ColumnMap: Equatable {
    var date = -1
    var description = -1
    var amount = -1
    var debit = -1
    var credit = -1
    var marker = -1
    var hasHeader = false
}

enum SpendingSign: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case negative = "Negative numbers"
    case positive = "Positive numbers"
    var id: String { rawValue }
}

enum ImportStatus: Equatable {
    case add
    case needsCategory
    case skipped
    case onSetup
    case alreadyThere
    case maybeThere   // the same amount was logged by hand within a few days
}

/// Reads a bank's CSV download the way the spreadsheet's Bank Import tab does.
enum BankImport {
    static let skip = "(skip)"

    // MARK: Reading the file

    static func parseCSV(_ text: String) -> [[String]] {
        let firstLine = text.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? ""
        let commas = firstLine.filter { $0 == "," }.count
        let semicolons = firstLine.filter { $0 == ";" }.count
        let delimiter: Character = firstLine.contains("\t") ? "\t" : (semicolons > commas ? ";" : ",")
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        let chars = Array(text)
        var i = 0
        func endRow() {
            row.append(field)
            field = ""
            if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
            row = []
        }
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(c)
                }
            } else if c == "\"" {
                quoted = true
            } else if c == delimiter {
                row.append(field)
                field = ""
            } else if c.isNewline {
                endRow()
            } else {
                field.append(c)
            }
            i += 1
        }
        endRow()
        return rows
    }

    static func parseAmount(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        var negative = false
        if s.hasPrefix("(") && s.hasSuffix(")") {
            negative = true
            s = String(s.dropFirst().dropLast())
        }
        s = s.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
        if s.hasPrefix("+") { s = String(s.dropFirst()) }
        guard let first = s.first, first.isNumber || first == "-" || first == "." else { return nil }
        guard let v = Double(s) else { return nil }
        return negative ? -abs(v) : v
    }

    static func parseDate(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let token = trimmed.split(separator: " ").first.map(String.init) else { return nil }
        for separator in ["/", "-", "."] {
            let parts = token.split(separator: Character(separator), omittingEmptySubsequences: false)
            if parts.count == 3, let a = Int(parts[0]), let b = Int(parts[1]), let c = Int(parts[2]) {
                var y = c, m = a, d = b
                if a > 31 {
                    y = a
                    m = b
                    d = c
                }
                if y < 100 { y += 2000 }
                guard (1...12).contains(m), (1...31).contains(d), (1990...2100).contains(y), d <= Day.eom(y, m) else { return nil }
                return Day.of(y, m, d)
            }
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        for format in ["MMM d, yyyy", "MMMM d, yyyy", "d MMM yyyy", "MMM d yyyy"] {
            f.dateFormat = format
            if let date = f.date(from: trimmed) {
                let c = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC") ?? .current, from: date)
                if let y = c.year, let m = c.month, let d = c.day { return Day.of(y, m, d) }
            }
        }
        return nil
    }

    private static func firstIndex(_ header: [String], exact: String? = nil, containing: [String] = [], starting: [String] = []) -> Int {
        if let exact, let i = header.firstIndex(of: exact) { return i }
        for word in containing {
            if let i = header.firstIndex(where: { $0.contains(word) }) { return i }
        }
        for word in starting {
            if let i = header.firstIndex(where: { $0.hasPrefix(word) }) { return i }
        }
        return -1
    }

    /// Works out which column is which, from the header row when there is one and from the contents otherwise.
    static func detect(_ rows: [[String]]) -> ColumnMap {
        var map = ColumnMap()
        guard let first = rows.first else { return map }
        let header = first.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        let words = ["date", "description", "amount", "debit", "credit", "memo", "payee", "details", "withdraw", "deposit"]
        let hasHeaderWord = header.contains(where: { cell in words.contains(where: { cell.contains($0) }) })
        let hasDate = first.contains(where: { parseDate($0) != nil })
        if hasHeaderWord && !hasDate {
            map.hasHeader = true
            map.date = firstIndex(header, containing: ["date"])
            map.description = firstIndex(header, exact: "description",
                                         containing: ["description", "memo", "payee", "merchant", "name", "details"])
            map.amount = firstIndex(header, exact: "amount", containing: ["amount"])
            if map.amount < 0 {
                map.debit = firstIndex(header, exact: "debit", containing: ["withdraw", "money out"], starting: ["debit"])
                map.credit = firstIndex(header, exact: "credit", containing: ["deposit", "money in"], starting: ["credit"])
            } else {
                map.marker = firstIndex(header, containing: ["indicator", "debit/credit", "credit/debit", "dr/cr"])
            }
            return map
        }
        // No header: go by what the first few rows hold.
        let sample = Array(rows.prefix(5))
        let width = sample.map { $0.count }.max() ?? 0
        var longest = 0
        for col in 0..<width {
            let cells = sample.map { col < $0.count ? $0[col] : "" }
            if map.date < 0 && cells.contains(where: { parseDate($0) != nil }) {
                map.date = col
                continue
            }
            if map.amount < 0 && cells.allSatisfy({ parseAmount($0) != nil }) {
                map.amount = col
                continue
            }
            let letters = cells.map { $0.filter { $0.isLetter }.count }.max() ?? 0
            if letters > longest {
                longest = letters
                map.description = col
            }
        }
        return map
    }

    // MARK: Tidying descriptions

    private static let keepCapitals: Set<String> = [
        "DFAS", "ATM", "ACH", "POS", "USAA", "NFCU", "SCU", "LLC", "USA", "US", "IRS", "VA", "DMV", "UPS", "USPS",
        "CVS", "HEB", "TSP", "AAFES", "PX", "BX", "TV", "ID", "IRA", "HOA", "HSA", "APR",
    ]

    /// Bank text usually arrives in capitals. For showing only, "CITY GROCERY #114" becomes "City Grocery #114".
    /// Text that already has small letters is left alone, and what is saved never changes.
    static func tidy(_ text: String) -> String {
        guard text.rangeOfCharacter(from: .lowercaseLetters) == nil,
              text.rangeOfCharacter(from: .uppercaseLetters) != nil else { return text }
        var out = ""
        var run = ""
        for ch in text + " " {
            if ch.isLetter {
                run.append(ch)
                continue
            }
            if !run.isEmpty {
                let word: String = keepCapitals.contains(run) ? run : String(run.prefix(1)) + run.dropFirst().lowercased()
                out += word
                run = ""
            }
            out.append(ch)
        }
        return String(out.dropLast())
    }

    private static func mid(_ s: String, from position: Int) -> String {
        // 1-based start, like the spreadsheet's MID.
        let chars = Array(s)
        return position - 1 < chars.count ? String(chars[max(0, position - 1)...]) : ""
    }

    private static func char(_ s: String, at position: Int) -> Character? {
        let chars = Array(s)
        return position >= 1 && position <= chars.count ? chars[position - 1] : nil
    }

    /// Drops the bank's own prefixes, card numbers and date stamps so the merchant is what is left.
    static func clean(_ raw: String) -> String {
        let j = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        if j.isEmpty { return "" }
        var k = j
        if let range = j.range(of: "Debit Card ", options: .caseInsensitive) {
            let start = j.distance(from: j.startIndex, to: range.lowerBound) + 1
            k = mid(j, from: start + 16)
        } else {
            for prefix in ["Zelle DB ", "Zelle CR ", "Deposit - ACH Paid From ", "Paid To - ", "External Deposit ",
                           "External Withdrawal ", "POS Withdrawal "] where j.hasPrefix(prefix) {
                k = String(j.dropFirst(prefix.count))
            }
        }
        var out = k
        if k.hasPrefix("Transaction ") {
            out = (char(k, at: 15) == "-" && char(k, at: 18) == "-") ? mid(k, from: 22) : mid(k, from: 13)
        } else if char(k, at: 3) == "-" && char(k, at: 6) == "-" {
            out = mid(k, from: 10)
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func key(_ cleaned: String) -> String {
        cleaned.split(separator: " ").prefix(2).joined(separator: " ").uppercased()
    }

    // MARK: Rows

    static func read(_ text: String, spending: SpendingSign) -> (rows: [BankRow], map: ColumnMap, ignored: Int) {
        let table = parseCSV(text)
        let map = detect(table)
        var signedColumn: [Double] = []
        if map.amount >= 0 {
            for r in table {
                if map.amount < r.count, let v = parseAmount(r[map.amount]) { signedColumn.append(v) }
            }
        }
        let positives = signedColumn.filter { $0 > 0 }.count
        let negatives = signedColumn.filter { $0 < 0 }.count
        let flip: Bool
        switch spending {
        case .positive: flip = true
        case .negative: flip = false
        case .auto: flip = map.amount >= 0 && map.marker < 0 && positives > negatives
        }
        var rows: [BankRow] = []
        var ignored = 0
        for (index, r) in table.enumerated() {
            if map.hasHeader && index == 0 { continue }
            func cell(_ col: Int) -> String { col >= 0 && col < r.count ? r[col] : "" }
            let day = parseDate(cell(map.date))
            var amount: Double? = nil
            if map.amount >= 0 {
                if let v = parseAmount(cell(map.amount)) {
                    if map.marker >= 0 {
                        let mark = cell(map.marker).trimmingCharacters(in: .whitespaces).uppercased()
                        amount = mark.hasPrefix("D") ? -abs(v) : abs(v)
                    } else {
                        amount = flip ? -v : v
                    }
                }
            } else {
                let out = parseAmount(cell(map.debit))
                let into = parseAmount(cell(map.credit))
                if out != nil || into != nil { amount = abs(into ?? 0) - abs(out ?? 0) }
            }
            guard let day, let amount else {
                ignored += 1
                continue
            }
            let cleaned = clean(cell(map.description))
            rows.append(BankRow(id: index, day: day, description: cleaned.isEmpty ? "No description" : cleaned,
                                amount: amount, key: key(cleaned)))
        }
        return (rows, map, ignored)
    }

    // MARK: Categories

    /// The category for one row: what was picked for it, else what was picked for the same merchant in this
    /// import, else the first saved rule whose text appears in the description.
    static func category(for row: BankRow, picks: [Int: String], rows: [BankRow], rules: [ImportRule]) -> String? {
        if let own = picks[row.id] { return own }
        if !row.key.isEmpty {
            for other in rows where other.key == row.key {
                if let pick = picks[other.id] { return pick }
            }
        }
        let text = row.description.lowercased()
        for rule in rules where !rule.key.isEmpty {
            if text.contains(rule.key.lowercased()) { return rule.category }
        }
        return nil
    }

    /// What goes into the log for a row filed under a group: money in to an income line, or money out to any
    /// other line, is positive; a refund comes out negative.
    static func loggedAmount(_ signed: Double, group: MoneyGroup) -> Double {
        ((group == .income ? signed : -signed) * 100).rounded() / 100
    }
}
