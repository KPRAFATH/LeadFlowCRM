import SwiftData
import SwiftUI

struct DraftInstallmentItem: Identifiable {
    let id = UUID()
    var dueDate: Date
    var amountText: String
}

enum InstallmentFrequency: String, CaseIterable, Identifiable {
    case monthly = "Monthly"
    case biweekly = "Every 2 Weeks"
    case weekly = "Weekly"

    var id: String { rawValue }
}

struct CreateSaleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    @Query(sort: \Lead.name) private var leads: [Lead]
    @Query private var existingSales: [Sale]

    let preselectedLead: Lead?
    let markLeadAsWon: Bool

    @State private var selectedLeadID: UUID?
    @State private var shouldMarkAsWon: Bool = true
    @State private var saleDate = Date()
    @State private var totalAmountText = ""
    @State private var invoiceNumber = ""
    @State private var notes = ""

    @State private var hasDueDate = true
    @State private var paymentDueDate = DubaiCalendar.calendar.date(byAdding: .day, value: 7, to: Date()) ?? Date()

    @State private var useInstallments = false
    @State private var installmentCount = 3
    @State private var firstInstallmentDate = DubaiCalendar.calendar.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    @State private var frequency: InstallmentFrequency = .monthly
    @State private var draftInstallments: [DraftInstallmentItem] = []

    @State private var validationError: String?

    private var selectedLead: Lead? {
        if let preselectedLead { return preselectedLead }
        guard let selectedLeadID else { return nil }
        return leads.first { $0.id == selectedLeadID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Create Sale")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Customer *") {
                    if let preselectedLead {
                        LabeledContent("Lead") {
                            Text("\(preselectedLead.name) (\(preselectedLead.phoneNumber))")
                                .fontWeight(.medium)
                        }
                    } else {
                        SearchableLeadPicker(
                            leads: leads,
                            selectedLeadID: $selectedLeadID
                        )
                    }

                    Text("Creating a sale automatically moves this lead to the Customers section.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Sale Details (AED)") {
                    DatePicker("Sale Date (\(DubaiCalendar.shortTimeZoneLabel))", selection: $saleDate, displayedComponents: .date)
                        .environment(\.timeZone, DubaiCalendar.timeZone)

                    TextField("Total Sale Amount (AED) *", text: $totalAmountText)
                        .monospacedDigit()

                    if let fils = AEDCurrency.parseToFils(totalAmountText), fils > 0 {
                        Text("Formatted: \(AEDCurrency.formatFils(fils))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        TextField("Invoice Number", text: $invoiceNumber)
                        Button("Auto") {
                            invoiceNumber = InvoiceGeneratorService.suggestedInvoiceNumber(existingSales: existingSales)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    TextField("Description / Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section("Payment Schedule") {
                    Toggle("Use installment schedule", isOn: $useInstallments)
                        .onChange(of: useInstallments) { _, enabled in
                            if enabled && draftInstallments.isEmpty {
                                generateInstallments()
                            }
                        }

                    if !useInstallments {
                        Toggle("Set payment due date", isOn: $hasDueDate)
                        if hasDueDate {
                            DatePicker("Payment Due Date (\(DubaiCalendar.shortTimeZoneLabel))", selection: $paymentDueDate, displayedComponents: .date)
                                .environment(\.timeZone, DubaiCalendar.timeZone)
                        }
                    } else {
                        Stepper("Installments: \(installmentCount)", value: $installmentCount, in: 2...24)
                        DatePicker("First Due Date (\(DubaiCalendar.shortTimeZoneLabel))", selection: $firstInstallmentDate, displayedComponents: .date)
                            .environment(\.timeZone, DubaiCalendar.timeZone)
                        Picker("Frequency", selection: $frequency) {
                            ForEach(InstallmentFrequency.allCases) { freq in
                                Text(freq.rawValue).tag(freq)
                            }
                        }
                        Button("Auto-Split Amount into Installments") {
                            generateInstallments()
                        }

                        ForEach($draftInstallments) { $item in
                            HStack {
                                DatePicker("Due", selection: $item.dueDate, displayedComponents: .date)
                                    .labelsHidden()
                                    .environment(\.timeZone, DubaiCalendar.timeZone)
                                TextField("Amount (AED)", text: $item.amountText)
                                    .monospacedDigit()
                            }
                        }
                    }
                }

                if let validationError {
                    Text(validationError)
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack(spacing: 10) {
                Spacer()
                Button("Create Sale") {
                    saveSale(openInvoiceAfter: false)
                }
                .buttonStyle(.bordered)

                Button {
                    saveSale(openInvoiceAfter: true)
                } label: {
                    Label("Create & Generate Invoice", systemImage: "doc.richtext")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 560, height: preselectedLead == nil ? 730 : 640)
        .onAppear {
            shouldMarkAsWon = markLeadAsWon
            if let lead = preselectedLead {
                selectedLeadID = lead.id
            }
            if invoiceNumber.isEmpty {
                invoiceNumber = InvoiceGeneratorService.suggestedInvoiceNumber(existingSales: existingSales)
            }
        }
    }

    private func generateInstallments() {
        let totalFils = AEDCurrency.parseToFils(totalAmountText) ?? 0
        let splits = totalFils > 0
            ? AEDCurrency.splitFils(totalFils, into: installmentCount)
            : Array(repeating: Int64(0), count: installmentCount)

        let cal = DubaiCalendar.calendar
        draftInstallments = (0..<installmentCount).map { idx in
            let date: Date
            switch frequency {
            case .monthly:
                date = cal.date(byAdding: .month, value: idx, to: firstInstallmentDate) ?? firstInstallmentDate
            case .biweekly:
                date = cal.date(byAdding: .day, value: idx * 14, to: firstInstallmentDate) ?? firstInstallmentDate
            case .weekly:
                date = cal.date(byAdding: .day, value: idx * 7, to: firstInstallmentDate) ?? firstInstallmentDate
            }
            let amountStr = splits[idx] > 0 ? AEDCurrency.formatPlainAmount(splits[idx]) : ""
            return DraftInstallmentItem(dueDate: date, amountText: amountStr)
        }
    }

    private func saveSale(openInvoiceAfter: Bool = false) {
        guard let lead = selectedLead else {
            validationError = "Please select a lead."
            return
        }
        guard let totalPaise = AEDCurrency.parseToFils(totalAmountText), totalPaise > 0 else {
            validationError = "Please enter a valid sale amount greater than AED 0."
            return
        }

        var validatedInstallments: [(Date, Int64)] = []
        if useInstallments {
            guard !draftInstallments.isEmpty else {
                validationError = "Generate or add at least 2 installments."
                return
            }
            var sum: Int64 = 0
            for (idx, item) in draftInstallments.enumerated() {
                guard let amt = AEDCurrency.parseToFils(item.amountText), amt > 0 else {
                    validationError = "Installment #\(idx + 1) must have a valid amount greater than AED 0."
                    return
                }
                sum += amt
                validatedInstallments.append((item.dueDate, amt))
            }
            if sum != totalPaise {
                validationError = "Installments total \(AEDCurrency.formatFils(sum)), which must equal the sale amount \(AEDCurrency.formatFils(totalPaise))."
                return
            }
        }

        validationError = nil

        let sale = Sale(
            lead: lead,
            saleDate: saleDate,
            totalAmountPaise: totalPaise,
            invoiceNumber: invoiceNumber,
            invoiceGenerated: openInvoiceAfter,
            invoiceGeneratedAt: openInvoiceAfter ? Date() : nil,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            paymentDueDate: (!useInstallments && hasDueDate) ? paymentDueDate : nil
        )
        modelContext.insert(sale)

        for (index, item) in validatedInstallments.enumerated() {
            let inst = Installment(
                sale: sale,
                installmentNumber: index + 1,
                dueDate: item.0,
                amountPaise: item.1
            )
            modelContext.insert(inst)
        }

        lead.status = .won
        if appState.selectedLeadID == lead.id {
            appState.selectedLeadID = nil
        }
        if appState.selectedProspectID == lead.id {
            appState.selectedProspectID = nil
        }
        appState.selectedClientID = lead.id

        try? modelContext.save()

        Task {
            await notificationService.scheduleSalePaymentNotifications(for: sale, settings: settings)
        }

        appState.openSale(sale)
        appState.showToast("Sale of \(AEDCurrency.formatFils(totalPaise)) created. \(lead.name) moved to Customers.")
        dismiss()
        if openInvoiceAfter {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                appState.activeSheet = .generateInvoice(sale)
            }
        }
    }
}
