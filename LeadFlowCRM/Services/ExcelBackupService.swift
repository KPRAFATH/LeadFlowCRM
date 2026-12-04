import Foundation
import SwiftData
import zlib

enum ExcelBackupService {
    struct SheetSpec {
        let name: String
        let headers: [String]
        let rows: [[String]]
    }

    @MainActor
    static func exportBackupXLSX(context: ModelContext) throws -> Data {
        let leads = try context.fetch(FetchDescriptor<Lead>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
        let calls = try context.fetch(FetchDescriptor<CallLog>(sortBy: [SortDescriptor(\.callDate, order: .reverse)]))
        let followUps = try context.fetch(FetchDescriptor<FollowUp>(sortBy: [SortDescriptor(\.dueDate, order: .forward)]))
        let sales = try context.fetch(FetchDescriptor<Sale>(sortBy: [SortDescriptor(\.saleDate, order: .reverse)]))
        let payments = try context.fetch(FetchDescriptor<Payment>(sortBy: [SortDescriptor(\.paymentDate, order: .reverse)]))

        let tz = DubaiCalendar.shortTimeZoneLabel

        let leadsSheet = SheetSpec(
            name: "Leads",
            headers: [
                "Name", "Phone Number", "Email", "Education", "Job", "Nationality",
                "Salary (AED)", "Lead Source", "Product / Service", "Status",
                "Created Date (\(tz))", "Last Contacted (\(tz))", "Notes"
            ],
            rows: leads.map { lead in
                [
                    lead.name,
                    lead.phoneNumber,
                    lead.email,
                    lead.company,
                    lead.job,
                    lead.nationality,
                    lead.salaryFils.map(AEDCurrency.formatPlainAmount) ?? "",
                    lead.leadSource,
                    lead.productOrService,
                    lead.status.rawValue,
                    DubaiCalendar.formatDateTime(lead.createdAt),
                    lead.lastContactedAt.map(DubaiCalendar.formatDateTime) ?? "",
                    lead.notes
                ]
            }
        )

        let callsSheet = SheetSpec(
            name: "Calls",
            headers: ["Call Date (\(tz))", "Lead Name", "Phone Number", "Outcome", "Notes"],
            rows: calls.map { call in
                [
                    DubaiCalendar.formatDateTime(call.callDate),
                    call.lead?.name ?? "Unknown",
                    call.lead?.phoneNumber ?? "",
                    call.outcome.rawValue,
                    call.notes
                ]
            }
        )

        let followUpsSheet = SheetSpec(
            name: "Follow-ups",
            headers: ["Due Date (\(tz))", "Lead Name", "Phone Number", "Status", "Completed Date (\(tz))", "Notes"],
            rows: followUps.map { fu in
                [
                    DubaiCalendar.formatDateTime(fu.dueDate),
                    fu.lead?.name ?? "Unknown",
                    fu.lead?.phoneNumber ?? "",
                    fu.status.rawValue,
                    fu.completedAt.map(DubaiCalendar.formatDateTime) ?? "",
                    fu.notes
                ]
            }
        )

        let salesSheet = SheetSpec(
            name: "Sales",
            headers: [
                "Sale Date (\(tz))", "Lead Name", "Phone Number", "Invoice Number",
                "Total Amount (AED)", "Total Paid (AED)", "Remaining Balance (AED)",
                "Payment Status", "Next Due Date (\(tz))", "Notes"
            ],
            rows: sales.map { sale in
                [
                    DubaiCalendar.formatDate(sale.saleDate),
                    sale.lead?.name ?? "Unknown",
                    sale.lead?.phoneNumber ?? "",
                    sale.invoiceNumber,
                    AEDCurrency.formatPlainAmount(sale.totalAmountPaise),
                    AEDCurrency.formatPlainAmount(sale.totalPaidPaise),
                    AEDCurrency.formatPlainAmount(sale.remainingBalancePaise),
                    sale.paymentStatus.rawValue,
                    sale.nextPaymentDueDate.map(DubaiCalendar.formatDate) ?? "",
                    sale.notes
                ]
            }
        )

        let paymentsSheet = SheetSpec(
            name: "Payments",
            headers: [
                "Payment Date (\(tz))", "Lead Name", "Phone Number", "Invoice Number",
                "Amount (AED)", "Method", "Reference Number", "Sale Date (\(tz))", "Notes"
            ],
            rows: payments.map { payment in
                [
                    DubaiCalendar.formatDateTime(payment.paymentDate),
                    payment.sale?.lead?.name ?? "Unknown",
                    payment.sale?.lead?.phoneNumber ?? "",
                    payment.invoiceNumber.isEmpty ? (payment.sale?.invoiceNumber ?? "") : payment.invoiceNumber,
                    AEDCurrency.formatPlainAmount(payment.amountPaise),
                    payment.method.rawValue,
                    payment.referenceNumber,
                    payment.sale.map { DubaiCalendar.formatDate($0.saleDate) } ?? "",
                    payment.notes
                ]
            }
        )

        return buildWorkbook(sheets: [leadsSheet, callsSheet, followUpsSheet, salesSheet, paymentsSheet])
    }

    static func generateSampleLeadsXLSX() -> Data {
        let sampleSheet = SheetSpec(
            name: "Leads Template",
            headers: [
                "Name", "Phone Number", "Email", "Education", "Job",
                "Nationality", "Salary (AED)", "Lead Source", "Product / Service", "Notes"
            ],
            rows: [
                [
                    "Ahmed Al Mansoori", "+971501234567", "ahmed@example.com", "Bachelor's Degree",
                    "Engineer", "UAE", "18000", "Website", "Consultation", "Interested in full package"
                ],
                [
                    "Sara Khan", "0529876543", "sara@example.com", "Master's Degree",
                    "Manager", "India", "22000", "Referral", "Premium Plan", "Prefers evening call"
                ]
            ]
        )
        return buildWorkbook(sheets: [sampleSheet])
    }

    static func buildWorkbook(sheets: [SheetSpec]) -> Data {
        var sharedStrings: [String] = []
        var sharedIndex: [String: Int] = [:]

        func intern(_ value: String) -> Int {
            let clean = sanitizeXMLText(value)
            if let existing = sharedIndex[clean] {
                return existing
            }
            let idx = sharedStrings.count
            sharedStrings.append(clean)
            sharedIndex[clean] = idx
            return idx
        }

        var entries: [(String, Data)] = []

        var sheetOverrides = ""
        var workbookSheets = ""
        var workbookRels = ""

        for (i, sheet) in sheets.enumerated() {
            let sheetNum = i + 1
            let path = "xl/worksheets/sheet\(sheetNum).xml"
            sheetOverrides += "\n  <Override PartName=\"/\(path)\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
            workbookSheets += "\n    <sheet name=\"\(escapeXML(sheet.name))\" sheetId=\"\(sheetNum)\" r:id=\"rId\(sheetNum)\"/>"
            workbookRels += "\n  <Relationship Id=\"rId\(sheetNum)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(sheetNum).xml\"/>"

            var rowsXML = ""
            let allRows = [sheet.headers] + sheet.rows
            for (rIdx, row) in allRows.enumerated() {
                let rowNum = rIdx + 1
                var cellsXML = ""
                for (cIdx, val) in row.enumerated() {
                    let ref = "\(columnLetters(for: cIdx))\(rowNum)"
                    let sIdx = intern(val)
                    let styleAttr = rIdx == 0 ? " s=\"1\"" : ""
                    cellsXML += "<c r=\"\(ref)\" t=\"s\"\(styleAttr)><v>\(sIdx)</v></c>"
                }
                rowsXML += "\n    <row r=\"\(rowNum)\">\(cellsXML)</row>"
            }

            let worksheetXML = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
              <sheetData>\(rowsXML)
              </sheetData>
            </worksheet>
            """
            entries.append((path, Data(worksheetXML.utf8)))
        }

        let sharedRelID = sheets.count + 1
        let stylesRelID = sheets.count + 2
        workbookRels += "\n  <Relationship Id=\"rId\(sharedRelID)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings\" Target=\"sharedStrings.xml\"/>"
        workbookRels += "\n  <Relationship Id=\"rId\(stylesRelID)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"

        let contentTypesXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
          <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>\(sheetOverrides)
        </Types>
        """

        let rootRelsXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """

        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets>\(workbookSheets)
          </sheets>
        </workbook>
        """

        let workbookRelsXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\(workbookRels)
        </Relationships>
        """

        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <fonts count="2">
            <font><sz val="11"/><name val="Calibri"/></font>
            <font><b/><sz val="11"/><name val="Calibri"/></font>
          </fonts>
          <fills count="2">
            <fill><patternFill patternType="none"/></fill>
            <fill><patternFill patternType="gray125"/></fill>
          </fills>
          <borders count="1">
            <border><left/><right/><top/><bottom/><diagonal/></border>
          </borders>
          <cellStyleXfs count="1">
            <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
          </cellStyleXfs>
          <cellXfs count="2">
            <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
            <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>
          </cellXfs>
        </styleSheet>
        """

        let siXML = sharedStrings.map { "<si><t xml:space=\"preserve\">\(escapeXML($0))</t></si>" }.joined()
        let sharedStringsXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="\(sharedStrings.count)" uniqueCount="\(sharedStrings.count)">
          \(siXML)
        </sst>
        """

        var archiveEntries: [(String, Data)] = [
            ("[Content_Types].xml", Data(contentTypesXML.utf8)),
            ("_rels/.rels", Data(rootRelsXML.utf8)),
            ("xl/workbook.xml", Data(workbookXML.utf8)),
            ("xl/_rels/workbook.xml.rels", Data(workbookRelsXML.utf8)),
            ("xl/styles.xml", Data(stylesXML.utf8)),
            ("xl/sharedStrings.xml", Data(sharedStringsXML.utf8))
        ]
        archiveEntries.append(contentsOf: entries)

        return makeStoredZipArchive(entries: archiveEntries)
    }

    private static func columnLetters(for index: Int) -> String {
        var n = index + 1
        var result = ""
        while n > 0 {
            let rem = (n - 1) % 26
            result = String(UnicodeScalar(65 + rem)!) + result
            n = (n - 1) / 26
        }
        return result
    }

    private static func sanitizeXMLText(_ text: String) -> String {
        String(text.unicodeScalars.filter { scalar in
            let v = scalar.value
            return v == 0x09 || v == 0x0A || v == 0x0D || (v >= 0x20 && v <= 0xD7FF) || (v >= 0xE000 && v <= 0xFFFD) || (v >= 0x10000 && v <= 0x10FFFF)
        })
    }

    private static func escapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func makeStoredZipArchive(entries: [(String, Data)]) -> Data {
        var archive = Data()
        var centralDirectory = Data()

        for (name, payload) in entries {
            let nameData = Data(name.utf8)
            let offset = UInt32(archive.count)
            let crc = UInt32(payload.withUnsafeBytes { buf -> uLong in
                guard let base = buf.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return 0 }
                return crc32(0, base, uInt(payload.count))
            })
            let size = UInt32(payload.count)

            archive.appendLittleEndian(UInt32(0x04034B50))
            archive.appendLittleEndian(UInt16(20))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(crc)
            archive.appendLittleEndian(size)
            archive.appendLittleEndian(size)
            archive.appendLittleEndian(UInt16(nameData.count))
            archive.appendLittleEndian(UInt16(0))
            archive.append(nameData)
            archive.append(payload)

            centralDirectory.appendLittleEndian(UInt32(0x02014B50))
            centralDirectory.appendLittleEndian(UInt16(20))
            centralDirectory.appendLittleEndian(UInt16(20))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(crc)
            centralDirectory.appendLittleEndian(size)
            centralDirectory.appendLittleEndian(size)
            centralDirectory.appendLittleEndian(UInt16(nameData.count))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt32(0))
            centralDirectory.appendLittleEndian(offset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        archive.appendLittleEndian(UInt32(0x06054B50))
        archive.appendLittleEndian(UInt16(0))
        archive.appendLittleEndian(UInt16(0))
        archive.appendLittleEndian(UInt16(entries.count))
        archive.appendLittleEndian(UInt16(entries.count))
        archive.appendLittleEndian(cdSize)
        archive.appendLittleEndian(cdOffset)
        archive.appendLittleEndian(UInt16(0))
        return archive
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
