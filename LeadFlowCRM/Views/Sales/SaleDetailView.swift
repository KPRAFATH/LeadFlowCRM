import SwiftData
import SwiftUI

struct SaleDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    let sale: Sale

    @State private var paymentToDelete: Payment?
    @State private var showDeleteSaleConfirmation = false

    private var now: Date { Date() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerCard
                amountsGrid
                actionsRow

                if !sale.installments.isEmpty {
                    installmentsSection
                }

                paymentHistorySection
            }
            .padding(18)
        }
        .confirmationDialog(
            "Delete Payment?",
            isPresented: Binding(
                get: { paymentToDelete != nil },
                set: { if !$0 { paymentToDelete = nil } }
            ),
            presenting: paymentToDelete
        ) { payment in
            Button("Delete Payment of \(AEDCurrency.formatFils(payment.amountPaise))", role: .destructive) {
                deletePayment(payment)
            }
            Button("Cancel", role: .cancel) {
                paymentToDelete = nil
            }
        } message: { _ in
            Text("Removing this payment will recalculate the remaining balance.")
        }
        .confirmationDialog("Delete Sale?", isPresented: $showDeleteSaleConfirmation) {
            Button("Delete Sale", role: .destructive) {
                notificationService.cancelSalePaymentNotifications(for: sale)
                if appState.selectedSaleID == sale.id {
                    appState.selectedSaleID = nil
                }
                modelContext.delete(sale)
                try? modelContext.save()
                appState.showToast("Sale deleted.")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete this sale and all its payment records.")
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    if let lead = sale.lead {
                        Button {
                            appState.openLead(lead)
                        } label: {
                            Text(lead.name)
                                .font(.title3.bold())
                        }
                        .buttonStyle(.link)

                        Text(lead.phoneNumber)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Unknown Customer").font(.title3.bold())
                    }
                }
                Spacer()
                PaymentStatusBadge(status: sale.paymentStatus, isOverdue: sale.isPaymentOverdue(reference: now))
            }

            Divider()

            HStack {
                Label("Sale Date: \(DubaiCalendar.formatDate(sale.saleDate))", systemImage: "calendar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let nextDue = sale.nextPaymentDueDate {
                    Label("Next Due: \(DubaiCalendar.formatDate(nextDue))", systemImage: "clock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(sale.isPaymentOverdue(reference: now) ? .red : .orange)
                }
            }

            if !sale.invoiceNumber.isEmpty {
                Label("Invoice: \(sale.invoiceNumber)", systemImage: "doc.text")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if !sale.notes.isEmpty {
                Text(sale.notes)
                    .font(.callout)
                    .padding(.top, 2)
            }
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var amountsGrid: some View {
        HStack(spacing: 10) {
            SummaryMetricCard(
                title: "Total Sale",
                value: AEDCurrency.formatFils(sale.totalAmountPaise),
                icon: "banknote",
                tint: .blue
            )
            SummaryMetricCard(
                title: "Total Paid",
                value: AEDCurrency.formatFils(sale.totalPaidPaise),
                icon: "checkmark.circle",
                tint: .green
            )
            SummaryMetricCard(
                title: "Remaining Balance",
                value: AEDCurrency.formatFils(sale.remainingBalancePaise),
                subtitle: sale.overpaidPaise > 0 ? "Overpaid by \(AEDCurrency.formatFils(sale.overpaidPaise))" : nil,
                icon: "hourglass",
                tint: sale.remainingBalancePaise > 0 ? .orange : .secondary
            )
        }
    }

    private var actionsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    appState.activeSheet = .recordPayment(sale)
                } label: {
                    Label("Record Payment", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    appState.activeSheet = .generateInvoice(sale)
                } label: {
                    Label(sale.invoiceGenerated ? "Invoice" : "Create Invoice", systemImage: "doc.richtext")
                }
                .buttonStyle(.bordered)

                Spacer()
            }

            HStack(spacing: 10) {
                if let lead = sale.lead {
                    Button {
                        appState.openLead(lead)
                    } label: {
                        Label(lead.isClient ? "View Customer" : (lead.isProspect ? "View Prospect" : "View Lead"), systemImage: "person")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Spacer()

                Button(role: .destructive) {
                    showDeleteSaleConfirmation = true
                } label: {
                    Label("Delete Sale", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var installmentsSection: some View {
        GroupBox("Installment Schedule (\(sale.installments.count))") {
            VStack(spacing: 8) {
                ForEach(sale.installmentAllocations) { alloc in
                    let isOverdue = !alloc.isPaid && DubaiCalendar.isDateOverdue(alloc.installment.dueDate, reference: now)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Installment #\(alloc.installment.installmentNumber)")
                                .font(.callout.weight(.medium))
                            Text("Due: \(DubaiCalendar.formatDate(alloc.installment.dueDate))")
                                .font(.caption)
                                .foregroundStyle(isOverdue ? .red : .secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(AEDCurrency.formatFils(alloc.installment.amountPaise))
                                .font(.callout.bold())
                                .monospacedDigit()
                            if alloc.isPaid {
                                Text("Paid")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.green)
                            } else {
                                Text("Due: \(AEDCurrency.formatFils(alloc.remainingPaise))")
                                    .font(.caption2)
                                    .foregroundStyle(isOverdue ? .red : .orange)
                            }
                        }
                    }
                    Divider()
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var paymentHistorySection: some View {
        GroupBox("Payment History (\(sale.payments.count))") {
            if sale.sortedPayments.isEmpty {
                Text("No payments recorded yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 10)
            } else {
                VStack(spacing: 8) {
                    ForEach(sale.sortedPayments) { payment in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(AEDCurrency.formatFils(payment.amountPaise))
                                        .font(.callout.bold())
                                        .monospacedDigit()
                                    StatusPill(text: payment.method.rawValue, color: .teal, icon: payment.method.icon)
                                }
                                Text(DubaiCalendar.formatDateTime(payment.paymentDate))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if !payment.invoiceNumber.isEmpty {
                                    Text("Invoice: \(payment.invoiceNumber)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if !payment.referenceNumber.isEmpty {
                                    Text("Ref #: \(payment.referenceNumber)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if !payment.notes.isEmpty {
                                    Text(payment.notes)
                                        .font(.caption)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                paymentToDelete = payment
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        Divider()
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func deletePayment(_ payment: Payment) {
        modelContext.delete(payment)
        try? modelContext.save()
        Task {
            await notificationService.scheduleSalePaymentNotifications(for: sale, settings: settings)
        }
        appState.showToast("Payment removed.")
        paymentToDelete = nil
    }
}
