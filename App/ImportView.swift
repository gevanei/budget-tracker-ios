import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    @EnvironmentObject var store: Store
    @State private var text: String?
    @State private var picks: [Int: String] = [:]
    @State private var leftOut: Set<Int> = []
    @State private var forced: Set<Int> = []
    @State private var spending: SpendingSign = .auto
    @State private var account = ""
    @State private var choosing = false
    @State private var message: String?
    /// The file as it was last worked out; done again only when something it depends on changes.
    @State private var lines: [ImportLine] = []
    @State private var ignored = 0

    var body: some View {
        Group {
            if text != nil {
                review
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
            work()
        }
        .onChange(of: text) { _, _ in work() }
        .onChange(of: picks) { _, _ in work() }
        .onChange(of: leftOut) { _, _ in work() }
        .onChange(of: forced) { _, _ in work() }
        .onChange(of: spending) { _, _ in work() }
        .onChange(of: store.entries) { _, _ in work() }
        .onChange(of: store.config) { _, _ in work() }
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
            if let rules = store.config.rules, !rules.isEmpty {
                NavigationLink(value: "rules") {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "text.magnifyingglass", group: .bills)
                        Text("Remembered merchants").font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(rules.count)").foregroundStyle(Theme.sub).monospacedDigit()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub)
                    }
                    .padding(16)
                    .cardSurface()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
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
        leftOut = []
        forced = []
        spending = .auto
        message = nil
        text = string
    }

    // MARK: Reviewing

    private func work() {
        guard let text else {
            lines = []
            return
        }
        let read = BankImport.read(text, spending: spending)
        ignored = read.ignored
        lines = BankImport.review(read.rows, picks: picks, leftOut: leftOut, forced: forced, entries: store.entries,
                                  model: store.snapshot.model)
    }

    private var review: some View {
        let adding = lines.filter { $0.goesIn }
        let needs = lines.filter { $0.status == .needsCategory }.count
        let left = lines.count - adding.count - needs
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
                    ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                        if index > 0 { Divider().overlay(Theme.line) }
                        lineRow(line)
                    }
                }
                if ignored > 0 {
                    Text("\(ignored) \(ignored == 1 ? "line" : "lines") had no date or amount and \(ignored == 1 ? "was" : "were") ignored.")
                        .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Start over with another file") { startOver() }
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

    private func startOver() {
        text = nil
        picks = [:]
        leftOut = []
        forced = []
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
            guard let slot = line.slot else { return line.logged < 0 ? "refund" : "ready" }
            if slot.sub != nil { return "\(slot.title), in place of \(Fmt.monthDay(slot.day))" }
            return slot.auto ? "in place of Setup's \(Fmt.monthDay(slot.day))" : "pays the \(Fmt.monthDay(slot.day)) one"
        case .updates:
            let was = line.was ?? 0
            if was == 0 { return "you had skipped it" }
            return abs(was - line.logged) < 0.005 ? "the one you ticked" : "the one you ticked at \(Fmt.money(was, cents: true))"
        case .needsCategory: return "needs a category"
        case .skipped: return "left out"
        case .onSetup: return "counts itself already"
        case .alreadyThere: return "already logged"
        case .maybeThere: return "looks like one you logged" + (line.near.map { " \(Fmt.monthDay($0))" } ?? "")
        }
    }

    private func lineRow(_ line: ImportLine) -> some View {
        let amount = line.row.amount ?? 0
        let needs = line.status == .needsCategory
        let dimmed = !needs && !line.goesIn
        let label = line.status == .skipped ? "Left out" : (line.category ?? "Choose a category")
        return HStack(alignment: .top, spacing: 12) {
            if let group = line.group, let category = line.category {
                IconBadge(symbol: Icons.symbol(for: category, group: group), group: group)
            } else {
                IconBadge(symbol: needs ? "questionmark" : (line.status == .skipped ? "minus" : "checkmark"), group: needs ? .expenses : .bills)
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
                Text("\(Fmt.monthDay(line.row.day ?? 0)) · \(statusText(line))").font(.footnote)
                    .foregroundStyle(needs ? Theme.accent : Theme.sub).lineLimit(1).minimumScaleFactor(0.85)
                if line.status == .alreadyThere {
                    EmptyView()   // nothing to decide about it
                } else {
                    CategoryMenu(label: label, needs: needs) { picked in
                        leftOut.remove(line.row.id)
                        picks[line.row.id] = picked
                    } extra: {
                        if line.status == .maybeThere || line.status == .updates {
                            Button("It is a different one: add it") { forced.insert(line.row.id) }
                        }
                        if line.status == .onSetup {
                            Button("Add it on top of Setup's") { forced.insert(line.row.id) }
                        }
                        if line.status == .skipped {
                            if leftOut.contains(line.row.id) {
                                Button("Bring it back") { leftOut.remove(line.row.id) }
                            }
                        } else {
                            Button("Leave this one out") { leftOut.insert(line.row.id) }
                        }
                        Button("Always leave out \(BankImport.tidy(line.row.key))") {
                            leftOut.remove(line.row.id)
                            picks[line.row.id] = BankImport.skip
                        }
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func add(_ adding: [ImportLine]) {
        guard let current = text else { return }
        var entries: [Entry] = []
        for line in adding {
            let old = line.replaces.flatMap { id in store.entries.first { $0.id == id } }
            if let e = BankImport.entry(for: line, account: account, existing: old) { entries.append(e) }
        }
        let changed = adding.filter { $0.status == .updates }.count
        let new = entries.count - changed
        store.addImported(entries)
        // Remember every category that was picked by hand, so the same merchant files itself next time.
        let rows = BankImport.read(current, spending: spending).rows
        for (id, category) in picks {
            if let row = rows.first(where: { $0.id == id }) { store.learn(key: row.key, category: category) }
        }
        var words = "Added \(new) \(new == 1 ? "transaction" : "transactions")"
        if changed > 0 { words += " and put the bank's date and amount on \(changed) you had ticked off" }
        message = words + ". They are on the Activity tab."
        startOver()
    }
}
