import Foundation
import Observation
import SwiftData
import UserNotifications

@Observable
@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    var authorizationStatus: UNAuthorizationStatus = .notDetermined
    var lastError: String?

    private var canUseUserNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    var isAuthorized: Bool {
        switch authorizationStatus {
        case .authorized, .provisional:
            return true
        default:
            return authorizationStatus.rawValue == 4 // .ephemeral where available
        }
    }

    override init() {
        super.init()
        if Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    func refreshAuthorizationStatus() async {
        guard canUseUserNotifications else {
            authorizationStatus = .notDetermined
            return
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    func requestPermissionIfNeeded() async -> Bool {
        guard canUseUserNotifications else { return false }
        let center = UNUserNotificationCenter.current()
        let current = await center.notificationSettings()
        authorizationStatus = current.authorizationStatus

        switch current.authorizationStatus {
        case .authorized, .provisional:
            return true
        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                await refreshAuthorizationStatus()
                return granted
            } catch {
                lastError = error.localizedDescription
                await refreshAuthorizationStatus()
                return false
            }
        case .denied:
            return false
        @unknown default:
            return isAuthorized
        }
    }

    func cancelFollowUpNotification(identifier: String) {
        guard canUseUserNotifications, !identifier.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    func announceUpdate(version: String) async {
        await refreshAuthorizationStatus()
        guard isAuthorized else { return }
        let content = UNMutableNotificationContent()
        content.title = "LeadFlow CRM update available"
        content.body = "Version \(version) is ready. Open Settings → Software Updates to install it."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "software-update-\(version)", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func scheduleFollowUpNotification(_ followUp: FollowUp, settings: AppSettings) async {
        cancelFollowUpNotification(identifier: followUp.notificationIdentifier)

        guard canUseUserNotifications,
              settings.notificationsEnabled,
              settings.followUpNotificationsEnabled,
              followUp.status == .pending else {
            return
        }

        await refreshAuthorizationStatus()
        guard isAuthorized else {
            return
        }

        let now = Date()
        let leadSeconds = TimeInterval(max(0, settings.reminderLeadMinutes) * 60)
        var fireDate = followUp.dueDate.addingTimeInterval(-leadSeconds)
        if fireDate <= now {
            fireDate = followUp.dueDate
        }
        guard fireDate > now else { return }

        let content = UNMutableNotificationContent()
        let leadName = followUp.lead?.name ?? "Lead"
        content.title = "Follow-up Reminder: \(leadName)"
        let timeStr = DubaiCalendar.formatDateTime(followUp.dueDate)
        let tzLabel = DubaiCalendar.shortTimeZoneLabel
        content.body = followUp.notes.isEmpty
            ? "Scheduled for \(timeStr) \(tzLabel)"
            : "\(timeStr) \(tzLabel) — \(followUp.notes)"
        content.sound = .default

        let comps = DubaiCalendar.calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(
            identifier: followUp.notificationIdentifier,
            content: content,
            trigger: trigger
        )

        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func cancelSalePaymentNotifications(for sale: Sale) {
        guard canUseUserNotifications else { return }
        var ids = [sale.notificationIdentifier]
        ids.append(contentsOf: sale.installments.map(\.notificationIdentifier))
        let filtered = ids.filter { !$0.isEmpty }
        guard !filtered.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: filtered)
        center.removeDeliveredNotifications(withIdentifiers: filtered)
    }

    func scheduleSalePaymentNotifications(for sale: Sale, settings: AppSettings) async {
        cancelSalePaymentNotifications(for: sale)

        guard canUseUserNotifications,
              settings.notificationsEnabled,
              settings.paymentNotificationsEnabled,
              sale.remainingBalancePaise > 0 else {
            return
        }

        await refreshAuthorizationStatus()
        guard isAuthorized else {
            return
        }

        let now = Date()
        let leadName = sale.lead?.name ?? "Customer"

        if !sale.installments.isEmpty {
            for alloc in sale.installmentAllocations where !alloc.isPaid {
                let fireDate = DubaiCalendar.notificationDate(
                    forDueDate: alloc.installment.dueDate,
                    hour: settings.defaultPaymentReminderHour
                )
                guard fireDate > now else { continue }

                let content = UNMutableNotificationContent()
                content.title = "Installment Due: \(leadName)"
                content.body = "Installment #\(alloc.installment.installmentNumber) of \(AEDCurrency.formatFils(alloc.remainingPaise)) is due on \(DubaiCalendar.formatDate(alloc.installment.dueDate))."
                content.sound = .default

                let comps = DubaiCalendar.calendar.dateComponents(
                    [.year, .month, .day, .hour, .minute, .second],
                    from: fireDate
                )
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let request = UNNotificationRequest(
                    identifier: alloc.installment.notificationIdentifier,
                    content: content,
                    trigger: trigger
                )
                try? await UNUserNotificationCenter.current().add(request)
            }
        } else if let dueDate = sale.paymentDueDate {
            let fireDate = DubaiCalendar.notificationDate(
                forDueDate: dueDate,
                hour: settings.defaultPaymentReminderHour
            )
            guard fireDate > now else { return }

            let content = UNMutableNotificationContent()
            content.title = "Payment Due: \(leadName)"
            content.body = "Remaining balance of \(AEDCurrency.formatFils(sale.remainingBalancePaise)) is due on \(DubaiCalendar.formatDate(dueDate))."
            content.sound = .default

            let comps = DubaiCalendar.calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: fireDate
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(
                identifier: sale.notificationIdentifier,
                content: content,
                trigger: trigger
            )
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    func sendTestNotification() async -> Bool {
        guard canUseUserNotifications else { return false }
        let granted = await requestPermissionIfNeeded()
        guard granted || isAuthorized else { return false }

        let content = UNMutableNotificationContent()
        content.title = "LeadFlow CRM Notifications Active"
        content.body = "Follow-up and payment reminders are enabled."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "leadflow-test-notification",
            content: content,
            trigger: trigger
        )
        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func syncAllNotifications(context: ModelContext, settings: AppSettings) async {
        guard canUseUserNotifications else { return }
        let center = UNUserNotificationCenter.current()

        // Remove all existing LeadFlow CRM pending notifications first to guarantee no duplicates or stale reminders.
        let pending = await center.pendingNotificationRequests()
        let leadFlowIDs = pending.map(\.identifier).filter {
            $0.hasPrefix("followup-") || $0.hasPrefix("sale-payment-") || $0.hasPrefix("installment-")
        }
        if !leadFlowIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: leadFlowIDs)
        }

        guard settings.notificationsEnabled else { return }
        await refreshAuthorizationStatus()
        guard isAuthorized else {
            return
        }

        if settings.followUpNotificationsEnabled {
            let followUps = (try? context.fetch(FetchDescriptor<FollowUp>())) ?? []
            for followUp in followUps where followUp.status == .pending {
                await scheduleFollowUpNotification(followUp, settings: settings)
            }
        }

        if settings.paymentNotificationsEnabled {
            let sales = (try? context.fetch(FetchDescriptor<Sale>())) ?? []
            for sale in sales where sale.remainingBalancePaise > 0 {
                await scheduleSalePaymentNotifications(for: sale, settings: settings)
            }
        }
    }
}
