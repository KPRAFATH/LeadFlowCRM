import Foundation

enum ReportCategory: String, CaseIterable, Identifiable, Sendable {
    case leads = "Leads & Sales Reports"
    case accounts = "Accounts Reports"

    var id: String { rawValue }
}

enum ReportType: String, CaseIterable, Identifiable, Sendable {
    case calls = "Calls"
    case dailyCalls = "Daily Calls"
    case dailySales = "Sales"
    case paymentsReceived = "Payments"
    case expenses = "Expenses"
    case profitAndLoss = "P&L"
    case trialBalance = "Trial Balance"
    case cashFlow = "Cash Flow"
    case accountsReceivable = "AR"
    case accountsPayable = "AP"
    case balanceSheet = "Balance Sheet"
    case outstandingPayments = "Outstanding"
    case lostLeads = "Lost"
    case allLeads = "All Leads"

    var id: String { rawValue }

    var category: ReportCategory {
        switch self {
        case .calls, .dailyCalls, .dailySales, .paymentsReceived, .outstandingPayments, .lostLeads, .allLeads:
            return .leads
        case .expenses, .profitAndLoss, .trialBalance, .cashFlow, .accountsReceivable, .accountsPayable, .balanceSheet:
            return .accounts
        }
    }

    static func reports(for category: ReportCategory) -> [ReportType] {
        switch category {
        case .leads:
            return [.calls, .dailyCalls, .dailySales, .paymentsReceived, .outstandingPayments, .lostLeads, .allLeads]
        case .accounts:
            return [.expenses, .profitAndLoss, .trialBalance, .cashFlow, .accountsReceivable, .accountsPayable, .balanceSheet]
        }
    }
}

struct DailyCallsDaySummary: Identifiable, Sendable {
    let dayKey: String
    let displayDate: String
    let totalCalls: Int
    let connectedCount: Int
    let noAnswerCount: Int
    let busyCount: Int
    let callbackRequestedCount: Int
    let notInterestedCount: Int
    let wrongNumberCount: Int

    var id: String { dayKey }
}

struct DailyCallsReportResult: Sendable {
    let totalCalls: Int
    let outcomeCounts: [CallOutcome: Int]
    let dailyBreakdown: [DailyCallsDaySummary]
}

struct DailySalesDaySummary: Identifiable, Sendable {
    let dayKey: String
    let displayDate: String
    let salesCount: Int
    let totalSaleValuePaise: Int64

    var id: String { dayKey }
}

struct DailySalesReportResult: Sendable {
    let salesCount: Int
    let totalSaleValuePaise: Int64
    let dailyBreakdown: [DailySalesDaySummary]
}

struct PaymentsReceivedDaySummary: Identifiable, Sendable {
    let dayKey: String
    let displayDate: String
    let paymentCount: Int
    let totalReceivedPaise: Int64

    var id: String { dayKey }
}

struct PaymentReportRow: Identifiable, Sendable {
    let id: UUID
    let saleID: UUID?
    let paymentDate: Date
    let leadName: String
    let invoiceNumber: String
    let descriptionText: String
    let paymentMethod: PaymentMethod
    let amountPaise: Int64
}

struct PaymentsReceivedReportResult: Sendable {
    let paymentCount: Int
    let totalReceivedPaise: Int64
    let methodTotalsPaise: [PaymentMethod: Int64]
    let dailyBreakdown: [PaymentsReceivedDaySummary]
    let rows: [PaymentReportRow]
}

struct OutstandingSaleRow: Identifiable, Sendable {
    let saleID: UUID
    let leadID: UUID?
    let leadName: String
    let leadPhone: String
    let saleDate: Date
    let totalAmountPaise: Int64
    let totalPaidPaise: Int64
    let remainingBalancePaise: Int64
    let nextDueDate: Date?
    let overdueAmountPaise: Int64
    let paymentStatus: PaymentStatus

    var id: UUID { saleID }
    var isOverdue: Bool { overdueAmountPaise > 0 }
}

struct OutstandingReportResult: Sendable {
    let totalOutstandingPaise: Int64
    let totalOverduePaise: Int64
    let unpaidCount: Int
    let overdueCount: Int
    let rows: [OutstandingSaleRow]
}

struct LostLeadRow: Identifiable, Sendable {
    let leadID: UUID
    let name: String
    let phoneNumber: String
    let education: String
    let reason: String
    let lostDate: Date

    var id: UUID { leadID }
}

struct LostLeadsReportResult: Sendable {
    let totalLostCount: Int
    let wrongNumberCount: Int
    let notInterestedCount: Int
    let otherCount: Int
    let rows: [LostLeadRow]
}

