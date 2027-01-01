import SwiftData
import SwiftUI

@main
struct ClassLedgerApp: App {
    @State private var security = AppSecurity()
    @State private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(security)
                .environment(settings)
                .tint(.brand)
        }
    }
}

struct RootView: View {
    @Environment(AppSecurity.self) private var security
    @Environment(\.scenePhase) private var scenePhase
    @State private var container: ModelContainer?
    @State private var openError: String?
    @State private var lockWindow = LockWindow()

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            if security.hasUnlocked {
                if let container {
                    MainTabs().modelContainer(container)
                } else if let openError {
                    ContentUnavailableView {
                        Label("Records could not be opened", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text("\(openError)\n\nYour data has not been changed. Don't delete the app, because that would delete the records. Restart your iPhone and try again.")
                    } actions: {
                        Button("Try again", action: openContainer).buttonStyle(.borderedProminent)
                    }
                } else {
                    ProgressView().onAppear(perform: openContainer)
                }
            }
        }
        .background(WindowReader { window in
            guard lockWindow.attach(to: window, security: security) else { return }
            security.start(storeExists: StoreLocation.storeExists)
            lockWindow.update(isVisible: needsCover)
        })
        .onChange(of: needsCover) { _, covered in lockWindow.update(isVisible: covered) }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: security.didBecomeActive()
            case .background: security.didEnterBackground()
            default: security.willLeaveForeground()
            }
        }
    }

    private var needsCover: Bool { security.state != .unlocked || security.isCovered }

    private func openContainer() {
        do {
            container = try StoreLocation.openContainer()
            openError = nil
        } catch {
            openError = error.localizedDescription
        }
    }
}

enum AppTab: Hashable { case dashboard, students, batches, payments, settings }

struct MainTabs: View {
    // Reading the phase redraws the tabs when the app returns, so a new month is picked up.
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = AppTab.dashboard

    var body: some View {
        let period = Period.current
        TabView(selection: $tab) {
            DashboardView(period: period, tab: $tab)
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2") }.tag(AppTab.dashboard)
            StudentsView(period: period)
                .tabItem { Label("Students", systemImage: "person.2") }.tag(AppTab.students)
            BatchesView()
                .tabItem { Label("Batches", systemImage: "rectangle.stack") }.tag(AppTab.batches)
            PaymentsView()
                .tabItem { Label("Payments", systemImage: "creditcard") }.tag(AppTab.payments)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(AppTab.settings)
        }
        .id(period)
    }
}
