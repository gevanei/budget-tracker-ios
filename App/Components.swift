import SwiftUI

struct Card<Content: View>: View {
    var title: String?
    var trailing: String?
    var action: (() -> Void)?
    var content: Content

    /// With an `action`, the small text at the end of the heading is a link to more.
    init(title: String? = nil, trailing: String? = nil, action: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.action = action
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { SectionTitle(title: title, trailing: trailing, action: action) }
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface()
        }
    }
}

/// A heading that sits on the cream above its card, so the white boxes hold rows and nothing else.
struct SectionTitle: View {
    var title: String
    var trailing: String?
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.display(20)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing, let action {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(trailing)
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    }
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    .padding(.vertical, 6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if let trailing {
                Text(trailing).font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).monospacedDigit()
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }
}

struct Meter: View {
    var value: Double
    var color: Color
    var height: CGFloat = 6
    var track: Color = Theme.line

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color.gradient).frame(width: geo.size.width * CGFloat(max(0, min(1, value))))
            }
        }
        .frame(height: height)
    }
}

/// A big serif amount with smaller, quieter cents.
struct MoneyDisplay: View {
    var value: Double
    var size: CGFloat
    var color: Color = Theme.ink
    var centsColor: Color = Theme.sub
    var showCents = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(showCents ? Fmt.dollars(value) : Fmt.money(value)).font(Theme.display(size)).foregroundStyle(color)
                .contentTransition(.numericText())
            if showCents { Text(Fmt.cents(value)).font(Theme.display(size * 0.5)).foregroundStyle(centsColor) }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// An amount at the end of a row.
struct RowAmount: View {
    var value: Double
    var cents = false
    var prefix = ""
    var color: Color = Theme.ink

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(prefix + (cents ? Fmt.dollars(value) : Fmt.money(value))).font(.body.weight(.semibold)).foregroundStyle(color)
            if cents { Text(Fmt.cents(value)).font(.footnote.weight(.medium)).foregroundStyle(Theme.sub) }
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(prefix + Fmt.money(value, cents: cents))
    }
}

/// The round coloured badge that starts every row: a small coin in the group's colour with a white symbol.
struct IconBadge: View {
    var symbol: String
    var group: MoneyGroup
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            Circle().fill(Theme.coin(group))
            Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .frame(width: size, height: size)
        .shadow(color: Theme.coinBottom(group).opacity(0.28), radius: 4, x: 0, y: 3)
        .accessibilityHidden(true)
    }
}

/// One line of money: badge, name, a quieter second line, and something at the end.
struct IconRow<Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var symbol: String
    var group: MoneyGroup
    var title: String
    var subtitle: String?
    var subtitleColor: Color
    var trailing: Trailing

    init(symbol: String, group: MoneyGroup, title: String, subtitle: String? = nil, subtitleColor: Color = Theme.sub,
         @ViewBuilder trailing: () -> Trailing) {
        self.symbol = symbol
        self.group = group
        self.title = title
        self.subtitle = subtitle
        self.subtitleColor = subtitleColor
        self.trailing = trailing()
    }

    var body: some View {
        // One line each at ordinary sizes; with very large text the words wrap instead of being cut off.
        let lines = typeSize.isAccessibilitySize ? 3 : 1
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, group: group)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(lines)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.footnote).foregroundStyle(subtitleColor).lineLimit(lines)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            trailing.layoutPriority(1)
        }
        .padding(.vertical, typeSize.isAccessibilitySize ? 6 : 0)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

struct EmptyNote: View {
    var text: String
    var body: some View { Text(text).italic().foregroundStyle(Theme.sub).padding(.vertical, 4) }
}

struct Rows<Data: RandomAccessCollection, RowView: View>: View where Data.Element: Identifiable {
    var data: Data
    var empty: String
    var inset: CGFloat
    var row: (Data.Element) -> RowView

    init(data: Data, empty: String, inset: CGFloat = 48, @ViewBuilder row: @escaping (Data.Element) -> RowView) {
        self.data = data
        self.empty = empty
        self.inset = inset
        self.row = row
    }

    var body: some View {
        if data.isEmpty {
            EmptyNote(text: empty)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(data.enumerated()), id: \.element.id) { index, element in
                    if index > 0 { Divider().overlay(Theme.line).padding(.leading, inset) }
                    row(element)
                }
            }
        }
    }
}

/// Side by side where it fits, underneath each other where it does not.
struct Flow<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing, content: content)
            VStack(alignment: .leading, spacing: spacing * 0.6, content: content)
        }
    }
}

/// A small rounded label, used for status and for "about $40 a day".
struct Pill: View {
    var text: String
    var fill: Color
    var ink: Color

    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(fill).foregroundStyle(ink).clipShape(Capsule())
    }
}

