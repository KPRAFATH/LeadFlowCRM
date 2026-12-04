import Foundation
import SwiftData

@Model
final class Installment {
    var id: UUID = UUID()
    var sale: Sale?
    var installmentNumber: Int = 1
    var dueDate: Date = Date()
    var amountPaise: Int64 = 0
    var notes: String = ""
    var notificationIdentifier: String = ""

    init(
        id: UUID = UUID(),
        sale: Sale? = nil,
        installmentNumber: Int,
        dueDate: Date,
        amountPaise: Int64,
        notes: String = ""
    ) {
        self.id = id
        self.sale = sale
        self.installmentNumber = installmentNumber
        self.dueDate = dueDate
        self.amountPaise = max(0, amountPaise)
        self.notes = notes
        self.notificationIdentifier = "installment-\(id.uuidString)"
    }
}