enum ReportService {
    static func buildDailyCallsReport(
        calls: [CallLog],
        from startDate: Date,
        to endDate: Date
    ) -> DailyCallsReportResult {
        let rangeStart = DubaiCalendar.startOfDay(for: startDate)
        let rangeEnd = DubaiCalendar.endOfDay(for: endDate)

        let filtered = calls.filter { $0.callDate >= rangeStart && $0.callDate <= rangeEnd }

        var totalOutcomeCounts: [CallOutcome: Int] = [:]
        for outcome in CallOutcome.allCases {
            totalOutcomeCounts[outcome] = 0
        }

        var groupedByDay: [String: [CallLog]] = [:]
        for call in filtered {
            totalOutcomeCounts[call.outcome, default: 0] += 1
            let key = DubaiCalendar.dayKey(for: call.callDate)
            groupedByDay[key, default: []].append(call)
        }

        let daily = groupedByDay.keys.sorted(by: >).map { key -> DailyCallsDaySummary in
            let dayCalls = groupedByDay[key] ?? []
            let display = DubaiCalendar.dateFromDayKey(key).map(DubaiCalendar.formatDate) ?? key
            return DailyCallsDaySummary(
                dayKey: key,
                displayDate: display,
                totalCalls: dayCalls.count,
                connectedCount: dayCalls.filter { $0.outcome == .connected }.count,
                noAnswerCount: dayCalls.filter { $0.outcome == .noAnswer }.count,
                busyCount: dayCalls.filter { $0.outcome == .busy }.count,
                callbackRequestedCount: dayCalls.filter { $0.outcome == .callbackRequested }.count,
                notInterestedCount: dayCalls.filter { $0.outcome == .notInterested }.count,
                wrongNumberCount: dayCalls.filter { $0.outcome == .wrongNumber }.count
            )
        }

        return DailyCallsReportResult(
            totalCalls: filtered.count,
            outcomeCounts: totalOutcomeCounts,
            dailyBreakdown: daily
        )
    }

    static func buildDailySalesReport(
        sales: [Sale],
        from startDate: Date,
        to endDate: Date
    ) -> DailySalesReportResult {
        let rangeStart = DubaiCalendar.startOfDay(for: startDate)
        let rangeEnd = DubaiCalendar.endOfDay(for: endDate)

        let filtered = sales.filter { $0.saleDate >= rangeStart && $0.saleDate <= rangeEnd }
        var grouped: [String: [Sale]] = [:]
        for sale in filtered {
            let key = DubaiCalendar.dayKey(for: sale.saleDate)
            grouped[key, default: []].append(sale)
        }

        let daily = grouped.keys.sorted(by: >).map { key -> DailySalesDaySummary in
            let daySales = grouped[key] ?? []
            let display = DubaiCalendar.dateFromDayKey(key).map(DubaiCalendar.formatDate) ?? key
            let sum = daySales.reduce(Int64(0)) { $0 + $1.totalAmountPaise }
            return DailySalesDaySummary(
                dayKey: key,
                displayDate: display,
                salesCount: daySales.count,
                totalSaleValuePaise: sum
            )
        }

        let totalValue = filtered.reduce(Int64(0)) { $0 + $1.totalAmountPaise }
        return DailySalesReportResult(
            salesCount: filtered.count,
            totalSaleValuePaise: totalValue,
            dailyBreakdown: daily
        )
    }

