import SwiftUI

@main
struct BudgetTrackerApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).tint(Theme.accent)
        }
    }
}

private enum SheetKind: Identifiable {
    case add
    case edit(Entry)

    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let e): return e.id.uuidString
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @State private var sheet: SheetKind?
    @State private var tab = "home"

    var body: some View {
        TabView(selection: $tab) {
            page { HomeView() }.tabItem { Label("Home", systemImage: "house") }.tag("home")
            page { ActivityView(onEdit: { sheet = .edit($0) }) }.tabItem { Label("Activity", systemImage: "list.bullet") }.tag("activity")
            page { PlanView() }.tabItem { Label("Plan", systemImage: "chart.bar") }.tag("plan")
            SetupView().tabItem { Label("Setup", systemImage: "slider.horizontal.3") }.tag("setup")
        }
        #if DEBUG
        .onAppear {
            let env = ProcessInfo.processInfo.environment
            if let t = env["BT_TAB"] { tab = t }
            if env["BT_SHEET"] == "add" { sheet = .add }
        }
        #endif
        .sheet(item: $sheet) { kind in
            switch kind {
            case .add: AddEntryView(editing: nil)
            case .edit(let e): AddEntryView(editing: e)
            }
        }
    }

    private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let mv = store.snapshot.month
        let status: (text: String, good: Bool)? = store.isSetUp ? (mv.onTrack ? "on track" : "over budget", mv.onTrack) : nil
        return VStack(spacing: 0) {
            MonthHeader(status: status, onAdd: { sheet = .add })
            content()
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}
