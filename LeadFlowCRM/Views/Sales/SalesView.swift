import SwiftData
import SwiftUI

struct SalesView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(NotificationService.self) private var notificationService

    @Query(sort: \Sale.saleDate, order: .reverse) private var sales: [Sale]

    @State private var saleToDelete: Sale?

    private var now: Date { Date() }

    private var filteredSales: [Sale] {
        let query = appState.salesTabSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let normQuery = PhoneNumberNormalizer.normalize(query)

        return sales.filter { sale in
            switch appState.salesTabFilterSelection {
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
                let match = name.localizedCaseInsensitiveContains(query)
                    || phone.localizedCaseInsensitiveContains(query)
                    || (!normQuery.isEmpty && norm.contains(normQuery))
                    || invoiceNo.localizedCaseInsensitiveContains(query)
                    || desc.localizedCaseInsensitiveContains(query)
                if !match { return false }
            }
            return true
        }
    }

    private var selectedSale: Sale? {
        guard let id = appState.selectedSalesTabID else { return nil }
        return sales.first { $0.id == id }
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

    var body: some View {
        @Bindable var bindableAppState = appState

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SummaryMetricCard(
                    title: "Total Sales",
                    value: "\(sales.count)",
                    icon: "bag.fill",
                    tint: .blue
                )
                SummaryMetricCard(
                    title: "Total Sales Value",
                    value: AEDCurrency.formatFils(totalSalesPaise),
                    icon: "banknote",
                    tint: .indigo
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
                    tint: totalOutstandingPaise > 0 ? .orange : .secondary
                )
            }
            .padding(14)

            Divider()

            HSplitView {
                VStack(spacing: 0) {
                    HStack {
                        Picker("Filter", selection: $bindableAppState.salesTabFilterSelection) {
                            ForEach(SaleFilterOption.allCases) { opt in
                                Text(opt.rawValue).tag(opt)
                            }
                        }
                        .frame(maxWidth: 230)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.bar)

                    Divider()

                    if filteredSales.isEmpty {
                        ContentUnavailableView {
                            Label(sales.isEmpty ? "No Sales Yet" : "No Matching Sales", systemImage: "bag")
                        } description: {
                            Text(sales.isEmpty ? "Create a sale for a lead or customer to move them to Customers and track invoices and payments." : "Try adjusting your filter or search.")
                        } actions: {
                            Button("New Sale") {
                                appState.activeSheet = .createSale(nil, markAsWon: true)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Table(filteredSales, selection: $bindableAppState.selectedSalesTabID) {
                            TableColumn("Sale Date") { sale in
                                Text(DubaiCalendar.formatDate(sale.saleDate))
                                    .monospacedDigit()
                            }
                            .width(min: 95, ideal: 110)

                            TableColumn("Customer") { sale in
                                Text(sale.lead?.name ?? "Unknown")
                                    .fontWeight(.medium)
                                    .lineLimit(1)
                            }
                            .width(min: 120, ideal: 155)

                            TableColumn("Description") { sale in
                                Text(InvoiceGeneratorService.resolvedDescription(for: sale))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .width(min: 110, ideal: 155)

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
                            .width(min: 85, ideal: 100)

                            TableColumn("Balance") { sale in
                                Text(AEDCurrency.formatFils(sale.remainingBalancePaise))
                                    .monospacedDigit()
                                    .foregroundStyle(sale.remainingBalancePaise > 0 ? .orange : .secondary)
                            }
                            .width(min: 85, ideal: 100)

                            TableColumn("Status") { sale in
                                PaymentStatusBadge(
                                    status: sale.paymentStatus,
                                    isOverdue: sale.isPaymentOverdue(reference: now)
                                )
                            }
                            .width(min: 125, ideal: 150)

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
                        systemImage: "bag",
                        description: Text("Choose a sale to view details, record payments, manage installments, or create its invoice.")
                    )
                    .frame(minWidth: 340, idealWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .navigationTitle("Sales")
        .searchable(text: $bindableAppState.salesTabSearchText, prompt: "Search client, phone, invoice #, or description")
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
                if appState.selectedSalesTabID == sale.id {
                    appState.selectedSalesTabID = nil
                }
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
}
