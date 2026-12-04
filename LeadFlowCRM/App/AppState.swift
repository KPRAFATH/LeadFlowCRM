import Foundation
import Observation
import SwiftUI

enum ProspectActionKind: String, Identifiable {
    case documentReceived = "Document Received"
    case overviewSchedule = "Overview Schedule"
    case meetingSchedule = "Meeting Schedule"
    case meetingDone = "Meeting Done"

    var id: String { rawValue }
}

enum ActiveSheet: Identifiable {
    case addLead
    case editLead(Lead)
    case importLeads
    case logCall(Lead?)
    case markNoAnswer(Lead)
    case markLost(Lead, initialReason: String)
    case moveToProspect(Lead)
    case prospectAction(Lead, ProspectActionKind)
    case addFollowUp(Lead?)
    case editFollowUp(FollowUp)
    case createSale(Lead?, markAsWon: Bool)
    case recordPayment(Sale)
    case generateInvoice(Sale)

    var id: String {
        switch self {
        case .addLead: return "addLead"
        case .editLead(let lead): return "editLead-\(lead.id)"
        case .importLeads: return "importLeads"
        case .logCall(let lead): return "logCall-\(lead?.id.uuidString ?? "none")"
        case .markNoAnswer(let lead): return "markNoAnswer-\(lead.id)"
        case .markLost(let lead, let reason): return "markLost-\(lead.id)-\(reason)"
        case .moveToProspect(let lead): return "moveToProspect-\(lead.id)"
        case .prospectAction(let lead, let kind): return "prospectAction-\(lead.id)-\(kind.id)"
        case .addFollowUp(let lead): return "addFollowUp-\(lead?.id.uuidString ?? "none")"
        case .editFollowUp(let fu): return "editFollowUp-\(fu.id)"
        case .createSale(let lead, let mark): return "createSale-\(lead?.id.uuidString ?? "none")-\(mark)"
        case .recordPayment(let sale): return "recordPayment-\(sale.id)"
        case .generateInvoice(let sale): return "generateInvoice-\(sale.id)"
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case error
        case info
    }

    let id = UUID()
    let kind: Kind
    let text: String
}

@Observable
@MainActor
final class AppState {
    var selectedSidebarItem: SidebarItem = .dashboard
    var selectedLeadID: UUID?
    var selectedProspectID: UUID?
    var selectedClientID: UUID?
    var selectedSalesTabID: UUID?
    var selectedSaleID: UUID?
    var selectedInvoiceSaleID: UUID?
    var selectedFollowUpID: UUID?

    var leadsSearchText: String = ""
    var leadsSectionTab: LeadsSectionTab = .newLeads
    var leadsStatusFilter: LeadStatus? = nil
    var leadsSourceFilter: String = "All"
    var leadsDatePreset: DateRangePreset = .allTime

    var prospectsSearchText: String = ""
    var prospectsSectionTab: ProspectStage = .documentReceive
    var prospectsStatusFilter: LeadStatus? = nil

    var clientsSearchText: String = ""

    var salesTabSearchText: String = ""
    var salesTabFilterSelection: SaleFilterOption = .all

    var followUpAudienceTab: FollowUpAudienceTab = .lead
    var followUpFilterSelection: FollowUpFilterTab = .allPending
    var scheduleHubTab: ScheduleHubTab = .followUps
    var selectedReportCategory: ReportCategory = .leads
    var selectedReport: ReportType = .calls

    var callsSearchText: String = ""
    var callsOutcomeFilter: CallOutcome? = nil
    var callsDatePreset: DateRangePreset = .allTime

    var saleSearchText: String = ""
    var saleFilterSelection: SaleFilterOption = .all
    var invoicePaymentSection: InvoicePaymentSection = .payments

    var invoicesSearchText: String = ""
    var invoicesFilterSelection: SaleFilterOption = .all

    var activeSheet: ActiveSheet?
    var toast: ToastMessage?

    func showToast(_ text: String, kind: ToastMessage.Kind = .success) {
        let message = ToastMessage(kind: kind, text: text)
        toast = message
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if self.toast?.id == message.id {
                self.toast = nil
            }
        }
    }

    func openLead(_ lead: Lead) {
        if lead.isClient {
            openClient(lead)
            return
        }
        if lead.isProspect {
            openProspect(lead)
            return
        }
        leadsSearchText = ""
        leadsStatusFilter = nil
        leadsSourceFilter = "All"
        leadsDatePreset = .allTime
        selectedLeadID = lead.id
        selectedSidebarItem = .leads
    }