    static func buildPaymentsReceivedReport(
        payments: [Payment],
        from startDate: Date,
        to endDate: Date
    ) -> PaymentsReceivedReportResult {
        let rangeStart = DubaiCalendar.startOfDay(for: startDate)
        let rangeEnd = DubaiCalendar.endOfDay(for: endDate)

        let filtered = payments.filter { $0.paymentDate >= rangeStart && $0.paymentDate <= rangeEnd }

        var methodTotals: [PaymentMethod: Int64] = [:]
        for method in PaymentMethod.allCases {
            methodTotals[method] = 0
        }

        var grouped: [String: [Payment]] = [:]
        for payment in filtered {
            methodTotals[payment.method, default: 0] += payment.amountPaise
            let key = DubaiCalendar.dayKey(for: payment.paymentDate)
            grouped[key, default: []].append(payment)
        }

        let daily = grouped.keys.sorted(by: >).map { key -> PaymentsReceivedDaySummary in
            let dayPayments = grouped[key] ?? []
            let display = DubaiCalendar.dateFromDayKey(key).map(DubaiCalendar.formatDate) ?? key
            let sum = dayPayments.reduce(Int64(0)) { $0 + $1.amountPaise }
            return PaymentsReceivedDaySummary(
                dayKey: key,
                displayDate: display,
                paymentCount: dayPayments.count,
                totalReceivedPaise: sum
            )
        }

        let rows = filtered
            .sorted { $0.paymentDate > $1.paymentDate }
            .map { payment -> PaymentReportRow in
                let resolvedInvoice: String = {
                    if !payment.invoiceNumber.isEmpty { return payment.invoiceNumber }
                    if let saleInvoice = payment.sale?.invoiceNumber, !saleInvoice.isEmpty { return saleInvoice }
                    return payment.referenceNumber
                }()

                let resolvedDescription: String = {
                    let trimmedPaymentNotes = payment.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedPaymentNotes.isEmpty { return trimmedPaymentNotes }
                    if let saleNotes = payment.sale?.notes.trimmingCharacters(in: .whitespacesAndNewlines), !saleNotes.isEmpty {
                        return saleNotes
                    }
                    return payment.sale?.lead?.productOrService ?? ""
                }()

                return PaymentReportRow(
                    id: payment.id,
                    saleID: payment.sale?.id,
                    paymentDate: payment.paymentDate,
                    leadName: payment.sale?.lead?.name ?? "Unknown",
                    invoiceNumber: resolvedInvoice,
                    descriptionText: resolvedDescription,
                    paymentMethod: payment.method,
                    amountPaise: payment.amountPaise
                )
            }

        let totalReceived = filtered.reduce(Int64(0)) { $0 + $1.amountPaise }
        return PaymentsReceivedReportResult(
            paymentCount: filtered.count,
            totalReceivedPaise: totalReceived,
            methodTotalsPaise: methodTotals,
            dailyBreakdown: daily,
            rows: rows
        )
    }

    static func buildOutstandingReport(
        sales: [Sale],
        reference: Date = Date()
    ) -> OutstandingReportResult {
        let openSales = sales.filter { $0.remainingBalancePaise > 0 }
        let rows = openSales.map { sale -> OutstandingSaleRow in
            OutstandingSaleRow(
                saleID: sale.id,
                leadID: sale.lead?.id,
                leadName: sale.lead?.name ?? "Unknown Lead",
                leadPhone: sale.lead?.phoneNumber ?? "",
                saleDate: sale.saleDate,
                totalAmountPaise: sale.totalAmountPaise,
                totalPaidPaise: sale.totalPaidPaise,
                remainingBalancePaise: sale.remainingBalancePaise,
                nextDueDate: sale.nextPaymentDueDate,
                overdueAmountPaise: sale.overdueAmountPaise(reference: reference),
                paymentStatus: sale.paymentStatus
            )
        }
        .sorted { lhs, rhs in
            if lhs.isOverdue != rhs.isOverdue {
                return lhs.isOverdue && !rhs.isOverdue
            }
            let d1 = lhs.nextDueDate ?? Date.distantFuture
            let d2 = rhs.nextDueDate ?? Date.distantFuture
            return d1 < d2
        }

        let totalOutstanding = rows.reduce(Int64(0)) { $0 + $1.remainingBalancePaise }
        let totalOverdue = rows.reduce(Int64(0)) { $0 + $1.overdueAmountPaise }
        let overdueCount = rows.filter(\.isOverdue).count

        return OutstandingReportResult(
            totalOutstandingPaise: totalOutstanding,
            totalOverduePaise: totalOverdue,
            unpaidCount: rows.count,
            overdueCount: overdueCount,
            rows: rows
        )
    }

    static func buildLostLeadsReport(leads: [Lead]) -> LostLeadsReportResult {
        let lostLeads = leads.filter { $0.status == .lost }
        var wrongNumberCount = 0
        var notInterestedCount = 0
        var otherCount = 0

        let rows = lostLeads.map { lead -> LostLeadRow in
            let resolvedReason: String = {
                let explicit = lead.lostReason.trimmingCharacters(in: .whitespacesAndNewlines)
                if !explicit.isEmpty { return explicit }
                if let lastWrongOrLost = lead.callLogs
                    .sorted(by: { $0.callDate > $1.callDate })
                    .first(where: { $0.outcome == .wrongNumber || $0.outcome == .notInterested }) {
                    return lastWrongOrLost.outcome.rawValue
                }
                return "Lost"
            }()

            let lower = resolvedReason.lowercased()
            if lower.contains("wrong") {
                wrongNumberCount += 1
            } else if lower.contains("not interested") {
                notInterestedCount += 1
            } else {
                otherCount += 1
            }

            let date = lead.lostAt ?? lead.lastContactedAt ?? lead.createdAt
            return LostLeadRow(
                leadID: lead.id,
                name: lead.name,
                phoneNumber: lead.phoneNumber,
                education: lead.company,
                reason: resolvedReason,
                lostDate: date
            )
        }
        .sorted { $0.lostDate > $1.lostDate }

        return LostLeadsReportResult(
            totalLostCount: rows.count,
            wrongNumberCount: wrongNumberCount,
            notInterestedCount: notInterestedCount,
            otherCount: otherCount,
            rows: rows
        )
    }

