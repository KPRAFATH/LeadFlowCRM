import SwiftData
import SwiftUI

struct RecordPaymentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    let sale: Sale

    @State private var amountText = ""
    @State private var paymentDate = Date()
    @State private var method: PaymentMethod = .upi
    @State private var invoiceNumber = ""
    @State private var referenceNumber = ""
    @State private var notes = ""

    @State private var validationError: String?
    @State private var pendingOverpaymentPaise: Int64?

    private var parsedAmountPaise: Int64? {
        AEDCurrency.parseToFils(amountText)
    }

    private var projectedRemainingPaise: Int64 {
        let entered = parsedAmountPaise ?? 0
        return max(0, sale.remainingBalancePaise - entered)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Record Payment")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Sale Balance Summary") {
                    LabeledContent("Customer") {
                        Text(sale.lead?.name ?? "Unknown")
                            .fontWeight(.medium)
                    }
                    LabeledContent("Total Sale Amount") {
                        Text(AEDCurrency.formatFils(sale.totalAmountPaise)).monospacedDigit()
                    }
                    LabeledContent("Already Paid") {
                        Text(AEDCurrency.formatFils(sale.totalPaidPaise)).monospacedDigit().foregroundStyle(.green)
                    }
                    LabeledContent("Current Remaining Balance") {
                        Text(AEDCurrency.formatFils(sale.remainingBalancePaise))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundStyle(.orange)
                    }
                }

                Section("Payment Details") {
                    HStack {
                        TextField("Payment Amount (AED) *", text: $amountText)
                            .monospacedDigit()
                        if sale.remainingBalancePaise > 0 {
                            Button("Full Balance") {
                                amountText = AEDCurrency.formatPlainAmount(sale.remainingBalancePaise)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    if let amt = parsedAmountPaise, amt > 0 {
                        LabeledContent("New Remaining Balance") {
                            Text(AEDCurrency.formatFils(projectedRemainingPaise))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundStyle(projectedRemainingPaise == 0 ? .green : .primary)
                        }
                    }

                    DatePicker("Payment Date & Time (\(DubaiCalendar.shortTimeZoneLabel))", selection: $paymentDate, displayedComponents: [.date, .hourAndMinute])
                        .environment(\.timeZone, DubaiCalendar.timeZone)

                    Picker("Payment Method", selection: $method) {
                        ForEach(PaymentMethod.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }

                    TextField("Invoice Number", text: $invoiceNumber)
                    TextField("Transaction / Reference Number", text: $referenceNumber)
                    TextField("Description / Notes", text: $notes, axis: .vertical)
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
                Button("Record Payment") {
                    attemptSavePayment()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 500, height: 570)
        .onAppear {
            if sale.remainingBalancePaise > 0 {
                amountText = AEDCurrency.formatPlainAmount(sale.remainingBalancePaise)
            }
            if invoiceNumber.isEmpty && !sale.invoiceNumber.isEmpty {
                invoiceNumber = sale.invoiceNumber
            }
        }
        .alert(
            "Payment Exceeds Remaining Balance",
            isPresented: Binding(
                get: { pendingOverpaymentPaise != nil },
                set: { if !$0 { pendingOverpaymentPaise = nil } }
            ),
            presenting: pendingOverpaymentPaise
        ) { amountPaise in
            Button("Record Anyway", role: .destructive) {
                commitPayment(amountPaise: amountPaise)
            }
            Button("Cancel", role: .cancel) {
                pendingOverpaymentPaise = nil
            }
        } message: { amountPaise in
            Text("You entered \(AEDCurrency.formatFils(amountPaise)), which is greater than the remaining balance of \(AEDCurrency.formatFils(sale.remainingBalancePaise)). Do you want to record this payment anyway?")
        }
    }

    private func attemptSavePayment() {
        guard let amountPaise = AEDCurrency.parseToFils(amountText), amountPaise > 0 else {
            validationError = "Please enter a valid payment amount greater than AED 0."
            return
        }
        validationError = nil

        if amountPaise > sale.remainingBalancePaise {
            pendingOverpaymentPaise = amountPaise
            return
        }

        commitPayment(amountPaise: amountPaise)
    }

    private func commitPayment(amountPaise: Int64) {
        let payment = Payment(
            sale: sale,
            amountPaise: amountPaise,
            paymentDate: paymentDate,
            method: method,
            invoiceNumber: invoiceNumber,
            referenceNumber: referenceNumber,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        modelContext.insert(payment)
        try? modelContext.save()

        Task {
            await notificationService.scheduleSalePaymentNotifications(for: sale, settings: settings)
        }

        let newBalance = sale.remainingBalancePaise
        appState.showToast("Recorded \(AEDCurrency.formatFils(amountPaise)). New balance: \(AEDCurrency.formatFils(newBalance)).")
        dismiss()
    }
}