    func openProspect(_ prospect: Lead) {
        prospectsSearchText = ""
        prospectsStatusFilter = nil
        prospectsSectionTab = prospect.prospectStage
        selectedProspectID = prospect.id
        selectedSidebarItem = .prospects
    }

    func openClient(_ client: Lead) {
        clientsSearchText = ""
        selectedClientID = client.id
        selectedSidebarItem = .clients
    }

    func openLead(id: UUID?) {
        guard let id else { return }
        leadsSearchText = ""
        leadsStatusFilter = nil
        leadsSourceFilter = "All"
        leadsDatePreset = .allTime
        selectedLeadID = id
        selectedSidebarItem = .leads
    }

    func openLeads(status: LeadStatus? = nil, section: LeadsSectionTab = .newLeads, datePreset: DateRangePreset = .allTime) {
        leadsSearchText = ""
        leadsStatusFilter = status
        leadsSectionTab = status == .noAnswer ? .noAnswer : section
        leadsSourceFilter = "All"
        leadsDatePreset = datePreset
        selectedSidebarItem = .leads
    }

    func openSale(_ sale: Sale) {
        saleSearchText = ""
        saleFilterSelection = .all
        invoicePaymentSection = .payments
        selectedSaleID = sale.id
        selectedSidebarItem = .payments
    }

    func openSale(id: UUID) {
        saleSearchText = ""
        saleFilterSelection = .all
        invoicePaymentSection = .payments
        selectedSaleID = id
        selectedSidebarItem = .payments
    }

    func openSales(filter: SaleFilterOption) {
        saleSearchText = ""
        saleFilterSelection = filter
        invoicePaymentSection = .payments
        selectedSidebarItem = .payments
    }

    func openSalesSection(filter: SaleFilterOption = .all) {
        salesTabSearchText = ""
        salesTabFilterSelection = filter
        selectedSidebarItem = .sales
    }

    func openInvoice(_ sale: Sale) {
        invoicesSearchText = ""
        invoicesFilterSelection = .all
        invoicePaymentSection = .invoices
        selectedInvoiceSaleID = sale.id
        selectedSidebarItem = .invoices
    }

    func openFollowUp(_ followUp: FollowUp, filterTab: FollowUpFilterTab? = nil) {
        selectedFollowUpID = followUp.id
        if let filterTab {
            followUpFilterSelection = filterTab
        }
        selectedSidebarItem = .followUps
    }

    func openFollowUps(filterTab: FollowUpFilterTab) {
        followUpFilterSelection = filterTab
        selectedSidebarItem = .followUps
    }

    func openCalls(outcome: CallOutcome? = nil, datePreset: DateRangePreset = .allTime) {
        callsSearchText = ""
        callsOutcomeFilter = outcome
        callsDatePreset = datePreset
        selectedReportCategory = .leads
        selectedReport = .calls
        selectedSidebarItem = .reports
    }
}

enum LeadsSectionTab: String, CaseIterable, Identifiable {
    case newLeads = "New Leads"
    case scheduleNextTime = "Schedule Next Time"
    case noAnswer = "No Answer"

    var id: String { rawValue }
}

enum ScheduleHubTab: String, CaseIterable, Identifiable {
    case followUps = "Follow-ups"
    case meetings = "Schedule Meeting"

    var id: String { rawValue }
}

enum FollowUpAudienceTab: String, CaseIterable, Identifiable {
    case lead = "Lead Follow-up"
    case documentReceive = "Document Receive"
    case overviewSchedule = "Overview Schedule"
    case meetingSchedule = "Meeting Schedule"
    case meetingDone = "Meeting Done"
    case customer = "Customer"

    var id: String { rawValue }
}

enum FollowUpFilterTab: String, CaseIterable, Identifiable {
    case overdue = "Overdue"
    case today = "Today"
    case upcoming = "Upcoming"
    case allPending = "All Pending"
    case history = "Completed / Cancelled"

    var id: String { rawValue }
}

enum InvoicePaymentSection: String, CaseIterable, Identifiable {
    case invoices = "Invoices"
    case payments = "Payments"

    var id: String { rawValue }
}

enum SaleFilterOption: String, CaseIterable, Identifiable {
    case all = "All Sales"
    case open = "Open Balance"
    case dueAndOverdue = "Due & Overdue"
    case overdue = "Overdue"
    case salesToday = "Sales Today"
    case paymentsToday = "Payments Collected Today"
    case unpaid = "Unpaid"
    case partiallyPaid = "Partially Paid"
    case paid = "Paid"

    var id: String { rawValue }
}
