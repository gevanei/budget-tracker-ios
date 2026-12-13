import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    @EnvironmentObject var store: Store
    @State private var text: String?
    @State private var picks: [Int: String] = [:]
    @State private var forced: Set<Int> = []
    @State private var spending: SpendingSign = .auto
    @State private var account = ""
    @State private var choosing = false
    @State private var message: String?

    private struct ImportLine: Identifiable {
        let row: BankRow
        let category: String?
        let group: MoneyGroup?
        let status: ImportStatus
        let logged: Double
        var near: Int? = nil     // the day of the hand-logged entry this row looks like
        var covers: Int? = nil   // the one date of its Setup line this row is the real payment for
        var itself = false       // its line counts itself, so the row goes in place of that date
        var id: Int { row.id }
    }

    var body: some View {
        Group {
            if let text {
                review(text)
            } else {
                start
            }
        }
        .navigationTitle("Bank import")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]) { result in
            if case .success(let url) = result { load(url) }
        }
        .onAppear {
            if account.isEmpty { account = store.config.accounts.first ?? "" }
            #if DEBUG
            if text == nil, let path = ProcessInfo.processInfo.environment["BT_IMPORT"],
               let data = FileManager.default.contents(atPath: path) {
                text = String(data: data, encoding: .utf8)
            }
            #endif
        }
    }

    // MARK: Choosing a file

    private var start: some View {
        Screen {
            HeroCard {
                Overline(text: "BANK IMPORT")
                Text("Bring in a download").font(Theme.display(32)).foregroundStyle(Theme.onHero)
                Text("Log a whole statement in one go. Merchants you have filed before are filed for you.")
                    .font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            }
            Card(title: "How") {
                step(1, "In your bank's app or website, download your transactions as a CSV file and save it to Files.")
                step(2, "Choose that file here. The app works out which column is the date, the description and the amount.")
                step(3, "Check the categories, pick one for anything new, then add them all.")
            }
            Button { choosing = true } label: {
                Label("Choose a bank file", systemImage: "doc.badge.plus").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            }
            .accentSurface()
            Button {
                if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                    open(pasted)
                } else {
                    message = "There is no text on the clipboard."
                }
            } label: {
                Label("Paste copied rows instead", systemImage: "doc.on.clipboard").font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .foregroundStyle(Theme.accent)
            if let message {
                Text(message).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("The file is read on this iPhone and nothing is sent anywhere. PDF statements cannot be read; use the CSV download.")
                .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.footnote.weight(.bold)).foregroundStyle(Theme.accent)
                .frame(width: 24, height: 24).background(Theme.accent.opacity(0.16)).clipShape(Circle())
            Text(text).font(.subheadline).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
    }

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            message = "Could not open that file."
            return
        }
        if let string = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
            open(string)
        } else {
            message = "That file is not text the app can read."
        }
    }

    private func open(_ string: String) {
        if BankImport.read(string, spending: .auto).rows.isEmpty {
            message = "No dates and amounts were found in that. Make sure it is the CSV download, not a PDF."
            return
        }
        picks = [:]
        forced = []
        spending = .auto
        message = nil
        text = string
    }

    // MARK: Reviewing

    private func lines(_ rows: [BankRow]) -> [ImportLine] {
        let rules = store.config.rules ?? []
        let startDay = Day.parse(store.config.start)
        var existing = Set<String>()
        for e in store.entries { existing.insert(signature(date: e.date, note: e.note, amount: e.amount)) }
        // Entries typed in by hand, by amount in cents. The bank's row for the same purchase has other words and
        // often a date a day or two later, so it is matched on the amount and a few days either side. Each
        // hand-logged entry can account for one row only.
        var byHand: [Int: [Int]] = [:]
        for e in store.entries where e.source == nil && e.amount != 0 {
            if let d = Day.parse(e.date) { byHand[Int((e.amount * 100).rounded()), default: []].append(d) }
        }
        let model = store.snapshot.model
        var taken = Set<String>()
        var out: [ImportLine] = []
        for row in rows {
            let category = BankImport.category(for: row, picks: picks, rows: rows, rules: rules)
            guard let category else {
                out.append(ImportLine(row: row, category: nil, group: nil, status: .needsCategory, logged: 0))
                continue
            }
            if category == BankImport.skip {
                out.append(ImportLine(row: row, category: category, group: nil, status: .skipped, logged: 0))
                continue
            }
            guard let group = store.group(of: category) else {
                out.append(ImportLine(row: row, category: nil, group: nil, status: .needsCategory, logged: 0))
                continue
            }
            let logged = BankImport.loggedAmount(row.amount ?? 0, group: group)
            var status = ImportStatus.add
            var near: Int? = nil
            let cents = Int((logged * 100).rounded())
            // A row for a line with dates of its own is the real payment for the nearest open one, if one is near.
            var covers: Int? = nil
            if group != .expenses, logged > 0, let day = row.day, let cat = model.cat(category),
               let guess = Engine.likelyDate(model, cat, near: day), !taken.contains("\(category)|\(guess)") {
                covers = guess
            }
            var itself = false
            if let startDay, let day = row.day, day >= startDay { itself = store.countsItself(category, on: day) }
            if existing.contains(signature(date: Day.iso(row.day ?? 0), note: note(row), amount: logged)) {
                status = .alreadyThere
            } else if itself && covers == nil {
                // Setup counts this line already and no date of it is near: adding the row would count it twice.
                status = .onSetup
            } else if !forced.contains(row.id), let day = row.day, var days = byHand[cents] {
                let close = days.filter { abs($0 - day) <= 3 }
                if let match = close.min(by: { abs($0 - day) < abs($1 - day) }), let i = days.firstIndex(of: match) {
                    status = .maybeThere
                    near = match
                    days.remove(at: i)
                    byHand[cents] = days
                }
            }
            if status == .add, let covers { taken.insert("\(category)|\(covers)") } else { covers = nil }
            out.append(ImportLine(row: row, category: category, group: group, status: status, logged: logged, near: near,
                                  covers: covers, itself: itself))
        }
        return out
    }

    private func note(_ row: BankRow) -> String { String(row.description.prefix(60)) }

    private func signature(date: String, note: String, amount: Double) -> String {
        "\(date)|\(note)|\(Int((amount * 100).rounded()))"
    }

    private func review(_ text: String) -> some View {
        let read = BankImport.read(text, spending: spending)
        let all = lines(read.rows)
        let adding = all.filter { $0.status == .add }
        let needs = all.filter { $0.status == .needsCategory }.count
        let left = all.count - adding.count - needs
        return ScrollView {
            LazyVStack(spacing: Theme.gap) {
                HStack(spacing: 10) {
                    count(adding.count, "to add", Theme.deep(.income))
                    count(needs, "need a category", needs > 0 ? Theme.accent : Theme.sub)
                    count(left, "left out", Theme.sub)
                }
                Card {
                    HStack {
                        Text("Money I spent shows as").foregroundStyle(Theme.ink)
                        Spacer()
                        Picker("Money I spent shows as", selection: $spending) {
                            ForEach(SpendingSign.allCases) { s in Text(s.rawValue).tag(s) }
                        }
                        .labelsHidden()
                    }
                    Divider().overlay(Theme.line)
                    HStack {
                        Text("These came out of").foregroundStyle(Theme.ink)
                        Spacer()
                        Picker("These came out of", selection: $account) {
                            ForEach(store.config.accounts, id: \.self) { a in Text(a).tag(a) }
                        }
                        .labelsHidden()
                    }
                }
                Card {
                    ForEach(Array(all.enumerated()), id: \.element.id) { index, line in
                        if index > 0 { Divider().overlay(Theme.line) }
                        lineRow(line)
                    }
                }
                if read.ignored > 0 {
                    Text("\(read.ignored) \(read.ignored == 1 ? "line" : "lines") had no date or amount and \(read.ignored == 1 ? "was" : "were") ignored.")
                        .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Start over with another file") {
                    self.text = nil
                    forced = []
                    picks = [:]
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).padding(.top, 4)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Backdrop())
        .safeAreaInset(edge: .bottom) {
            Button { add(adding) } label: {
                Text(adding.isEmpty ? "Nothing to add yet" : "Add \(adding.count) \(adding.count == 1 ? "transaction" : "transactions")")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            }
            .background {
                if adding.isEmpty { Theme.sub.opacity(0.4) } else { Theme.accentGradient }
            }
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Theme.accentBottom.opacity(adding.isEmpty ? 0 : 0.35), radius: 10, x: 0, y: 6)
            .disabled(adding.isEmpty)
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 10)
            .background(Theme.bg)
        }
    }

    private func count(_ n: Int, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(Theme.display(26)).foregroundStyle(color).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .cardSurface(18)
    }

    private func statusText(_ line: ImportLine) -> String {
        switch line.status {
        case .add:
            if line.itself, let covers = line.covers { return "in place of Setup's \(dateText(covers))" }
            return line.logged < 0 ? "refund" : "ready"
        case .needsCategory: return "needs a category"
        case .skipped: return "left out"
        case .onSetup: return "counts itself already"
        case .alreadyThere: return "already logged"
        case .maybeThere: return "looks like one you logged" + (line.near.map { " \(dateText($0))" } ?? "")
        }
    }

    /// "Dec 1", with the year only when it is not this year.
    private func dateText(_ day: Int) -> String {
        let t = Day.ymd(day)
        let short = "\(Fmt.months[t.m - 1].prefix(3)) \(t.d)"
        return t.y == Day.ymd(Day.today()).y ? short : "\(short), \(t.y)"
    }

    private func lineRow(_ line: ImportLine) -> some View {
        let amount = line.row.amount ?? 0
        let needs = line.status == .needsCategory
        let dimmed = line.status == .skipped || line.status == .onSetup || line.status == .alreadyThere
            || line.status == .maybeThere
        let label = needs ? "Choose a category" : (line.category == BankImport.skip ? "Left out" : (line.category ?? ""))
        return HStack(alignment: .top, spacing: 12) {
            if let group = line.group, let category = line.category {
                IconBadge(symbol: Icons.symbol(for: category, group: group), group: group)
            } else {
                IconBadge(symbol: needs ? "questionmark" : "minus", group: needs ? .expenses : .bills)
            }
            VStack(alignment: .leading, spacing: 5) {
                // The amount shares the first line only, so the status underneath has the full width.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(BankImport.tidy(line.row.description)).font(.body.weight(.medium))
                        .foregroundStyle(dimmed ? Theme.sub : Theme.ink)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Text((amount > 0 ? "+" : "") + Fmt.money(abs(amount), cents: true))
                        .font(.body.weight(.semibold)).monospacedDigit().lineLimit(1).layoutPriority(1)
                        .foregroundStyle(dimmed ? Theme.sub : (amount > 0 ? Theme.deep(.income) : Theme.ink))
                }
                Text("\(dateText(line.row.day ?? 0)) · \(statusText(line))").font(.footnote)
                    .foregroundStyle(needs ? Theme.accent : Theme.sub).lineLimit(1).minimumScaleFactor(0.85)
                Menu {
                    ForEach(MoneyGroup.allCases) { g in
                        Section(g.label) {
                            ForEach(store.names(g), id: \.self) { name in
                                Button(name) { picks[line.row.id] = name }
                            }
                        }
                    }
                    Section {
                        if line.status == .maybeThere {
                            Button("It is a different one: add it") { forced.insert(line.row.id) }
                        }
                        Button("Leave this one out") { picks[line.row.id] = BankImport.skip }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(label).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(needs ? Theme.accent : Theme.bg)
                    .foregroundStyle(needs ? Color.white : Theme.ink)
                    .clipShape(Capsule())
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func add(_ adding: [ImportLine]) {
        guard let current = text else { return }
        var entries: [Entry] = []
        for line in adding {
            guard let category = line.category, let day = line.row.day else { continue }
            entries.append(Entry(date: Day.iso(day), category: category, amount: line.logged, note: note(line.row),
                                 account: account, covers: line.covers.map { Day.iso($0) }, source: "bank"))
        }
        store.addEntries(entries)
        // Remember every category that was picked by hand, so the same merchant files itself next time.
        let rows = BankImport.read(current, spending: spending).rows
        for (id, category) in picks {
            if let row = rows.first(where: { $0.id == id }) { store.learn(key: row.key, category: category) }
        }
        message = "Added \(entries.count) \(entries.count == 1 ? "transaction" : "transactions"). They are on the Activity tab."
        picks = [:]
        forced = []
        text = nil
    }
}
