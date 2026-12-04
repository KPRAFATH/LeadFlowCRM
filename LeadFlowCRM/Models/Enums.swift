import Foundation
import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case dashboard = "Dashboard"
    case leads = "Leads"
    case prospects = "Prospects"
    case scheduleMeeting = "Schedule Meeting"
    case clients = "Customers"
    case followUps = "Follow-ups"
    case calls = "Calls"
    case sales = "Sales"
    case invoices = "Invoices"
    case payments = "Payments"
    case expenses = "Expenses"
    case chartOfAccounts = "Chart of Accounts"
    case salesAndPayments = "Invoices & Payments"
    case reports = "Reports"
    case settings = "Settings"

    static let mainMenuItems: [SidebarItem] = [
        .dashboard, .leads, .prospects, .followUps, .scheduleMeeting, .clients, .sales, .invoices, .payments, .expenses, .chartOfAccounts, .reports
    ]

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .leads: return "person.2"
        case .prospects: return "person.crop.circle.badge.clock"
        case .scheduleMeeting: return "calendar.badge.plus"
        case .clients: return "person.crop.circle.badge.checkmark"
        case .followUps: return "calendar.badge.clock"
        case .calls: return "phone.arrow.up.right"
        case .sales: return "bag"
        case .invoices: return "doc.richtext"
        case .payments: return "banknote"
        case .expenses: return "creditcard"
        case .chartOfAccounts: return "list.bullet.rectangle"
        case .salesAndPayments: return "doc.text.below.ecg"
        case .reports: return "chart.bar.doc.horizontal"
        case .settings: return "gearshape"
        }
    }
}

enum ProspectStage: String, CaseIterable, Codable, Identifiable, Sendable {
    case documentReceive = "Document Receive"
    case overviewSchedule = "Overview Schedule"
    case meetingSchedule = "Meeting Schedule"
    case meetingDone = "Meeting Done"

    var id: String { rawValue }
}

enum LeadStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case newUncalled = "New / Uncalled"
    case noAnswer = "No Answer"
    case contacted = "Contacted"
    case followUp = "Follow-up"
    case won = "Won"
    case lost = "Lost"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .newUncalled: return .blue
        case .noAnswer: return .orange
        case .contacted: return .teal
        case .followUp: return .indigo
        case .won: return .green
        case .lost: return .secondary
        }
    }

    var icon: String {
        switch self {
        case .newUncalled: return "sparkles"
        case .noAnswer: return "phone.down"
        case .contacted: return "phone.connection"
        case .followUp: return "clock.arrow.circlepath"
        case .won: return "checkmark.seal.fill"
        case .lost: return "xmark.circle"
        }
    }

    static func parseFlexible(_ value: String) -> LeadStatus? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "/", with: " ")
            .split(separator: " ")
            .joined(separator: " ")

        switch normalized {
        case "new", "uncalled", "new uncalled", "fresh":
            return .newUncalled
        case "no answer", "noanswer", "unanswered", "busy", "missed":
            return .noAnswer
        case "contacted", "called", "reached", "connected", "prospect":
            return .contacted
        case "follow up", "followup", "callback", "pending":
            return .followUp
        case "won", "closed won", "converted", "customer", "client":
            return .won
        case "lost", "closed lost", "dead", "not interested":
            return .lost
        default:
            return LeadStatus.allCases.first { $0.rawValue.lowercased() == trimmed.lowercased() }
        }
    }
}

enum CallOutcome: String, CaseIterable, Codable, Identifiable, Sendable {
    case connected = "Connected"
    case noAnswer = "No Answer"
    case busy = "Busy"
    case callbackRequested = "Callback Requested"
    case notInterested = "Not Interested"
    case wrongNumber = "Wrong Number"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .connected: return .green
        case .noAnswer: return .orange
        case .busy: return .yellow
        case .callbackRequested: return .blue
        case .notInterested: return .secondary
        case .wrongNumber: return .red
        }
    }

    var icon: String {
        switch self {
        case .connected: return "phone.fill.checkmark"
        case .noAnswer: return "phone.down"
        case .busy: return "phone.badge.waveform"
        case .callbackRequested: return "phone.arrow.down.left"
        case .notInterested: return "hand.raised"
        case .wrongNumber: return "exclamationmark.triangle"
        }
    }

    var isConnected: Bool {
        self == .connected || self == .callbackRequested
    }

    var isUnanswered: Bool {
        self == .noAnswer || self == .busy
    }
}

enum FollowUpStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case pending = "Pending"
    case completed = "Completed"
    case cancelled = "Cancelled"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .pending: return .orange
        case .completed: return .green
        case .cancelled: return .secondary
        }
    }

    var icon: String {
        switch self {
        case .pending: return "clock"
        case .completed: return "checkmark.circle.fill"
        case .cancelled: return "slash.circle"
        }
    }
}

enum PaymentMethod: String, CaseIterable, Codable, Identifiable, Sendable {
    case cash = "Cash"
    case bankTransfer = "Bank Transfer"
    case upi = "UPI"
    case card = "Card"
    case other = "Other"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .cash: return "banknote"
        case .bankTransfer: return "building.columns"
        case .upi: return "qrcode"
        case .card: return "creditcard"
        case .other: return "ellipsis.circle"
        }
    }
}

enum PaymentStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case unpaid = "Unpaid"
    case partiallyPaid = "Partially Paid"
    case paid = "Paid"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .unpaid: return .red
        case .partiallyPaid: return .orange
        case .paid: return .green
        }
    }
}

enum DuplicateHandlingMode: String, CaseIterable, Identifiable, Sendable {
    case skip = "Skip Duplicate"
    case update = "Update Existing"
    case importAnyway = "Import Anyway"

    var id: String { rawValue }
}
