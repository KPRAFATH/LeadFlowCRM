import Foundation
import SwiftData

@Model
final class CallLog {
    var id: UUID = UUID()
    var lead: Lead?
    var callDate: Date = Date()
    var outcomeRaw: String = CallOutcome.connected.rawValue
    var notes: String = ""
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        lead: Lead? = nil,
        callDate: Date = Date(),
        outcome: CallOutcome = .connected,
        notes: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.lead = lead
        self.callDate = callDate
        self.outcomeRaw = outcome.rawValue
        self.notes = notes
        self.createdAt = createdAt
    }

    var outcome: CallOutcome {
        get { CallOutcome(rawValue: outcomeRaw) ?? .connected }
        set { outcomeRaw = newValue.rawValue }
    }
}
