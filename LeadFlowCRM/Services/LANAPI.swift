import Foundation
import SwiftData

@MainActor
enum LANAPI {
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoFallbackFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func handle(_ request: LANRequest, user: CRMUser, context: ModelContext) -> LANResponse {
        do {
            if request.method == "GET", request.path == "/api/bootstrap" {
                return try bootstrap(user: user, context: context)
            }
            if request.method == "GET", request.path == "/api/leads/sample-csv" {
                guard user.canAccess(.leads) else { return jsonError("403 Forbidden", "Access denied.") }
                let csv = "Name,Phone,Email,Company,Job,Nationality,Age Category,Salary (AED),Source,Product / Service,Notes\n"
                    + "Ahmed Al Mansoori,+971501234567,ahmed@example.com,Al Noor Trading,Manager,UAE,30-40,18000,Instagram,Business Setup,Interested in mainland license\n"
                return LANResponse(
                    contentType: "text/csv; charset=utf-8",
                    body: Data(csv.utf8),
                    headers: ["Content-Disposition: attachment; filename=\"leadflow_sample_leads.csv\""]
                )
            }
            if request.method == "GET", request.path == "/api/backup/json" {
                guard user.isAdmin else { return jsonError("403 Forbidden", "Admin access required.") }
                let data = try BackupService.exportBackupData(context: context)
                return LANResponse(
                    contentType: "application/json; charset=utf-8",
                    body: data,
                    headers: ["Content-Disposition: attachment; filename=\"LeadFlowCRM-Backup.json\""]
                )
            }

            guard request.method == "POST" else {
                return jsonError("404 Not Found", "Unknown API endpoint.")
            }

            let payload = (try? JSONSerialization.jsonObject(with: request.body) as? [String: Any]) ?? [:]

            switch request.path {
            case "/api/leads/save":
                guard user.canAccess(.leads) || user.canAccess(.prospects) || user.canAccess(.clients) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try saveLead(payload, user: user, context: context)

            case "/api/leads/delete":
                guard user.canAccess(.leads) || user.canAccess(.prospects) || user.canAccess(.clients) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try deleteLead(payload, context: context)

            case "/api/leads/import":
                guard user.canImportLeads else {
                    return jsonError("403 Forbidden", "Lead upload access is not enabled for your account.")
                }
                return try importLeads(payload, user: user, context: context)

            case "/api/leads/allocate":
                guard user.isAdmin else { return jsonError("403 Forbidden", "Admin access required.") }
                return try allocateLeads(payload, context: context)

            case "/api/leads/no-answer":
                guard user.canAccess(.leads) || user.canAccess(.prospects) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try markNoAnswer(payload, context: context)

            case "/api/leads/move-to-prospect":
                guard user.canAccess(.leads) || user.canAccess(.prospects) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try moveToProspect(payload, context: context)

            case "/api/leads/prospect-action":
                guard user.canAccess(.prospects) || user.canAccess(.scheduleMeeting) || user.canAccess(.leads) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try prospectAction(payload, context: context)

            case "/api/leads/mark-lost":
                guard user.canAccess(.leads) || user.canAccess(.prospects) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try markLost(payload, context: context)

            case "/api/leads/restore":
                guard user.canAccess(.leads) || user.canAccess(.reports) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try restoreLead(payload, context: context)

            case "/api/calls/log":
                guard user.canAccess(.leads) || user.canAccess(.prospects) || user.canAccess(.calls) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try logCall(payload, context: context)

            case "/api/calls/delete":
                guard user.canAccess(.leads) || user.canAccess(.calls) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try deleteByID(CallLog.self, payload: payload, context: context, message: "Call log deleted.")

            case "/api/followups/save":
                guard user.canAccess(.followUps) || user.canAccess(.scheduleMeeting) || user.canAccess(.leads) || user.canAccess(.prospects) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try saveFollowUp(payload, context: context)

            case "/api/followups/complete":
                guard user.canAccess(.followUps) || user.canAccess(.scheduleMeeting) || user.canAccess(.dashboard) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try completeFollowUp(payload, context: context)

            case "/api/followups/cancel":
                guard user.canAccess(.followUps) || user.canAccess(.scheduleMeeting) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try cancelFollowUp(payload, context: context)

            case "/api/followups/delete":
                guard user.canAccess(.followUps) || user.canAccess(.scheduleMeeting) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try deleteByID(FollowUp.self, payload: payload, context: context, message: "Follow-up deleted.")

            case "/api/sales/create":
                guard user.canAccess(.sales) || user.canAccess(.clients) || user.canAccess(.prospects) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try createSale(payload, context: context)

            case "/api/sales/delete":
                guard user.canAccess(.sales) else { return jsonError("403 Forbidden", "Access denied.") }
                return try deleteByID(Sale.self, payload: payload, context: context, message: "Sale deleted.")

            case "/api/sales/generate-invoice":
                guard user.canAccess(.sales) || user.canAccess(.invoices) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try generateInvoice(payload, context: context)

            case "/api/payments/record":
                guard user.canAccess(.payments) || user.canAccess(.sales) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try recordPayment(payload, context: context)

            case "/api/payments/delete":
                guard user.canAccess(.payments) || user.canAccess(.sales) else {
                    return jsonError("403 Forbidden", "Access denied.")
                }
                return try deleteByID(Payment.self, payload: payload, context: context, message: "Payment deleted.")

            case "/api/expenses/save":
                guard user.canAccess(.expenses) else { return jsonError("403 Forbidden", "Access denied.") }
                return try saveExpense(payload, context: context)

            case "/api/expenses/delete":
                guard user.canAccess(.expenses) else { return jsonError("403 Forbidden", "Access denied.") }
                return try deleteByID(Expense.self, payload: payload, context: context, message: "Expense deleted.")

            case "/api/accounts/save":
                guard user.canAccess(.chartOfAccounts) else { return jsonError("403 Forbidden", "Access denied.") }
                return try saveAccount(payload, context: context)

            case "/api/accounts/delete":
                guard user.canAccess(.chartOfAccounts) else { return jsonError("403 Forbidden", "Access denied.") }
                return try deleteByID(Account.self, payload: payload, context: context, message: "Account deleted.")

            case "/api/settings/save":
                guard user.isAdmin else { return jsonError("403 Forbidden", "Admin access required.") }
                return saveSettings(payload)

            case "/api/users/save":
                guard user.isAdmin else { return jsonError("403 Forbidden", "Admin access required.") }
                return try saveUser(payload, currentUser: user, context: context)

            case "/api/users/delete":
                guard user.isAdmin else { return jsonError("403 Forbidden", "Admin access required.") }
                return try deleteUser(payload, currentUser: user, context: context)

            default:
                return jsonError("404 Not Found", "Unknown API endpoint.")
            }
        } catch let err as APIError {
            return jsonError("400 Bad Request", err.message)
        } catch {
            return jsonError("500 Internal Server Error", error.localizedDescription)
        }
    }

