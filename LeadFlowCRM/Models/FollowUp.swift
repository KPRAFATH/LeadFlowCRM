import Foundation
import SwiftData

@Model
final class FollowUp {
    var id: UUID = UUID()
    var lead: Lead?
    var dueDate: Date = Date()
    var notes: String = ""
    var statusRaw: String = FollowUpStatus.pending.rawValue
    var completedAt: Date?
    var createdAt: Date = Date()
    var notificationIdentifier: String = ""

    init(
        id: UUID = UUID(),
        lead: Lead? = nil,
        dueDate: Date,
        notes: String = "",
        status: FollowUpStatus = .pending,
        completedAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.lead = lead
        self.dueDate = dueDate
        self.notes = notes
        self.statusRaw = status.rawValue
        self.completedAt = completedAt
        self.createdAt = createdAt
        self.notificationIdentifier = "followup-\(id.uuidString)"
    }

    var status: FollowUpStatus {
        get { FollowUpStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    func isOverdue(reference: Date = Date()) -> Bool {
        status == .pending && dueDate < reference
    }

    func isDueToday(reference: Date = Date()) -> Bool {
        status == .pending && DubaiCalendar.isToday(dueDate, reference: reference) && dueDate >= reference
    }

    func isUpcoming(withinDays days: Int, reference: Date = Date()) -> Bool {
        guard status == .pending else { return false }
        let endToday = DubaiCalendar.endOfDay(for: reference)
        let windowEnd = DubaiCalendar.endOfWindow(days: days, reference: reference)
        return dueDate > endToday && dueDate <= windowEnd
    }
}
