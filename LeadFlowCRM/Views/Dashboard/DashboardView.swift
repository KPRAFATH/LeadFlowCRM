import AppKit
import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    @Query(sort: \Lead.createdAt, order: .reverse) private var leads: [Lead]
    @Query(sort: \CallLog.callDate, order: .reverse) private var callLogs: [CallLog]
    @Query(sort: \FollowUp.dueDate, order: .forward) private var followUps: [FollowUp]
    @Query(sort: \Sale.saleDate, order: .reverse) private var sales: [Sale]
    @Query(sort: \Payment.paymentDate, order: .reverse) private var payments: [Payment]
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]

    private var now: Date { Date() }

    private var leadsPoolCount: Int {
        leads.filter(\.isInLeadsPool).count
    }

    private var noAnswerLeadsCount: Int {
        leads.filter { $0.isInLeadsPool && $0.noAnswerCount > 0 }.count
    }

    private var prospectsCount: Int {
        leads.filter(\.isProspect).count
    }

    private var customersCount: Int {
        leads.filter(\.isClient).count
    }

    private var totalExpensesFils: Int64 {
        expenses.reduce(0) { $0 + $1.amountFils }
    }

    private var totalAPFils: Int64 {
        expenses.reduce(0) { $0 + $1.balanceFils }
    }

    private var uncalledLeads: [Lead] {
        leads.filter { $0.status == .newUncalled }
    }

    private var overdueFollowUps: [FollowUp] {
        followUps.filter { $0.isOverdue(reference: now) }
    }

    private var todayFollowUps: [FollowUp] {
        followUps.filter { $0.isDueToday(reference: now) }
    }

    private var upcomingFollowUps: [FollowUp] {
        followUps.filter { $0.isUpcoming(withinDays: settings.reminderWindowDays, reference: now) }
    }

    private var callsToday: [CallLog] {
        callLogs.filter { DubaiCalendar.isToday($0.callDate, reference: now) }
    }

    private var connectedCallsTodayCount: Int {
        callsToday.filter { $0.outcome.isConnected }.count
    }

    private var unansweredCallsTodayCount: Int {
        callsToday.filter { $0.outcome.isUnanswered }.count
    }

    private var salesToday: [Sale] {
        sales.filter { DubaiCalendar.isToday($0.saleDate, reference: now) }
    }

    private var salesTodayValuePaise: Int64 {
        salesToday.reduce(0) { $0 + $1.totalAmountPaise }
    }

    private var paymentsCollectedTodayPaise: Int64 {
        payments
            .filter { DubaiCalendar.isToday($0.paymentDate, reference: now) }
            .reduce(0) { $0 + $1.amountPaise }
    }

    private var totalOutstandingPaise: Int64 {
        sales.reduce(0) { $0 + $1.remainingBalancePaise }
    }

    private var overduePaymentAmountPaise: Int64 {
        sales.reduce(0) { $0 + $1.overdueAmountPaise(reference: now) }
    }

    private var dueAndOverdueSales: [Sale] {
        sales.filter {
            $0.remainingBalancePaise > 0 &&
            ($0.isPaymentOverdue(reference: now) || $0.isPaymentDueToday(reference: now))
        }
        .sorted { lhs, rhs in
            let lOverdue = lhs.isPaymentOverdue(reference: now)
            let rOverdue = rhs.isPaymentOverdue(reference: now)
            if lOverdue != rOverdue { return lOverdue }
            return (lhs.nextPaymentDueDate ?? .distantFuture) < (rhs.nextPaymentDueDate ?? .distantFuture)
        }
    }

    private var upcomingPaymentSales: [Sale] {
        let endToday = DubaiCalendar.endOfDay(for: now)
        let windowEnd = DubaiCalendar.endOfWindow(days: settings.reminderWindowDays, reference: now)
        return sales.filter { sale in
            guard sale.remainingBalancePaise > 0, let due = sale.nextPaymentDueDate else { return false }
            return due > endToday && due <= windowEnd
        }
        .sorted { ($0.nextPaymentDueDate ?? .distantFuture) < ($1.nextPaymentDueDate ?? .distantFuture) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if settings.notificationsEnabled && notificationService.authorizationStatus == .denied {
                    notificationDisabledBanner
                }

                metricsGrid

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 400), spacing: 16)], spacing: 16) {
                    overdueFollowUpsCard
                    todayFollowUpsCard
                    uncalledLeadsCard
                    duePaymentsCard
                }

                upcomingRemindersCard
            }
            .padding(20)
        }
        .navigationTitle("Dashboard")
        .task {
            await notificationService.refreshAuthorizationStatus()
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    appState.scheduleHubTab = .meetings
                    appState.selectedSidebarItem = .scheduleMeeting
                } label: {
                    Label("Schedule Meeting", systemImage: "calendar")
                }

                Button {
                    appState.activeSheet = .addFollowUp(nil)
                } label: {
                    Label("Add Follow-up", systemImage: "calendar.badge.plus")
                }

                Button {
                    appState.activeSheet = .importLeads
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                }

                Button {
                    appState.activeSheet = .addLead
                } label: {
                    Label("New Lead", systemImage: "person.badge.plus")
                }
            }
        }
    }

    private var notificationDisabledBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "bell.slash.fill")
                .foregroundStyle(.orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("macOS Notifications Are Disabled")
                    .font(.callout.weight(.semibold))
                Text("All due follow-up and payment reminders remain visible inside LeadFlow CRM. You can enable system alerts in macOS System Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh") {
                Task {
                    await notificationService.refreshAuthorizationStatus()
                    if notificationService.isAuthorized {
                        await notificationService.syncAllNotifications(context: modelContext, settings: settings)
                        appState.showToast("Notifications are enabled.")
                    }
                }
            }
            .buttonStyle(.bordered)

            Button("Open Notification Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(12)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }

    private var metricsGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 12)], spacing: 12) {
                SummaryMetricCard(
                    title: "Leads Pool",
                    value: "\(leadsPoolCount)",
                    subtitle: "\(uncalledLeads.count) new • \(noAnswerLeadsCount) no answer",
                    icon: "person.2.fill",
                    tint: .blue
                ) {
                    appState.openLeads(status: .newUncalled)
                }
                SummaryMetricCard(
                    title: "Prospects",
                    value: "\(prospectsCount)",
                    subtitle: "Doc, Overview & Meetings",
                    icon: "person.crop.circle.badge.clock",
                    tint: .teal
                ) {
                    appState.selectedSidebarItem = .prospects
                }
                SummaryMetricCard(
                    title: "Customers",
                    value: "\(customersCount)",
                    subtitle: "Converted sales",
                    icon: "person.crop.circle.badge.checkmark",
                    tint: .green
                ) {
                    appState.selectedSidebarItem = .clients
                }
                SummaryMetricCard(
                    title: "Follow-ups & Meetings",
                    value: "\(todayFollowUps.count + overdueFollowUps.count)",
                    subtitle: "\(todayFollowUps.count) today • \(overdueFollowUps.count) overdue",
                    icon: "calendar.badge.clock",
                    tint: overdueFollowUps.isEmpty ? .orange : .red
                ) {
                    appState.openFollowUps(filterTab: overdueFollowUps.isEmpty ? .today : .overdue)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 12)], spacing: 12) {
                SummaryMetricCard(
                    title: "Sales Today",
                    value: AEDCurrency.formatFils(salesTodayValuePaise),
                    subtitle: "\(salesToday.count) \(salesToday.count == 1 ? "sale" : "sales") booked today",
                    icon: "bag.fill",
                    tint: .blue
                ) {
                    appState.openSalesSection(filter: .salesToday)
                }
                SummaryMetricCard(
                    title: "Collected Today",
                    value: AEDCurrency.formatFils(paymentsCollectedTodayPaise),
                    subtitle: "Payments received today",
                    icon: "banknote.fill",
                    tint: .mint
                ) {
                    appState.openSales(filter: .paymentsToday)
                }
                SummaryMetricCard(
                    title: "Total Expenses",
                    value: AEDCurrency.formatFils(totalExpensesFils),
                    subtitle: "AP Balance: \(AEDCurrency.formatFils(totalAPFils))",
                    icon: "creditcard.fill",
                    tint: .red
                ) {
                    appState.selectedSidebarItem = .expenses
                }
                SummaryMetricCard(
                    title: "Accounts Receivable (AR)",
                    value: AEDCurrency.formatFils(totalOutstandingPaise),
                    subtitle: "Overdue: \(AEDCurrency.formatFils(overduePaymentAmountPaise))",
                    icon: "hourglass",
                    tint: overduePaymentAmountPaise > 0 ? .orange : .indigo
                ) {
                    appState.openSales(filter: .open)
                }
            }
        }
    }

    private var overdueFollowUpsCard: some View {
        DashboardSectionCard(
            title: "Overdue Follow-ups",
            count: overdueFollowUps.count,
            icon: "clock.badge.exclamationmark.fill",
            tint: .red,
            emptyText: "No overdue follow-ups.",
            headerAction: {
                appState.openFollowUps(filterTab: .overdue)
            }
        ) {
            ForEach(overdueFollowUps.prefix(8)) { followUp in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(followUp.lead?.name ?? "Unknown Lead")
                            .font(.callout.weight(.semibold))
                        Text(DubaiCalendar.formatDateTime(followUp.dueDate))
                            .font(.caption)
                            .foregroundStyle(.red)
                        if !followUp.notes.isEmpty {
                            Text(followUp.notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button("Done") {
                        markFollowUpCompleted(followUp)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Reschedule") {
                        appState.activeSheet = .editFollowUp(followUp)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .onTapGesture {
                    appState.openFollowUp(followUp, filterTab: .overdue)
                }
                Divider()
            }
        }
    }

    private var todayFollowUpsCard: some View {
        DashboardSectionCard(
            title: "Follow-ups Due Today",
            count: todayFollowUps.count,
            icon: "calendar.badge.clock",
            tint: .orange,
            emptyText: "No remaining follow-ups scheduled for today.",
            headerAction: {
                appState.openFollowUps(filterTab: .today)
            }
        ) {
            ForEach(todayFollowUps.prefix(8)) { followUp in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(followUp.lead?.name ?? "Unknown Lead")
                            .font(.callout.weight(.semibold))
                        Text(DubaiCalendar.formatTime(followUp.dueDate) + (followUp.lead?.phoneNumber.isEmpty == false ? " • \(followUp.lead?.phoneNumber ?? "")" : ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !followUp.notes.isEmpty {
                            Text(followUp.notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button("Done") {
                        markFollowUpCompleted(followUp)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if let lead = followUp.lead {
                        Button("Open") {
                            appState.openLead(lead)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .onTapGesture {
                    appState.openFollowUp(followUp, filterTab: .today)
                }
                Divider()
            }
        }
    }

    private var uncalledLeadsCard: some View {
        DashboardSectionCard(
            title: "New / Uncalled Leads",
            count: uncalledLeads.count,
            icon: "sparkles",
            tint: .blue,
            emptyText: "All leads have been contacted.",
            headerAction: {
                appState.openLeads(status: .newUncalled)
            }
        ) {
            ForEach(uncalledLeads.prefix(8)) { lead in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(lead.name)
                            .font(.callout.weight(.semibold))
                        Text([lead.phoneNumber, lead.leadSource, lead.productOrService].filter { !$0.isEmpty }.joined(separator: " • "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("No Answer") {
                        appState.activeSheet = .markNoAnswer(lead)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Prospect") {
                        appState.activeSheet = .moveToProspect(lead)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .onTapGesture {
                    appState.openLead(lead)
                }
                Divider()
            }
        }
    }

    private var duePaymentsCard: some View {
        DashboardSectionCard(
            title: "Due & Overdue Payments",
            count: dueAndOverdueSales.count,
            icon: "banknote.fill",
            tint: .red,
            emptyText: "No due or overdue payments.",
            headerAction: {
                appState.openSales(filter: .dueAndOverdue)
            }
        ) {
            ForEach(dueAndOverdueSales.prefix(8)) { sale in
                let isOverdue = sale.isPaymentOverdue(reference: now)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(sale.lead?.name ?? "Unknown Customer")
                                .font(.callout.weight(.semibold))
                            PaymentStatusBadge(status: sale.paymentStatus, isOverdue: isOverdue)
                        }
                        Text("Balance: \(AEDCurrency.formatFils(sale.remainingBalancePaise)) • Due: \(sale.nextPaymentDueDate.map(DubaiCalendar.formatDate) ?? "-")")
                            .font(.caption)
                            .foregroundStyle(isOverdue ? .red : .secondary)
                    }
                    Spacer()
                    Button("Record Payment") {
                        appState.activeSheet = .recordPayment(sale)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .onTapGesture {
                    appState.openSale(sale)
                }
                Divider()
            }
        }
    }

    private var upcomingRemindersCard: some View {
        DashboardSectionCard(
            title: "Upcoming Reminders (Next \(settings.reminderWindowDays) Days)",
            count: upcomingFollowUps.count + upcomingPaymentSales.count,
            icon: "bell.badge",
            tint: .indigo,
            emptyText: "No upcoming follow-ups or payment due dates in the next \(settings.reminderWindowDays) days.",
            headerAction: {
                appState.openFollowUps(filterTab: .upcoming)
            }
        ) {
            ForEach(upcomingFollowUps) { followUp in
                HStack(spacing: 10) {
                    StatusPill(text: "Follow-up", color: .orange, icon: "calendar")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(followUp.lead?.name ?? "Unknown Lead")
                            .font(.callout.weight(.medium))
                        Text(DubaiCalendar.formatDateTime(followUp.dueDate) + (followUp.notes.isEmpty ? "" : " — \(followUp.notes)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Open") {
                        appState.openFollowUp(followUp, filterTab: .upcoming)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .onTapGesture {
                    appState.openFollowUp(followUp, filterTab: .upcoming)
                }
                Divider()
            }

            ForEach(upcomingPaymentSales) { sale in
                HStack(spacing: 10) {
                    StatusPill(text: "Payment Due", color: .indigo, icon: "banknote")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sale.lead?.name ?? "Unknown Customer")
                            .font(.callout.weight(.medium))
                        Text("Due \(sale.nextPaymentDueDate.map(DubaiCalendar.formatDate) ?? "") • Balance: \(AEDCurrency.formatFils(sale.remainingBalancePaise))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open Sale") {
                        appState.openSale(sale)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .onTapGesture {
                    appState.openSale(sale)
                }
                Divider()
            }
        }
    }

    private func markFollowUpCompleted(_ followUp: FollowUp) {
        followUp.status = .completed
        followUp.completedAt = Date()
        try? modelContext.save()
        notificationService.cancelFollowUpNotification(identifier: followUp.notificationIdentifier)
        appState.showToast("Follow-up marked completed.")
    }
}

private struct DashboardSectionCard<Content: View>: View {
    let title: String
    let count: Int
    let icon: String
    let tint: Color
    let emptyText: String
    var headerAction: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    @State private var isHeaderHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let headerAction {
                Button(action: headerAction) {
                    headerRow(interactive: true)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isHeaderHovered = hovering
                }
            } else {
                headerRow(interactive: false)
            }

            if count == 0 {
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 16)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        headerAction?()
                    }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    content()
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 0.75)
        )
    }

    private func headerRow(interactive: Bool) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(tint)
            Spacer()
            Text("\(count)")
                .font(.caption.bold())
                .monospacedDigit()
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(tint.opacity(0.15), in: Capsule())
                .foregroundStyle(tint)
            if interactive {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isHeaderHovered ? AnyShapeStyle(tint) : AnyShapeStyle(.tertiary))
            }
        }
        .contentShape(Rectangle())
    }
}
