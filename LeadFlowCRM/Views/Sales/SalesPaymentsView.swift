import AppKit
import PDFKit
import SwiftData
import SwiftUI

struct SalesPaymentsView: View {
    var fixedSection: InvoicePaymentSection? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    @Query(sort: \Sale.saleDate, order: .reverse) private var sales: [Sale]

    @State private var saleToDelete: Sale?
    @State private var isEditingSelectedInvoice = false
    @State private var editInvoiceNumber = ""
    @State private var editDescription = ""
    @State private var exportError: String?

    private var activeSection: InvoicePaymentSection {
        fixedSection ?? appState.invoicePaymentSection
    }

    private var now: Date { Date() }

    private var generatedInvoiceSales: [Sale] {
        sales.filter(\.invoiceGenerated)
    }

    private var filteredPaymentsSales: [Sale] {
        filterSales(sales, query: appState.saleSearchText, filterOption: appState.saleFilterSelection)
    }

    private var filteredInvoicesSales: [Sale] {
        filterSales(generatedInvoiceSales, query: appState.invoicesSearchText, filterOption: appState.invoicesFilterSelection)
    }

    private var selectedSale: Sale? {
        guard let id = appState.selectedSaleID else { return nil }
        return sales.first { $0.id == id }
    }

    private var selectedInvoiceSale: Sale? {
        guard let id = appState.selectedInvoiceSaleID else { return nil }
        return generatedInvoiceSales.first { $0.id == id }
    }

    private var totalSalesPaise: Int64 {
        sales.reduce(0) { $0 + $1.totalAmountPaise }
    }

    private var totalPaidPaise: Int64 {
        sales.reduce(0) { $0 + $1.totalPaidPaise }
    }

    private var totalOutstandingPaise: Int64 {
        sales.reduce(0) { $0 + $1.remainingBalancePaise }
    }

    private var totalOverduePaise: Int64 {
        sales.reduce(0) { $0 + $1.overdueAmountPaise(reference: now) }
    }

    var body: some View {
        @Bindable var bindableAppState = appState

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SummaryMetricCard(
                    title: activeSection == .invoices ? "Generated Invoices" : "Total Sales Value",
                    value: activeSection == .invoices
                        ? "\(generatedInvoiceSales.count)"
                        : AEDCurrency.formatFils(totalSalesPaise),
                    icon: activeSection == .invoices ? "doc.richtext" : "bag.fill",
                    tint: .blue
                )
                SummaryMetricCard(
                    title: "Total Collected",
                    value: AEDCurrency.formatFils(totalPaidPaise),
                    icon: "checkmark.circle.fill",
                    tint: .green
                )
                SummaryMetricCard(
                    title: "Remaining Balance",
                    value: AEDCurrency.formatFils(totalOutstandingPaise),
                    icon: "hourglass",
                    tint: .orange
                )
                SummaryMetricCard(
                    title: "Overdue Amount",
                    value: AEDCurrency.formatFils(totalOverduePaise),
                    icon: "exclamationmark.triangle.fill",
                    tint: totalOverduePaise > 0 ? .red : .secondary
                )
            }
            .padding(14)

            Divider()

