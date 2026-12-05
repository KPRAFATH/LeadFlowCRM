import Foundation
import SwiftData

@Model
final class Lead {
    var id: UUID = UUID()
    var name: String = ""
    var phoneNumber: String = ""
    var normalizedPhone: String = ""
    var email: String = ""
    var company: String = ""
    var job: String = ""
    var nationality: String = ""
    var ageCategory: String = ""
    var salaryFils: Int64?
    var leadSource: String = ""
    var productOrService: String = ""
    var notes: String = ""
    var statusRaw: String = LeadStatus.newUncalled.rawValue
    var prospectStageRaw: String = ProspectStage.documentReceive.rawValue
    var documentReceived: Bool = false
    var lostReason: String = ""
    var lostAt: Date?
    var assignedUserID: String = ""
    var assignedUserName: String = ""
    var createdAt: Date = Date()
    var lastContactedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \CallLog.lead)
    var callLogs: [CallLog] = []

    @Relationship(deleteRule: .cascade, inverse: \FollowUp.lead)
    var followUps: [FollowUp] = []

    @Relationship(deleteRule: .cascade, inverse: \Sale.lead)
    var sales: [Sale] = []

    init(
        id: UUID = UUID(),
        name: String,
        phoneNumber: String,
        email: String = "",
        company: String = "",
        job: String = "",
        nationality: String = "",
        ageCategory: String = "",
        salaryFils: Int64? = nil,
        leadSource: String = "",
        productOrService: String = "",
        notes: String = "",
        status: LeadStatus = .newUncalled,
        lostReason: String = "",
        lostAt: Date? = nil,
        assignedUserID: String = "",
        assignedUserName: String = "",
        createdAt: Date = Date(),
        lastContactedAt: Date? = nil
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.phoneNumber = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        self.normalizedPhone = PhoneNumberNormalizer.normalize(phoneNumber)
        self.email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        self.company = company.trimmingCharacters(in: .whitespacesAndNewlines)
        self.job = job.trimmingCharacters(in: .whitespacesAndNewlines)
        self.nationality = nationality.trimmingCharacters(in: .whitespacesAndNewlines)
        self.ageCategory = ageCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        self.salaryFils = salaryFils
        self.leadSource = leadSource.trimmingCharacters(in: .whitespacesAndNewlines)
        self.productOrService = productOrService.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes
        self.statusRaw = status.rawValue
        self.lostReason = lostReason.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lostAt = lostAt
        self.assignedUserID = assignedUserID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.assignedUserName = assignedUserName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.createdAt = createdAt
        self.lastContactedAt = lastContactedAt
    }

    var status: LeadStatus {
        get { LeadStatus(rawValue: statusRaw) ?? .newUncalled }
        set { statusRaw = newValue.rawValue }
    }

    var prospectStage: ProspectStage {
        get { ProspectStage(rawValue: prospectStageRaw) ?? .documentReceive }
        set { prospectStageRaw = newValue.rawValue }
    }

    var isClient: Bool {
        status == .won || !sales.isEmpty
    }

    var noAnswerCalls: [CallLog] {
        callLogs
            .filter { $0.outcome == .noAnswer || $0.outcome == .busy }
            .sorted { $0.callDate < $1.callDate }
    }

    var noAnswerCount: Int {
        noAnswerCalls.count
    }

    var lastNoAnswerAt: Date? {
        noAnswerCalls.last?.callDate
    }

    var hasConnectedCall: Bool {
        callLogs.contains { $0.outcome.isConnected }
    }

    var isProspect: Bool {
        guard !isClient && status != .lost else { return false }
        return status == .contacted || status == .followUp || hasConnectedCall
    }

    var hasPendingFollowUp: Bool {
        followUps.contains { $0.status == .pending }
    }

    var isInLeadsPool: Bool {
        !isClient && !isProspect && status != .lost
    }

    var isScheduledNextTime: Bool {
        isInLeadsPool && (hasPendingFollowUp || followUps.contains { $0.status == .completed })
    }

    var isNoAnswerLead: Bool {
        isInLeadsPool && !isScheduledNextTime && (status == .noAnswer || noAnswerCount > 0)
    }

    var isNewLead: Bool {
        isInLeadsPool && !isScheduledNextTime && status == .newUncalled && noAnswerCount == 0
    }

    func updatePhoneNumber(_ newPhone: String) {
        self.phoneNumber = newPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        self.normalizedPhone = PhoneNumberNormalizer.normalize(newPhone)
    }

    var totalSalesPaise: Int64 {
        sales.reduce(0) { $0 + $1.totalAmountPaise }
    }

    var totalPaidPaise: Int64 {
        sales.reduce(0) { $0 + $1.totalPaidPaise }
    }

    var remainingBalancePaise: Int64 {
        sales.reduce(0) { $0 + $1.remainingBalancePaise }
    }

    var sortedCallLogs: [CallLog] {
        callLogs.sorted { $0.callDate > $1.callDate }
    }

    var sortedFollowUps: [FollowUp] {
        followUps.sorted { $0.dueDate < $1.dueDate }
    }

    var sortedSales: [Sale] {
        sales.sorted { $0.saleDate > $1.saleDate }
    }

    var allPaymentsSorted: [Payment] {
        sales.flatMap(\.payments).sorted { $0.paymentDate > $1.paymentDate }
    }
}