/// Month switcher and the add button, shown above the three money tabs.
struct MonthHeader: View {
    @EnvironmentObject var store: Store
    var onAdd: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button { store.stepMonth(-1) } label: { Image(systemName: "chevron.left").font(.subheadline.weight(.semibold)).frame(width: 36, height: 36) }
                .background(Theme.card).clipShape(Circle()).shadow(color: Theme.shadow, radius: 6, x: 0, y: 3)
                .accessibilityLabel("Previous month")
            Text("\(Fmt.months[store.month - 1]) \(String(store.year))")
                .font(Theme.display(24)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
            Button { store.stepMonth(1) } label: { Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).frame(width: 36, height: 36) }
                .background(Theme.card).clipShape(Circle()).shadow(color: Theme.shadow, radius: 6, x: 0, y: 3)
                .accessibilityLabel("Next month")
            Spacer(minLength: 4)
            Button(action: onAdd) { Image(systemName: "plus").font(.headline).frame(width: 44, height: 44) }
                .background(Theme.accentGradient).foregroundStyle(.white).clipShape(Circle())
                .shadow(color: Theme.accentBottom.opacity(0.4), radius: 8, x: 0, y: 5)
                .accessibilityLabel("Log a transaction")
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.margin)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }
}

/// The frame every Tools screen sits in: a scrolling column of cards on the cream background.
struct Screen<Content: View>: View {
    var content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.gap) { content }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, 32)
        }
        .background(Backdrop())
        .tabBarShelf()
    }
}

/// The cream canvas, with a faint warm light falling from the top of the screen.
struct Backdrop: View {
    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg
            LinearGradient(colors: [Theme.accent.opacity(0.13), Theme.accent.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 340)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// A white card: rounded, lifted off the canvas by a soft shadow.
    func cardSurface(_ radius: CGFloat = Theme.radius) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self.background(Theme.card)
            .clipShape(shape)
            .overlay(shape.stroke(Theme.cardStroke, lineWidth: 1))
            .shadow(color: Theme.shadow, radius: 12, x: 0, y: 6)
    }

    /// The dark block behind a screen's one big number.
    func heroSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let glow = RadialGradient(colors: [Theme.heroGlow.opacity(0.62), Theme.heroGlow.opacity(0)],
                                  center: .topTrailing, startRadius: 0, endRadius: 250)
        let ember = RadialGradient(colors: [Theme.color(.savings).opacity(0.2), Theme.color(.savings).opacity(0)],
                                   center: .bottomLeading, startRadius: 0, endRadius: 220)
        return self.background {
            ZStack {
                LinearGradient(colors: [Theme.heroTop, Theme.heroBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                glow
                ember
            }
        }
        .clipShape(shape)
        .overlay(shape.stroke(Theme.heroStroke, lineWidth: 1))
        .shadow(color: Theme.heroShadow, radius: 18, x: 0, y: 12)
    }

    /// A terracotta button face.
    func accentSurface(_ radius: CGFloat = 16) -> some View {
        self.background(Theme.accentGradient)
            .foregroundStyle(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: Theme.accentBottom.opacity(0.35), radius: 10, x: 0, y: 6)
    }
}

/// Keeps the floating tab bar on plain cream: rows fade out just above it instead of showing through it.
private struct TabBarShelf: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg], startPoint: .top, endPoint: .bottom)
                    .frame(height: 18)
                Theme.bg.frame(height: 1).background(Theme.bg, ignoresSafeAreaEdges: .bottom)
            }
            .allowsHitTesting(false)
        }
    }
}

extension View {
    func tabBarShelf() -> some View { modifier(TabBarShelf()) }

    /// A Done key over the number pad, which has no key of its own to put it away.
    func doneKey() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .fontWeight(.semibold)
            }
        }
    }
}

/// A dark block for a screen's headline figure.
struct HeroCard<Content: View>: View {
    var content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .heroSurface()
    }
}

struct Overline: View {
    var text: String
    var body: some View {
        Text(text).font(.caption.weight(.semibold)).kerning(0.8).foregroundStyle(Theme.onHero.opacity(0.6))
    }
}

/// Previous and next arrows around a label, for moving between months or years.
struct Stepper2: View {
    var label: String
    var back: () -> Void
    var forward: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: back) { Image(systemName: "chevron.left").font(.subheadline.weight(.semibold)).frame(width: 36, height: 36) }
                .background(Theme.card).clipShape(Circle()).shadow(color: Theme.shadow, radius: 6, x: 0, y: 3)
                .accessibilityLabel("Previous")
            Text(label).font(Theme.display(22)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
            Button(action: forward) { Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).frame(width: 36, height: 36) }
                .background(Theme.card).clipShape(Circle()).shadow(color: Theme.shadow, radius: 6, x: 0, y: 3)
                .accessibilityLabel("Next")
        }
        .foregroundStyle(Theme.ink)
    }
}

/// Two figures side by side in one card.
struct StatPair: View {
    var left: StatCard
    var right: StatCard

    var body: some View {
        HStack(spacing: 14) {
            left
            Rectangle().fill(Theme.line).frame(width: 1, height: 36)
            right
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .cardSurface()
    }
}

/// A label and one figure. Shown in pairs inside a `StatPair`.
struct StatCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var label: String
    var value: String
    var symbol: String
    var group: MoneyGroup

    var body: some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, group: group, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption).foregroundStyle(Theme.sub).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                Text(value).font(Theme.display(20)).foregroundStyle(Theme.ink).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