    // MARK: - Bootstrap

    private static func bootstrap(user: CRMUser, context: ModelContext) throws -> LANResponse {
        let now = Date()
        let settings = AppSettings()

        let allLeads = try context.fetch(FetchDescriptor<Lead>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            .filter { user.canViewLead($0) }
        let allCalls = try context.fetch(FetchDescriptor<CallLog>(sortBy: [SortDescriptor(\.callDate, order: .reverse)]))
            .filter { $0.lead.map { user.canViewLead($0) } ?? user.isAdmin }
        let allFollowUps = try context.fetch(FetchDescriptor<FollowUp>(sortBy: [SortDescriptor(\.dueDate, order: .forward)]))
            .filter { $0.lead.map { user.canViewLead($0) } ?? user.isAdmin }
        let allSales = try context.fetch(FetchDescriptor<Sale>(sortBy: [SortDescriptor(\.saleDate, order: .reverse)]))
            .filter { $0.lead.map { user.canViewLead($0) } ?? user.isAdmin }
        let allPayments = try context.fetch(FetchDescriptor<Payment>(sortBy: [SortDescriptor(\.paymentDate, order: .reverse)]))
            .filter { $0.sale?.lead.map { user.canViewLead($0) } ?? user.isAdmin }
        let allAccounts = try context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.code, order: .forward)]))
        let allExpenses = try context.fetch(FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date, order: .reverse)]))

        let accessibleSections = SidebarItem.mainMenuItems.filter { user.canAccess($0) }.map(\.rawValue)

        let uncalledCount = allLeads.filter { $0.isInLeadsPool && $0.noAnswerCount > 0 }.count
        let dueAndOverdueFollowUpsCount = allFollowUps.filter {
            !$0.notes.hasPrefix("[Meeting]") && ($0.isOverdue(reference: now) || $0.isDueToday(reference: now))
        }.count
        let dueAndOverdueMeetingsCount = allFollowUps.filter {
            $0.notes.hasPrefix("[Meeting]") && ($0.isOverdue(reference: now) || $0.isDueToday(reference: now))
        }.count
        let overdueSalesCount = allSales.filter {
            $0.isPaymentOverdue(reference: now) || $0.isPaymentDueToday(reference: now)
        }.count

        let canViewLeads = user.canAccess(.leads) || user.canAccess(.prospects) || user.canAccess(.clients)
            || user.canAccess(.followUps) || user.canAccess(.scheduleMeeting) || user.canAccess(.dashboard)
            || user.canAccess(.reports) || user.canAccess(.sales) || user.canAccess(.invoices) || user.canAccess(.payments)
        let canViewSales = user.canAccess(.sales) || user.canAccess(.invoices) || user.canAccess(.payments)
            || user.canAccess(.dashboard) || user.canAccess(.reports) || user.canAccess(.clients)

        let leadsJSON: [[String: Any]] = canViewLeads ? allLeads.map { serializeLead($0) } : []
        let callsJSON: [[String: Any]] = (user.canAccess(.calls) || user.canAccess(.leads) || user.canAccess(.prospects) || user.canAccess(.reports))
            ? allCalls.map { serializeCall($0) } : []
        let followUpsJSON: [[String: Any]] = (user.canAccess(.followUps) || user.canAccess(.scheduleMeeting) || user.canAccess(.dashboard) || user.canAccess(.leads) || user.canAccess(.prospects))
            ? allFollowUps.map { serializeFollowUp($0, now: now, reminderDays: settings.reminderWindowDays) } : []
        let salesJSON: [[String: Any]] = canViewSales
            ? allSales.map { serializeSale($0, now: now, reminderDays: settings.reminderWindowDays) } : []
        let paymentsJSON: [[String: Any]] = (user.canAccess(.payments) || user.canAccess(.sales) || user.canAccess(.reports) || user.canAccess(.dashboard))
            ? allPayments.map { serializePayment($0) } : []
        let accountsJSON: [[String: Any]] = (user.canAccess(.chartOfAccounts) || user.canAccess(.expenses) || user.canAccess(.reports))
            ? allAccounts.map { serializeAccount($0) } : []
        let expensesJSON: [[String: Any]] = (user.canAccess(.expenses) || user.canAccess(.reports) || user.canAccess(.chartOfAccounts))
            ? allExpenses.map { serializeExpense($0) } : []

        var usersJSON: [[String: Any]] = []
        if user.isAdmin {
            let users = try context.fetch(FetchDescriptor<CRMUser>(sortBy: [SortDescriptor(\.name, order: .forward)]))
            usersJSON = users.map { u in
                [
                    "id": u.id.uuidString,
                    "userID": u.userID,
                    "name": u.name,
                    "position": u.position,
                    "isAdmin": u.isAdmin,
                    "canUploadLeads": u.canImportLeads,
                    "permissions": u.permissions.map(\.rawValue).sorted()
                ]
            }
        }

        let logoBase64: String = settings.companyLogoData?.base64EncodedString() ?? ""
        let body: [String: Any] = [
            "serverNow": iso(now),
            "todayFormatted": DubaiCalendar.formatDate(now),
            "user": [
                "id": user.id.uuidString,
                "userID": user.userID,
                "name": user.name,
                "position": user.position,
                "isAdmin": user.isAdmin,
                "canUploadLeads": user.canImportLeads,
                "accessibleSections": accessibleSections
            ],
            "settings": [
                "companyName": settings.companyName,
                "companyLogoBase64": logoBase64,
                "reminderWindowDays": settings.reminderWindowDays,
                "appearanceMode": settings.appearanceMode.rawValue,
                "invoiceTemplateStyle": settings.invoiceTemplateStyle.rawValue,
                "invoiceAccentTheme": settings.invoiceAccentTheme.rawValue,
                "invoiceHeaderTitle": settings.invoiceHeaderTitle,
                "invoiceShowLogo": settings.invoiceShowLogo,
                "invoiceBankDetails": settings.invoiceBankDetails,
                "invoiceFooterNotes": settings.invoiceFooterNotes
            ],
            "counts": [
                "uncalledLeads": uncalledCount,
                "dueFollowUps": dueAndOverdueFollowUpsCount,
                "dueMeetings": dueAndOverdueMeetingsCount,
                "overdueSales": overdueSalesCount
            ],
            "leads": leadsJSON,
            "callLogs": callsJSON,
            "followUps": followUpsJSON,
            "sales": salesJSON,
            "payments": paymentsJSON,
            "accounts": accountsJSON,
            "expenses": expensesJSON,
            "users": usersJSON
        ]
        return jsonOK(body)
    }

    // MARK: - Lead Actions

    private static func saveLead(_ p: [String: Any], user: CRMUser, context: ModelContext) throws -> LANResponse {
        let name = str(p["name"])
        let phone = str(p["phoneNumber"])
        guard !name.isEmpty, !phone.isEmpty else {
            throw APIError("Name and phone number are required.")
        }

        let lead: Lead
        let isNew: Bool
        if let id = uuid(p["id"]), let existing = try fetchByID(Lead.self, id: id, context: context) {
            lead = existing
            lead.name = name
            lead.updatePhoneNumber(phone)
            isNew = false
        } else {
            lead = Lead(name: name, phoneNumber: phone)
            context.insert(lead)
            isNew = true
        }

        if user.isAdmin {
            if let assignedID = p["assignedUserID"] as? String {
                let norm = CRMUser.normalizedID(assignedID)
                if norm.isEmpty {
                    lead.assignedUserID = ""
                    lead.assignedUserName = ""
                } else if let target = try context.fetch(FetchDescriptor<CRMUser>(predicate: #Predicate { $0.userID == norm })).first {
                    lead.assignedUserID = target.userID
                    lead.assignedUserName = target.name
                }
            }
        } else if isNew {
            lead.assignedUserID = user.userID
            lead.assignedUserName = user.name
        }

        lead.email = str(p["email"])
        lead.company = str(p["company"])
        lead.job = str(p["job"])
        lead.nationality = str(p["nationality"])
        lead.ageCategory = str(p["ageCategory"])
        if let salary = p["salaryFils"] as? Int64 {
            lead.salaryFils = salary > 0 ? salary : nil
        } else if let salaryNum = p["salaryFils"] as? NSNumber {
            let v = salaryNum.int64Value
            lead.salaryFils = v > 0 ? v : nil
        } else if let aedStr = p["salaryAED"] as? String {
            let trimmed = aedStr.trimmingCharacters(in: .whitespacesAndNewlines)
            lead.salaryFils = trimmed.isEmpty ? nil : AEDCurrency.parseToFils(trimmed)
        }
        lead.leadSource = str(p["leadSource"])
        lead.productOrService = str(p["productOrService"])
        lead.notes = p["notes"] as? String ?? ""

        if let statusStr = p["status"] as? String, let parsed = LeadStatus(rawValue: statusStr) {
            lead.status = parsed
            if parsed != .lost {
                lead.lostReason = ""
                lead.lostAt = nil
            } else if lead.lostAt == nil {
                lead.lostAt = Date()
            }
        }
        if let stageStr = p["prospectStage"] as? String, let stage = ProspectStage(rawValue: stageStr) {
            lead.prospectStage = stage
        }

        try context.save()
        return jsonOK(["ok": true, "message": "Lead saved.", "id": lead.id.uuidString])
    }

    private static func deleteLead(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["id"]), let lead = try fetchByID(Lead.self, id: id, context: context) else {
            throw APIError("Lead not found.")
        }
        context.delete(lead)
        try context.save()
        return jsonOK(["ok": true, "message": "Lead deleted."])
    }

    private static func importLeads(_ p: [String: Any], user: CRMUser, context: ModelContext) throws -> LANResponse {
        let rawCSV = p["csvText"] as? String ?? ""
        guard !rawCSV.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw APIError("Paste CSV data or select a CSV file first.")
        }
        let modeStr = str(p["duplicateMode"])
        let mode = DuplicateHandlingMode(rawValue: modeStr) ?? .skip

        let parsed = try CSVParser.parse(data: Data(rawCSV.utf8))
        guard !parsed.rows.isEmpty else {
            throw APIError("CSV needs a header row and at least one data row.")
        }

        let headers = parsed.headers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func col(_ names: [String]) -> Int? {
            headers.firstIndex { h in names.contains { h == $0 || h.contains($0) } }
        }
        let nameIdx = col(["name", "full name", "lead name", "customer"])
        let phoneIdx = col(["phone", "mobile", "whatsapp", "contact"])
        let emailIdx = col(["email", "e-mail"])
        let companyIdx = col(["company", "business", "organization"])
        let jobIdx = col(["job", "role", "title", "designation"])
        let natIdx = col(["nationality", "country"])
        let ageIdx = col(["age", "age category"])
        let salaryIdx = col(["salary"])
        let sourceIdx = col(["source", "channel"])
        let productIdx = col(["product", "service"])
        let notesIdx = col(["notes", "remark", "comment"])

        guard let nameIdx, let phoneIdx else {
            throw APIError("CSV must contain Name and Phone columns.")
        }

        let existing = try context.fetch(FetchDescriptor<Lead>())
        var byPhone: [String: Lead] = [:]
        for l in existing where !l.normalizedPhone.isEmpty {
            byPhone[l.normalizedPhone] = l
        }

        var imported = 0
        var updated = 0
        var skipped = 0
        var failed = 0

        for row in parsed.rows {
            func val(_ idx: Int?) -> String {
                guard let idx, idx < row.count else { return "" }
                return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let name = val(nameIdx)
            let phone = val(phoneIdx)
            guard !name.isEmpty, !phone.isEmpty else {
                failed += 1
                continue
            }
            let norm = PhoneNumberNormalizer.normalize(phone)
            if !norm.isEmpty, let match = byPhone[norm] {
                switch mode {
                case .skip:
                    skipped += 1
                    continue
                case .update:
                    match.name = name
                    match.updatePhoneNumber(phone)
                    if !val(emailIdx).isEmpty { match.email = val(emailIdx) }
                    if !val(companyIdx).isEmpty { match.company = val(companyIdx) }
                    if !val(jobIdx).isEmpty { match.job = val(jobIdx) }
                    if !val(natIdx).isEmpty { match.nationality = val(natIdx) }
                    if !val(ageIdx).isEmpty { match.ageCategory = val(ageIdx) }
                    if let sal = AEDCurrency.parseToFils(val(salaryIdx)) { match.salaryFils = sal }
                    if !val(sourceIdx).isEmpty { match.leadSource = val(sourceIdx) }
                    if !val(productIdx).isEmpty { match.productOrService = val(productIdx) }
                    if !val(notesIdx).isEmpty { match.notes = val(notesIdx) }
                    updated += 1
                    continue
                case .importAnyway:
                    break
                }
            }
            let lead = Lead(
                name: name,
                phoneNumber: phone,
                email: val(emailIdx),
                company: val(companyIdx),
                job: val(jobIdx),
                nationality: val(natIdx),
                ageCategory: val(ageIdx),
                salaryFils: AEDCurrency.parseToFils(val(salaryIdx)),
                leadSource: val(sourceIdx),
                productOrService: val(productIdx),
                notes: val(notesIdx),
                assignedUserID: user.isAdmin ? "" : user.userID,
                assignedUserName: user.isAdmin ? "" : user.name
            )
            context.insert(lead)
            if !norm.isEmpty && byPhone[norm] == nil {
                byPhone[norm] = lead
            }
            imported += 1
        }
        try context.save()
        return jsonOK([
            "ok": true,
            "message": "Imported \(imported), updated \(updated), skipped \(skipped), failed \(failed).",
            "imported": imported,
            "updated": updated,
            "skipped": skipped,
            "failed": failed
        ])
    }

    private static func markNoAnswer(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["leadID"]), let lead = try fetchByID(Lead.self, id: id, context: context) else {
            throw APIError("Lead not found.")
        }
        let outcome = CallOutcome(rawValue: str(p["outcome"])) ?? .noAnswer
        let notes = p["notes"] as? String ?? ""
        let call = CallLog(lead: lead, callDate: Date(), outcome: outcome, notes: notes)
        context.insert(call)
        lead.lastContactedAt = Date()
        if !lead.isProspect && !lead.isClient && lead.status != .lost {
            lead.status = .noAnswer
        }
        if let followDate = date(p["followUpDate"]) {
            let fu = FollowUp(lead: lead, dueDate: followDate, notes: notes.isEmpty ? "Retry call (No Answer)" : notes)
            context.insert(fu)
        }
        try context.save()
        return jsonOK(["ok": true, "message": "Marked \(outcome.rawValue)."])
    }

    private static func moveToProspect(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["leadID"]), let lead = try fetchByID(Lead.self, id: id, context: context) else {
            throw APIError("Lead not found.")
        }
        let stage = ProspectStage(rawValue: str(p["stage"])) ?? .documentReceive
        let docReceived = (p["documentReceived"] as? Bool) ?? (stage != .documentReceive)
        let notes = p["notes"] as? String ?? ""

        let call = CallLog(lead: lead, callDate: Date(), outcome: .connected, notes: notes.isEmpty ? "Moved to Prospects (\(stage.rawValue))" : notes)
        context.insert(call)
        lead.status = .contacted
        lead.prospectStage = stage
        lead.documentReceived = docReceived
        lead.lostReason = ""
        lead.lostAt = nil
        lead.lastContactedAt = Date()

        if let followDate = date(p["followUpDate"]) {
            let prefix = stage == .meetingSchedule ? "[Meeting] " : ""
            let fu = FollowUp(lead: lead, dueDate: followDate, notes: prefix + (notes.isEmpty ? stage.rawValue : notes))
            context.insert(fu)
        }
        try context.save()
        return jsonOK(["ok": true, "message": "\(lead.name) moved to Prospects."])
    }

    private static func prospectAction(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["leadID"]), let lead = try fetchByID(Lead.self, id: id, context: context) else {
            throw APIError("Lead not found.")
        }
        let kind = str(p["kind"])
        let completed = (p["completed"] as? Bool) ?? true
        let notes = p["notes"] as? String ?? ""
        let meetingDate = date(p["meetingDate"])

        switch kind {
        case "documentReceive":
            lead.documentReceived = completed
            lead.prospectStage = completed ? .overviewSchedule : .documentReceive
        case "overviewSchedule":
            lead.prospectStage = completed ? .meetingSchedule : .overviewSchedule
        case "meetingSchedule":
            lead.prospectStage = .meetingSchedule
            if let meetingDate {
                let fu = FollowUp(lead: lead, dueDate: meetingDate, notes: "[Meeting] " + (notes.isEmpty ? "Scheduled Meeting" : notes))
                context.insert(fu)
            }
        case "meetingDone":
            lead.prospectStage = .meetingDone
            for fu in lead.followUps where fu.status == .pending && fu.notes.hasPrefix("[Meeting]") {
                fu.status = .completed
                fu.completedAt = Date()
            }
        default:
            throw APIError("Unsupported prospect action.")
        }
        if !notes.isEmpty {
            let call = CallLog(lead: lead, callDate: Date(), outcome: .connected, notes: notes)
            context.insert(call)
        }
        lead.lastContactedAt = Date()
        try context.save()
        return jsonOK(["ok": true, "message": "Prospect stage updated."])
    }

    private static func markLost(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["leadID"]), let lead = try fetchByID(Lead.self, id: id, context: context) else {
            throw APIError("Lead not found.")
        }
        let reason = str(p["reason"])
        let notes = p["notes"] as? String ?? ""
        lead.status = .lost
        lead.lostReason = reason.isEmpty ? "Not Interested" : reason
        lead.lostAt = Date()
        for fu in lead.followUps where fu.status == .pending {
            fu.status = .cancelled
        }
        let call = CallLog(lead: lead, callDate: Date(), outcome: .notInterested, notes: notes.isEmpty ? "Marked Lost: \(lead.lostReason)" : notes)
        context.insert(call)
        try context.save()
        return jsonOK(["ok": true, "message": "\(lead.name) marked as Lost."])
    }

    private static func restoreLead(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["leadID"]), let lead = try fetchByID(Lead.self, id: id, context: context) else {
            throw APIError("Lead not found.")
        }
        lead.status = .newUncalled
        lead.lostReason = ""
        lead.lostAt = nil
        try context.save()
        return jsonOK(["ok": true, "message": "\(lead.name) restored to Leads."])
    }

    private static func allocateLeads(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        let rawIDs = p["leadIDs"] as? [String] ?? []
        let targetIDs = Set(rawIDs.compactMap { UUID(uuidString: $0) })
        guard !targetIDs.isEmpty else {
            throw APIError("Select at least one lead to allocate.")
        }
        let userID = CRMUser.normalizedID(str(p["userID"]))
        var assignedName = ""
        var assignedID = ""
        if !userID.isEmpty {
            guard let targetUser = try context.fetch(FetchDescriptor<CRMUser>(predicate: #Predicate { $0.userID == userID })).first else {
                throw APIError("Selected user not found.")
            }
            assignedID = targetUser.userID
            assignedName = targetUser.name
        }
        let leads = try context.fetch(FetchDescriptor<Lead>())
        var count = 0
        for lead in leads where targetIDs.contains(lead.id) {
            lead.assignedUserID = assignedID
            lead.assignedUserName = assignedName
            count += 1
        }
        try context.save()
        let msg = assignedID.isEmpty ? "Unassigned \(count) lead(s)." : "Allocated \(count) lead(s) to \(assignedName)."
        return jsonOK(["ok": true, "message": msg])
    }

    // MARK: - Calls & Follow-ups

    private static func logCall(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["leadID"]), let lead = try fetchByID(Lead.self, id: id, context: context) else {
            throw APIError("Select a valid lead.")
        }
        let outcome = CallOutcome(rawValue: str(p["outcome"])) ?? .connected
        let callDate = date(p["callDate"]) ?? Date()
        let notes = p["notes"] as? String ?? ""

        let call = CallLog(lead: lead, callDate: callDate, outcome: outcome, notes: notes)
        context.insert(call)
        lead.lastContactedAt = callDate
        if outcome.isConnected && lead.status != .won && lead.status != .lost {
            lead.status = outcome == .callbackRequested ? .followUp : .contacted
        } else if outcome.isUnanswered && lead.isInLeadsPool {
            lead.status = .noAnswer
        }

        if let followDate = date(p["followUpDate"]) {
            let fu = FollowUp(lead: lead, dueDate: followDate, notes: notes.isEmpty ? "Follow-up after call" : notes)
            context.insert(fu)
        }

        try context.save()
        return jsonOK(["ok": true, "message": "Call logged."])
    }

    private static func saveFollowUp(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let dueDate = date(p["dueDate"]) else {
            throw APIError("A valid date and time is required.")
        }
        let isMeeting = (p["isMeeting"] as? Bool) ?? false
        var notes = (p["notes"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if isMeeting && !notes.hasPrefix("[Meeting]") {
            notes = "[Meeting] " + (notes.isEmpty ? "Scheduled Meeting" : notes)
        } else if !isMeeting && notes.hasPrefix("[Meeting]") {
            notes = String(notes.dropFirst("[Meeting]".count)).trimmingCharacters(in: .whitespaces)
        }

        let fu: FollowUp
        if let id = uuid(p["id"]), let existing = try fetchByID(FollowUp.self, id: id, context: context) {
            fu = existing
            fu.dueDate = dueDate
            fu.notes = notes
            if let statusStr = p["status"] as? String, let status = FollowUpStatus(rawValue: statusStr) {
                fu.status = status
                fu.completedAt = status == .completed ? (fu.completedAt ?? Date()) : nil
            }
        } else {
            guard let leadID = uuid(p["leadID"]), let lead = try fetchByID(Lead.self, id: leadID, context: context) else {
                throw APIError("Select a valid lead.")
            }
            fu = FollowUp(lead: lead, dueDate: dueDate, notes: notes)
            context.insert(fu)
        }
        try context.save()
        return jsonOK(["ok": true, "message": isMeeting ? "Meeting saved." : "Follow-up saved."])
    }

    private static func completeFollowUp(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["id"]), let fu = try fetchByID(FollowUp.self, id: id, context: context) else {
            throw APIError("Follow-up not found.")
        }
        fu.status = .completed
        fu.completedAt = Date()

        if let nextDate = date(p["nextFollowUpDate"]), let lead = fu.lead {
            let nextIsMeeting = (p["nextIsMeeting"] as? Bool) ?? false
            var nextNotes = (p["nextNotes"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if nextIsMeeting && !nextNotes.hasPrefix("[Meeting]") {
                nextNotes = "[Meeting] " + (nextNotes.isEmpty ? "Scheduled Meeting" : nextNotes)
            }
            let nextFU = FollowUp(lead: lead, dueDate: nextDate, notes: nextNotes)
            context.insert(nextFU)
        }
        if (p["markLost"] as? Bool) == true, let lead = fu.lead {
            lead.status = .lost
            lead.lostReason = str(p["lostReason"]).isEmpty ? "Not Interested" : str(p["lostReason"])
            lead.lostAt = Date()
        }
        try context.save()
        return jsonOK(["ok": true, "message": "Completed."])
    }

    private static func cancelFollowUp(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["id"]), let fu = try fetchByID(FollowUp.self, id: id, context: context) else {
            throw APIError("Follow-up not found.")
        }
        fu.status = .cancelled
        try context.save()
        return jsonOK(["ok": true, "message": "Cancelled."])
    }

    // MARK: - Sales & Payments

    private static func createSale(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let leadID = uuid(p["leadID"]), let lead = try fetchByID(Lead.self, id: leadID, context: context) else {
            throw APIError("Select a customer or lead.")
        }
        let totalPaise = int64(p["totalAmountPaise"])
        guard totalPaise > 0 else {
            throw APIError("Sale amount must be greater than zero.")
        }
        let saleDate = date(p["saleDate"]) ?? Date()
        let dueDate = date(p["paymentDueDate"])
        let notes = p["notes"] as? String ?? ""
        let generateInvoice = (p["generateInvoice"] as? Bool) ?? true

        var invoiceNumber = str(p["invoiceNumber"])
        if generateInvoice && invoiceNumber.isEmpty {
            let existing = try context.fetch(FetchDescriptor<Sale>())
            invoiceNumber = nextInvoiceNumber(existing: existing, on: saleDate)
        }

        let sale = Sale(
            lead: lead,
            saleDate: saleDate,
            totalAmountPaise: totalPaise,
            invoiceNumber: invoiceNumber,
            invoiceGenerated: generateInvoice,
            invoiceGeneratedAt: generateInvoice ? Date() : nil,
            notes: notes,
            paymentDueDate: dueDate
        )
        context.insert(sale)

        if let instList = p["installments"] as? [[String: Any]] {
            for (idx, item) in instList.enumerated() {
                let amt = int64(item["amountPaise"])
                guard amt > 0, let iDue = date(item["dueDate"]) else { continue }
                let inst = Installment(
                    sale: sale,
                    installmentNumber: idx + 1,
                    dueDate: iDue,
                    amountPaise: amt,
                    notes: item["notes"] as? String ?? ""
                )
                context.insert(inst)
            }
        }

        let initialPay = int64(p["initialPaymentPaise"])
        if initialPay > 0 {
            let method = PaymentMethod(rawValue: str(p["initialPaymentMethod"])) ?? .bankTransfer
            let payment = Payment(
                sale: sale,
                amountPaise: initialPay,
                paymentDate: saleDate,
                method: method,
                invoiceNumber: invoiceNumber,
                referenceNumber: str(p["initialPaymentReference"]),
                notes: "Initial payment"
            )
            context.insert(payment)
        }

        if (p["markLeadAsWon"] as? Bool) ?? true {
            lead.status = .won
            lead.lostReason = ""
            lead.lostAt = nil
        }

        try context.save()
        return jsonOK(["ok": true, "message": "Sale created.", "id": sale.id.uuidString])
    }

    private static func generateInvoice(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["id"]), let sale = try fetchByID(Sale.self, id: id, context: context) else {
            throw APIError("Sale not found.")
        }
        if sale.invoiceNumber.isEmpty {
            let existing = try context.fetch(FetchDescriptor<Sale>())
            sale.invoiceNumber = nextInvoiceNumber(existing: existing, on: sale.saleDate)
        }
        sale.invoiceGenerated = true
        sale.invoiceGeneratedAt = sale.invoiceGeneratedAt ?? Date()
        try context.save()
        return jsonOK(["ok": true, "message": "Invoice \(sale.invoiceNumber) ready.", "invoiceNumber": sale.invoiceNumber])
    }

    private static func recordPayment(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        guard let saleID = uuid(p["saleID"]), let sale = try fetchByID(Sale.self, id: saleID, context: context) else {
            throw APIError("Sale not found.")
        }
        let amount = int64(p["amountPaise"])
        guard amount > 0 else { throw APIError("Payment amount must be greater than zero.") }
        let payDate = date(p["paymentDate"]) ?? Date()
        let method = PaymentMethod(rawValue: str(p["method"])) ?? .bankTransfer
        let payment = Payment(
            sale: sale,
            amountPaise: amount,
            paymentDate: payDate,
            method: method,
            invoiceNumber: sale.invoiceNumber,
            referenceNumber: str(p["referenceNumber"]),
            notes: p["notes"] as? String ?? ""
        )
        context.insert(payment)
        if let lead = sale.lead, lead.status != .won {
            lead.status = .won
        }
        try context.save()
        return jsonOK(["ok": true, "message": "Payment recorded."])
    }

    // MARK: - Expenses & Chart of Accounts

    private static func saveExpense(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        let category = str(p["category"])
        let amount = int64(p["amountFils"])
        guard !category.isEmpty, amount > 0 else {
            throw APIError("Category and amount greater than zero are required.")
        }
        let expDate = date(p["date"]) ?? Date()
        let paid = p["paidAmountFils"] != nil ? int64(p["paidAmountFils"]) : amount
        let method = PaymentMethod(rawValue: str(p["paymentMethod"])) ?? .bankTransfer
        let code = str(p["accountCode"]).isEmpty ? "5900" : str(p["accountCode"])

        let expense: Expense
        if let id = uuid(p["id"]), let existing = try fetchByID(Expense.self, id: id, context: context) {
            expense = existing
            expense.date = expDate
            expense.category = category
            expense.accountCode = code
            expense.vendor = str(p["vendor"])
            expense.descriptionText = str(p["descriptionText"])
            expense.amountFils = amount
            expense.paidAmountFils = min(max(0, paid), amount)
            expense.paymentMethod = method
            expense.referenceNumber = str(p["referenceNumber"])
            expense.notes = p["notes"] as? String ?? ""
        } else {
            expense = Expense(
                date: expDate,
                category: category,
                accountCode: code,
                vendor: str(p["vendor"]),
                descriptionText: str(p["descriptionText"]),
                amountFils: amount,
                paidAmountFils: paid,
                paymentMethod: method,
                referenceNumber: str(p["referenceNumber"]),
                notes: p["notes"] as? String ?? ""
            )
            context.insert(expense)
        }
        try context.save()
        return jsonOK(["ok": true, "message": "Expense saved."])
    }

    private static func saveAccount(_ p: [String: Any], context: ModelContext) throws -> LANResponse {
        let code = str(p["code"])
        let name = str(p["name"])
        guard !code.isEmpty, !name.isEmpty else {
            throw APIError("Account code and name are required.")
        }
        let type = AccountType(rawValue: str(p["type"])) ?? .expense
        let opening = int64(p["openingBalanceFils"])

        let account: Account
        if let id = uuid(p["id"]), let existing = try fetchByID(Account.self, id: id, context: context) {
            account = existing
            account.code = code
            account.name = name
            account.type = type
            account.subType = str(p["subType"])
            account.openingBalanceFils = opening
            account.notes = p["notes"] as? String ?? ""
            account.isActive = (p["isActive"] as? Bool) ?? true
        } else {
            account = Account(
                code: code,
                name: name,
                type: type,
                subType: str(p["subType"]),
                openingBalanceFils: opening,
                notes: p["notes"] as? String ?? "",
                isActive: (p["isActive"] as? Bool) ?? true
            )
            context.insert(account)
        }
        try context.save()
        return jsonOK(["ok": true, "message": "Account saved."])
    }

    // MARK: - Settings & Users

    private static func saveSettings(_ p: [String: Any]) -> LANResponse {
        let settings = AppSettings()
        if let name = p["companyName"] as? String { settings.companyName = name }
        if let days = p["reminderWindowDays"] as? Int { settings.reminderWindowDays = max(1, min(60, days)) }
        if let styleStr = p["invoiceTemplateStyle"] as? String, let style = InvoiceTemplateStyle(rawValue: styleStr) {
            settings.invoiceTemplateStyle = style
        }
        if let accentStr = p["invoiceAccentTheme"] as? String, let accent = InvoiceAccentTheme(rawValue: accentStr) {
            settings.invoiceAccentTheme = accent
        }
        if let header = p["invoiceHeaderTitle"] as? String { settings.invoiceHeaderTitle = header }
        if let showLogo = p["invoiceShowLogo"] as? Bool { settings.invoiceShowLogo = showLogo }
        if let bank = p["invoiceBankDetails"] as? String { settings.invoiceBankDetails = bank }
        if let footer = p["invoiceFooterNotes"] as? String { settings.invoiceFooterNotes = footer }
        return jsonOK(["ok": true, "message": "Settings saved."])
    }

    private static func saveUser(_ p: [String: Any], currentUser: CRMUser, context: ModelContext) throws -> LANResponse {
        let name = str(p["name"])
        let position = str(p["position"])
        let userID = CRMUser.normalizedID(str(p["userID"]))
        let isAdmin = (p["isAdmin"] as? Bool) ?? false
        let canUploadLeads = (p["canUploadLeads"] as? Bool) ?? false
        let permStrings = p["permissions"] as? [String] ?? []
        let permissions = Set(permStrings.compactMap { SidebarItem(rawValue: $0) })
        let password = p["password"] as? String ?? ""

        guard !name.isEmpty, !userID.isEmpty else {
            throw APIError("Name and User ID are required.")
        }

        if let id = uuid(p["id"]), let existing = try fetchByID(CRMUser.self, id: id, context: context) {
            existing.name = name
            existing.position = position
            existing.userID = userID
            if existing.id != currentUser.id || isAdmin {
                existing.isAdmin = isAdmin
            }
            existing.canUploadLeads = isAdmin ? true : canUploadLeads
            existing.permissions = permissions
            if !password.isEmpty {
                try existing.setPassword(password)
            }
        } else {
            guard !password.isEmpty else {
                throw APIError("Password (min 8 chars) is required for new users.")
            }
            let duplicate = try context.fetch(FetchDescriptor<CRMUser>(predicate: #Predicate { $0.userID == userID })).first
            guard duplicate == nil else { throw APIError("User ID already exists.") }
            let newUser = CRMUser(name: name, position: position, userID: userID, isAdmin: isAdmin, canUploadLeads: canUploadLeads, permissions: permissions)
            try newUser.setPassword(password)
            context.insert(newUser)
        }
        try context.save()
        return jsonOK(["ok": true, "message": "User saved."])
    }

    private static func deleteUser(_ p: [String: Any], currentUser: CRMUser, context: ModelContext) throws -> LANResponse {
        guard let id = uuid(p["id"]), let target = try fetchByID(CRMUser.self, id: id, context: context) else {
            throw APIError("User not found.")
        }
        guard target.id != currentUser.id else {
            throw APIError("You cannot delete the currently signed-in administrator.")
        }
        context.delete(target)
        try context.save()
        return jsonOK(["ok": true, "message": "User deleted."])
    }

    // MARK: - Serialization Helpers

    private static func serializeLead(_ l: Lead) -> [String: Any] {
        var dict: [String: Any] = [
            "id": l.id.uuidString,
            "name": l.name,
            "phoneNumber": l.phoneNumber,
            "email": l.email,
            "company": l.company,
            "job": l.job,
            "nationality": l.nationality,
            "ageCategory": l.ageCategory,
            "leadSource": l.leadSource,
            "productOrService": l.productOrService,
            "notes": l.notes,
            "status": l.status.rawValue,
            "prospectStage": l.prospectStage.rawValue,
            "documentReceived": l.documentReceived,
            "lostReason": l.lostReason,
            "assignedUserID": l.assignedUserID,
            "assignedUserName": l.assignedUserName,
            "createdAt": iso(l.createdAt),
            "isInLeadsPool": l.isInLeadsPool,
            "isProspect": l.isProspect,
            "isClient": l.isClient,
            "isNewLead": l.isNewLead,
            "isNoAnswerLead": l.isNoAnswerLead,
            "isScheduledNextTime": l.isScheduledNextTime,
            "noAnswerCount": l.noAnswerCount,
            "totalSalesPaise": l.totalSalesPaise,
            "totalPaidPaise": l.totalPaidPaise,
            "remainingBalancePaise": l.remainingBalancePaise
        ]
        if let salary = l.salaryFils { dict["salaryFils"] = salary }
        if let lostAt = l.lostAt { dict["lostAt"] = iso(lostAt) }
        if let lastContacted = l.lastContactedAt { dict["lastContactedAt"] = iso(lastContacted) }
        if let lastNoAnswer = l.lastNoAnswerAt { dict["lastNoAnswerAt"] = iso(lastNoAnswer) }
        return dict
    }

    private static func serializeCall(_ c: CallLog) -> [String: Any] {
        [
            "id": c.id.uuidString,
            "leadID": c.lead?.id.uuidString ?? "",
            "leadName": c.lead?.name ?? "Unknown Lead",
            "leadPhone": c.lead?.phoneNumber ?? "",
            "callDate": iso(c.callDate),
            "outcome": c.outcome.rawValue,
            "notes": c.notes
        ]
    }

    private static func serializeFollowUp(_ f: FollowUp, now: Date, reminderDays: Int) -> [String: Any] {
        var dict: [String: Any] = [
            "id": f.id.uuidString,
            "leadID": f.lead?.id.uuidString ?? "",
            "leadName": f.lead?.name ?? "Unknown Lead",
            "leadPhone": f.lead?.phoneNumber ?? "",
            "dueDate": iso(f.dueDate),
            "notes": f.notes,
            "isMeeting": f.notes.hasPrefix("[Meeting]"),
            "status": f.status.rawValue,
            "isOverdue": f.isOverdue(reference: now),
            "isDueToday": f.isDueToday(reference: now),
            "isUpcoming": f.isUpcoming(withinDays: reminderDays, reference: now)
        ]
        if let completedAt = f.completedAt { dict["completedAt"] = iso(completedAt) }
        return dict
    }

    private static func serializeSale(_ s: Sale, now: Date, reminderDays: Int) -> [String: Any] {
        var dict: [String: Any] = [
            "id": s.id.uuidString,
            "leadID": s.lead?.id.uuidString ?? "",
            "leadName": s.lead?.name ?? "Unknown Customer",
            "leadPhone": s.lead?.phoneNumber ?? "",
            "saleDate": iso(s.saleDate),
            "totalAmountPaise": s.totalAmountPaise,
            "totalPaidPaise": s.totalPaidPaise,
            "remainingBalancePaise": s.remainingBalancePaise,
            "paymentStatus": s.paymentStatus.rawValue,
            "invoiceNumber": s.invoiceNumber,
            "invoiceGenerated": s.invoiceGenerated,
            "notes": s.notes,
            "isPaymentOverdue": s.isPaymentOverdue(reference: now),
            "isPaymentDueToday": s.isPaymentDueToday(reference: now),
            "isPaymentDueSoon": s.isPaymentDueSoon(withinDays: reminderDays, reference: now),
            "installments": s.installmentAllocations.map { alloc in
                [
                    "id": alloc.installment.id.uuidString,
                    "installmentNumber": alloc.installment.installmentNumber,
                    "dueDate": iso(alloc.installment.dueDate),
                    "amountPaise": alloc.installment.amountPaise,
                    "paidPaise": alloc.paidPaise,
                    "remainingPaise": alloc.remainingPaise,
                    "isPaid": alloc.isPaid,
                    "notes": alloc.installment.notes
                ]
            }
        ]
        if let due = s.paymentDueDate { dict["paymentDueDate"] = iso(due) }
        if let nextDue = s.nextPaymentDueDate { dict["nextPaymentDueDate"] = iso(nextDue) }
        return dict
    }

    private static func serializePayment(_ p: Payment) -> [String: Any] {
        [
            "id": p.id.uuidString,
            "saleID": p.sale?.id.uuidString ?? "",
            "leadID": p.sale?.lead?.id.uuidString ?? "",
            "leadName": p.sale?.lead?.name ?? "Unknown Customer",
            "invoiceNumber": p.invoiceNumber.isEmpty ? (p.sale?.invoiceNumber ?? "") : p.invoiceNumber,
            "amountPaise": p.amountPaise,
            "paymentDate": iso(p.paymentDate),
            "method": p.method.rawValue,
            "referenceNumber": p.referenceNumber,
            "notes": p.notes
        ]
    }

    private static func serializeAccount(_ a: Account) -> [String: Any] {
        [
            "id": a.id.uuidString,
            "code": a.code,
            "name": a.name,
            "type": a.type.rawValue,
            "subType": a.subType,
            "openingBalanceFils": a.openingBalanceFils,
            "notes": a.notes,
            "isActive": a.isActive
        ]
    }

    private static func serializeExpense(_ e: Expense) -> [String: Any] {
        [
            "id": e.id.uuidString,
            "date": iso(e.date),
            "category": e.category,
            "accountCode": e.accountCode,
            "vendor": e.vendor,
            "descriptionText": e.descriptionText,
            "amountFils": e.amountFils,
            "paidAmountFils": e.paidAmountFils,
            "balanceFils": e.balanceFils,
            "paymentMethod": e.paymentMethod.rawValue,
            "referenceNumber": e.referenceNumber,
            "notes": e.notes
        ]
    }

    // MARK: - Utilities

    private static func nextInvoiceNumber(existing: [Sale], on date: Date) -> String {
        let cal = DubaiCalendar.calendar
        let year = cal.component(.year, from: date)
        let prefix = "INV-\(year)-"
        let maxNum = existing
            .map(\.invoiceNumber)
            .filter { $0.hasPrefix(prefix) }
            .compactMap { Int($0.dropFirst(prefix.count)) }
            .max() ?? 0
        return String(format: "%@%04d", prefix, maxNum + 1)
    }

    private static func deleteByID<T: PersistentModel>(_ type: T.Type, payload: [String: Any], context: ModelContext, message: String) throws -> LANResponse {
        guard let id = uuid(payload["id"]) else { throw APIError("Invalid ID.") }
        let items = try context.fetch(FetchDescriptor<T>())
        for item in items {
            if let l = item as? Lead, l.id == id { context.delete(l); try context.save(); return jsonOK(["ok": true, "message": message]) }
            if let c = item as? CallLog, c.id == id { context.delete(c); try context.save(); return jsonOK(["ok": true, "message": message]) }
            if let f = item as? FollowUp, f.id == id { context.delete(f); try context.save(); return jsonOK(["ok": true, "message": message]) }
            if let s = item as? Sale, s.id == id { context.delete(s); try context.save(); return jsonOK(["ok": true, "message": message]) }
            if let p = item as? Payment, p.id == id { context.delete(p); try context.save(); return jsonOK(["ok": true, "message": message]) }
            if let e = item as? Expense, e.id == id { context.delete(e); try context.save(); return jsonOK(["ok": true, "message": message]) }
            if let a = item as? Account, a.id == id { context.delete(a); try context.save(); return jsonOK(["ok": true, "message": message]) }
        }
        throw APIError("Item not found.")
    }

    private static func fetchByID<T: PersistentModel>(_ type: T.Type, id: UUID, context: ModelContext) throws -> T? {
        let items = try context.fetch(FetchDescriptor<T>())
        return items.first { item in
            if let l = item as? Lead { return l.id == id }
            if let f = item as? FollowUp { return f.id == id }
            if let s = item as? Sale { return s.id == id }
            if let e = item as? Expense { return e.id == id }
            if let a = item as? Account { return a.id == id }
            if let u = item as? CRMUser { return u.id == id }
            return false
        }
    }

    private static func iso(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }

    private static func date(_ any: Any?) -> Date? {
        guard let str = any as? String, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let d = isoFormatter.date(from: str) { return d }
        if let d = isoFallbackFormatter.date(from: str) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = DubaiCalendar.timeZone
        for fmt in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            df.dateFormat = fmt
            if let d = df.date(from: str) { return d }
        }
        return nil
    }

    private static func uuid(_ any: Any?) -> UUID? {
        guard let str = any as? String else { return nil }
        return UUID(uuidString: str)
    }

    private static func str(_ any: Any?) -> String {
        (any as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func int64(_ any: Any?) -> Int64 {
        if let v = any as? Int64 { return v }
        if let v = any as? Int { return Int64(v) }
        if let v = any as? NSNumber { return v.int64Value }
        if let s = any as? String { return Int64(s) ?? AEDCurrency.parseToFils(s) ?? 0 }
        return 0
    }

    private static func jsonOK(_ dict: [String: Any]) -> LANResponse {
        let data = (try? JSONSerialization.data(withJSONObject: dict)) ?? Data("{}".utf8)
        return LANResponse(contentType: "application/json; charset=utf-8", body: data)
    }

    private static func jsonError(_ status: String, _ message: String) -> LANResponse {
        let data = (try? JSONSerialization.data(withJSONObject: ["ok": false, "error": message])) ?? Data("{}".utf8)
        return LANResponse(status: status, contentType: "application/json; charset=utf-8", body: data)
    }

    private struct APIError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }
}
