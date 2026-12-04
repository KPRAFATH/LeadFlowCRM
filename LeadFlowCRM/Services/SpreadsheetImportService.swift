import CoreXLSX
import Foundation
import SwiftData

enum LeadImportField: String, CaseIterable, Identifiable, Sendable {
    case name = "Name *"
    case phoneNumber = "Phone Number *"
    case email = "Email"
    case company = "Education"
    case job = "Job"
    case nationality = "Nationality"
    case salary = "Salary (AED)"
    case leadSource = "Lead Source"
    case productOrService = "Product / Service"
    case notes = "Notes"
    case status = "Status"
    case createdDate = "Created Date"

    var id: String { rawValue }

    var isRequired: Bool {
        self == .name || self == .phoneNumber
    }
}

struct FailedImportRow: Identifiable, Sendable {
    let id = UUID()
    let rowNumber: Int
    let rawValues: [String]
    let reason: String
}

struct ImportPreviewRow: Identifiable, Sendable {
    let id = UUID()
    let rowNumber: Int
    let name: String
    let phoneNumber: String
    let normalizedPhone: String
    let email: String
    let company: String
    let job: String
    let nationality: String
    let salaryFils: Int64?
    let leadSource: String
    let productOrService: String
    let status: LeadStatus
    let validationError: String?
    let isDuplicateInDatabase: Bool
    let isDuplicateInFile: Bool
}

struct ImportExecutionResult: Sendable {
    let totalRows: Int
    let importedCount: Int
    let updatedCount: Int
    let skippedCount: Int
    let failedRows: [FailedImportRow]
    let headers: [String]
}

enum SpreadsheetImportService {
    static func parseSpreadsheet(url: URL) throws -> ParsedTable {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }

        let ext = url.pathExtension.lowercased()
        if ext == "xlsx" {
            return try parseXLSX(url: url)
        } else if ext == "csv" || ext == "txt" {
            let data = try Data(contentsOf: url)
            return try CSVParser.parse(data: data)
        } else {
            throw NSError(
                domain: "LeadFlowCRM.Import",
                code: 10,
                userInfo: [NSLocalizedDescriptionKey: "Unsupported file format '.\(ext)'. Please select a .xlsx or .csv file."]
            )
        }
    }

    static func parseXLSX(url: URL) throws -> ParsedTable {
        // Read data into memory while security-scoped access is active, then pass Data to XLSXFile
        let data = try Data(contentsOf: url)
        let file = try XLSXFile(data: data)
        let workbooks = try file.parseWorkbooks()
        guard let firstWorkbook = workbooks.first else {
            throw NSError(
                domain: "LeadFlowCRM.Import",
                code: 11,
                userInfo: [NSLocalizedDescriptionKey: "No worksheet found inside the Excel workbook."]
            )
        }

        let sharedStrings = try file.parseSharedStrings()
        let sheets = try file.parseWorksheetPathsAndNames(workbook: firstWorkbook)
        guard let firstSheet = sheets.first else {
            throw NSError(
                domain: "LeadFlowCRM.Import",
                code: 12,
                userInfo: [NSLocalizedDescriptionKey: "The Excel workbook does not contain any sheets."]
            )
        }

        let worksheet = try file.parseWorksheet(at: firstSheet.path)
        let rawRows = worksheet.data?.rows ?? []
        guard !rawRows.isEmpty else {
            return ParsedTable(headers: [], rows: [])
        }

        var maxColCount = 0
        var denseRows: [[String]] = []

        for row in rawRows {
            var rowDict: [Int: String] = [:]
            var rowMaxCol = 0
            for cell in row.cells {
                let colIdx = columnIndex(from: cell.reference.column.value)
                rowMaxCol = max(rowMaxCol, colIdx + 1)

                var value = ""
                if let sharedStrings {
                    value = cell.stringValue(sharedStrings) ?? cell.value ?? ""
                } else {
                    value = cell.value ?? ""
                }

                // Clean trailing ".0" produced by Excel numeric formatting for whole numbers (like phone numbers)
                if cell.type == .number || cell.type == nil {
                    value = cleanNumericCellString(value)
                }
                rowDict[colIdx] = value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            maxColCount = max(maxColCount, rowMaxCol)
            if rowMaxCol > 0 {
                let dense = (0..<rowMaxCol).map { rowDict[$0] ?? "" }
                if dense.contains(where: { !$0.isEmpty }) {
                    denseRows.append(dense)
                }
            }
        }

        guard let headerRow = denseRows.first else {
            return ParsedTable(headers: [], rows: [])
        }

        let normalizedWidth = max(maxColCount, headerRow.count)
        let headers = (0..<normalizedWidth).map { idx -> String in
            let raw = idx < headerRow.count ? headerRow[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return raw.isEmpty ? "Column \(idx + 1)" : raw
        }

        let body = denseRows.dropFirst().map { row -> [String] in
            if row.count < normalizedWidth {
                return row + Array(repeating: "", count: normalizedWidth - row.count)
            }
            return Array(row.prefix(normalizedWidth))
        }

        return ParsedTable(headers: headers, rows: body)
    }

    static func cleanNumericCellString(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // Handle trailing .0 for integer phone numbers stored as Excel numbers
        if trimmed.hasSuffix(".0"), let prefix = trimmed.split(separator: ".").first, prefix.allSatisfy(\.isNumber) {
            return String(prefix)
        }
        // Handle scientific notation if Excel stored a 10+ digit phone number as e.g. 9.87654321E+9
        if (trimmed.contains("E") || trimmed.contains("e")),
           let dec = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX")) {
            let ns = NSDecimalNumber(decimal: dec)
            if dec == Decimal(ns.int64Value) {
                return "\(ns.int64Value)"
            }
        }
        return trimmed
    }

    static func columnIndex(from columnLetters: String) -> Int {
        var result = 0
        for char in columnLetters.uppercased().unicodeScalars {
            guard char.value >= 65 && char.value <= 90 else { continue }
            result = result * 26 + Int(char.value - 64)
        }
        return max(0, result - 1)
    }

    static func suggestMapping(headers: [String]) -> [LeadImportField: Int] {
        var mapping: [LeadImportField: Int] = [:]
        for (idx, header) in headers.enumerated() {
            let h = header.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if mapping[.name] == nil && (h == "name" || h == "full name" || h == "lead name" || h == "customer name" || h == "client") {
                mapping[.name] = idx
            } else if mapping[.phoneNumber] == nil && (h.contains("phone") || h.contains("mobile") || h.contains("contact no") || h == "whatsapp" || h == "tel") {
                mapping[.phoneNumber] = idx
            } else if mapping[.email] == nil && (h.contains("email") || h.contains("e-mail")) {
                mapping[.email] = idx
            } else if mapping[.company] == nil && (h.contains("education") || h.contains("qualification") || h.contains("degree") || h.contains("company") || h.contains("business") || h.contains("organization") || h.contains("org")) {
                mapping[.company] = idx
            } else if mapping[.job] == nil && (h == "job" || h.contains("job title") || h.contains("occupation") || h.contains("profession") || h.contains("designation") || h == "role") {
                mapping[.job] = idx
            } else if mapping[.nationality] == nil && (h.contains("nationality") || h.contains("citizenship") || h == "country") {
                mapping[.nationality] = idx
            } else if mapping[.salary] == nil && (h.contains("salary") || h.contains("income") || h.contains("pay") || h == "ctc") {
                mapping[.salary] = idx
            } else if mapping[.leadSource] == nil && (h.contains("source") || h.contains("channel") || h.contains("campaign")) {
                mapping[.leadSource] = idx
            } else if mapping[.productOrService] == nil && (h.contains("product") || h.contains("service") || h.contains("interest") || h.contains("plan")) {
                mapping[.productOrService] = idx
            } else if mapping[.notes] == nil && (h.contains("note") || h.contains("remark") || h.contains("comment") || h.contains("description")) {
                mapping[.notes] = idx
            } else if mapping[.status] == nil && (h == "status" || h == "lead status" || h == "stage") {
                mapping[.status] = idx
            } else if mapping[.createdDate] == nil && (h.contains("created") || h == "date" || h == "lead date") {
                mapping[.createdDate] = idx
            }
        }
        return mapping
    }

    static func buildPreview(
        table: ParsedTable,
        mapping: [LeadImportField: Int],
        existingNormalizedPhones: Set<String>
    ) -> [ImportPreviewRow] {
        var seenInFile: Set<String> = []
        return table.rows.enumerated().map { index, row in
            let rowNumber = index + 2 // 1-based including header row
            let name = cellValue(row, index: mapping[.name])
            let phone = cellValue(row, index: mapping[.phoneNumber])
            let normalized = PhoneNumberNormalizer.normalize(phone)
            let email = cellValue(row, index: mapping[.email])
            let company = cellValue(row, index: mapping[.company])
            let job = cellValue(row, index: mapping[.job])
            let nationality = cellValue(row, index: mapping[.nationality])
            let salaryRaw = cellValue(row, index: mapping[.salary])
            let source = cellValue(row, index: mapping[.leadSource])
            let product = cellValue(row, index: mapping[.productOrService])
            let statusRaw = cellValue(row, index: mapping[.status])
            let dateRaw = cellValue(row, index: mapping[.createdDate])

            let validationError = validateRow(
                name: name,
                phone: phone,
                salaryRaw: salaryRaw,
                statusRaw: statusRaw,
                dateRaw: dateRaw
            )

            let parsedSalary = salaryRaw.isEmpty ? nil : AEDCurrency.parseToFils(salaryRaw)
            let parsedStatus = statusRaw.isEmpty ? .newUncalled : (LeadStatus.parseFlexible(statusRaw) ?? .newUncalled)
            let dupDB = !normalized.isEmpty && existingNormalizedPhones.contains(normalized)
            let dupFile = !normalized.isEmpty && seenInFile.contains(normalized)
            if !normalized.isEmpty {
                seenInFile.insert(normalized)
            }

            return ImportPreviewRow(
                rowNumber: rowNumber,
                name: name,
                phoneNumber: phone,
                normalizedPhone: normalized,
                email: email,
                company: company,
                job: job,
                nationality: nationality,
                salaryFils: parsedSalary,
                leadSource: source,
                productOrService: product,
                status: parsedStatus,
                validationError: validationError,
                isDuplicateInDatabase: dupDB,
                isDuplicateInFile: dupFile
            )
        }
    }

    @MainActor
    static func executeImport(
        table: ParsedTable,
        mapping: [LeadImportField: Int],
        duplicateMode: DuplicateHandlingMode,
        context: ModelContext
    ) throws -> ImportExecutionResult {
        let existingLeads = try context.fetch(FetchDescriptor<Lead>())
        var phoneToLead: [String: Lead] = [:]
        for lead in existingLeads where !lead.normalizedPhone.isEmpty {
            if phoneToLead[lead.normalizedPhone] == nil {
                phoneToLead[lead.normalizedPhone] = lead
            }
        }

        var importedCount = 0
        var updatedCount = 0
        var skippedCount = 0
        var failedRows: [FailedImportRow] = []

        for (index, row) in table.rows.enumerated() {
            let rowNumber = index + 2
            let name = cellValue(row, index: mapping[.name])
            let phone = cellValue(row, index: mapping[.phoneNumber])
            let email = cellValue(row, index: mapping[.email])
            let company = cellValue(row, index: mapping[.company])
            let job = cellValue(row, index: mapping[.job])
            let nationality = cellValue(row, index: mapping[.nationality])
            let salaryRaw = cellValue(row, index: mapping[.salary])
            let source = cellValue(row, index: mapping[.leadSource])
            let product = cellValue(row, index: mapping[.productOrService])
            let notes = cellValue(row, index: mapping[.notes])
            let statusRaw = cellValue(row, index: mapping[.status])
            let dateRaw = cellValue(row, index: mapping[.createdDate])

            if let error = validateRow(name: name, phone: phone, salaryRaw: salaryRaw, statusRaw: statusRaw, dateRaw: dateRaw) {
                failedRows.append(FailedImportRow(rowNumber: rowNumber, rawValues: row, reason: error))
                continue
            }

            let normalized = PhoneNumberNormalizer.normalize(phone)
            let salaryFils = salaryRaw.isEmpty ? nil : AEDCurrency.parseToFils(salaryRaw)
            let status = statusRaw.isEmpty ? .newUncalled : (LeadStatus.parseFlexible(statusRaw) ?? .newUncalled)
            let createdAt = dateRaw.isEmpty ? Date() : (DubaiCalendar.parseFlexibleDate(dateRaw) ?? Date())

            if let existing = phoneToLead[normalized] {
                switch duplicateMode {
                case .skip:
                    skippedCount += 1
                case .update:
                    existing.name = name
                    existing.updatePhoneNumber(phone)
                    if !email.isEmpty { existing.email = email }
                    if !company.isEmpty { existing.company = company }
                    if !job.isEmpty { existing.job = job }
                    if !nationality.isEmpty { existing.nationality = nationality }
                    if let salaryFils { existing.salaryFils = salaryFils }
                    if !source.isEmpty { existing.leadSource = source }
                    if !product.isEmpty { existing.productOrService = product }
                    if !notes.isEmpty {
                        existing.notes = existing.notes.isEmpty ? notes : "\(existing.notes)\n\(notes)"
                    }
                    if !statusRaw.isEmpty {
                        existing.status = status
                    }
                    updatedCount += 1
                case .importAnyway:
                    let lead = Lead(
                        name: name,
                        phoneNumber: phone,
                        email: email,
                        company: company,
                        job: job,
                        nationality: nationality,
                        salaryFils: salaryFils,
                        leadSource: source,
                        productOrService: product,
                        notes: notes,
                        status: status,
                        createdAt: createdAt
                    )
                    context.insert(lead)
                    importedCount += 1
                }
            } else {
                let lead = Lead(
                    name: name,
                    phoneNumber: phone,
                    email: email,
                    company: company,
                    job: job,
                    nationality: nationality,
                    salaryFils: salaryFils,
                    leadSource: source,
                    productOrService: product,
                    notes: notes,
                    status: status,
                    createdAt: createdAt
                )
                context.insert(lead)
                phoneToLead[normalized] = lead
                importedCount += 1
            }
        }

        try context.save()

        return ImportExecutionResult(
            totalRows: table.rows.count,
            importedCount: importedCount,
            updatedCount: updatedCount,
            skippedCount: skippedCount,
            failedRows: failedRows,
            headers: table.headers
        )
    }

    static func exportFailedRowsCSV(headers: [String], failedRows: [FailedImportRow]) -> String {
        let outHeaders = ["Row Number", "Import Error"] + headers
        let outRows = failedRows.map { failed -> [String] in
            var padded = failed.rawValues
            if padded.count < headers.count {
                padded.append(contentsOf: Array(repeating: "", count: headers.count - padded.count))
            }
            return ["\(failed.rowNumber)", failed.reason] + Array(padded.prefix(headers.count))
        }
        return CSVParser.encodeCSV(headers: outHeaders, rows: outRows)
    }

    private static func cellValue(_ row: [String], index: Int?) -> String {
        guard let idx = index, idx >= 0, idx < row.count else { return "" }
        return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func validateRow(name: String, phone: String, salaryRaw: String = "", statusRaw: String, dateRaw: String) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Missing required lead name."
        }
        if let phoneErr = PhoneNumberNormalizer.validationError(for: phone) {
            return phoneErr
        }
        if !salaryRaw.isEmpty && AEDCurrency.parseToFils(salaryRaw) == nil {
            return "Invalid salary '\(salaryRaw)'."
        }
        if !statusRaw.isEmpty && LeadStatus.parseFlexible(statusRaw) == nil {
            return "Unrecognized status '\(statusRaw)'."
        }
        if !dateRaw.isEmpty && DubaiCalendar.parseFlexibleDate(dateRaw) == nil {
            return "Invalid created date '\(dateRaw)'."
        }
        return nil
    }
}
