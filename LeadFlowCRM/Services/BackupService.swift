import Foundation
import SwiftData

struct LeadFlowBackupDTO: Codable, Sendable {
    var version: Int = 1
    var exportedAt: Date
    var timezone: String
    var leads: [LeadDTO]
    var callLogs: [CallLogDTO]
    var followUps: [FollowUpDTO]
    var sales: [SaleDTO]
    var payments: [PaymentDTO]
    var installments: [InstallmentDTO]

    struct LeadDTO: Codable, Sendable {
        var id: UUID
        var name: String
        var phoneNumber: String
        var email: String
        var company: String
        var job: String?
        var nationality: String?
        var salaryFils: Int64?
        var leadSource: String
        var productOrService: String
        var notes: String
        var statusRaw: String
        var lostReason: String?
        var lostAt: Date?
        var createdAt: Date
        var lastContactedAt: Date?
    }

    struct CallLogDTO: Codable, Sendable {
        var id: UUID
        var leadID: UUID?
        var callDate: Date
        var outcomeRaw: String
        var notes: String
        var createdAt: Date
    }

    struct FollowUpDTO: Codable, Sendable {
        var id: UUID
        var leadID: UUID?
        var dueDate: Date
        var notes: String
        var statusRaw: String
        var completedAt: Date?
        var createdAt: Date
    }

    struct SaleDTO: Codable, Sendable {
        var id: UUID
        var leadID: UUID?
        var saleDate: Date
        var totalAmountPaise: Int64
        var invoiceNumber: String?
        var invoiceGenerated: Bool?
        var invoiceGeneratedAt: Date?
        var notes: String
        var paymentDueDate: Date?
        var createdAt: Date
    }

    struct PaymentDTO: Codable, Sendable {
        var id: UUID
        var saleID: UUID?
        var amountPaise: Int64
        var paymentDate: Date
        var methodRaw: String
        var invoiceNumber: String?
        var referenceNumber: String
        var notes: String
        var createdAt: Date
    }

    struct InstallmentDTO: Codable, Sendable {
        var id: UUID
        var saleID: UUID?
        var installmentNumber: Int
        var dueDate: Date
        var amountPaise: Int64
        var notes: String
    }
}

