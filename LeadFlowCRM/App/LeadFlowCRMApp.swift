import SwiftData
import SwiftUI

@main
struct LeadFlowCRMApp: App {
    @State private var appState = AppState()
    @State private var settings = AppSettings()
    @State private var notificationService = NotificationService()
    @State private var updateService = SoftwareUpdateService()
    @State private var authSession = AuthSession()
    @State private var lanHosting = LANHosting()

    let modelContainer: ModelContainer

    init() {
        Self.migrateSandboxDataIfNeeded()
        let schema = Schema([
            Lead.self,
            CallLog.self,
            FollowUp.self,
            Sale.self,
            Payment.self,
            Installment.self,
            Account.self,
            Expense.self,
            CRMUser.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            modelContainer = try ModelContainer(for: schema, configurations: [config])
            Account.seedDefaultsIfNeeded(in: modelContainer.mainContext)
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            AccountAccessView()
                .environment(appState)
                .environment(settings)
                .environment(notificationService)
                .environment(updateService)
                .environment(authSession)
                .environment(lanHosting)
                .preferredColorScheme(settings.appearanceMode.colorScheme)
                .frame(minWidth: 960, minHeight: 640)
                .task {
                    await notificationService.refreshAuthorizationStatus()
                    if settings.notificationsEnabled && notificationService.authorizationStatus == .notDetermined {
                        _ = await notificationService.requestPermissionIfNeeded()
                    }
                    await notificationService.syncAllNotifications(
                        context: modelContainer.mainContext,
                        settings: settings
                    )
                    if settings.autoCheckUpdates {
                        await updateService.checkForUpdates(settings: settings, notifications: notificationService, silent: true)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task {
                        await notificationService.refreshAuthorizationStatus()
                        if settings.notificationsEnabled && notificationService.isAuthorized {
                            await notificationService.syncAllNotifications(
                                context: modelContainer.mainContext,
                                settings: settings
                            )
                        }
                    }
                }
        }
        .modelContainer(modelContainer)
        .defaultSize(width: 1240, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Lead") {
                    appState.activeSheet = .addLead
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(authSession.currentUser?.canAccess(.leads) != true)

                Button("Import Leads (Excel / CSV)...") {
                    appState.activeSheet = .importLeads
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(authSession.currentUser?.canImportLeads != true)
                .disabled(authSession.currentUser?.canAccess(.leads) != true)

                Divider()

                Button("Log Call") {
                    appState.activeSheet = .logCall(nil)
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(authSession.currentUser?.canAccess(.reports) != true)

                Button("New Follow-up") {
                    appState.activeSheet = .addFollowUp(nil)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(authSession.currentUser?.canAccess(.followUps) != true)
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    appState.selectedSidebarItem = .settings
                }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(authSession.currentUser?.isAdmin != true)
            }
        }
    }

    /// Migrates SwiftData store, backups, and preferences from the legacy sandbox container
    /// when transitioning to unsandboxed execution so in-place self-updates preserve all data.
    private static func migrateSandboxDataIfNeeded() {
        guard NSClassFromString("XCTestCase") == nil,
              ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil else {
            return
        }

        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let bundleID = Bundle.main.bundleIdentifier ?? "com.leadflow.crm"
        let containerLibrary = home
            .appendingPathComponent("Library/Containers", isDirectory: true)
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("Data/Library", isDirectory: true)

        guard fm.fileExists(atPath: containerLibrary.path) else { return }

        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? fm.createDirectory(at: appSupport, withIntermediateDirectories: true)
            let targetStore = appSupport.appendingPathComponent("default.store")
            let legacyAppSupport = containerLibrary.appendingPathComponent("Application Support", isDirectory: true)
            let legacyStore = legacyAppSupport.appendingPathComponent("default.store")

            if !fm.fileExists(atPath: targetStore.path), fm.fileExists(atPath: legacyStore.path) {
                for name in ["default.store", "default.store-shm", "default.store-wal", "LeadFlowCRM"] {
                    let src = legacyAppSupport.appendingPathComponent(name)
                    let dst = appSupport.appendingPathComponent(name)
                    if fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) {
                        try? fm.copyItem(at: src, to: dst)
                    }
                }
            }
        }

        let legacyPlist = containerLibrary
            .appendingPathComponent("Preferences", isDirectory: true)
            .appendingPathComponent("\(bundleID).plist")
        if let legacyDict = NSDictionary(contentsOf: legacyPlist) as? [String: Any] {
            let defaults = UserDefaults.standard
            for (key, value) in legacyDict where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
    }
}
