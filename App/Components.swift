import SwiftUI

struct Card<Content: View>: View {
    var title: String?
    var trailing: String?
    var content: Content

    init(title: String? = nil, trailing: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(Theme.display(18)).foregroundStyle(Theme.ink)
                    Spacer()
                    if let trailing { Text(trailing).font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).monospacedDigit() }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct Meter: View {
    var value: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                Capsule().fill(color).frame(width: geo.size.width * max(0, min(1, value)))
            }
        }
        .frame(height: 6)
    }
}

struct MeterSpec {
    var value: Double
    var color: Color
}

struct InfoRow: View {
    var name: String
    var detail: String? = nil
    var amount: String? = nil
    var right: String? = nil
    var rightStrong = false
    var meter: MeterSpec? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(Theme.ink)
                    if let detail { Text(detail).font(.caption).foregroundStyle(Theme.sub) }
                }
                Spacer(minLength: 8)
                if let amount { Text(amount).fontWeight(.bold).foregroundStyle(Theme.ink).monospacedDigit() }
                if let right {
                    Text(right).font(.footnote.weight(rightStrong ? .bold : .regular))
                        .foregroundStyle(rightStrong ? Theme.accent : Theme.sub)
                        .frame(minWidth: 62, alignment: .trailing)
                }
            }
            if let meter { Meter(value: meter.value, color: meter.color) }
        }
        .padding(.vertical, 8)
    }
}

struct EmptyNote: View {
    var text: String
    var body: some View { Text(text).italic().foregroundStyle(Theme.sub).padding(.vertical, 4) }
}

struct Rows<Data: RandomAccessCollection, RowView: View>: View where Data.Element: Identifiable {
    var data: Data
    var empty: String
    var row: (Data.Element) -> RowView

    init(data: Data, empty: String, @ViewBuilder row: @escaping (Data.Element) -> RowView) {
        self.data = data
        self.empty = empty
        self.row = row
    }

    var body: some View {
        if data.isEmpty {
            EmptyNote(text: empty)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(data.enumerated()), id: \.element.id) { index, element in
                    if index > 0 { Divider().overlay(Theme.line) }
                    row(element)
                }
            }
        }
    }
}

/// Month switcher, status pill and the add button, shown above every tab.
struct MonthHeader: View {
    @EnvironmentObject var store: Store
    var status: (text: String, good: Bool)?
    var onAdd: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button { store.stepMonth(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
                .background(Theme.card).clipShape(Circle()).accessibilityLabel("Previous month")
            Text("\(Fmt.months[store.month - 1]) \(String(store.year))")
                .font(Theme.display(22)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
            Button { store.stepMonth(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
                .background(Theme.card).clipShape(Circle()).accessibilityLabel("Next month")
            Spacer(minLength: 4)
            if let status {
                Text(status.text).font(.caption2.weight(.bold)).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(status.good ? Theme.good : Theme.bad).foregroundStyle(Theme.onStatus).clipShape(Capsule())
            }
            Button(action: onAdd) { Image(systemName: "plus").font(.headline).frame(width: 40, height: 40) }
                .background(Theme.accent).foregroundStyle(.white).clipShape(Circle()).accessibilityLabel("Log a transaction")
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
