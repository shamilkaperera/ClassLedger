import SwiftData
import SwiftUI

@main
struct ClassLedgerApp: App {
    @State private var security = AppSecurity()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(security)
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
            let opened = try StoreLocation.openContainer()
            try Ledger(opened.mainContext).ensurePeriod()
            container = opened
            openError = nil
        } catch {
            openError = error.localizedDescription
        }
    }
}

enum AppTab: Hashable { case students, batches, payments, settings }

/// Chosen on the Students screen, or by tapping a class place on the Batches screen.
struct ClassFilter: Equatable {
    var batchID: UUID?
    var placeID: UUID?
}

struct MainTabs: View {
    @State private var tab = AppTab.students
    @State private var filter = ClassFilter()

    var body: some View {
        TabView(selection: $tab) {
            StudentsView(filter: $filter)
                .tabItem { Label("Students", systemImage: "person.2") }.tag(AppTab.students)
            BatchesView { filter = $0; tab = .students }
                .tabItem { Label("Batches", systemImage: "rectangle.stack") }.tag(AppTab.batches)
            PaymentsView()
                .tabItem { Label("Payments", systemImage: "checkmark.circle") }.tag(AppTab.payments)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(AppTab.settings)
        }
    }
}