    // MARK: - Excel-compatible CSV Exports

    static func exportDailyCallsCSV(result: DailyCallsReportResult) -> String {
        let tz = DubaiCalendar.shortTimeZoneLabel
        let headers = [
            "Date (\(tz))", "Total Calls", "Connected", "No Answer",
            "Busy", "Callback Requested", "Not Interested", "Wrong Number"
        ]
        let rows = result.dailyBreakdown.map { day in
            [
                day.displayDate,
                "\(day.totalCalls)",
                "\(day.connectedCount)",
                "\(day.noAnswerCount)",
                "\(day.busyCount)",
                "\(day.callbackRequestedCount)",
                "\(day.notInterestedCount)",
                "\(day.wrongNumberCount)"
            ]
        }
        return CSVParser.encodeCSV(headers: headers, rows: rows)
    }

    static func exportDailySalesCSV(sales: [Sale], from startDate: Date, to endDate: Date) -> String {
        let rangeStart = DubaiCalendar.startOfDay(for: startDate)
        let rangeEnd = DubaiCalendar.endOfDay(for: endDate)
        let filtered = sales
            .filter { $0.saleDate >= rangeStart && $0.saleDate <= rangeEnd }
            .sorted { $0.saleDate > $1.saleDate }

        let tz = DubaiCalendar.shortTimeZoneLabel
        let headers = [
            "Sale Date (\(tz))", "Lead Name", "Phone Number", "Sale Amount (AED)",
            "Paid So Far (AED)", "Remaining Balance (AED)", "Payment Status", "Next Due Date", "Notes"
        ]
        let rows = filtered.map { sale in
            [
                DubaiCalendar.formatDate(sale.saleDate),
                sale.lead?.name ?? "Unknown",
                sale.lead?.phoneNumber ?? "",
                AEDCurrency.formatPlainAmount(sale.totalAmountPaise),
                AEDCurrency.formatPlainAmount(sale.totalPaidPaise),
                AEDCurrency.formatPlainAmount(sale.remainingBalancePaise),
                sale.paymentStatus.rawValue,
                sale.nextPaymentDueDate.map(DubaiCalendar.formatDate) ?? "",
                sale.notes
            ]
        }
        return CSVParser.encodeCSV(headers: headers, rows: rows)
    }

    static func exportPaymentsReceivedCSV(payments: [Payment], from startDate: Date, to endDate: Date) -> String {
        let report = buildPaymentsReceivedReport(payments: payments, from: startDate, to: endDate)
        let headers = [
            "Name", "Date", "Payment Collected (AED)",
            "Payment Type", "Invoice", "Description"
        ]
        let rows = report.rows.map { row in
            [
                row.leadName,
                DubaiCalendar.formatDate(row.paymentDate),
                AEDCurrency.formatPlainAmount(row.amountPaise),
                row.paymentMethod.rawValue,
                row.invoiceNumber,
                row.descriptionText
            ]
        }
        return CSVParser.encodeCSV(headers: headers, rows: rows)
    }

    static func exportOutstandingCSV(result: OutstandingReportResult) -> String {
        let tz = DubaiCalendar.shortTimeZoneLabel
        let headers = [
            "Lead Name", "Phone Number", "Sale Date (\(tz))", "Total Sale (AED)",
            "Total Paid (AED)", "Remaining Balance (AED)", "Overdue Amount (AED)",
            "Next Due Date", "Payment Status", "Overdue"
        ]
        let rows = result.rows.map { row in
            [
                row.leadName,
                row.leadPhone,
                DubaiCalendar.formatDate(row.saleDate),
                AEDCurrency.formatPlainAmount(row.totalAmountPaise),
                AEDCurrency.formatPlainAmount(row.totalPaidPaise),
                AEDCurrency.formatPlainAmount(row.remainingBalancePaise),
                AEDCurrency.formatPlainAmount(row.overdueAmountPaise),
                row.nextDueDate.map(DubaiCalendar.formatDate) ?? "",
                row.paymentStatus.rawValue,
                row.isOverdue ? "Yes" : "No"
            ]
        }
        return CSVParser.encodeCSV(headers: headers, rows: rows)
    }

    static func exportLostLeadsCSV(result: LostLeadsReportResult) -> String {
        let headers = ["Name", "Phone Number", "Education", "Mentioned Reason", "Date"]
        let rows = result.rows.map { row in
            [
                row.name,
                row.phoneNumber,
                row.education,
                row.reason,
                DubaiCalendar.formatDateTime(row.lostDate)
            ]
        }
        return CSVParser.encodeCSV(headers: headers, rows: rows)
    }
}
