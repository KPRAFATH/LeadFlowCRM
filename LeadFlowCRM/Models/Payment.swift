import Foundation
import SwiftData

@Model
final class Payment {
    var id: UUID = UUID()
    var sale: Sale?
    var amountPaise: Int64 = 0
    var paymentDate: Date = Date()
    var methodRaw: String = PaymentMethod.upi.rawValue
    var invoiceNumber: String = ""
    var referenceNumber: String = ""
    var notes: String = ""
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        sale: Sale? = nil,
        amountPaise: Int64,
        paymentDate: Date = Date(),
        method: PaymentMethod = .upi,
        invoiceNumber: String = "",
        referenceNumber: String = "",
        notes: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sale = sale
        self.amountPaise = max(0, amountPaise)
        self.paymentDate = paymentDate
        self.methodRaw = method.rawValue
        self.invoiceNumber = invoiceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        self.referenceNumber = referenceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes
        self.createdAt = createdAt
    }

    var method: PaymentMethod {
        get { PaymentMethod(rawValue: methodRaw) ?? .other }
        set { methodRaw = newValue.rawValue }
    }
}
