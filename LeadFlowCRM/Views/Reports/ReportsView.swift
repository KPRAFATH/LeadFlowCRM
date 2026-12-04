import SwiftData
import SwiftUI

struct ReportsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(NotificationService.self) private var notificationService

    @Query(sort: \Lead.createdAt, order: .reverse) private var leads: [Lead]
    @Query(sort: \CallLog.callDate, order: .reverse) private var callLogs: [CallLog]
    @Query(sort: \Sale.saleDate, order: .reverse) private var sales: [Sale]
    @Query(sort: \Payment.paymentDate, order: .reverse) private var payments: [Payment]
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \Account.code) private var accounts: [Account]

    @State private var datePreset: DateRangePreset = .today
    @State private var customStartDate: Date = DubaiCalendar.startOfDay(for: Date())
    @State private var customEndDate: Date = DubaiCalendar.endOfDay(for: Date())
    @State private var exportError: String?
    @State private var allLeadsSearchText = ""
    @State private var leadToDelete: Lead?
    @State private var selectedLostRowID: UUID?
    @State private var selectedAllLeadID: UUID?
    @State private var logHistoryLead: Lead?

    private var effectiveRange: (start: Date, end: Date) {
        if datePreset == .custom {
            let s = min(customStartDate, customEndDate)
            let e = max(customStartDate, customEndDate)
            return (DubaiCalendar.startOfDay(for: s), DubaiCalendar.endOfDay(for: e))
        }
        if let presetRange = DubaiCalendar.range(for: datePreset) {
            return presetRange
        }
        // All time
        let earliest = min(
            callLogs.map(\.callDate).min() ?? Date(),
            min(sales.map(\.saleDate).min() ?? Date(), payments.map(\.paymentDate).min() ?? Date())
        )
        return (DubaiCalendar.startOfDay(for: earliest), DubaiCalendar.endOfDay(for: Date()))
    }

    private var callsReport: DailyCallsReportResult {
        ReportService.buildDailyCallsReport(
            calls: callLogs,
            from: effectiveRange.start,
            to: effectiveRange.end
        )
    }

    private var salesReport: DailySalesReportResult {
        ReportService.buildDailySalesReport(
            sales: sales,
            from: effectiveRange.start,
            to: effectiveRange.end
        )
    }

    private var paymentsReport: PaymentsReceivedReportResult {
        ReportService.buildPaymentsReceivedReport(
            payments: payments,
            from: effectiveRange.start,
            to: effectiveRange.end
        )
    }

    private var outstandingReport: OutstandingReportResult {
        ReportService.buildOutstandingReport(sales: sales)
    }

    private var lostReport: LostLeadsReportResult {
        ReportService.buildLostLeadsReport(leads: leads)
    }

    var body: some View {
        VStack(spacing: 0) {
            controlsBar
            Divider()

            VStack(alignment: .leading, spacing: 16) {
                if let exportError {
                    Text(exportError)
                        .foregroundStyle(.red)
                        .font(.callout)
                }

                switch appState.selectedReport {
                case .calls:
                    CallsView()
                        .frame(minHeight: 460)
                case .dailyCalls:
                    dailyCallsSection
                case .dailySales:
                    dailySalesSection
                case .paymentsReceived:
                    paymentsReceivedSection
                case .expenses:
                    expensesReportSection
                case .profitAndLoss:
                    profitAndLossSection
                case .trialBalance:
                    trialBalanceSection
                case .cashFlow:
                    cashFlowSection
                case .accountsReceivable:
                    accountsReceivableSection
                case .accountsPayable:
                    accountsPayableSection
                case .balanceSheet:
                    balanceSheetSection
                case .outstandingPayments:
                    outstandingSection
                case .lostLeads:
                    lostSection
                case .allLeads:
                    allLeadsSection
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .navigationTitle("Reports")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    exportCurrentReportCSV()
                } label: {
                    Label("Export CSV (Excel)", systemImage: "square.and.arrow.up")
                }
            }
        }
        .confirmationDialog(
            "Delete Lead?",
            isPresented: Binding(
                get: { leadToDelete != nil },
                set: { if !$0 { leadToDelete = nil } }
            ),
            presenting: leadToDelete
        ) { lead in
            Button("Delete \"\(lead.name)\"", role: .destructive) {
                deleteLead(lead)
            }
            Button("Cancel", role: .cancel) {
                leadToDelete = nil
            }
        } message: { lead in
            Text("Deleting \(lead.name) will permanently delete their call logs, follow-ups, sales, and payment records.")
        }
        .sheet(item: $logHistoryLead) { lead in
            LeadLogHistorySheet(lead: lead)
        }
        .onChange(of: selectedLostRowID) { _, newValue in
            guard let id = newValue else { return }
            if let row = lostReport.rows.first(where: { $0.id == id }),
               let lead = leads.first(where: { $0.id == row.leadID }) {
                logHistoryLead = lead
            }
            selectedLostRowID = nil
        }
        .onChange(of: selectedAllLeadID) { _, newValue in
            guard let id = newValue else { return }
            if let lead = leads.first(where: { $0.id == id }) {
                logHistoryLead = lead
            }
            selectedAllLeadID = nil
        }
    }

    private var controlsBar: some View {
        @Bindable var bindableAppState = appState

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("", selection: $bindableAppState.selectedReportCategory) {
                    ForEach(ReportCategory.allCases) { category in
                        Text(category.rawValue).tag(category)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)
                Spacer()
            }
            .onChange(of: appState.selectedReportCategory) { _, newCategory in
                if appState.selectedReport.category != newCategory,
                   let first = ReportType.reports(for: newCategory).first {
                    appState.selectedReport = first
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ReportType.reports(for: appState.selectedReportCategory)) { type in
                        Button {
                            bindableAppState.selectedReport = type
                        } label: {
                            Text(type.rawValue)
                                .font(.callout.weight(appState.selectedReport == type ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    appState.selectedReport == type
                                        ? AnyShapeStyle(Color.accentColor)
                                        : AnyShapeStyle(.background.secondary),
                                    in: Capsule()
                                )
                                .foregroundStyle(appState.selectedReport == type ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

            if appState.selectedReport != .calls
                && appState.selectedReport != .outstandingPayments
                && appState.selectedReport != .lostLeads
                && appState.selectedReport != .allLeads
                && appState.selectedReport != .accountsReceivable
                && appState.selectedReport != .accountsPayable
                && appState.selectedReport != .balanceSheet {
                HStack(spacing: 10) {
                    Text("Date Range")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Picker("", selection: $datePreset) {
                        ForEach(DateRangePreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 155)

                    if datePreset == .custom {
                        DatePicker("", selection: $customStartDate, displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.timeZone, DubaiCalendar.timeZone)
                        Text("to")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        DatePicker("", selection: $customEndDate, displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.timeZone, DubaiCalendar.timeZone)
                    }

                    Spacer(minLength: 12)

                    Text("\(DubaiCalendar.formatDate(effectiveRange.start)) – \(DubaiCalendar.formatDate(effectiveRange.end))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    // MARK: - Daily Calls

    private var dailyCallsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                spacing: 12
            ) {
                SummaryMetricCard(
                    title: "Total Calls",
                    value: "\(callsReport.totalCalls)",
                    icon: "phone.fill",
                    tint: .blue,
                    fillHeight: true
                )
                ForEach(CallOutcome.allCases) { outcome in
                    SummaryMetricCard(
                        title: outcome.rawValue,
                        value: "\(callsReport.outcomeCounts[outcome] ?? 0)",
                        icon: outcome.icon,
                        tint: outcome.color,
                        fillHeight: true
                    )
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Daily Breakdown") {
                if callsReport.dailyBreakdown.isEmpty {
                    emptyReportView("No calls logged in the selected date range.")
                } else {
                    Table(callsReport.dailyBreakdown) {
                        TableColumn("Date") { day in
                            Text(day.displayDate)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 110, ideal: 130)

                        TableColumn("Total") { Text("\($0.totalCalls)").monospacedDigit().bold() }
                            .width(min: 60, ideal: 75)
                        TableColumn("Connected") { Text("\($0.connectedCount)").monospacedDigit() }
                            .width(min: 75, ideal: 90)
                        TableColumn("No Answer") { Text("\($0.noAnswerCount)").monospacedDigit() }
                            .width(min: 75, ideal: 90)
                        TableColumn("Busy") { Text("\($0.busyCount)").monospacedDigit() }
                            .width(min: 55, ideal: 70)
                        TableColumn("Callback") { Text("\($0.callbackRequestedCount)").monospacedDigit() }
                            .width(min: 70, ideal: 85)
                        TableColumn("Not Int.") { Text("\($0.notInterestedCount)").monospacedDigit() }
                            .width(min: 65, ideal: 80)
                        TableColumn("Wrong #") { Text("\($0.wrongNumberCount)").monospacedDigit() }
                            .width(min: 65, ideal: 80)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Daily Sales

    private var dailySalesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                spacing: 12
            ) {
                SummaryMetricCard(
                    title: "Sales Count",
                    value: "\(salesReport.salesCount)",
                    subtitle: "Sales booked in selected range",
                    icon: "bag.fill",
                    tint: .blue,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Total Sales Value",
                    value: AEDCurrency.formatFils(salesReport.totalSaleValuePaise),
                    subtitle: "Contracted value (not cash collected)",
                    icon: "banknote",
                    tint: .green,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Payments Collected (Same Period)",
                    value: AEDCurrency.formatFils(paymentsReport.totalReceivedPaise),
                    subtitle: "\(paymentsReport.paymentCount) payment(s) by payment date",
                    icon: "banknote.fill",
                    tint: .teal,
                    fillHeight: true
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Daily Sales Breakdown") {
                if salesReport.dailyBreakdown.isEmpty {
                    emptyReportView("No sales recorded in the selected date range.")
                } else {
                    Table(salesReport.dailyBreakdown) {
                        TableColumn("Date") { day in
                            Text(day.displayDate)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 130, ideal: 180)

                        TableColumn("Number of Sales") { Text("\($0.salesCount)").monospacedDigit() }
                            .width(min: 110, ideal: 150)

                        TableColumn("Total Sale Value") {
                            Text(AEDCurrency.formatFils($0.totalSaleValuePaise))
                                .monospacedDigit()
                                .bold()
                        }
                        .width(min: 130, ideal: 180)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Payments Received

    private var paymentsReceivedSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                spacing: 12
            ) {
                SummaryMetricCard(
                    title: "Total Amount Collected",
                    value: AEDCurrency.formatFils(paymentsReport.totalReceivedPaise),
                    subtitle: "\(paymentsReport.paymentCount) payment(s) in range",
                    icon: "banknote.fill",
                    tint: .green,
                    fillHeight: true
                )
                ForEach(PaymentMethod.allCases) { method in
                    let amount = paymentsReport.methodTotalsPaise[method] ?? 0
                    SummaryMetricCard(
                        title: method.rawValue,
                        value: AEDCurrency.formatFils(amount),
                        subtitle: methodShareSubtitle(amount: amount, total: paymentsReport.totalReceivedPaise),
                        icon: method.icon,
                        tint: .teal,
                        fillHeight: true
                    )
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Payments Received") {
                if paymentsReport.rows.isEmpty {
                    emptyReportView("No payments received in the selected date range.")
                } else {
                    Table(paymentsReport.rows) {
                        TableColumn("Name") { row in
                            if let saleID = row.saleID {
                                Button(row.leadName) {
                                    appState.openSale(id: saleID)
                                }
                                .buttonStyle(.link)
                                .lineLimit(1)
                            } else {
                                Text(row.leadName)
                                    .lineLimit(1)
                            }
                        }
                        .width(min: 150, ideal: 240)

                        TableColumn("Date") { row in
                            Text(DubaiCalendar.formatDate(row.paymentDate))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 120, ideal: 165)

                        TableColumn("Payment Collected") { row in
                            Text(AEDCurrency.formatFils(row.amountPaise))
                                .monospacedDigit()
                                .bold()
                                .foregroundStyle(.green)
                                .lineLimit(1)
                        }
                        .width(min: 140, ideal: 190)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Outstanding & Overdue

    private var outstandingSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2),
                spacing: 12
            ) {
                SummaryMetricCard(
                    title: "Total Outstanding Balance",
                    value: AEDCurrency.formatFils(outstandingReport.totalOutstandingPaise),
                    subtitle: "\(outstandingReport.unpaidCount) open sale(s)",
                    icon: "hourglass",
                    tint: .orange,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Total Overdue Amount",
                    value: AEDCurrency.formatFils(outstandingReport.totalOverduePaise),
                    subtitle: "\(outstandingReport.overdueCount) overdue sale(s)",
                    icon: "exclamationmark.triangle.fill",
                    tint: outstandingReport.totalOverduePaise > 0 ? .red : .green,
                    fillHeight: true
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Open & Overdue Sales") {
                if outstandingReport.rows.isEmpty {
                    emptyReportView("All sales are fully paid!")
                } else {
                    Table(outstandingReport.rows) {
                        TableColumn("Lead") { row in
                            Button(row.leadName) {
                                appState.openSale(id: row.saleID)
                            }
                            .buttonStyle(.link)
                            .lineLimit(1)
                        }
                        .width(min: 120, ideal: 160)

                        TableColumn("Sale Date") { row in
                            Text(DubaiCalendar.formatDate(row.saleDate))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 95, ideal: 110)

                        TableColumn("Total") { row in
                            Text(AEDCurrency.formatFils(row.totalAmountPaise))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 85, ideal: 105)

                        TableColumn("Paid") { row in
                            Text(AEDCurrency.formatFils(row.totalPaidPaise))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 85, ideal: 105)

                        TableColumn("Remaining") { row in
                            Text(AEDCurrency.formatFils(row.remainingBalancePaise))
                                .monospacedDigit()
                                .bold()
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                        }
                        .width(min: 90, ideal: 110)

                        TableColumn("Overdue") { row in
                            Text(AEDCurrency.formatFils(row.overdueAmountPaise))
                                .monospacedDigit()
                                .foregroundStyle(row.isOverdue ? .red : .secondary)
                                .lineLimit(1)
                        }
                        .width(min: 85, ideal: 105)

                        TableColumn("Next Due") { row in
                            Text(row.nextDueDate.map(DubaiCalendar.formatDate) ?? "—")
                                .monospacedDigit()
                                .foregroundStyle(row.isOverdue ? .red : .secondary)
                                .lineLimit(1)
                        }
                        .width(min: 95, ideal: 110)

                        TableColumn("Status") { row in
                            PaymentStatusBadge(status: row.paymentStatus, isOverdue: row.isOverdue)
                        }
                        .width(min: 130, ideal: 155)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Lost Leads

    private var lostSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                spacing: 12
            ) {
                SummaryMetricCard(
                    title: "Total Lost",
                    value: "\(lostReport.totalLostCount)",
                    subtitle: "Wrong number & lost leads",
                    icon: "xmark.circle.fill",
                    tint: .red,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Wrong Number",
                    value: "\(lostReport.wrongNumberCount)",
                    subtitle: "Marked wrong number",
                    icon: "phone.badge.minus",
                    tint: .orange,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Not Interested",
                    value: "\(lostReport.notInterestedCount)",
                    subtitle: "Declined / not interested",
                    icon: "hand.raised",
                    tint: .secondary,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Other Lost",
                    value: "\(lostReport.otherCount)",
                    subtitle: "Other reasons",
                    icon: "questionmark.circle",
                    tint: .indigo,
                    fillHeight: true
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Lost Leads") {
                if lostReport.rows.isEmpty {
                    emptyReportView("No lost or wrong-number leads recorded.")
                } else {
                    Table(lostReport.rows, selection: $selectedLostRowID) {
                        TableColumn("Name") { row in
                            Text(row.name)
                                .fontWeight(.medium)
                                .lineLimit(1)
                        }
                        .width(min: 120, ideal: 155)

                        TableColumn("Nationality") { row in
                            let nat = leads.first(where: { $0.id == row.leadID })?.nationality ?? ""
                            Text(nat.isEmpty ? "—" : nat)
                                .foregroundStyle(nat.isEmpty ? .tertiary : .primary)
                                .lineLimit(1)
                        }
                        .width(min: 85, ideal: 110)

                        TableColumn("Phone") { row in
                            Text(row.phoneNumber)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 105, ideal: 130)

                        TableColumn("Email") { row in
                            let mail = leads.first(where: { $0.id == row.leadID })?.email ?? ""
                            Text(mail.isEmpty ? "—" : mail)
                                .foregroundStyle(mail.isEmpty ? .tertiary : .primary)
                                .lineLimit(1)
                        }
                        .width(min: 120, ideal: 155)

                        TableColumn("Mentioned Reason") { row in
                            StatusPill(
                                text: row.reason,
                                color: row.reason.lowercased().contains("wrong") ? .orange : .red
                            )
                        }
                        .width(min: 140, ideal: 185)

                        TableColumn("Date") { row in
                            Text(DubaiCalendar.formatDateTime(row.lostDate))
                                .monospacedDigit()
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .width(min: 130, ideal: 155)

                        TableColumn("Action") { row in
                            Button("Restore") {
                                restoreLead(id: row.leadID)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .width(85)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var filteredAllLeads: [Lead] {
        let query = allLeadsSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return leads }
        return leads.filter { lead in
            SearchableLeadPicker.matches(lead, query: query)
                || lead.status.rawValue.localizedCaseInsensitiveContains(query)
                || leadStageLabel(lead).localizedCaseInsensitiveContains(query)
        }
    }

    private func leadStageLabel(_ lead: Lead) -> String {
        if lead.isClient { return "Customer" }
        if lead.isProspect { return "Prospect" }
        if lead.status == .lost { return "Lost" }
        if lead.isScheduledNextTime { return "Schedule Next Time" }
        if lead.isNoAnswerLead { return "No Answer" }
        return "New Lead"
    }

    private var allLeadsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                spacing: 12
            ) {
                SummaryMetricCard(
                    title: "Total Leads",
                    value: "\(leads.count)",
                    subtitle: "All records",
                    icon: "person.3.fill",
                    tint: .blue,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Leads Pool",
                    value: "\(leads.filter(\.isInLeadsPool).count)",
                    subtitle: "New, Scheduled & No Answer",
                    icon: "tray.full.fill",
                    tint: .orange,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Prospects",
                    value: "\(leads.filter(\.isProspect).count)",
                    subtitle: "Connected leads",
                    icon: "person.badge.clock.fill",
                    tint: .purple,
                    fillHeight: true
                )
                SummaryMetricCard(
                    title: "Customers",
                    value: "\(leads.filter(\.isClient).count)",
                    subtitle: "Converted to sales",
                    icon: "checkmark.seal.fill",
                    tint: .green,
                    fillHeight: true
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search name, phone, education, source, or status", text: $allLeadsSearchText)
                    .textFieldStyle(.plain)
                if !allLeadsSearchText.isEmpty {
                    Button {
                        allLeadsSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))

            GroupBox("All Leads (\(filteredAllLeads.count))") {
                if filteredAllLeads.isEmpty {
                    emptyReportView(
                        leads.isEmpty
                            ? "No leads in the database."
                            : "No leads match \"\(allLeadsSearchText)\"."
                    )
                } else {
                    Table(filteredAllLeads, selection: $selectedAllLeadID) {
                        TableColumn("Name") { lead in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lead.name)
                                    .fontWeight(.medium)
                                if !lead.company.isEmpty {
                                    Text(lead.company)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .width(min: 120, ideal: 155)

                        TableColumn("Nationality") { lead in
                            Text(lead.nationality.isEmpty ? "—" : lead.nationality)
                                .foregroundStyle(lead.nationality.isEmpty ? .tertiary : .primary)
                                .lineLimit(1)
                        }
                        .width(min: 85, ideal: 110)

                        TableColumn("Phone") { lead in
                            Text(lead.phoneNumber)
                                .monospacedDigit()
                        }
                        .width(min: 105, ideal: 125)

                        TableColumn("Email") { lead in
                            Text(lead.email.isEmpty ? "—" : lead.email)
                                .foregroundStyle(lead.email.isEmpty ? .tertiary : .primary)
                                .lineLimit(1)
                        }
                        .width(min: 120, ideal: 155)

                        TableColumn("Section") { lead in
                            Text(leadStageLabel(lead))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .width(min: 100, ideal: 120)

                        TableColumn("Status") { lead in
                            StatusPill(
                                text: lead.status.rawValue,
                                color: lead.status.color,
                                icon: lead.status.icon
                            )
                        }
                        .width(min: 110, ideal: 125)

                        TableColumn("Created") { lead in
                            Text(DubaiCalendar.formatDate(lead.createdAt))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .width(min: 100, ideal: 115)

                        TableColumn("Actions") { lead in
                            HStack(spacing: 6) {
                                Button("Edit") {
                                    appState.activeSheet = .editLead(lead)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Delete", role: .destructive) {
                                    leadToDelete = lead
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .width(min: 125, ideal: 135)
                    }
                    .frame(maxWidth: .infinity, minHeight: 260, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func deleteLead(_ lead: Lead) {
        for fu in lead.followUps {
            notificationService.cancelFollowUpNotification(identifier: fu.notificationIdentifier)
        }
        for sale in lead.sales {
            notificationService.cancelSalePaymentNotifications(for: sale)
        }
        if appState.selectedLeadID == lead.id {
            appState.selectedLeadID = nil
        }
        if appState.selectedProspectID == lead.id {
            appState.selectedProspectID = nil
        }
        if appState.selectedClientID == lead.id {
            appState.selectedClientID = nil
        }
        modelContext.delete(lead)
        try? modelContext.save()
        appState.showToast("Lead deleted.")
        leadToDelete = nil
    }

    private var filteredExpenses: [Expense] {
        expenses.filter { $0.date >= effectiveRange.start && $0.date <= effectiveRange.end }
    }

    private var rangeSalesTotalFils: Int64 {
        sales.filter { $0.saleDate >= effectiveRange.start && $0.saleDate <= effectiveRange.end }
            .reduce(0) { $0 + $1.totalAmountPaise }
    }

    private var rangePaymentsTotalFils: Int64 {
        payments.filter { $0.paymentDate >= effectiveRange.start && $0.paymentDate <= effectiveRange.end }
            .reduce(0) { $0 + $1.amountPaise }
    }

    private var rangeExpensesTotalFils: Int64 {
        filteredExpenses.reduce(0) { $0 + $1.amountFils }
    }

    private var rangeExpensePaidTotalFils: Int64 {
        filteredExpenses.reduce(0) { $0 + $1.paidAmountFils }
    }

    private var arSales: [Sale] {
        sales.filter { $0.remainingBalancePaise > 0 }.sorted { $0.saleDate < $1.saleDate }
    }

    private var apExpenses: [Expense] {
        expenses.filter { $0.balanceFils > 0 }.sorted { $0.date < $1.date }
    }

    private var totalARFils: Int64 {
        arSales.reduce(0) { $0 + $1.remainingBalancePaise }
    }

    private var totalAPFils: Int64 {
        apExpenses.reduce(0) { $0 + $1.balanceFils }
    }

    private var cashAndBankFils: Int64 {
        let openingCash = accounts
            .filter { $0.code == "1000" || $0.code == "1010" }
            .reduce(0) { $0 + $1.openingBalanceFils }
        let totalIn = payments.reduce(0) { $0 + $1.amountPaise }
        let totalOut = expenses.reduce(0) { $0 + $1.paidAmountFils }
        return openingCash + totalIn - totalOut
    }

    private struct TrialBalanceRow: Identifiable {
        let id: String
        let code: String
        let name: String
        let type: AccountType
        let debitFils: Int64
        let creditFils: Int64
    }

    private var trialBalanceRows: [TrialBalanceRow] {
        let totalSalesAll = sales.reduce(0) { $0 + $1.totalAmountPaise }
        let cashPaymentsIn = payments.filter { $0.method == .cash }.reduce(0) { $0 + $1.amountPaise }
        let bankPaymentsIn = payments.filter { $0.method != .cash }.reduce(0) { $0 + $1.amountPaise }
        let cashExpensesOut = expenses.filter { $0.paymentMethod == .cash }.reduce(0) { $0 + $1.paidAmountFils }
        let bankExpensesOut = expenses.filter { $0.paymentMethod != .cash }.reduce(0) { $0 + $1.paidAmountFils }

        var rows: [TrialBalanceRow] = []
        for acc in accounts {
            let balance: Int64
            switch acc.code {
            case "1000":
                balance = acc.openingBalanceFils + cashPaymentsIn - cashExpensesOut
            case "1010":
                balance = acc.openingBalanceFils + bankPaymentsIn - bankExpensesOut
            case "1200":
                balance = acc.openingBalanceFils + totalARFils
            case "2000":
                balance = acc.openingBalanceFils + totalAPFils
            case "4000":
                balance = acc.openingBalanceFils + totalSalesAll
            default:
                if acc.type == .expense {
                    let expSum = expenses.filter { $0.accountCode == acc.code }.reduce(0) { $0 + $1.amountFils }
                    balance = acc.openingBalanceFils + expSum
                } else {
                    balance = acc.openingBalanceFils
                }
            }

            let debit: Int64
            let credit: Int64
            if acc.type.isDebitNormal {
                debit = balance >= 0 ? balance : 0
                credit = balance < 0 ? -balance : 0
            } else {
                credit = balance >= 0 ? balance : 0
                debit = balance < 0 ? -balance : 0
            }
            if debit != 0 || credit != 0 {
                rows.append(TrialBalanceRow(id: acc.code, code: acc.code, name: acc.name, type: acc.type, debitFils: debit, creditFils: credit))
            }
        }
        let knownCodes = Set(accounts.map(\.code))
        let unmappedExpenses = expenses.filter { !knownCodes.contains($0.accountCode) }.reduce(0) { $0 + $1.amountFils }
        if unmappedExpenses > 0 {
            rows.append(TrialBalanceRow(id: "unmapped", code: "5999", name: "Unmapped Expenses", type: .expense, debitFils: unmappedExpenses, creditFils: 0))
        }
        return rows
    }

    private var expensesReportSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                SummaryMetricCard(title: "Total Expenses", value: AEDCurrency.formatFils(rangeExpensesTotalFils), icon: "creditcard.fill", tint: .red, fillHeight: true)
                SummaryMetricCard(title: "Paid", value: AEDCurrency.formatFils(rangeExpensePaidTotalFils), icon: "checkmark.circle.fill", tint: .green, fillHeight: true)
                SummaryMetricCard(title: "Unpaid (AP)", value: AEDCurrency.formatFils(rangeExpensesTotalFils - rangeExpensePaidTotalFils), icon: "clock.fill", tint: .orange, fillHeight: true)
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Expenses in Range (\(filteredExpenses.count))") {
                if filteredExpenses.isEmpty {
                    emptyReportView("No expenses recorded in this date range.")
                } else {
                    Table(filteredExpenses) {
                        TableColumn("Date") { exp in Text(DubaiCalendar.formatDate(exp.date)).monospacedDigit().font(.caption) }.width(100)
                        TableColumn("Category") { exp in Text(exp.category).fontWeight(.medium) }.width(min: 140, ideal: 170)
                        TableColumn("Vendor") { exp in Text(exp.vendor.isEmpty ? "—" : exp.vendor) }.width(min: 110, ideal: 140)
                        TableColumn("Amount") { exp in Text(AEDCurrency.formatFils(exp.amountFils)).monospacedDigit() }.width(105)
                        TableColumn("Paid") { exp in Text(AEDCurrency.formatFils(exp.paidAmountFils)).monospacedDigit().foregroundStyle(.green) }.width(100)
                        TableColumn("Balance") { exp in Text(AEDCurrency.formatFils(exp.balanceFils)).monospacedDigit().foregroundStyle(exp.balanceFils > 0 ? .orange : .secondary) }.width(100)
                    }
                    .frame(maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
                }
            }
        }
    }

    private var profitAndLossSection: some View {
        let netProfit = rangeSalesTotalFils - rangeExpensesTotalFils
        let groupedExpenses = Dictionary(grouping: filteredExpenses, by: \.category)
            .map { (category: $0.key, total: $0.value.reduce(0) { $0 + $1.amountFils }) }
            .sorted { $0.total > $1.total }

        return VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                SummaryMetricCard(title: "Revenue (Sales)", value: AEDCurrency.formatFils(rangeSalesTotalFils), icon: "arrow.up.right.circle.fill", tint: .blue, fillHeight: true)
                SummaryMetricCard(title: "Total Expenses", value: AEDCurrency.formatFils(rangeExpensesTotalFils), icon: "arrow.down.right.circle.fill", tint: .red, fillHeight: true)
                SummaryMetricCard(title: "Net Profit / (Loss)", value: AEDCurrency.formatFils(netProfit), icon: "chart.line.uptrend.xyaxis", tint: netProfit >= 0 ? .green : .red, fillHeight: true)
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Profit & Loss Statement") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Operating Revenue (Sales & Services)").fontWeight(.semibold)
                        Spacer()
                        Text(AEDCurrency.formatFils(rangeSalesTotalFils)).monospacedDigit().fontWeight(.semibold)
                    }
                    Divider()
                    Text("Operating Expenses").font(.subheadline.bold()).foregroundStyle(.secondary)
                    if groupedExpenses.isEmpty {
                        Text("No expenses recorded in this period.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(groupedExpenses, id: \.category) { item in
                            HStack {
                                Text(item.category)
                                Spacer()
                                Text(AEDCurrency.formatFils(item.total)).monospacedDigit()
                            }
                            .font(.callout)
                        }
                    }
                    Divider()
                    HStack {
                        Text("Total Expenses").fontWeight(.semibold)
                        Spacer()
                        Text(AEDCurrency.formatFils(rangeExpensesTotalFils)).monospacedDigit().fontWeight(.semibold).foregroundStyle(.red)
                    }
                    Divider()
                    HStack {
                        Text("Net Profit / (Loss)").font(.headline)
                        Spacer()
                        Text(AEDCurrency.formatFils(netProfit))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(netProfit >= 0 ? .green : .red)
                    }
                }
                .padding(8)
            }
        }
    }

    private var trialBalanceSection: some View {
        let totalDebit = trialBalanceRows.reduce(0) { $0 + $1.debitFils }
        let totalCredit = trialBalanceRows.reduce(0) { $0 + $1.creditFils }

        return VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                SummaryMetricCard(title: "Total Debits", value: AEDCurrency.formatFils(totalDebit), icon: "plus.circle.fill", tint: .blue, fillHeight: true)
                SummaryMetricCard(title: "Total Credits", value: AEDCurrency.formatFils(totalCredit), icon: "minus.circle.fill", tint: .purple, fillHeight: true)
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Trial Balance") {
                if trialBalanceRows.isEmpty {
                    emptyReportView("No account balances recorded yet.")
                } else {
                    Table(trialBalanceRows) {
                        TableColumn("Code") { row in Text(row.code).font(.body.monospaced()) }.width(75)
                        TableColumn("Account") { row in Text(row.name).fontWeight(.medium) }.width(min: 180, ideal: 240)
                        TableColumn("Type") { row in Text(row.type.rawValue).foregroundStyle(.secondary) }.width(100)
                        TableColumn("Debit") { row in Text(row.debitFils > 0 ? AEDCurrency.formatFils(row.debitFils) : "—").monospacedDigit() }.width(125)
                        TableColumn("Credit") { row in Text(row.creditFils > 0 ? AEDCurrency.formatFils(row.creditFils) : "—").monospacedDigit() }.width(125)
                    }
                    .frame(maxWidth: .infinity, minHeight: 260, maxHeight: .infinity)
                }
            }
        }
    }

    private var cashFlowSection: some View {
        let netCashFlow = rangePaymentsTotalFils - rangeExpensePaidTotalFils

        return VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                SummaryMetricCard(title: "Cash Inflow", value: AEDCurrency.formatFils(rangePaymentsTotalFils), icon: "arrow.down.left.circle.fill", tint: .green, fillHeight: true)
                SummaryMetricCard(title: "Cash Outflow", value: AEDCurrency.formatFils(rangeExpensePaidTotalFils), icon: "arrow.up.right.circle.fill", tint: .red, fillHeight: true)
                SummaryMetricCard(title: "Net Cash Flow", value: AEDCurrency.formatFils(netCashFlow), icon: "banknote.fill", tint: netCashFlow >= 0 ? .blue : .orange, fillHeight: true)
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Cash Flow Statement") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Operating Cash Inflows (Customer Payments Received)")
                        Spacer()
                        Text(AEDCurrency.formatFils(rangePaymentsTotalFils)).monospacedDigit().foregroundStyle(.green)
                    }
                    HStack {
                        Text("Operating Cash Outflows (Expenses Paid)")
                        Spacer()
                        Text("(\(AEDCurrency.formatFils(rangeExpensePaidTotalFils)))").monospacedDigit().foregroundStyle(.red)
                    }
                    Divider()
                    HStack {
                        Text("Net Cash Flow for Period").fontWeight(.semibold)
                        Spacer()
                        Text(AEDCurrency.formatFils(netCashFlow)).monospacedDigit().fontWeight(.semibold).foregroundStyle(netCashFlow >= 0 ? .green : .red)
                    }
                    Divider()
                    HStack {
                        Text("Current Cash & Bank Balance").font(.headline)
                        Spacer()
                        Text(AEDCurrency.formatFils(cashAndBankFils)).font(.headline.monospacedDigit())
                    }
                }
                .padding(8)
            }
        }
    }

    private var accountsReceivableSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            SummaryMetricCard(title: "Total Accounts Receivable (AR)", value: AEDCurrency.formatFils(totalARFils), subtitle: "\(arSales.count) open customer balances", icon: "doc.text.magnifyingglass", tint: .orange)

            GroupBox("Accounts Receivable (AR)") {
                if arSales.isEmpty {
                    emptyReportView("No open Accounts Receivable balances.")
                } else {
                    Table(arSales) {
                        TableColumn("Invoice") { sale in Text(InvoiceGeneratorService.resolvedInvoiceNumber(for: sale)).monospacedDigit() }.width(110)
                        TableColumn("Customer") { sale in Text(sale.lead?.name ?? "Unknown").fontWeight(.medium) }.width(min: 140, ideal: 180)
                        TableColumn("Date") { sale in Text(DubaiCalendar.formatDate(sale.saleDate)).monospacedDigit().font(.caption) }.width(100)
                        TableColumn("Total") { sale in Text(AEDCurrency.formatFils(sale.totalAmountPaise)).monospacedDigit() }.width(105)
                        TableColumn("Paid") { sale in Text(AEDCurrency.formatFils(sale.totalPaidPaise)).monospacedDigit().foregroundStyle(.green) }.width(100)
                        TableColumn("Receivable (AR)") { sale in Text(AEDCurrency.formatFils(sale.remainingBalancePaise)).monospacedDigit().foregroundStyle(.orange) }.width(115)
                    }
                    .frame(maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
                }
            }
        }
    }

    private var accountsPayableSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            SummaryMetricCard(title: "Total Accounts Payable (AP)", value: AEDCurrency.formatFils(totalAPFils), subtitle: "\(apExpenses.count) unpaid vendor bills", icon: "tray.and.arrow.up.fill", tint: .red)

            GroupBox("Accounts Payable (AP)") {
                if apExpenses.isEmpty {
                    emptyReportView("No unpaid Accounts Payable balances.")
                } else {
                    Table(apExpenses) {
                        TableColumn("Date") { exp in Text(DubaiCalendar.formatDate(exp.date)).monospacedDigit().font(.caption) }.width(100)
                        TableColumn("Vendor") { exp in Text(exp.vendor.isEmpty ? "—" : exp.vendor).fontWeight(.medium) }.width(min: 130, ideal: 165)
                        TableColumn("Category") { exp in Text(exp.category) }.width(min: 130, ideal: 165)
                        TableColumn("Total") { exp in Text(AEDCurrency.formatFils(exp.amountFils)).monospacedDigit() }.width(105)
                        TableColumn("Paid") { exp in Text(AEDCurrency.formatFils(exp.paidAmountFils)).monospacedDigit().foregroundStyle(.green) }.width(100)
                        TableColumn("Payable (AP)") { exp in Text(AEDCurrency.formatFils(exp.balanceFils)).monospacedDigit().foregroundStyle(.red) }.width(115)
                    }
                    .frame(maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
                }
            }
        }
    }

    private var balanceSheetSection: some View {
        let totalAssets = cashAndBankFils + totalARFils
        let totalLiabilities = totalAPFils
        let equity = totalAssets - totalLiabilities

        return VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                SummaryMetricCard(title: "Total Assets", value: AEDCurrency.formatFils(totalAssets), icon: "building.columns.fill", tint: .blue, fillHeight: true)
                SummaryMetricCard(title: "Total Liabilities", value: AEDCurrency.formatFils(totalLiabilities), icon: "exclamationmark.circle.fill", tint: .orange, fillHeight: true)
                SummaryMetricCard(title: "Total Equity", value: AEDCurrency.formatFils(equity), icon: "checkmark.seal.fill", tint: .green, fillHeight: true)
            }
            .fixedSize(horizontal: false, vertical: true)

            GroupBox("Balance Sheet") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Assets").font(.subheadline.bold()).foregroundStyle(.secondary)
                    HStack {
                        Text("Cash & Bank Balances")
                        Spacer()
                        Text(AEDCurrency.formatFils(cashAndBankFils)).monospacedDigit()
                    }
                    HStack {
                        Text("Accounts Receivable (AR)")
                        Spacer()
                        Text(AEDCurrency.formatFils(totalARFils)).monospacedDigit()
                    }
                    HStack {
                        Text("Total Assets").fontWeight(.semibold)
                        Spacer()
                        Text(AEDCurrency.formatFils(totalAssets)).monospacedDigit().fontWeight(.semibold)
                    }
                    Divider()
                    Text("Liabilities").font(.subheadline.bold()).foregroundStyle(.secondary)
                    HStack {
                        Text("Accounts Payable (AP)")
                        Spacer()
                        Text(AEDCurrency.formatFils(totalLiabilities)).monospacedDigit()
                    }
                    HStack {
                        Text("Total Liabilities").fontWeight(.semibold)
                        Spacer()
                        Text(AEDCurrency.formatFils(totalLiabilities)).monospacedDigit().fontWeight(.semibold)
                    }
                    Divider()
                    Text("Equity").font(.subheadline.bold()).foregroundStyle(.secondary)
                    HStack {
                        Text("Owner's Equity & Retained Earnings").fontWeight(.semibold)
                        Spacer()
                        Text(AEDCurrency.formatFils(equity)).monospacedDigit().fontWeight(.semibold).foregroundStyle(.green)
                    }
                }
                .padding(8)
            }
        }
    }

    private func restoreLead(id: UUID) {
        guard let lead = leads.first(where: { $0.id == id }) else { return }
        lead.status = .newUncalled
        lead.lostReason = ""
        lead.lostAt = nil
        try? modelContext.save()
        appState.showToast("Restored \(lead.name).")
    }

    private func methodShareSubtitle(amount: Int64, total: Int64) -> String {
        guard total > 0 else { return "0% of total" }
        let percent = Int((Double(amount) / Double(total) * 100.0).rounded())
        return "\(percent)% of total"
    }

    private func emptyReportView(_ message: String) -> some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
    }

    private func exportCurrentReportCSV() {
        exportError = nil
        let dateStamp = DubaiCalendar.dayKey(for: Date())
        let csvContent: String
        let fileName: String

        switch appState.selectedReport {
        case .calls:
            let rows = callLogs.map { call in
                [
                    DubaiCalendar.formatDateTime(call.callDate),
                    call.lead?.name ?? "Unknown",
                    call.lead?.phoneNumber ?? "",
                    call.outcome.rawValue,
                    call.notes
                ]
            }
            csvContent = CSVParser.encodeCSV(
                headers: ["Date", "Lead", "Phone", "Outcome", "Notes"],
                rows: rows
            )
            fileName = "LeadFlow-Calls-\(dateStamp).csv"
        case .dailyCalls:
            csvContent = ReportService.exportDailyCallsCSV(result: callsReport)
            fileName = "LeadFlow-Daily-Calls-\(dateStamp).csv"
        case .dailySales:
            csvContent = ReportService.exportDailySalesCSV(
                sales: sales,
                from: effectiveRange.start,
                to: effectiveRange.end
            )
            fileName = "LeadFlow-Daily-Sales-\(dateStamp).csv"
        case .paymentsReceived:
            csvContent = ReportService.exportPaymentsReceivedCSV(
                payments: payments,
                from: effectiveRange.start,
                to: effectiveRange.end
            )
            fileName = "LeadFlow-Payments-Received-\(dateStamp).csv"
        case .expenses:
            let rows = filteredExpenses.map { exp in
                [
                    DubaiCalendar.formatDate(exp.date),
                    exp.accountCode,
                    exp.category,
                    exp.vendor,
                    exp.descriptionText,
                    AEDCurrency.formatPlainAmount(exp.amountFils),
                    AEDCurrency.formatPlainAmount(exp.paidAmountFils),
                    AEDCurrency.formatPlainAmount(exp.balanceFils)
                ]
            }
            csvContent = CSVParser.encodeCSV(
                headers: ["Date", "Account Code", "Category", "Vendor", "Description", "Amount", "Paid", "Balance"],
                rows: rows
            )
            fileName = "LeadFlow-Expenses-\(dateStamp).csv"
        case .profitAndLoss:
            let rows = [
                ["Revenue (Sales)", AEDCurrency.formatPlainAmount(rangeSalesTotalFils)],
                ["Total Expenses", AEDCurrency.formatPlainAmount(rangeExpensesTotalFils)],
                ["Net Profit / (Loss)", AEDCurrency.formatPlainAmount(rangeSalesTotalFils - rangeExpensesTotalFils)]
            ]
            csvContent = CSVParser.encodeCSV(headers: ["Line Item", "Amount (AED)"], rows: rows)
            fileName = "LeadFlow-Profit-And-Loss-\(dateStamp).csv"
        case .trialBalance:
            let rows = trialBalanceRows.map { row in
                [
                    row.code,
                    row.name,
                    row.type.rawValue,
                    AEDCurrency.formatPlainAmount(row.debitFils),
                    AEDCurrency.formatPlainAmount(row.creditFils)
                ]
            }
            csvContent = CSVParser.encodeCSV(headers: ["Code", "Account", "Type", "Debit (AED)", "Credit (AED)"], rows: rows)
            fileName = "LeadFlow-Trial-Balance-\(dateStamp).csv"
        case .cashFlow:
            let rows = [
                ["Cash Inflow (Customer Payments)", AEDCurrency.formatPlainAmount(rangePaymentsTotalFils)],
                ["Cash Outflow (Expense Payments)", AEDCurrency.formatPlainAmount(rangeExpensePaidTotalFils)],
                ["Net Cash Flow", AEDCurrency.formatPlainAmount(rangePaymentsTotalFils - rangeExpensePaidTotalFils)]
            ]
            csvContent = CSVParser.encodeCSV(headers: ["Cash Flow Item", "Amount (AED)"], rows: rows)
            fileName = "LeadFlow-Cash-Flow-\(dateStamp).csv"
        case .accountsReceivable:
            let rows = arSales.map { sale in
                [
                    InvoiceGeneratorService.resolvedInvoiceNumber(for: sale),
                    sale.lead?.name ?? "Unknown",
                    DubaiCalendar.formatDate(sale.saleDate),
                    AEDCurrency.formatPlainAmount(sale.totalAmountPaise),
                    AEDCurrency.formatPlainAmount(sale.totalPaidPaise),
                    AEDCurrency.formatPlainAmount(sale.remainingBalancePaise)
                ]
            }
            csvContent = CSVParser.encodeCSV(headers: ["Invoice", "Customer", "Date", "Total", "Paid", "Balance (AR)"], rows: rows)
            fileName = "LeadFlow-AR-\(dateStamp).csv"
        case .accountsPayable:
            let rows = apExpenses.map { exp in
                [
                    DubaiCalendar.formatDate(exp.date),
                    exp.vendor,
                    exp.category,
                    AEDCurrency.formatPlainAmount(exp.amountFils),
                    AEDCurrency.formatPlainAmount(exp.paidAmountFils),
                    AEDCurrency.formatPlainAmount(exp.balanceFils)
                ]
            }
            csvContent = CSVParser.encodeCSV(headers: ["Date", "Vendor", "Category", "Total", "Paid", "Balance (AP)"], rows: rows)
            fileName = "LeadFlow-AP-\(dateStamp).csv"
        case .balanceSheet:
            let rows = [
                ["Assets — Cash & Bank", AEDCurrency.formatPlainAmount(cashAndBankFils)],
                ["Assets — Accounts Receivable (AR)", AEDCurrency.formatPlainAmount(totalARFils)],
                ["Total Assets", AEDCurrency.formatPlainAmount(cashAndBankFils + totalARFils)],
                ["Liabilities — Accounts Payable (AP)", AEDCurrency.formatPlainAmount(totalAPFils)],
                ["Equity & Retained Earnings", AEDCurrency.formatPlainAmount(cashAndBankFils + totalARFils - totalAPFils)]
            ]
            csvContent = CSVParser.encodeCSV(headers: ["Balance Sheet Item", "Amount (AED)"], rows: rows)
            fileName = "LeadFlow-Balance-Sheet-\(dateStamp).csv"
        case .outstandingPayments:
            csvContent = ReportService.exportOutstandingCSV(result: outstandingReport)
            fileName = "LeadFlow-Outstanding-Payments-\(dateStamp).csv"
        case .lostLeads:
            csvContent = ReportService.exportLostLeadsCSV(result: lostReport)
            fileName = "LeadFlow-Lost-Leads-\(dateStamp).csv"
        case .allLeads:
            let rows = filteredAllLeads.map { lead in
                [
                    lead.name,
                    lead.phoneNumber,
                    lead.company,
                    lead.leadSource,
                    leadStageLabel(lead),
                    lead.status.rawValue,
                    DubaiCalendar.formatDate(lead.createdAt)
                ]
            }
            csvContent = CSVParser.encodeCSV(
                headers: ["Name", "Phone", "Education", "Source", "Section", "Status", "Created"],
                rows: rows
            )
            fileName = "LeadFlow-All-Leads-\(dateStamp).csv"
        }

        do {
            if let savedURL = try MacFilePicker.saveCSVFile(defaultFileName: fileName, content: csvContent) {
                appState.showToast("Exported report to \(savedURL.lastPathComponent).")
            }
        } catch {
            exportError = "Failed to export CSV: \(error.localizedDescription)"
        }
    }
}
