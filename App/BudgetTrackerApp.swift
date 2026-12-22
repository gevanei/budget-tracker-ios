import SwiftUI

@main
struct BudgetTrackerApp: App {
    @StateObject private var store = Store()

    init() {
        // Navigation titles use the same serif and ink as the rest of the app.
        let ink = Theme.ui(light: 0x3F322E, dark: 0xF3EAE2)
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: Theme.uiSerif(34), .foregroundColor: ink]
        bar.titleTextAttributes = [.font: Theme.uiSerif(17, weight: .semibold), .foregroundColor: ink]
    }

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
    @State private var toolPath: [String] = []
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $tab) {
            page {
                HomeView(onSetup: { tab = "setup" }, onTool: { tool in
                    toolPath = [tool]
                    tab = "tools"
                })
            }.tabItem { Label("Home", systemImage: "house") }.tag("home")
            page { ActivityView(onEdit: { sheet = .edit($0) }) }.tabItem { Label("Activity", systemImage: "list.bullet") }.tag("activity")
            page { PlanView() }.tabItem { Label("Plan", systemImage: "chart.bar") }.tag("plan")
            ToolsView(path: $toolPath).tabItem { Label("Tools", systemImage: "square.grid.2x2") }.tag("tools")
            SetupView().tabItem { Label("Setup", systemImage: "slider.horizontal.3") }.tag("setup")
        }
        #if DEBUG
        .onAppear {
            let env = ProcessInfo.processInfo.environment
            if let t = env["BT_TAB"] { tab = t }
            if env["BT_SHEET"] == "add" { sheet = .add }
        }
        #endif
        .onChange(of: phase) { _, now in
            if now == .active { store.wake() }
        }
        .alert(store.trouble?.title ?? "", isPresented: Binding(get: { store.trouble != nil }, set: { if !$0 { store.trouble = nil } }),
               presenting: store.trouble) { _ in
            Button("OK") { store.trouble = nil }
        } message: { t in
            Text(t.text)
        }
        .sheet(item: $sheet) { kind in
            switch kind {
            case .add: AddEntryView(editing: nil)
            case .edit(let e): AddEntryView(editing: e)
            }
        }
    }

    private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            MonthHeader(onAdd: { sheet = .add })
            content()
        }
        .background(Backdrop())
        .tabBarShelf()
    }
}
