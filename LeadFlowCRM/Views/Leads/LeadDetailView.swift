import SwiftData
import SwiftUI

struct LeadDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(NotificationService.self) private var notificationService

    let lead: Lead
    var onBack: (() -> Void)? = nil

    @State private var selectedSection: DetailSection = .overview

    enum DetailSection: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case followUps = "Follow-ups"
        case meetings = "Meetings"
        case sales = "Invoices & Payments"

        var id: String { rawValue }
    }

    private var availableSections: [DetailSection] {
        lead.isClient
            ? [.overview, .followUps, .meetings, .sales]
            : [.overview, .followUps, .meetings]
    }

    private var leadFollowUpsOnly: [FollowUp] {
        lead.sortedFollowUps.filter { !$0.notes.hasPrefix("[Meeting]") }
    }

    private var leadMeetingsOnly: [FollowUp] {
        lead.sortedFollowUps.filter { $0.notes.hasPrefix("[Meeting]") }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let onBack {
                    HStack {
                        Button {
                            onBack()
                        } label: {
                            Label(lead.isProspect ? "Back to Prospects" : "Back to Leads", systemImage: "chevron.left")
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                    }
                }

                headerCard
                quickActionsBar
                if lead.isClient {
                    financialStrip
                }

                Picker("Section", selection: $selectedSection) {
                    ForEach(availableSections) { section in
                        Text(sectionLabel(section)).tag(section)
                    }
                }
                .pickerStyle(.segmented)

                switch selectedSection {
                case .overview:
                    overviewContent
                case .followUps:
                    followUpsSection
                case .meetings:
                    meetingsSection
                case .sales:
                    if lead.isClient {
                        salesAndPaymentsSection
                    }
                }
            }
            .padding(18)
        }
        .onChange(of: lead.id) { _, _ in
            if !availableSections.contains(selectedSection) {
                selectedSection = .overview
            }
        }
    }

    private func sectionLabel(_ section: DetailSection) -> String {
        switch section {
        case .overview: return "Overview"
        case .followUps: return "Follow-ups (\(leadFollowUpsOnly.count))"
        case .meetings: return "Meetings (\(leadMeetingsOnly.count))"
        case .sales: return "Sales (\(lead.sales.count))"
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lead.name)
                        .font(.title2.bold())
                    if !lead.company.isEmpty {
                        Text(lead.company)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                LeadStatusBadge(status: lead.status)
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("Phone").foregroundStyle(.secondary).font(.caption)
                    Text(lead.phoneNumber).font(.callout).monospacedDigit().textSelection(.enabled)
                }
                GridRow {
                    Text("Email").foregroundStyle(.secondary).font(.caption)
                    Text(lead.email.isEmpty ? "—" : lead.email)
                        .font(.callout)
                        .foregroundStyle(lead.email.isEmpty ? .tertiary : .primary)
                        .textSelection(.enabled)
                }
                GridRow {
                    Text("Education").foregroundStyle(.secondary).font(.caption)
                    Text(lead.company.isEmpty ? "—" : lead.company)
                        .font(.callout)
                        .foregroundStyle(lead.company.isEmpty ? .tertiary : .primary)
                }
                GridRow {
                    Text("Job").foregroundStyle(.secondary).font(.caption)
                    Text(lead.job.isEmpty ? "—" : lead.job)
                        .font(.callout)
                        .foregroundStyle(lead.job.isEmpty ? .tertiary : .primary)
                }
                GridRow {
                    Text("Nationality").foregroundStyle(.secondary).font(.caption)
                    Text(lead.nationality.isEmpty ? "—" : lead.nationality)
                        .font(.callout)
                        .foregroundStyle(lead.nationality.isEmpty ? .tertiary : .primary)
                }
                GridRow {
                    Text("Age Category").foregroundStyle(.secondary).font(.caption)
                    Text(lead.ageCategory.isEmpty ? "—" : lead.ageCategory)
                        .font(.callout)
                        .foregroundStyle(lead.ageCategory.isEmpty ? .tertiary : .primary)
                }
                GridRow {
                    Text("Salary").foregroundStyle(.secondary).font(.caption)
                    if let salaryFils = lead.salaryFils {
                        Text(AEDCurrency.formatFils(salaryFils)).font(.callout).monospacedDigit()
                    } else {
                        Text("—").font(.callout).foregroundStyle(.tertiary)
                    }
                }
                GridRow {
                    Text("Source").foregroundStyle(.secondary).font(.caption)
                    Text(lead.leadSource.isEmpty ? "—" : lead.leadSource)
                        .font(.callout)
                        .foregroundStyle(lead.leadSource.isEmpty ? .tertiary : .primary)
                }
                GridRow {
                    Text("Product / Service").foregroundStyle(.secondary).font(.caption)
                    Text(lead.productOrService.isEmpty ? "—" : lead.productOrService)
                        .font(.callout)
                        .foregroundStyle(lead.productOrService.isEmpty ? .tertiary : .primary)
                }
                if lead.status == .lost && !lead.lostReason.isEmpty {
                    GridRow {
                        Text("Lost Reason").foregroundStyle(.secondary).font(.caption)
                        Text(lead.lostReason).font(.callout).foregroundStyle(.red)
                    }
                }
                GridRow {
                    Text("Last Contacted").foregroundStyle(.secondary).font(.caption)
                    Text(lead.lastContactedAt.map(DubaiCalendar.formatDateTime) ?? "Not contacted yet").font(.caption)
                }
            }
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var quickActionsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !lead.isClient && !lead.isProspect {
                    Button {
                        appState.activeSheet = .moveToProspect(lead)
                    } label: {
                        Label("Prospect", systemImage: "person.crop.circle.badge.clock")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        appState.activeSheet = .addFollowUp(lead)
                    } label: {
                        Label("Add Follow-up", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.bordered)

                    if lead.status != .lost {
                        Button {
                            appState.activeSheet = .markNoAnswer(lead)
                        } label: {
                            Label("No Answer (\(lead.noAnswerCount))", systemImage: "phone.down")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            appState.activeSheet = .markLost(lead, initialReason: "Not Interested")
                        } label: {
                            Label("Lost", systemImage: "xmark.circle")
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        appState.activeSheet = .editLead(lead)
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .buttonStyle(.bordered)
                } else if lead.isProspect {
                    Button {
                        appState.activeSheet = .addFollowUp(lead)
                    } label: {
                        Label("Add Follow-up", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.bordered)

                    switch lead.prospectStage {
                    case .documentReceive:
                        Button {
                            appState.activeSheet = .prospectAction(lead, .documentReceived)
                        } label: {
                            Label("Document Received", systemImage: "doc.badge.checkmark")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            appState.activeSheet = .prospectAction(lead, .overviewSchedule)
                        } label: {
                            Label("Overview Schedule", systemImage: "list.clipboard")
                        }
                        .buttonStyle(.borderedProminent)

                    case .overviewSchedule:
                        Button {
                            appState.activeSheet = .prospectAction(lead, .meetingSchedule)
                        } label: {
                            Label("Meeting Schedule", systemImage: "calendar.badge.clock")
                        }
                        .buttonStyle(.borderedProminent)

                    case .meetingSchedule:
                        Button {
                            appState.activeSheet = .prospectAction(lead, .meetingDone)
                        } label: {
                            Label("Meeting Done", systemImage: "checkmark.circle")
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            appState.activeSheet = .createSale(lead, markAsWon: true)
                        } label: {
                            Label("Close Sale", systemImage: "checkmark.seal")
                        }
                        .buttonStyle(.bordered)

                    case .meetingDone:
                        Button {
                            appState.activeSheet = .createSale(lead, markAsWon: true)
                        } label: {
                            Label("Close Sale", systemImage: "checkmark.seal")
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    Button {
                        appState.activeSheet = .markNoAnswer(lead)
                    } label: {
                        Label("No Answer (\(lead.noAnswerCount))", systemImage: "phone.down")
                    }
                    .buttonStyle(.bordered)

                    if lead.status != .lost {
                        Button {
                            appState.activeSheet = .markLost(lead, initialReason: "Not Interested")
                        } label: {
                            Label("Lost", systemImage: "xmark.circle")
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    Button {
                        appState.activeSheet = .createSale(lead, markAsWon: true)
                    } label: {
                        Label("Add Sale", systemImage: "checkmark.seal")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        appState.activeSheet = .addFollowUp(lead)
                    } label: {
                        Label("Add Follow-up", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var financialStrip: some View {
        HStack(spacing: 10) {
            SummaryMetricCard(
                title: "Total Sales",
                value: AEDCurrency.formatFils(lead.totalSalesPaise),
                icon: "bag",
                tint: .blue
            )
            SummaryMetricCard(
                title: "Total Paid",
                value: AEDCurrency.formatFils(lead.totalPaidPaise),
                icon: "checkmark.circle",
                tint: .green
            )
            SummaryMetricCard(
                title: "Balance",
                value: AEDCurrency.formatFils(lead.remainingBalancePaise),
                icon: "banknote",
                tint: lead.remainingBalancePaise > 0 ? .orange : .secondary
            )
        }
    }

    private var overviewContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Notes") {
                if lead.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("No notes recorded for this lead.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                } else {
                    Text(lead.notes)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.vertical, 4)
                }
            }

            activityLogSection

            if lead.isClient && !lead.sortedSales.isEmpty {
                GroupBox("Sales Summary") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(lead.sortedSales) { sale in
                            saleCard(sale)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var callsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if lead.sortedCallLogs.isEmpty {
                ContentUnavailableView(
                    "No Calls Logged",
                    systemImage: "phone.slash",
                    description: Text("Log the first call attempt to track conversation history.")
                )
            } else {
                ForEach(lead.sortedCallLogs) { call in
                    GroupBox {
                        callRow(call)
                    }
                }
            }
        }
    }

    private func callRow(_ call: CallLog) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                CallOutcomeBadge(outcome: call.outcome)
                Spacer()
                Text(DubaiCalendar.formatDateTime(call.callDate))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !call.notes.isEmpty {
                Text(call.notes)
                    .font(.callout)
                    .foregroundStyle(.primary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var followUpsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if leadFollowUpsOnly.isEmpty {
                ContentUnavailableView(
                    "No Follow-ups",
                    systemImage: "calendar.badge.exclamationmark",
                    description: Text("Schedule a follow-up reminder for this lead.")
                )
            } else {
                ForEach(leadFollowUpsOnly) { fu in
                    GroupBox {
                        followUpRow(fu)
                    }
                }
            }
        }
    }

    private var meetingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                Button {
                    appState.activeSheet = .prospectAction(lead, .meetingSchedule)
                } label: {
                    Label("Schedule Meeting", systemImage: "calendar.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if leadMeetingsOnly.isEmpty {
                ContentUnavailableView(
                    "No Meetings Scheduled",
                    systemImage: "calendar.badge.clock",
                    description: Text("Schedule a meeting to track upcoming and completed meetings here.")
                )
            } else {
                ForEach(leadMeetingsOnly) { meeting in
                    GroupBox {
                        followUpRow(meeting)
                    }
                }
            }
        }
    }

    private func followUpRow(_ fu: FollowUp) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    FollowUpStatusBadge(status: fu.status, isOverdue: fu.isOverdue())
                    Text(DubaiCalendar.formatDateTime(fu.dueDate))
                        .font(.caption.weight(.medium))
                }
                if !fu.notes.isEmpty {
                    Text(fu.notes)
                        .font(.callout)
                }
            }
            Spacer()
            if fu.status == .pending {
                Button("Complete") {
                    fu.status = .completed
                    fu.completedAt = Date()
                    try? modelContext.save()
                    notificationService.cancelFollowUpNotification(identifier: fu.notificationIdentifier)
                    appState.showToast("Follow-up completed.")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Reschedule") {
                    appState.activeSheet = .editFollowUp(fu)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var salesAndPaymentsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if lead.sortedSales.isEmpty {
                ContentUnavailableView(
                    "No Sales Recorded",
                    systemImage: "banknote",
                    description: Text("Mark this lead as Won and create a sale to track payments and balances.")
                )
            } else {
                ForEach(lead.sortedSales) { sale in
                    saleCard(sale)
                }
            }

            if !lead.allPaymentsSorted.isEmpty {
                GroupBox("All Payments (\(lead.allPaymentsSorted.count))") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(lead.allPaymentsSorted) { payment in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AEDCurrency.formatFils(payment.amountPaise))
                                        .font(.callout.bold())
                                    Text("\(payment.method.rawValue) • \(DubaiCalendar.formatDate(payment.paymentDate))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if !payment.referenceNumber.isEmpty {
                                        Text("Ref: \(payment.referenceNumber)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            Divider()
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func saleCard(_ sale: Sale) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sale on \(DubaiCalendar.formatDate(sale.saleDate))")
                        .font(.callout.weight(.semibold))
                    if !sale.notes.isEmpty {
                        Text(sale.notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                PaymentStatusBadge(status: sale.paymentStatus, isOverdue: sale.isPaymentOverdue())
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading) {
                    Text("Total").font(.caption2).foregroundStyle(.secondary)
                    Text(AEDCurrency.formatFils(sale.totalAmountPaise)).font(.callout.bold())
                }
                VStack(alignment: .leading) {
                    Text("Paid").font(.caption2).foregroundStyle(.secondary)
                    Text(AEDCurrency.formatFils(sale.totalPaidPaise)).font(.callout.bold()).foregroundStyle(.green)
                }
                VStack(alignment: .leading) {
                    Text("Remaining").font(.caption2).foregroundStyle(.secondary)
                    Text(AEDCurrency.formatFils(sale.remainingBalancePaise)).font(.callout.bold()).foregroundStyle(sale.remainingBalancePaise > 0 ? .orange : .secondary)
                }
                Spacer()
                if sale.remainingBalancePaise > 0 {
                    Button("Record Payment") {
                        appState.activeSheet = .recordPayment(sale)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                Button {
                    appState.activeSheet = .generateInvoice(sale)
                } label: {
                    Label(sale.invoiceGenerated ? "Invoice" : "Create Invoice", systemImage: "doc.richtext")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Open Sale") {
                    appState.openSale(sale)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let due = sale.nextPaymentDueDate {
                Text("Next Due: \(DubaiCalendar.formatDate(due))")
                    .font(.caption)
                    .foregroundStyle(sale.isPaymentOverdue() ? .red : .secondary)
            }
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }

    private struct ActivityLogItem: Identifiable {
        let id: String
        let date: Date
        let statusPosition: String
        let attemptBadge: String?
        let notes: String
        let color: Color
    }

    private var activityLogItems: [ActivityLogItem] {
        var items: [ActivityLogItem] = []

        let noAnswerIndexMap: [UUID: Int] = Dictionary(
            uniqueKeysWithValues: lead.noAnswerCalls.enumerated().map { ($0.element.id, $0.offset + 1) }
        )

        for call in lead.callLogs {
            let attemptNum = noAnswerIndexMap[call.id]
            let badgeText = attemptNum.map { "#\($0)" }
            let cleanNotes: String = {
                if let attemptNum,
                   call.notes == "Attempt #\(attemptNum) — \(call.outcome.rawValue)" {
                    return ""
                }
                return call.notes
            }()
            items.append(
                ActivityLogItem(
                    id: "call-\(call.id.uuidString)",
                    date: call.callDate,
                    statusPosition: call.outcome.rawValue,
                    attemptBadge: badgeText,
                    notes: cleanNotes,
                    color: call.outcome.color
                )
            )
        }

        for fu in lead.followUps {
            items.append(
                ActivityLogItem(
                    id: "fu-\(fu.id.uuidString)",
                    date: fu.createdAt,
                    statusPosition: "Scheduled (\(fu.status.rawValue))",
                    attemptBadge: nil,
                    notes: fu.notes,
                    color: fu.status.color
                )
            )
        }

        if lead.status == .lost {
            items.append(
                ActivityLogItem(
                    id: "lost-\(lead.id.uuidString)",
                    date: lead.lostAt ?? lead.lastContactedAt ?? lead.createdAt,
                    statusPosition: "Lost",
                    attemptBadge: nil,
                    notes: lead.lostReason,
                    color: .red
                )
            )
        }

        items.append(
            ActivityLogItem(
                id: "created-\(lead.id.uuidString)",
                date: lead.createdAt,
                statusPosition: "New Lead",
                attemptBadge: nil,
                notes: lead.leadSource.isEmpty ? "" : "Source: \(lead.leadSource)",
                color: .blue
            )
        )

        return items.sorted { $0.date > $1.date }
    }

    private var activityLogSection: some View {
        LeadActivityLogSection(lead: lead)
    }

    private func moveToProspects() {
        let now = Date()
        if !lead.hasConnectedCall {
            let call = CallLog(
                lead: lead,
                callDate: now,
                outcome: .connected,
                notes: "Moved to Prospects"
            )
            modelContext.insert(call)
            lead.callLogs.append(call)
        }
        lead.lastContactedAt = now
        if lead.status == .newUncalled || lead.status == .noAnswer || lead.status == .lost {
            lead.status = .contacted
        }
        if appState.selectedLeadID == lead.id {
            appState.selectedLeadID = nil
        }
        try? modelContext.save()
        appState.openProspect(lead)
        appState.showToast("\(lead.name) moved to Prospects.")
    }
}

struct LeadActivityLogSection: View {
    let lead: Lead

    private struct LogEntry: Identifiable {
        let id: String
        let date: Date
        let statusPosition: String
        let attemptBadge: String?
        let notes: String
        let color: Color
    }

    private var entries: [LogEntry] {
        var items: [LogEntry] = []

        var attemptCounter = 0
        let chronologicalCalls = lead.callLogs.sorted { $0.callDate < $1.callDate }
        for call in chronologicalCalls {
            let badgeText: String?
            if call.outcome == .noAnswer || call.outcome == .busy {
                attemptCounter += 1
                badgeText = "#\(attemptCounter)"
            } else {
                badgeText = nil
            }
            let cleanNotes: String = {
                if badgeText != nil && call.notes.hasPrefix("No Answer attempt #") {
                    return ""
                }
                return call.notes
            }()
            items.append(
                LogEntry(
                    id: "call-\(call.id.uuidString)",
                    date: call.callDate,
                    statusPosition: call.outcome.rawValue,
                    attemptBadge: badgeText,
                    notes: cleanNotes,
                    color: call.outcome.color
                )
            )
        }

        for fu in lead.followUps {
            items.append(
                LogEntry(
                    id: "fu-\(fu.id.uuidString)",
                    date: fu.createdAt,
                    statusPosition: "Scheduled (\(fu.status.rawValue))",
                    attemptBadge: nil,
                    notes: fu.notes,
                    color: fu.status.color
                )
            )
        }

        if lead.status == .lost {
            items.append(
                LogEntry(
                    id: "lost-\(lead.id.uuidString)",
                    date: lead.lostAt ?? lead.lastContactedAt ?? lead.createdAt,
                    statusPosition: "Lost",
                    attemptBadge: nil,
                    notes: lead.lostReason,
                    color: .red
                )
            )
        }

        items.append(
            LogEntry(
                id: "created-\(lead.id.uuidString)",
                date: lead.createdAt,
                statusPosition: "New Lead",
                attemptBadge: nil,
                notes: lead.leadSource.isEmpty ? "" : "Source: \(lead.leadSource)",
                color: .blue
            )
        )

        return items.sorted { $0.date > $1.date }
    }

    var body: some View {
        GroupBox("Log (\(entries.count))") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { idx, item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(DubaiCalendar.formatDateTime(item.date))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)

                            StatusPill(text: item.statusPosition, color: item.color)

                            if let attemptBadge = item.attemptBadge {
                                Text(attemptBadge)
                                    .font(.caption2.bold())
                                    .monospacedDigit()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.16), in: Capsule())
                                    .foregroundStyle(.orange)
                            }

                            Spacer()
                        }

                        if !item.notes.isEmpty {
                            Text(item.notes)
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                    }
                    if idx < entries.count - 1 {
                        Divider()
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct LeadLogHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    let lead: Lead

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lead.name)
                        .font(.headline)
                    HStack(spacing: 12) {
                        if !lead.nationality.isEmpty {
                            Text(lead.nationality)
                        }
                        Text(lead.phoneNumber)
                            .monospacedDigit()
                        if !lead.email.isEmpty {
                            Text(lead.email)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                LeadStatusBadge(status: lead.status)
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !lead.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        GroupBox("Notes") {
                            Text(lead.notes)
                                .font(.callout)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 2)
                        }
                    }

                    LeadActivityLogSection(lead: lead)
                }
                .padding()
            }
        }
        .frame(minWidth: 560, minHeight: 420)
    }
}
