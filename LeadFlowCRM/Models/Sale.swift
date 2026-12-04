import Foundation
import SwiftData

@Model
final class Sale {
    var id: UUID = UUID()
    var lead: Lead?
    var saleDate: Date = Date()
    var totalAmountPaise: Int64 = 0
    var invoiceNumber: String = ""
    var invoiceGenerated: Bool = false
    var invoiceGeneratedAt: Date?
    var notes: String = ""
    var paymentDueDate: Date?
    var createdAt: Date = Date()
    var notificationIdentifier: String = ""

    @Relationship(deleteRule: .cascade, inverse: \Payment.sale)
    var payments: [Payment] = []

    @Relationship(deleteRule: .cascade, inverse: \Installment.sale)
    var installments: [Installment] = []

    init(
        id: UUID = UUID(),
        lead: Lead? = nil,
        saleDate: Date = Date(),
        totalAmountPaise: Int64,
        invoiceNumber: String = "",
        invoiceGenerated: Bool = false,
        invoiceGeneratedAt: Date? = nil,
        notes: String = "",
        paymentDueDate: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.lead = lead
        self.saleDate = saleDate
        self.totalAmountPaise = max(0, totalAmountPaise)
        self.invoiceNumber = invoiceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        self.invoiceGenerated = invoiceGenerated
        self.invoiceGeneratedAt = invoiceGeneratedAt
        self.notes = notes
        self.paymentDueDate = paymentDueDate
        self.createdAt = createdAt
        self.notificationIdentifier = "sale-payment-\(id.uuidString)"
    }

    var totalPaidPaise: Int64 {
        payments.reduce(0) { $0 + $1.amountPaise }
    }

    var remainingBalancePaise: Int64 {
        max(0, totalAmountPaise - totalPaidPaise)
    }

    var overpaidPaise: Int64 {
        max(0, totalPaidPaise - totalAmountPaise)
    }

    var paymentStatus: PaymentStatus {
        let paid = totalPaidPaise
        if paid <= 0 {
            return .unpaid
        } else if paid < totalAmountPaise {
            return .partiallyPaid
        } else {
            return .paid
        }
    }

    var sortedPayments: [Payment] {
        payments.sorted { $0.paymentDate > $1.paymentDate }
    }

    var sortedInstallments: [Installment] {
        installments.sorted {
            if $0.dueDate == $1.dueDate {
                return $0.installmentNumber < $1.installmentNumber
            }
            return $0.dueDate < $1.dueDate
        }
    }

    struct InstallmentAllocation: Identifiable {
        let installment: Installment
        let paidPaise: Int64
        let remainingPaise: Int64
        var id: UUID { installment.id }
        var isPaid: Bool { remainingPaise <= 0 }
    }

    var installmentAllocations: [InstallmentAllocation] {
        var available = totalPaidPaise
        return sortedInstallments.map { installment in
            let applied = min(installment.amountPaise, max(0, available))
            available -= applied
            let remaining = max(0, installment.amountPaise - applied)
            return InstallmentAllocation(
                installment: installment,
                paidPaise: applied,
                remainingPaise: remaining
            )
        }
    }

    var nextPaymentDueDate: Date? {
        guard remainingBalancePaise > 0 else { return nil }
        if !installments.isEmpty {
            if let firstUnpaid = installmentAllocations.first(where: { !$0.isPaid }) {
                return firstUnpaid.installment.dueDate
            }
        }
        return paymentDueDate
    }

    func overdueAmountPaise(reference: Date = Date()) -> Int64 {
        guard remainingBalancePaise > 0 else { return 0 }
        if !installments.isEmpty {
            let overdueInstallmentTotal = installmentAllocations
                .filter { !$0.isPaid && DubaiCalendar.isDateOverdue($0.installment.dueDate, reference: reference) }
                .reduce(Int64(0)) { $0 + $1.remainingPaise }
            return min(remainingBalancePaise, overdueInstallmentTotal)
        }
        if let due = paymentDueDate, DubaiCalendar.isDateOverdue(due, reference: reference) {
            return remainingBalancePaise
        }
        return 0
    }

    func isPaymentOverdue(reference: Date = Date()) -> Bool {
        overdueAmountPaise(reference: reference) > 0
    }

    func isPaymentDueToday(reference: Date = Date()) -> Bool {
        guard remainingBalancePaise > 0, let due = nextPaymentDueDate else { return false }
        return DubaiCalendar.isToday(due, reference: reference)
    }

    func isPaymentDueSoon(withinDays days: Int, reference: Date = Date()) -> Bool {
        guard remainingBalancePaise > 0, let due = nextPaymentDueDate else { return false }
        let startToday = DubaiCalendar.startOfDay(for: reference)
        let windowEnd = DubaiCalendar.endOfWindow(days: days, reference: reference)
        return due >= startToday && due <= windowEnd
    }
}