enum AccountType: String, CaseIterable, Codable, Identifiable, Sendable {
    case asset = "Asset"
    case liability = "Liability"
    case equity = "Equity"
    case income = "Income"
    case expense = "Expense"

    var id: String { rawValue }

    var isDebitNormal: Bool {
        self == .asset || self == .expense
    }
}

@Model
final class Account {
    var id: UUID = UUID()
    var code: String = ""
    var name: String = ""
    var typeRaw: String = AccountType.expense.rawValue
    var subType: String = ""
    var openingBalanceFils: Int64 = 0
    var notes: String = ""
    var isActive: Bool = true
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        code: String,
        name: String,
        type: AccountType,
        subType: String = "",
        openingBalanceFils: Int64 = 0,
        notes: String = "",
        isActive: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.typeRaw = type.rawValue
        self.subType = subType.trimmingCharacters(in: .whitespacesAndNewlines)
        self.openingBalanceFils = openingBalanceFils
        self.notes = notes
        self.isActive = isActive
        self.createdAt = createdAt
    }

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    static func seedDefaultsIfNeeded(in context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        guard existing.isEmpty else { return }

        let defaults: [(String, String, AccountType, String)] = [
            ("1000", "Cash on Hand", .asset, "Current Asset"),
            ("1010", "Bank Account (AED)", .asset, "Current Asset"),
            ("1200", "Accounts Receivable (AR)", .asset, "Current Asset"),
            ("2000", "Accounts Payable (AP)", .liability, "Current Liability"),
            ("3000", "Owner's Equity", .equity, "Equity"),
            ("4000", "Sales & Service Revenue", .income, "Operating Income"),
            ("5000", "Salaries & Wages", .expense, "Operating Expense"),
            ("5100", "Office Rent", .expense, "Operating Expense"),
            ("5200", "Marketing & Advertising", .expense, "Operating Expense"),
            ("5300", "Utilities & Internet", .expense, "Operating Expense"),
            ("5400", "Office Supplies", .expense, "Operating Expense"),
            ("5500", "Travel & Transport", .expense, "Operating Expense"),
            ("5900", "General & Other Expenses", .expense, "Operating Expense")
        ]

        for (code, name, type, subType) in defaults {
            context.insert(Account(code: code, name: name, type: type, subType: subType))
        }
        try? context.save()
    }
}

@Model
final class Expense {
    var id: UUID = UUID()
    var date: Date = Date()
    var category: String = ""
    var accountCode: String = "5900"
    var vendor: String = ""
    var descriptionText: String = ""
    var amountFils: Int64 = 0
    var paidAmountFils: Int64 = 0
    var paymentMethodRaw: String = PaymentMethod.bankTransfer.rawValue
    var referenceNumber: String = ""
    var notes: String = ""
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        date: Date = Date(),
        category: String,
        accountCode: String = "5900",
        vendor: String = "",
        descriptionText: String = "",
        amountFils: Int64,
        paidAmountFils: Int64? = nil,
        paymentMethod: PaymentMethod = .bankTransfer,
        referenceNumber: String = "",
        notes: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.date = date
        self.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accountCode = accountCode.trimmingCharacters(in: .whitespacesAndNewlines)
        self.vendor = vendor.trimmingCharacters(in: .whitespacesAndNewlines)
        self.descriptionText = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.amountFils = max(0, amountFils)
        self.paidAmountFils = min(max(0, paidAmountFils ?? amountFils), max(0, amountFils))
        self.paymentMethodRaw = paymentMethod.rawValue
        self.referenceNumber = referenceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes
        self.createdAt = createdAt
    }

    var paymentMethod: PaymentMethod {
        get { PaymentMethod(rawValue: paymentMethodRaw) ?? .bankTransfer }
        set { paymentMethodRaw = newValue.rawValue }
    }

    var balanceFils: Int64 {
        max(0, amountFils - paidAmountFils)
    }

    var isPaid: Bool {
        balanceFils == 0
    }
}