enum BackupService {
    @MainActor
    static func exportBackupData(context: ModelContext) throws -> Data {
        let leads = try context.fetch(FetchDescriptor<Lead>())
        let calls = try context.fetch(FetchDescriptor<CallLog>())
        let followUps = try context.fetch(FetchDescriptor<FollowUp>())
        let sales = try context.fetch(FetchDescriptor<Sale>())
        let payments = try context.fetch(FetchDescriptor<Payment>())
        let installments = try context.fetch(FetchDescriptor<Installment>())

        let dto = LeadFlowBackupDTO(
            exportedAt: Date(),
            timezone: DubaiCalendar.timeZone.identifier,
            leads: leads.map {
                .init(
                    id: $0.id,
                    name: $0.name,
                    phoneNumber: $0.phoneNumber,
                    email: $0.email,
                    company: $0.company,
                    job: $0.job,
                    nationality: $0.nationality,
                    salaryFils: $0.salaryFils,
                    leadSource: $0.leadSource,
                    productOrService: $0.productOrService,
                    notes: $0.notes,
                    statusRaw: $0.statusRaw,
                    lostReason: $0.lostReason,
                    lostAt: $0.lostAt,
                    createdAt: $0.createdAt,
                    lastContactedAt: $0.lastContactedAt
                )
            },
            callLogs: calls.map {
                .init(
                    id: $0.id,
                    leadID: $0.lead?.id,
                    callDate: $0.callDate,
                    outcomeRaw: $0.outcomeRaw,
                    notes: $0.notes,
                    createdAt: $0.createdAt
                )
            },
            followUps: followUps.map {
                .init(
                    id: $0.id,
                    leadID: $0.lead?.id,
                    dueDate: $0.dueDate,
                    notes: $0.notes,
                    statusRaw: $0.statusRaw,
                    completedAt: $0.completedAt,
                    createdAt: $0.createdAt
                )
            },
            sales: sales.map {
                .init(
                    id: $0.id,
                    leadID: $0.lead?.id,
                    saleDate: $0.saleDate,
                    totalAmountPaise: $0.totalAmountPaise,
                    invoiceNumber: $0.invoiceNumber,
                    invoiceGenerated: $0.invoiceGenerated,
                    invoiceGeneratedAt: $0.invoiceGeneratedAt,
                    notes: $0.notes,
                    paymentDueDate: $0.paymentDueDate,
                    createdAt: $0.createdAt
                )
            },
            payments: payments.map {
                .init(
                    id: $0.id,
                    saleID: $0.sale?.id,
                    amountPaise: $0.amountPaise,
                    paymentDate: $0.paymentDate,
                    methodRaw: $0.methodRaw,
                    invoiceNumber: $0.invoiceNumber,
                    referenceNumber: $0.referenceNumber,
                    notes: $0.notes,
                    createdAt: $0.createdAt
                )
            },
            installments: installments.map {
                .init(
                    id: $0.id,
                    saleID: $0.sale?.id,
                    installmentNumber: $0.installmentNumber,
                    dueDate: $0.dueDate,
                    amountPaise: $0.amountPaise,
                    notes: $0.notes
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(dto)
    }

    static func decodeBackup(from data: Data) throws -> LeadFlowBackupDTO {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LeadFlowBackupDTO.self, from: data)
    }

    @MainActor
    static func deleteAllData(context: ModelContext) throws {
        // Delete child entities cleanly then leads
        for item in try context.fetch(FetchDescriptor<Installment>()) { context.delete(item) }
        for item in try context.fetch(FetchDescriptor<Payment>()) { context.delete(item) }
        for item in try context.fetch(FetchDescriptor<Sale>()) { context.delete(item) }
        for item in try context.fetch(FetchDescriptor<FollowUp>()) { context.delete(item) }
        for item in try context.fetch(FetchDescriptor<CallLog>()) { context.delete(item) }
        for item in try context.fetch(FetchDescriptor<Lead>()) { context.delete(item) }
        try context.save()
    }

    @MainActor
    static func restoreBackup(_ backup: LeadFlowBackupDTO, context: ModelContext, replaceExisting: Bool) throws {
        if replaceExisting {
            try deleteAllData(context: context)
        }

        var leadMap: [UUID: Lead] = [:]
        if !replaceExisting {
            let existingLeads = try context.fetch(FetchDescriptor<Lead>())
            for lead in existingLeads {
                leadMap[lead.id] = lead
            }
        }

        for dto in backup.leads {
            if let existing = leadMap[dto.id] {
                existing.name = dto.name
                existing.updatePhoneNumber(dto.phoneNumber)
                existing.email = dto.email
                existing.company = dto.company
                existing.job = dto.job ?? ""
                existing.nationality = dto.nationality ?? ""
                existing.salaryFils = dto.salaryFils
                existing.leadSource = dto.leadSource
                existing.productOrService = dto.productOrService
                existing.notes = dto.notes
                existing.statusRaw = dto.statusRaw
                existing.lostReason = dto.lostReason ?? ""
                existing.lostAt = dto.lostAt
                existing.createdAt = dto.createdAt
                existing.lastContactedAt = dto.lastContactedAt
            } else {
                let lead = Lead(
                    id: dto.id,
                    name: dto.name,
                    phoneNumber: dto.phoneNumber,
                    email: dto.email,
                    company: dto.company,
                    job: dto.job ?? "",
                    nationality: dto.nationality ?? "",
                    salaryFils: dto.salaryFils,
                    leadSource: dto.leadSource,
                    productOrService: dto.productOrService,
                    notes: dto.notes,
                    status: LeadStatus(rawValue: dto.statusRaw) ?? .newUncalled,
                    lostReason: dto.lostReason ?? "",
                    lostAt: dto.lostAt,
                    createdAt: dto.createdAt,
                    lastContactedAt: dto.lastContactedAt
                )
                context.insert(lead)
                leadMap[lead.id] = lead
            }
        }

        for dto in backup.callLogs {
            let call = CallLog(
                id: dto.id,
                lead: dto.leadID.flatMap { leadMap[$0] },
                callDate: dto.callDate,
                outcome: CallOutcome(rawValue: dto.outcomeRaw) ?? .connected,
                notes: dto.notes,
                createdAt: dto.createdAt
            )
            context.insert(call)
        }

        for dto in backup.followUps {
            let followUp = FollowUp(
                id: dto.id,
                lead: dto.leadID.flatMap { leadMap[$0] },
                dueDate: dto.dueDate,
                notes: dto.notes,
                status: FollowUpStatus(rawValue: dto.statusRaw) ?? .pending,
                completedAt: dto.completedAt,
                createdAt: dto.createdAt
            )
            context.insert(followUp)
        }

        var saleMap: [UUID: Sale] = [:]
        for dto in backup.sales {
            let sale = Sale(
                id: dto.id,
                lead: dto.leadID.flatMap { leadMap[$0] },
                saleDate: dto.saleDate,
                totalAmountPaise: dto.totalAmountPaise,
                invoiceNumber: dto.invoiceNumber ?? "",
                invoiceGenerated: dto.invoiceGenerated ?? false,
                invoiceGeneratedAt: dto.invoiceGeneratedAt,
                notes: dto.notes,
                paymentDueDate: dto.paymentDueDate,
                createdAt: dto.createdAt
            )
            context.insert(sale)
            saleMap[sale.id] = sale
        }

        for dto in backup.payments {
            let payment = Payment(
                id: dto.id,
                sale: dto.saleID.flatMap { saleMap[$0] },
                amountPaise: dto.amountPaise,
                paymentDate: dto.paymentDate,
                method: PaymentMethod(rawValue: dto.methodRaw) ?? .other,
                invoiceNumber: dto.invoiceNumber ?? "",
                referenceNumber: dto.referenceNumber,
                notes: dto.notes,
                createdAt: dto.createdAt
            )
            context.insert(payment)
        }

        for dto in backup.installments {
            let inst = Installment(
                id: dto.id,
                sale: dto.saleID.flatMap { saleMap[$0] },
                installmentNumber: dto.installmentNumber,
                dueDate: dto.dueDate,
                amountPaise: dto.amountPaise,
                notes: dto.notes
            )
            context.insert(inst)
        }

        try context.save()
    }
}