            HStack(spacing: 12) {
                if fixedSection == nil {
                    Picker("", selection: $bindableAppState.invoicePaymentSection) {
                        ForEach(InvoicePaymentSection.allCases) { section in
                            Text(sectionTitle(section)).tag(section)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)
                }

                Spacer()

                Picker(
                    "Filter",
                    selection: activeSection == .invoices
                        ? $bindableAppState.invoicesFilterSelection
                        : $bindableAppState.saleFilterSelection
                ) {
                    ForEach(SaleFilterOption.allCases) { opt in
                        Text(opt.rawValue).tag(opt)
                    }
                }
                .frame(maxWidth: 230)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.bar)

            Divider()

            if activeSection == .invoices {
                invoicesSectionBody
            } else {
                paymentsSectionBody
            }
        }
        .navigationTitle(fixedSection?.rawValue ?? "Invoices & Payments")
        .searchable(
            text: activeSection == .invoices
                ? $bindableAppState.invoicesSearchText
                : $bindableAppState.saleSearchText,
            prompt: activeSection == .invoices
                ? "Search invoice #, customer, phone, or description"
                : "Search customer, phone, or sale notes"
        )
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.activeSheet = .createSale(nil, markAsWon: true)
                } label: {
                    Label("New Sale", systemImage: "plus")
                }
            }
        }
        .confirmationDialog(
            "Delete Sale?",
            isPresented: Binding(
                get: { saleToDelete != nil },
                set: { if !$0 { saleToDelete = nil } }
            ),
            presenting: saleToDelete
        ) { sale in
            Button("Delete Sale", role: .destructive) {
                notificationService.cancelSalePaymentNotifications(for: sale)
                if appState.selectedSaleID == sale.id {
                    appState.selectedSaleID = nil
                }
                if appState.selectedInvoiceSaleID == sale.id {
                    appState.selectedInvoiceSaleID = nil
                }
                modelContext.delete(sale)
                try? modelContext.save()
                appState.showToast("Sale deleted.")
                saleToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                saleToDelete = nil
            }
        } message: { sale in
            Text("Deleting this sale for \(sale.lead?.name ?? "customer") will permanently remove all its payments and installment schedule.")
        }
    }

    // MARK: - Invoices Section (Generated Invoices)

    private var invoicesSectionBody: some View {
        @Bindable var bindableAppState = appState

        return HSplitView {
            VStack(spacing: 0) {
                if filteredInvoicesSales.isEmpty {
                    ContentUnavailableView {
                        Label(
                            generatedInvoiceSales.isEmpty ? "No Generated Invoices Yet" : "No Matching Invoices",
                            systemImage: "doc.richtext"
                        )
                    } description: {
                        Text(
                            generatedInvoiceSales.isEmpty
                                ? "Click \"Create Invoice\" on a sale in the Payments section (or use Create & Generate Invoice) to generate an invoice."
                                : "Try adjusting your filter or search."
                        )
                    } actions: {
                        if generatedInvoiceSales.isEmpty {
                            Button("Go to Payments") {
                                appState.invoicePaymentSection = .payments
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button("Reset Filters") {
                                appState.invoicesSearchText = ""
                                appState.invoicesFilterSelection = .all
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Table(filteredInvoicesSales, selection: $bindableAppState.selectedInvoiceSaleID) {
                        TableColumn("Invoice Number") { sale in
                            Text(InvoiceGeneratorService.resolvedInvoiceNumber(for: sale))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 115, ideal: 130)

                        TableColumn("Date") { sale in
                            Text(DubaiCalendar.formatDate(sale.invoiceGeneratedAt ?? sale.saleDate))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 95, ideal: 105)

                        TableColumn("Customer Name") { sale in
                            Text(sale.lead?.name ?? "Unknown")
                                .fontWeight(.medium)
                                .lineLimit(1)
                        }
                        .width(min: 120, ideal: 150)

                        TableColumn("Description") { sale in
                            Text(InvoiceGeneratorService.resolvedDescription(for: sale))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .width(min: 120, ideal: 165)

                        TableColumn("Amount") { sale in
                            Text(AEDCurrency.formatFils(sale.totalAmountPaise))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Paid Amount") { sale in
                            Text(AEDCurrency.formatFils(sale.totalPaidPaise))
                                .monospacedDigit()
                                .foregroundStyle(.green)
                                .lineLimit(1)
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Balance") { sale in
                            Text(AEDCurrency.formatFils(sale.remainingBalancePaise))
                                .monospacedDigit()
                                .foregroundStyle(sale.remainingBalancePaise > 0 ? .orange : .secondary)
                                .lineLimit(1)
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Status") { sale in
                            PaymentStatusBadge(
                                status: sale.paymentStatus,
                                isOverdue: sale.isPaymentOverdue(reference: now)
                            )
                        }
                        .width(min: 125, ideal: 150)

                        TableColumn("Action") { sale in
                            Button {
                                appState.activeSheet = .generateInvoice(sale)
                            } label: {
                                Label("Invoice", systemImage: "doc.richtext")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .width(88)
                    }
                    .contextMenu(forSelectionType: UUID.self) { ids in
                        if let id = ids.first, let sale = generatedInvoiceSales.first(where: { $0.id == id }) {
                            Button("Invoice") {
                                appState.activeSheet = .generateInvoice(sale)
                            }
                            if sale.remainingBalancePaise > 0 {
                                Button("Record Payment") {
                                    appState.activeSheet = .recordPayment(sale)
                                }
                            }
                            if let lead = sale.lead {
                                Button(lead.isClient ? "Open Customer" : "Open Lead") {
                                    appState.openLead(lead)
                                }
                            }
                        }
                    }
                }
            }
            .frame(minWidth: 520)

            if let sale = selectedInvoiceSale {
                invoiceInspector(for: sale)
                    .frame(minWidth: 360, idealWidth: 450)
            } else {
                ContentUnavailableView(
                    "Select an Invoice",
                    systemImage: "doc.richtext",
                    description: Text("Choose a generated invoice to view the PDF, edit details, save, or print.")
                )
                .frame(minWidth: 340, idealWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func invoiceInspector(for sale: Sale) -> some View {
        let pdfData = InvoiceGeneratorService.renderInvoicePDF(
            for: sale,
            companyName: settings.companyName,
            companyLogo: settings.companyLogoImage,
            invoiceNumberOverride: isEditingSelectedInvoice ? editInvoiceNumber : nil,
            descriptionOverride: isEditingSelectedInvoice ? editDescription : nil,
            style: settings.invoiceTemplateStyle,
            accentTheme: settings.invoiceAccentTheme,
            headerTitle: settings.invoiceHeaderTitle,
            showLogo: settings.invoiceShowLogo,
            bankDetails: settings.invoiceBankDetails,
            footerNotes: settings.invoiceFooterNotes
        )

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(InvoiceGeneratorService.resolvedInvoiceNumber(for: sale))
                        .font(.headline)
                    Text(sale.lead?.name ?? "Customer")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    if isEditingSelectedInvoice {
                        isEditingSelectedInvoice = false
                    } else {
                        editInvoiceNumber = InvoiceGeneratorService.resolvedInvoiceNumber(for: sale)
                        editDescription = InvoiceGeneratorService.resolvedDescription(for: sale)
                        isEditingSelectedInvoice = true
                    }
                } label: {
                    Label(isEditingSelectedInvoice ? "Cancel Edit" : "Edit", systemImage: isEditingSelectedInvoice ? "xmark" : "pencil")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    appState.activeSheet = .generateInvoice(sale)
                } label: {
                    Label("Open", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    saveInvoicePDF(for: sale, data: pdfData)
                } label: {
                    Label("Save PDF", systemImage: "arrow.down.doc")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(12)
            .background(.bar)

            if isEditingSelectedInvoice {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("Invoice Number", text: $editInvoiceNumber)
                            .textFieldStyle(.roundedBorder)
                        Button("Auto") {
                            editInvoiceNumber = InvoiceGeneratorService.suggestedInvoiceNumber(existingSales: sales, prefix: settings.invoicePrefix)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    TextField("Description", text: $editDescription)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        Button("Save Changes") {
                            let trimmedNo = editInvoiceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmedNo.isEmpty {
                                sale.invoiceNumber = trimmedNo
                            }
                            sale.notes = editDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                            try? modelContext.save()
                            isEditingSelectedInvoice = false
                            appState.showToast("Invoice updated.")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(.background.secondary)
            }

            if let exportError {
                Text(exportError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }

            Divider()

            PDFKitPreviewView(data: pdfData)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: sale.id) { _, _ in
            isEditingSelectedInvoice = false
        }
    }

    // MARK: - Payments Section

    private var paymentsSectionBody: some View {
        @Bindable var bindableAppState = appState

        return HSplitView {
            VStack(spacing: 0) {
                if filteredPaymentsSales.isEmpty {
                    ContentUnavailableView {
                        Label(sales.isEmpty ? "No Sales Yet" : "No Matching Sales", systemImage: "banknote")
                    } description: {
                        Text(sales.isEmpty ? "Mark a lead as Won or create a sale to track partial payments, installments, and invoices." : "Try adjusting your filter or search.")
                    } actions: {
                        Button("New Sale") {
                            appState.activeSheet = .createSale(nil, markAsWon: true)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Table(filteredPaymentsSales, selection: $bindableAppState.selectedSaleID) {
                        TableColumn("Sale Date") { sale in
                            Text(DubaiCalendar.formatDate(sale.saleDate))
                                .monospacedDigit()
                        }
                        .width(min: 95, ideal: 110)

                        TableColumn("Customer") { sale in
                            Text(sale.lead?.name ?? "Unknown")
                                .fontWeight(.medium)
                        }
                        .width(min: 120, ideal: 155)

                        TableColumn("Amount") { sale in
                            Text(AEDCurrency.formatFils(sale.totalAmountPaise))
                                .monospacedDigit()
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Paid") { sale in
                            Text(AEDCurrency.formatFils(sale.totalPaidPaise))
                                .monospacedDigit()
                                .foregroundStyle(.green)
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Balance") { sale in
                            Text(AEDCurrency.formatFils(sale.remainingBalancePaise))
                                .monospacedDigit()
                                .foregroundStyle(sale.remainingBalancePaise > 0 ? .orange : .secondary)
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Status") { sale in
                            PaymentStatusBadge(
                                status: sale.paymentStatus,
                                isOverdue: sale.isPaymentOverdue(reference: now)
                            )
                        }
                        .width(min: 125, ideal: 150)

                        TableColumn("Next Due") { sale in
                            if let due = sale.nextPaymentDueDate {
                                Text(DubaiCalendar.formatDate(due))
                                    .font(.caption)
                                    .foregroundStyle(sale.isPaymentOverdue(reference: now) ? .red : .secondary)
                            } else {
                                Text("—").foregroundStyle(.tertiary)
                            }
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Invoice") { sale in
                            Button {
                                appState.activeSheet = .generateInvoice(sale)
                            } label: {
                                Label(sale.invoiceGenerated ? "Invoice" : "Create Invoice", systemImage: "doc.richtext")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .width(min: 115, ideal: 125)
                    }
                    .contextMenu(forSelectionType: UUID.self) { ids in
                        if let id = ids.first, let sale = sales.first(where: { $0.id == id }) {
                            if sale.remainingBalancePaise > 0 {
                                Button("Record Payment") {
                                    appState.activeSheet = .recordPayment(sale)
                                }
                            }
                            Button(sale.invoiceGenerated ? "Invoice" : "Create Invoice") {
                                appState.activeSheet = .generateInvoice(sale)
                            }
                            if let lead = sale.lead {
                                Button(lead.isClient ? "Open Customer" : "Open Lead") {
                                    appState.openLead(lead)
                                }
                            }
                            Divider()
                            Button("Delete Sale", role: .destructive) {
                                saleToDelete = sale
                            }
                        }
                    }
                }
            }
            .frame(minWidth: 480)

            if let sale = selectedSale {
                SaleDetailView(sale: sale)
                    .frame(minWidth: 360, idealWidth: 450)
            } else {
                ContentUnavailableView(
                    "Select a Sale",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("Choose a sale to view payment history, installments, remaining balance, record payments, or create its invoice.")
                )
                .frame(minWidth: 340, idealWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Helpers

    private func sectionTitle(_ section: InvoicePaymentSection) -> String {
        switch section {
        case .invoices:
            return "Invoices (\(generatedInvoiceSales.count))"
        case .payments:
            return "Payments (\(sales.count))"
        }
    }

    private func filterSales(_ source: [Sale], query rawQuery: String, filterOption: SaleFilterOption) -> [Sale] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let normQuery = PhoneNumberNormalizer.normalize(query)

        return source.filter { sale in
            switch filterOption {
            case .all: break
            case .open:
                if sale.remainingBalancePaise <= 0 { return false }
            case .dueAndOverdue:
                if !(sale.remainingBalancePaise > 0 && (sale.isPaymentOverdue(reference: now) || sale.isPaymentDueToday(reference: now))) {
                    return false
                }
            case .overdue:
                if !sale.isPaymentOverdue(reference: now) { return false }
            case .salesToday:
                if !DubaiCalendar.isToday(sale.saleDate, reference: now) { return false }
            case .paymentsToday:
                if !sale.payments.contains(where: { DubaiCalendar.isToday($0.paymentDate, reference: now) }) {
                    return false
                }
            case .unpaid:
                if sale.paymentStatus != .unpaid { return false }
            case .partiallyPaid:
                if sale.paymentStatus != .partiallyPaid { return false }
            case .paid:
                if sale.paymentStatus != .paid { return false }
            }

            if !query.isEmpty {
                let invoiceNo = InvoiceGeneratorService.resolvedInvoiceNumber(for: sale)
                let desc = InvoiceGeneratorService.resolvedDescription(for: sale)
                let name = sale.lead?.name ?? ""
                let phone = sale.lead?.phoneNumber ?? ""
                let norm = sale.lead?.normalizedPhone ?? ""
                let match = invoiceNo.localizedCaseInsensitiveContains(query)
                    || desc.localizedCaseInsensitiveContains(query)
                    || name.localizedCaseInsensitiveContains(query)
                    || phone.localizedCaseInsensitiveContains(query)
                    || (!normQuery.isEmpty && norm.contains(normQuery))
                if !match { return false }
            }
            return true
        }
    }

    private func saveInvoicePDF(for sale: Sale, data: Data) {
        exportError = nil
        let invoiceNo = InvoiceGeneratorService.resolvedInvoiceNumber(for: sale)
        let safeNo = invoiceNo.replacingOccurrences(of: "/", with: "-")
        do {
            if let url = try MacFilePicker.savePDFFile(defaultFileName: "\(safeNo).pdf", data: data) {
                appState.showToast("Saved invoice PDF to \(url.lastPathComponent).")
            }
        } catch {
            exportError = "Failed to save PDF: \(error.localizedDescription)"
        }
    }
}

// MARK: - Expenses View

struct ExpensesView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \Account.code) private var accounts: [Account]

    @State private var searchText = ""
    @State private var showAddSheet = false
    @State private var expenseToEdit: Expense?
    @State private var expenseToDelete: Expense?

    private var filteredExpenses: [Expense] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return expenses }
        return expenses.filter { exp in
            exp.category.localizedCaseInsensitiveContains(query)
                || exp.vendor.localizedCaseInsensitiveContains(query)
                || exp.descriptionText.localizedCaseInsensitiveContains(query)
                || exp.accountCode.localizedCaseInsensitiveContains(query)
                || exp.referenceNumber.localizedCaseInsensitiveContains(query)
        }
    }

    private var totalExpensesFils: Int64 {
        filteredExpenses.reduce(0) { $0 + $1.amountFils }
    }

    private var totalPaidFils: Int64 {
        filteredExpenses.reduce(0) { $0 + $1.paidAmountFils }
    }

    private var totalPayableFils: Int64 {
        filteredExpenses.reduce(0) { $0 + $1.balanceFils }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SummaryMetricCard(
                    title: "Total Expenses",
                    value: AEDCurrency.formatFils(totalExpensesFils),
                    icon: "creditcard.fill",
                    tint: .red
                )
                SummaryMetricCard(
                    title: "Paid",
                    value: AEDCurrency.formatFils(totalPaidFils),
                    icon: "checkmark.circle.fill",
                    tint: .green
                )
                SummaryMetricCard(
                    title: "Accounts Payable (AP)",
                    value: AEDCurrency.formatFils(totalPayableFils),
                    icon: "clock.badge.exclamationmark.fill",
                    tint: totalPayableFils > 0 ? .orange : .secondary
                )
            }
            .padding(14)

            Divider()

            if filteredExpenses.isEmpty {
                ContentUnavailableView {
                    Label("No Expenses Recorded", systemImage: "creditcard")
                } description: {
                    Text("Record business expenses, vendor bills, and partial/unpaid payables.")
                } actions: {
                    Button("Add Expense") {
                        showAddSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(filteredExpenses) {
                    TableColumn("Date") { exp in
                        Text(DubaiCalendar.formatDate(exp.date))
                            .monospacedDigit()
                            .font(.caption)
                    }
                    .width(min: 95, ideal: 110)

                    TableColumn("Account / Category") { exp in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exp.category)
                                .fontWeight(.medium)
                            Text(exp.accountCode)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 140, ideal: 175)

                    TableColumn("Vendor") { exp in
                        Text(exp.vendor.isEmpty ? "—" : exp.vendor)
                            .foregroundStyle(exp.vendor.isEmpty ? .tertiary : .primary)
                    }
                    .width(min: 110, ideal: 145)

                    TableColumn("Description") { exp in
                        Text(exp.descriptionText.isEmpty ? "—" : exp.descriptionText)
                            .foregroundStyle(exp.descriptionText.isEmpty ? .tertiary : .primary)
                            .lineLimit(1)
                    }
                    .width(min: 130, ideal: 180)

                    TableColumn("Amount") { exp in
                        Text(AEDCurrency.formatFils(exp.amountFils))
                            .monospacedDigit()
                    }
                    .width(min: 95, ideal: 110)

                    TableColumn("Paid") { exp in
                        Text(AEDCurrency.formatFils(exp.paidAmountFils))
                            .monospacedDigit()
                            .foregroundStyle(.green)
                    }
                    .width(min: 90, ideal: 105)

                    TableColumn("Balance (AP)") { exp in
                        Text(AEDCurrency.formatFils(exp.balanceFils))
                            .monospacedDigit()
                            .foregroundStyle(exp.balanceFils > 0 ? .orange : .secondary)
                    }
                    .width(min: 95, ideal: 110)

                    TableColumn("Actions") { exp in
                        HStack(spacing: 6) {
                            Button("Edit") {
                                expenseToEdit = exp
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button(role: .destructive) {
                                expenseToDelete = exp
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .width(min: 100, ideal: 110)
                }
            }
        }
        .navigationTitle("Expenses")
        .searchable(text: $searchText, prompt: "Search category, vendor, description, or account")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showAddSheet = true
                } label: {
                    Label("Add Expense", systemImage: "plus")
                }
            }
        }
        .onAppear {
            Account.seedDefaultsIfNeeded(in: modelContext)
        }
        .sheet(isPresented: $showAddSheet) {
            ExpenseFormSheet(existingExpense: nil, accounts: accounts)
        }
        .sheet(item: $expenseToEdit) { exp in
            ExpenseFormSheet(existingExpense: exp, accounts: accounts)
        }
        .confirmationDialog(
            "Delete Expense?",
            isPresented: Binding(
                get: { expenseToDelete != nil },
                set: { if !$0 { expenseToDelete = nil } }
            ),
            presenting: expenseToDelete
        ) { exp in
            Button("Delete", role: .destructive) {
                modelContext.delete(exp)
                try? modelContext.save()
                appState.showToast("Expense deleted.")
                expenseToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                expenseToDelete = nil
            }
        }
    }
}

struct ExpenseFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    let existingExpense: Expense?
    let accounts: [Account]

    @State private var date = Date()
    @State private var selectedAccountCode = "5900"
    @State private var vendor = ""
    @State private var descriptionText = ""
    @State private var amountText = ""
    @State private var paidAmountText = ""
    @State private var paymentMethod: PaymentMethod = .bankTransfer
    @State private var referenceNumber = ""
    @State private var notes = ""
    @State private var validationError: String?

    private var expenseAccounts: [Account] {
        let filtered = accounts.filter { $0.type == .expense && $0.isActive }
        return filtered.isEmpty ? accounts : filtered
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existingExpense == nil ? "Add Expense" : "Edit Expense")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Expense Details") {
                    DatePicker("Date", selection: $date, displayedComponents: [.date])
                        .environment(\.timeZone, DubaiCalendar.timeZone)

                    if !expenseAccounts.isEmpty {
                        Picker("Expense Account", selection: $selectedAccountCode) {
                            ForEach(expenseAccounts) { acc in
                                Text("\(acc.code) — \(acc.name)").tag(acc.code)
                            }
                        }
                    }

                    TextField("Vendor / Supplier", text: $vendor)
                    TextField("Description *", text: $descriptionText)
                }

                Section("Amount & Payment") {
                    TextField("Total Amount (AED) *", text: $amountText)
                        .monospacedDigit()
                    TextField("Paid Amount (AED, leave blank if fully paid)", text: $paidAmountText)
                        .monospacedDigit()
                    Picker("Payment Method", selection: $paymentMethod) {
                        ForEach(PaymentMethod.allCases) { method in
                            Text(method.rawValue).tag(method)
                        }
                    }
                    TextField("Reference / Bill #", text: $referenceNumber)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let validationError {
                    Text(validationError)
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button(existingExpense == nil ? "Save Expense" : "Update Expense") {
                    saveExpense()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 480, height: 530)
        .onAppear {
            if let exp = existingExpense {
                date = exp.date
                selectedAccountCode = exp.accountCode
                vendor = exp.vendor
                descriptionText = exp.descriptionText
                amountText = AEDCurrency.formatPlainAmount(exp.amountFils)
                paidAmountText = AEDCurrency.formatPlainAmount(exp.paidAmountFils)
                paymentMethod = exp.paymentMethod
                referenceNumber = exp.referenceNumber
                notes = exp.notes
            } else if let firstCode = expenseAccounts.first?.code {
                selectedAccountCode = firstCode
            }
        }
    }

    private func saveExpense() {
        guard let amountFils = AEDCurrency.parseToFils(amountText), amountFils > 0 else {
            validationError = "Please enter a valid expense amount."
            return
        }
        let paidFils: Int64
        if paidAmountText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            paidFils = amountFils
        } else if let parsedPaid = AEDCurrency.parseToFils(paidAmountText) {
            paidFils = min(max(0, parsedPaid), amountFils)
        } else {
            validationError = "Please enter a valid paid amount."
            return
        }

        let categoryName = expenseAccounts.first(where: { $0.code == selectedAccountCode })?.name ?? "General Expense"

        if let exp = existingExpense {
            exp.date = date
            exp.accountCode = selectedAccountCode
            exp.category = categoryName
            exp.vendor = vendor.trimmingCharacters(in: .whitespacesAndNewlines)
            exp.descriptionText = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
            exp.amountFils = amountFils
            exp.paidAmountFils = paidFils
            exp.paymentMethod = paymentMethod
            exp.referenceNumber = referenceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            exp.notes = notes
            appState.showToast("Expense updated.")
        } else {
            let exp = Expense(
                date: date,
                category: categoryName,
                accountCode: selectedAccountCode,
                vendor: vendor,
                descriptionText: descriptionText,
                amountFils: amountFils,
                paidAmountFils: paidFils,
                paymentMethod: paymentMethod,
                referenceNumber: referenceNumber,
                notes: notes
            )
            modelContext.insert(exp)
            appState.showToast("Expense recorded.")
        }
        try? modelContext.save()
        dismiss()
    }
}

// MARK: - Chart of Accounts View

struct ChartOfAccountsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    @Query(sort: \Account.code) private var accounts: [Account]

    @State private var selectedTypeFilter: AccountType? = nil
    @State private var searchText = ""
    @State private var showAddSheet = false
    @State private var accountToEdit: Account?

    private var filteredAccounts: [Account] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return accounts.filter { acc in
            if let typeFilter = selectedTypeFilter, acc.type != typeFilter {
                return false
            }
            if !query.isEmpty {
                return acc.code.localizedCaseInsensitiveContains(query)
                    || acc.name.localizedCaseInsensitiveContains(query)
                    || acc.subType.localizedCaseInsensitiveContains(query)
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Account Type", selection: $selectedTypeFilter) {
                    Text("All Types").tag(Optional<AccountType>.none)
                    ForEach(AccountType.allCases) { type in
                        Text(type.rawValue).tag(Optional(type))
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 520)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            Table(filteredAccounts) {
                TableColumn("Code") { acc in
                    Text(acc.code)
                        .font(.body.monospaced())
                        .fontWeight(.semibold)
                }
                .width(min: 70, ideal: 85)

                TableColumn("Account Name") { acc in
                    Text(acc.name)
                        .fontWeight(.medium)
                }
                .width(min: 180, ideal: 240)

                TableColumn("Type") { acc in
                    StatusPill(text: acc.type.rawValue, color: colorForType(acc.type))
                }
                .width(min: 95, ideal: 110)

                TableColumn("Sub-Type") { acc in
                    Text(acc.subType.isEmpty ? "—" : acc.subType)
                        .foregroundStyle(acc.subType.isEmpty ? .tertiary : .secondary)
                }
                .width(min: 120, ideal: 150)

                TableColumn("Opening Balance") { acc in
                    Text(AEDCurrency.formatFils(acc.openingBalanceFils))
                        .monospacedDigit()
                }
                .width(min: 120, ideal: 140)

                TableColumn("Actions") { acc in
                    Button("Edit") {
                        accountToEdit = acc
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .width(80)
            }
        }
        .navigationTitle("Chart of Accounts")
        .searchable(text: $searchText, prompt: "Search code, account name, or sub-type")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showAddSheet = true
                } label: {
                    Label("Add Account", systemImage: "plus")
                }
            }
        }
        .onAppear {
            Account.seedDefaultsIfNeeded(in: modelContext)
        }
        .sheet(isPresented: $showAddSheet) {
            AccountFormSheet(existingAccount: nil)
        }
        .sheet(item: $accountToEdit) { acc in
            AccountFormSheet(existingAccount: acc)
        }
    }

    private func colorForType(_ type: AccountType) -> Color {
        switch type {
        case .asset: return .blue
        case .liability: return .orange
        case .equity: return .purple
        case .income: return .green
        case .expense: return .red
        }
    }
}

struct AccountFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    let existingAccount: Account?

    @State private var code = ""
    @State private var name = ""
    @State private var type: AccountType = .expense
    @State private var subType = ""
    @State private var openingBalanceText = "0"
    @State private var notes = ""
    @State private var validationError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existingAccount == nil ? "New Account" : "Edit Account")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Account Info") {
                    TextField("Account Code * (e.g. 5600)", text: $code)
                    TextField("Account Name *", text: $name)
                    Picker("Type", selection: $type) {
                        ForEach(AccountType.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    TextField("Sub-Type (e.g. Current Asset, Operating Expense)", text: $subType)
                    TextField("Opening Balance (AED)", text: $openingBalanceText)
                        .monospacedDigit()
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let validationError {
                    Text(validationError)
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Save Account") {
                    saveAccount()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 460, height: 420)
        .onAppear {
            if let acc = existingAccount {
                code = acc.code
                name = acc.name
                type = acc.type
                subType = acc.subType
                openingBalanceText = AEDCurrency.formatPlainAmount(acc.openingBalanceFils)
                notes = acc.notes
            }
        }
    }

    private func saveAccount() {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCode.isEmpty, !trimmedName.isEmpty else {
            validationError = "Code and Account Name are required."
            return
        }
        let openingFils = AEDCurrency.parseToFils(openingBalanceText) ?? 0

        if let acc = existingAccount {
            acc.code = trimmedCode
            acc.name = trimmedName
            acc.type = type
            acc.subType = subType.trimmingCharacters(in: .whitespacesAndNewlines)
            acc.openingBalanceFils = openingFils
            acc.notes = notes
            appState.showToast("Account updated.")
        } else {
            let acc = Account(
                code: trimmedCode,
                name: trimmedName,
                type: type,
                subType: subType,
                openingBalanceFils: openingFils,
                notes: notes
            )
            modelContext.insert(acc)
            appState.showToast("Account created.")
        }
        try? modelContext.save()
        dismiss()
    }
}
