import SwiftData
import SwiftUI

@main
struct LeadFlowCRMApp: App {
    @State private var appState = AppState()
    @State private var settings = AppSettings()
    @State private var notificationService = NotificationService()
    @State private var updateService = SoftwareUpdateService()

    let modelContainer: ModelContainer

    init() {
        let schema = Schema([
            Lead.self,
            CallLog.self,
            FollowUp.self,
            Sale.self,
            Payment.self,
            Installment.self,
            Account.self,
            Expense.self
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
            ContentView()
                .environment(appState)
                .environment(settings)
                .environment(notificationService)
                .environment(updateService)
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
                        await updateService.checkForUpdates(settings: settings, silent: true)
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

                Button("Import Leads (Excel / CSV)...") {
                    appState.activeSheet = .importLeads
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Divider()

                Button("Log Call") {
                    appState.activeSheet = .logCall(nil)
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button("New Follow-up") {
                    appState.activeSheet = .addFollowUp(nil)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    appState.selectedSidebarItem = .settings
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
