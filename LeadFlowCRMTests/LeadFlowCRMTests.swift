import CoreXLSX
import Foundation
import SwiftData
import XCTest
import zlib
@testable import LeadFlowCRM

@MainActor
final class LeadFlowCRMTests: XCTestCase {

    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            Lead.self,
            CallLog.self,
            FollowUp.self,
            Sale.self,
            Payment.self,
            Installment.self,
            Account.self,
            Expense.self,
            CRMUser.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    func testLocalLoginAndSectionPermissions() throws {
        let container = try makeInMemoryContainer()
        let admin = CRMUser(name: "Owner", position: "Director", userID: " OWNER ", isAdmin: true, permissions: [])
        try admin.setPassword("AdminPass123")
        let salesperson = CRMUser(name: "Sam", position: "Sales", userID: "SAM", isAdmin: false, permissions: [.leads, .prospects])
        try salesperson.setPassword("SalesPass123")
        container.mainContext.insert(admin)
        container.mainContext.insert(salesperson)
        try container.mainContext.save()

        XCTAssertEqual(admin.userID, "owner")
        XCTAssertTrue(admin.canAccess(.settings))
        XCTAssertTrue(salesperson.canAccess(.leads))
        XCTAssertFalse(salesperson.canAccess(.reports))
        XCTAssertFalse(salesperson.canAccess(.settings))
        XCTAssertFalse(salesperson.verifies("wrongPassword"))
        let session = AuthSession()
        XCTAssertFalse(session.signIn(users: [admin, salesperson], userID: "sam", password: "wrongPassword"))
        XCTAssertTrue(session.signIn(users: [admin, salesperson], userID: " Sam ", password: "SalesPass123"))
        XCTAssertEqual(session.currentUser?.id, salesperson.id)
        session.signOut()
        XCTAssertNil(session.currentUser)
    }

    func testExistingCRMStoreOpensWithUserAccounts() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("crm.store")
        let models: [any PersistentModel.Type] = [
            Lead.self, CallLog.self, FollowUp.self, Sale.self, Payment.self, Installment.self, Account.self, Expense.self
        ]
        let oldSchema = Schema(models)
        do {
            let oldContainer = try ModelContainer(for: oldSchema, configurations: [.init(schema: oldSchema, url: store)])
            oldContainer.mainContext.insert(Lead(name: "Existing Lead", phoneNumber: "0501110001"))
            try oldContainer.mainContext.save()
        }
        let schema = Schema(models + [CRMUser.self])
        let container = try ModelContainer(for: schema, configurations: [.init(schema: schema, url: store)])
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<Lead>()).map(\.name), ["Existing Lead"])
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<CRMUser>()), 0)
    }

    // MARK: - AED Currency Tests

    func testAEDCurrencyParsingAndFormattingExactFils() {
        XCTAssertEqual(AEDCurrency.parseToFils("125,000"), 12_500_000)
        XCTAssertEqual(AEDCurrency.parseToFils("AED 1,500.75"), 150_075)
        XCTAssertEqual(AEDCurrency.parseToFils("Dhs 99.99"), 9_999)
        XCTAssertEqual(AEDCurrency.parseToFils("0.05"), 5)
        XCTAssertNil(AEDCurrency.parseToFils("-100"))
        XCTAssertNil(AEDCurrency.parseToFils("10.123"))
        XCTAssertNil(AEDCurrency.parseToFils("abc"))

        XCTAssertEqual(AEDCurrency.formatFils(12_500_000), "AED 125,000")
        XCTAssertEqual(AEDCurrency.formatFils(150_075), "AED 1,500.75")
        XCTAssertEqual(AEDCurrency.splitFils(10_000, into: 3), [3333, 3333, 3334])
    }

    // MARK: - Phone Normalization Tests

    func testPhoneNumberNormalization() {
        XCTAssertEqual(PhoneNumberNormalizer.normalize("+971 50 123 4567"), "501234567")
        XCTAssertEqual(PhoneNumberNormalizer.normalize("050 123 4567"), "501234567")
        XCTAssertEqual(PhoneNumberNormalizer.normalize("00971 50-123-4567"), "501234567")
        XCTAssertEqual(PhoneNumberNormalizer.normalize("971501234567"), "501234567")
        XCTAssertTrue(PhoneNumberNormalizer.isValid("+971 50 123 4567"))
        XCTAssertFalse(PhoneNumberNormalizer.isValid("12345"))
    }

    // MARK: - Asia/Dubai Date & Overdue Logic Tests

    func testDubaiCalendarDateBoundariesAndOverdue() throws {
        let previousTZPref = DubaiCalendar.useSystemTimeZone
        DubaiCalendar.useSystemTimeZone = false
        defer { DubaiCalendar.useSystemTimeZone = previousTZPref }

        // 2026-12-02 20:15:00 UTC == 2026-12-03 00:15:00 GST (UTC+04:00)
        let iso = ISO8601DateFormatter()
        let utcNight = try XCTUnwrap(iso.date(from: "2026-12-02T20:15:00Z"))
        let utcEvening = try XCTUnwrap(iso.date(from: "2026-12-02T14:00:00Z")) // 18:00 GST on Dec 2

        XCTAssertEqual(DubaiCalendar.dayKey(for: utcEvening), "2026-12-02")
        XCTAssertEqual(DubaiCalendar.dayKey(for: utcNight), "2026-12-03")
        XCTAssertFalse(DubaiCalendar.isToday(utcEvening, reference: utcNight))
        XCTAssertTrue(DubaiCalendar.isDateOverdue(utcEvening, reference: utcNight))

        let dec3MorningGST = try XCTUnwrap(iso.date(from: "2026-12-03T06:00:00Z")) // 10:00 GST on Dec 3
        XCTAssertFalse(DubaiCalendar.isDateOverdue(dec3MorningGST, reference: utcNight))
        XCTAssertTrue(DubaiCalendar.isToday(dec3MorningGST, reference: utcNight))
    }

    // MARK: - Sale, Partial Payment & Installment Balance Tests

    func testSalePartialPaymentsAndInstallmentBalances() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let lead = Lead(name: "Omar Al Mansoori", phoneNumber: "+971 50 123 4567", status: .won)
        context.insert(lead)

        let dec1 = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-01"))
        let dec5 = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-05"))
        let dec10 = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-10"))
        let dec2 = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-02 15:00:00"))

        let sale = Sale(lead: lead, saleDate: dec1, totalAmountPaise: 1_000_000) // AED 10,000
        context.insert(sale)

        let inst1 = Installment(sale: sale, installmentNumber: 1, dueDate: dec1, amountPaise: 400_000) // AED 4,000
        let inst2 = Installment(sale: sale, installmentNumber: 2, dueDate: dec5, amountPaise: 300_000) // AED 3,000
        let inst3 = Installment(sale: sale, installmentNumber: 3, dueDate: dec10, amountPaise: 300_000) // AED 3,000
        context.insert(inst1)
        context.insert(inst2)
        context.insert(inst3)
        sale.installments = [inst1, inst2, inst3]

        XCTAssertEqual(sale.paymentStatus, .unpaid)
        XCTAssertEqual(sale.remainingBalancePaise, 1_000_000)
        XCTAssertEqual(sale.overdueAmountPaise(reference: dec2), 400_000) // inst1 due Dec 1 is overdue on Dec 2
        XCTAssertEqual(sale.nextPaymentDueDate, dec1)

        // Pay AED 2,500 -> inst1 has AED 1,500 overdue remaining
        let p1 = Payment(sale: sale, amountPaise: 250_000, paymentDate: dec2, method: .upi)
        context.insert(p1)
        sale.payments.append(p1)

        XCTAssertEqual(sale.paymentStatus, .partiallyPaid)
        XCTAssertEqual(sale.totalPaidPaise, 250_000)
        XCTAssertEqual(sale.remainingBalancePaise, 750_000)
        XCTAssertEqual(sale.overdueAmountPaise(reference: dec2), 150_000)
        XCTAssertEqual(sale.nextPaymentDueDate, dec1)

        // Pay another AED 1,500 -> inst1 fully covered, next due date moves to Dec 5
        let p2 = Payment(sale: sale, amountPaise: 150_000, paymentDate: dec2, method: .bankTransfer)
        context.insert(p2)
        sale.payments.append(p2)

        XCTAssertEqual(sale.remainingBalancePaise, 600_000)
        XCTAssertEqual(sale.overdueAmountPaise(reference: dec2), 0)
        XCTAssertEqual(sale.nextPaymentDueDate, dec5)

        // Pay remaining AED 6,000 -> Paid
        let p3 = Payment(sale: sale, amountPaise: 600_000, paymentDate: dec2, method: .card)
        context.insert(p3)
        sale.payments.append(p3)

        XCTAssertEqual(sale.paymentStatus, .paid)
        XCTAssertEqual(sale.remainingBalancePaise, 0)
        XCTAssertNil(sale.nextPaymentDueDate)
    }

    // MARK: - Follow-up Reminder Window Tests

    func testFollowUpOverdueDueTodayAndUpcomingLogic() throws {
        let now = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-02 14:00:00"))
        let pastHour = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-02 12:00:00"))
        let laterToday = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-02 17:00:00"))
        let twoDaysOut = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-04 11:00:00"))
        let fiveDaysOut = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-07 11:00:00"))

        let overdueFU = FollowUp(dueDate: pastHour, notes: "Missed")
        let todayFU = FollowUp(dueDate: laterToday, notes: "Later today")
        let upcomingFU = FollowUp(dueDate: twoDaysOut, notes: "In 2 days")
        let farFU = FollowUp(dueDate: fiveDaysOut, notes: "In 5 days")
        let completedFU = FollowUp(dueDate: pastHour, notes: "Done", status: .completed)

        XCTAssertTrue(overdueFU.isOverdue(reference: now))
        XCTAssertFalse(overdueFU.isDueToday(reference: now))

        XCTAssertTrue(todayFU.isDueToday(reference: now))
        XCTAssertFalse(todayFU.isOverdue(reference: now))

        XCTAssertTrue(upcomingFU.isUpcoming(withinDays: 3, reference: now))
        XCTAssertFalse(farFU.isUpcoming(withinDays: 3, reference: now))
        XCTAssertFalse(completedFU.isOverdue(reference: now))
    }

    // MARK: - Daily Reports & Excel CSV Export Tests

    func testDailyReportsAndSeparateSalesVsPayments() throws {
        let previousTZPref = DubaiCalendar.useSystemTimeZone
        DubaiCalendar.useSystemTimeZone = false
        defer { DubaiCalendar.useSystemTimeZone = previousTZPref }

        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let lead = Lead(name: "Layla Hassan", phoneNumber: "0501234567", status: .won)
        context.insert(lead)

        let dec1 = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-01 11:00:00"))
        let dec2 = try XCTUnwrap(DubaiCalendar.parseFlexibleDate("2026-12-02 16:00:00"))

        let call1 = CallLog(lead: lead, callDate: dec2, outcome: .connected)
        let call2 = CallLog(lead: lead, callDate: dec2, outcome: .noAnswer)
        let call3 = CallLog(lead: lead, callDate: dec1, outcome: .busy)
        context.insert(call1)
        context.insert(call2)
        context.insert(call3)

        // Sale booked on Dec 1 for AED 5,000, payment received on Dec 2 for AED 2,000
        let sale = Sale(lead: lead, saleDate: dec1, totalAmountPaise: 500_000, paymentDueDate: dec1)
        let payment = Payment(sale: sale, amountPaise: 200_000, paymentDate: dec2, method: .upi)
        context.insert(sale)
        context.insert(payment)
        sale.payments.append(payment)

        let callsDec2 = ReportService.buildDailyCallsReport(calls: [call1, call2, call3], from: dec2, to: dec2)
        XCTAssertEqual(callsDec2.totalCalls, 2)
        XCTAssertEqual(callsDec2.outcomeCounts[.connected], 1)
        XCTAssertEqual(callsDec2.outcomeCounts[.noAnswer], 1)

        // Sales on Dec 2 should be 0, while Payments received on Dec 2 should be AED 2,000
        let salesDec2 = ReportService.buildDailySalesReport(sales: [sale], from: dec2, to: dec2)
        let paymentsDec2 = ReportService.buildPaymentsReceivedReport(payments: [payment], from: dec2, to: dec2)
        XCTAssertEqual(salesDec2.salesCount, 0)
        XCTAssertEqual(salesDec2.totalSaleValuePaise, 0)
        XCTAssertEqual(paymentsDec2.paymentCount, 1)
        XCTAssertEqual(paymentsDec2.totalReceivedPaise, 200_000)

        let outstanding = ReportService.buildOutstandingReport(sales: [sale], reference: dec2)
        XCTAssertEqual(outstanding.totalOutstandingPaise, 300_000)
        XCTAssertEqual(outstanding.totalOverduePaise, 300_000)

        let csv = ReportService.exportDailyCallsCSV(result: callsDec2)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}Date (GST),Total Calls"))
        XCTAssertTrue(csv.contains("02 Dec 2026,2,1,1,0,0,0,0"))
    }

    // MARK: - CSV Import & Backup Round-Trip Tests

    func testCSVImportDuplicatesAndBackupRoundTrip() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let existing = Lead(name: "Existing User", phoneNumber: "0501234567", email: "old@example.com")
        context.insert(existing)
        try context.save()

        let csvString = """
        Full Name,Mobile,Email,Job Title,Nationality,Salary,Source,Status
        "Al Hashimi, Tariq",+971 55-987-6543,tariq@example.com,Civil Engineer,UAE,"AED 25,000",Website,
        Existing Updated,+971501234567,new@example.com,Sales Manager,Indian,18500,Referral,Contacted
        Missing Phone,,bad@example.com,Accountant,Egyptian,12000,Ads,New
        Invalid Salary,+971521112233,bad2@example.com,Driver,Pakistani,notanumber,Ads,New
        """
        let table = try CSVParser.parse(data: Data(csvString.utf8))
        let mapping = SpreadsheetImportService.suggestMapping(headers: table.headers)

        let result = try SpreadsheetImportService.executeImport(
            table: table,
            mapping: mapping,
            duplicateMode: .update,
            context: context
        )

        XCTAssertEqual(result.importedCount, 1)
        XCTAssertEqual(result.updatedCount, 1)
        XCTAssertEqual(result.skippedCount, 0)
        XCTAssertEqual(result.failedRows.count, 2)

        let fetchedLeads = try context.fetch(FetchDescriptor<Lead>())
        XCTAssertEqual(fetchedLeads.count, 2)
        let tariq = try XCTUnwrap(fetchedLeads.first { $0.normalizedPhone == "559876543" })
        XCTAssertEqual(tariq.name, "Al Hashimi, Tariq")
        XCTAssertEqual(tariq.job, "Civil Engineer")
        XCTAssertEqual(tariq.nationality, "UAE")
        XCTAssertEqual(tariq.salaryFils, 2_500_000)
        XCTAssertEqual(tariq.status, .newUncalled)

        // Backup & restore round-trip
        let backupData = try BackupService.exportBackupData(context: context)
        let decoded = try BackupService.decodeBackup(from: backupData)
        XCTAssertEqual(decoded.leads.count, 2)

        try BackupService.deleteAllData(context: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Lead>()).count, 0)

        try BackupService.restoreBackup(decoded, context: context, replaceExisting: true)
        let restored = try context.fetch(FetchDescriptor<Lead>())
        XCTAssertEqual(restored.count, 2)
        let restoredTariq = try XCTUnwrap(restored.first { $0.normalizedPhone == "559876543" })
        XCTAssertEqual(restoredTariq.job, "Civil Engineer")
        XCTAssertEqual(restoredTariq.nationality, "UAE")
        XCTAssertEqual(restoredTariq.salaryFils, 2_500_000)
    }

    // MARK: - XLSX Import & Failed Row Export Tests

    func testXLSXImportAndFailedRowCSVExport() throws {
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
          <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
        </Types>
        """
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
        let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets>
            <sheet name="Leads" sheetId="1" r:id="rId1"/>
          </sheets>
        </workbook>
        """
        let workbookRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
          <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
        </Relationships>
        """
        let sharedStrings = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="5" uniqueCount="5">
          <si><t>Name</t></si>
          <si><t>Phone</t></si>
          <si><t>Source</t></si>
          <si><t>Ananya Verma</t></si>
          <si><t>Referral</t></si>
        </sst>
        """
        let sheet1 = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1">
              <c r="A1" t="s"><v>0</v></c>
              <c r="B1" t="s"><v>1</v></c>
              <c r="C1" t="s"><v>2</v></c>
            </row>
            <row r="2">
              <c r="A2" t="s"><v>3</v></c>
              <c r="B2" t="n"><v>9876543210</v></c>
              <c r="C2" t="s"><v>4</v></c>
            </row>
          </sheetData>
        </worksheet>
        """

        let zipData = makeStoredZipArchive(entries: [
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(rels.utf8)),
            ("xl/workbook.xml", Data(workbook.utf8)),
            ("xl/_rels/workbook.xml.rels", Data(workbookRels.utf8)),
            ("xl/sharedStrings.xml", Data(sharedStrings.utf8)),
            ("xl/worksheets/sheet1.xml", Data(sheet1.utf8))
        ])

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-leads-\(UUID().uuidString).xlsx")
        try zipData.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let table = try SpreadsheetImportService.parseSpreadsheet(url: tempURL)
        XCTAssertEqual(table.headers, ["Name", "Phone", "Source"])
        XCTAssertEqual(table.rows.count, 1)
        XCTAssertEqual(table.rows[0], ["Ananya Verma", "9876543210", "Referral"])

        let container = try makeInMemoryContainer()
        let mapping = SpreadsheetImportService.suggestMapping(headers: table.headers)
        let result = try SpreadsheetImportService.executeImport(
            table: table,
            mapping: mapping,
            duplicateMode: .skip,
            context: container.mainContext
        )
        XCTAssertEqual(result.importedCount, 1)
        XCTAssertEqual(result.failedRows.count, 0)

        let failedCSV = SpreadsheetImportService.exportFailedRowsCSV(
            headers: ["Name", "Phone"],
            failedRows: [FailedImportRow(rowNumber: 3, rawValues: ["", "123"], reason: "Missing required lead name.")]
        )
        XCTAssertTrue(failedCSV.contains("Row Number,Import Error,Name,Phone"))
        XCTAssertTrue(failedCSV.contains("Missing required lead name."))
    }

    // MARK: - Searchable Lead Picker Filtering Tests

    func testSearchableLeadPickerFiltering() {
        let l1 = Lead(name: "Omar Al Mansoori", phoneNumber: "+971 50 111 2233", company: "Emaar", job: "Architect")
        let l2 = Lead(name: "Priya Nair", phoneNumber: "055 987 6543", company: "Dubai Holding", job: "Manager")
        let leads = [l1, l2]

        XCTAssertEqual(SearchableLeadPicker.filterLeads(leads, query: "").count, 2)
        XCTAssertEqual(SearchableLeadPicker.filterLeads(leads, query: "omar").map(\.id), [l1.id])
        XCTAssertEqual(SearchableLeadPicker.filterLeads(leads, query: "050111").map(\.id), [l1.id])
        XCTAssertEqual(SearchableLeadPicker.filterLeads(leads, query: "9876543").map(\.id), [l2.id])
        XCTAssertEqual(SearchableLeadPicker.filterLeads(leads, query: "architect").map(\.id), [l1.id])
        XCTAssertEqual(SearchableLeadPicker.filterLeads(leads, query: "holding").map(\.id), [l2.id])
        XCTAssertTrue(SearchableLeadPicker.filterLeads(leads, query: "nonexistent").isEmpty)
    }

    // MARK: - Excel (.xlsx) Backup Export Tests

    func testExcelBackupExportGeneratesValidMultiSheetWorkbook() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let lead = Lead(
            name: "Zayed Al Nahyan",
            phoneNumber: "+971 50 555 0101",
            email: "zayed@example.com",
            company: "Emirates Corp",
            job: "Director",
            nationality: "UAE",
            salaryFils: 3_500_000,
            leadSource: "Referral",
            notes: "VIP & Priority <lead>",
            status: .won
        )
        let call = CallLog(lead: lead, callDate: Date(), outcome: .connected, notes: "Intro call")
        let followUp = FollowUp(lead: lead, dueDate: Date().addingTimeInterval(3600), notes: "Send proposal")
        let sale = Sale(lead: lead, saleDate: Date(), totalAmountPaise: 1_200_000, notes: "Annual package")
        let payment = Payment(sale: sale, amountPaise: 600_000, paymentDate: Date(), method: .bankTransfer, referenceNumber: "TXN-101")

        context.insert(lead)
        context.insert(call)
        context.insert(followUp)
        context.insert(sale)
        context.insert(payment)
        try context.save()

        let xlsxData = try ExcelBackupService.exportBackupXLSX(context: context)
        let xlsxFile = try XLSXFile(data: xlsxData)
        let workbooks = try xlsxFile.parseWorkbooks()
        let firstWorkbook = try XCTUnwrap(workbooks.first)
        let sheets = try xlsxFile.parseWorksheetPathsAndNames(workbook: firstWorkbook)
        XCTAssertEqual(sheets.compactMap(\.name), ["Leads", "Calls", "Follow-ups", "Sales", "Payments"])

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("backup-test-\(UUID().uuidString).xlsx")
        try xlsxData.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let parsedLeads = try SpreadsheetImportService.parseSpreadsheet(url: tempURL)
        XCTAssertEqual(parsedLeads.rows.count, 1)
        XCTAssertEqual(parsedLeads.rows[0][0], "Zayed Al Nahyan")
        XCTAssertEqual(parsedLeads.rows[0][4], "Director")
        XCTAssertEqual(parsedLeads.rows[0][5], "UAE")
        XCTAssertEqual(parsedLeads.rows[0][6], "35000")
        XCTAssertEqual(parsedLeads.rows[0][12], "VIP & Priority <lead>")
    }

    // MARK: - System Timezone & Sidebar Menu Tests

    func testSystemTimeZoneOptionAndSidebarMenuItems() {
        XCTAssertFalse(SidebarItem.mainMenuItems.contains(.settings))
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.prospects))
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.followUps))
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.scheduleMeeting))
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.clients))
        XCTAssertEqual(SidebarItem.clients.rawValue, "Customers")
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.sales))
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.invoices))
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.payments))
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.expenses))
        XCTAssertTrue(SidebarItem.mainMenuItems.contains(.chartOfAccounts))
        XCTAssertFalse(SidebarItem.mainMenuItems.contains(.calls))
        XCTAssertEqual(SidebarItem.mainMenuItems.count, 12)
        if let leadsIdx = SidebarItem.mainMenuItems.firstIndex(of: .leads),
           let prospectsIdx = SidebarItem.mainMenuItems.firstIndex(of: .prospects),
           let followUpsIdx = SidebarItem.mainMenuItems.firstIndex(of: .followUps),
           let meetingIdx = SidebarItem.mainMenuItems.firstIndex(of: .scheduleMeeting),
           let clientsIdx = SidebarItem.mainMenuItems.firstIndex(of: .clients) {
            XCTAssertEqual(prospectsIdx, leadsIdx + 1)
            XCTAssertEqual(followUpsIdx, prospectsIdx + 1)
            XCTAssertEqual(meetingIdx, followUpsIdx + 1)
            XCTAssertEqual(clientsIdx, meetingIdx + 1)
        } else {
            XCTFail("Expected leads, prospects, followUps, scheduleMeeting, and clients in sidebar menu")
        }
        let salesIndex = SidebarItem.mainMenuItems.firstIndex(of: .sales)
        let invoicesIndex = SidebarItem.mainMenuItems.firstIndex(of: .invoices)
        let paymentsIndex = SidebarItem.mainMenuItems.firstIndex(of: .payments)
        XCTAssertNotNil(salesIndex)
        XCTAssertNotNil(invoicesIndex)
        XCTAssertNotNil(paymentsIndex)
        if let s = salesIndex, let i = invoicesIndex, let p = paymentsIndex {
            XCTAssertEqual(i, s + 1)
            XCTAssertEqual(p, i + 1)
        }

        let previous = DubaiCalendar.useSystemTimeZone
        defer { DubaiCalendar.useSystemTimeZone = previous }

        DubaiCalendar.useSystemTimeZone = false
        XCTAssertEqual(DubaiCalendar.timeZone, DubaiCalendar.dubaiTimeZone)
        XCTAssertEqual(DubaiCalendar.shortTimeZoneLabel, "GST")

        DubaiCalendar.useSystemTimeZone = true
        XCTAssertEqual(DubaiCalendar.timeZone, TimeZone.autoupdatingCurrent)
        XCTAssertTrue(DubaiCalendar.displayTimeZoneDescription.hasPrefix("System ("))
    }

    @MainActor
    func testAppStateDashboardNavigationAndFilters() {
        let appState = AppState()

        appState.openLeads(status: .newUncalled)
        XCTAssertEqual(appState.selectedSidebarItem, .leads)
        XCTAssertEqual(appState.leadsStatusFilter, .newUncalled)

        appState.openFollowUps(filterTab: .today)
        XCTAssertEqual(appState.selectedSidebarItem, .followUps)
        XCTAssertEqual(appState.followUpFilterSelection, .today)

        appState.openCalls(datePreset: .today)
        XCTAssertEqual(appState.selectedSidebarItem, .reports)
        XCTAssertEqual(appState.selectedReport, .calls)
        XCTAssertEqual(appState.callsDatePreset, .today)

        appState.openSales(filter: .dueAndOverdue)
        XCTAssertEqual(appState.selectedSidebarItem, .payments)
        XCTAssertEqual(appState.saleFilterSelection, .dueAndOverdue)

        let lead = Lead(name: "Test Lead", phoneNumber: "0501234567")
        XCTAssertFalse(lead.isClient)
        appState.leadsStatusFilter = .contacted
        appState.leadsSearchText = "abc"
        appState.openLead(lead)
        XCTAssertEqual(appState.selectedSidebarItem, .leads)
        XCTAssertEqual(appState.selectedLeadID, lead.id)
        XCTAssertNil(appState.leadsStatusFilter)
        XCTAssertEqual(appState.leadsSearchText, "")

        lead.status = .won
        XCTAssertTrue(lead.isClient)
        appState.openLead(lead)
        XCTAssertEqual(appState.selectedSidebarItem, .clients)
        XCTAssertEqual(appState.selectedClientID, lead.id)

        let sale = Sale(lead: lead, saleDate: Date(), totalAmountPaise: 100_000, invoiceGenerated: true)
        appState.openInvoice(sale)
        XCTAssertEqual(appState.selectedSidebarItem, .invoices)
        XCTAssertEqual(appState.invoicePaymentSection, .invoices)
        XCTAssertEqual(appState.selectedInvoiceSaleID, sale.id)
    }

    func testPaymentReportColumnsAndClientConversion() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let lead = Lead(name: "Mariam Al Qasimi", phoneNumber: "0509998888", productOrService: "Corporate Plan")
        context.insert(lead)
        XCTAssertFalse(lead.isClient)

        let sale = Sale(
            lead: lead,
            saleDate: Date(),
            totalAmountPaise: 50_000,
            invoiceNumber: "INV-2026-01",
            notes: "Annual consulting fee"
        )
        let payment = Payment(
            sale: sale,
            amountPaise: 50_000,
            paymentDate: Date(),
            method: .upi,
            invoiceNumber: "INV-2026-01",
            notes: "Full payment via UPI"
        )
        context.insert(sale)
        context.insert(payment)
        sale.payments.append(payment)
        lead.sales.append(sale)

        XCTAssertTrue(lead.isClient)

        let report = ReportService.buildPaymentsReceivedReport(payments: [payment], from: Date(), to: Date())
        XCTAssertEqual(report.rows.count, 1)
        let row = try XCTUnwrap(report.rows.first)
        XCTAssertEqual(row.leadName, "Mariam Al Qasimi")
        XCTAssertEqual(row.invoiceNumber, "INV-2026-01")
        XCTAssertEqual(row.descriptionText, "Full payment via UPI")
        XCTAssertEqual(row.paymentMethod, .upi)
        XCTAssertEqual(row.amountPaise, 50_000)

        let csv = ReportService.exportPaymentsReceivedCSV(payments: [payment], from: Date(), to: Date())
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}Name,Date,Payment Collected (AED),Payment Type,Invoice,Description"))
        XCTAssertFalse(csv.contains("(GST)"))

        let pdfData = InvoiceGeneratorService.renderInvoicePDF(
            for: sale,
            companyName: "West Zone",
            companyLogo: nil
        )
        XCTAssertTrue(pdfData.count > 500)
        XCTAssertTrue(String(decoding: pdfData.prefix(5), as: UTF8.self) == "%PDF-")
    }

    @MainActor
    func testLeadNoAnswerAttemptsAndProspectToClientPipeline() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let appState = AppState()

        let lead = Lead(name: "Nadia Al Suwaidi", phoneNumber: "0507771111")
        context.insert(lead)
        XCTAssertFalse(lead.isProspect)
        XCTAssertFalse(lead.isClient)
        XCTAssertEqual(lead.noAnswerCount, 0)

        let t1 = Date().addingTimeInterval(-3600)
        let t2 = Date().addingTimeInterval(-1800)
        let na1 = CallLog(lead: lead, callDate: t1, outcome: .noAnswer, notes: "Attempt #1")
        let na2 = CallLog(lead: lead, callDate: t2, outcome: .noAnswer, notes: "Attempt #2")
        context.insert(na1)
        context.insert(na2)
        lead.callLogs.append(contentsOf: [na1, na2])
        lead.status = .noAnswer

        XCTAssertEqual(lead.noAnswerCount, 2)
        XCTAssertEqual(lead.noAnswerCalls.map(\.callDate), [t1, t2])
        XCTAssertFalse(lead.isProspect)
        XCTAssertFalse(lead.isClient)
        appState.openLead(lead)
        XCTAssertEqual(appState.selectedSidebarItem, .leads)

        let connected = CallLog(lead: lead, callDate: Date(), outcome: .connected, notes: "Interested")
        context.insert(connected)
        lead.callLogs.append(connected)
        lead.status = .contacted

        XCTAssertTrue(lead.isProspect)
        XCTAssertFalse(lead.isClient)
        appState.openLead(lead)
        XCTAssertEqual(appState.selectedSidebarItem, .prospects)
        XCTAssertEqual(appState.selectedProspectID, lead.id)

        let sale = Sale(lead: lead, saleDate: Date(), totalAmountPaise: 250_000, invoiceGenerated: true)
        context.insert(sale)
        lead.sales.append(sale)
        lead.status = .won

        XCTAssertTrue(lead.isClient)
        XCTAssertFalse(lead.isProspect)
        appState.openLead(lead)
        XCTAssertEqual(appState.selectedSidebarItem, .clients)
        XCTAssertEqual(appState.selectedClientID, lead.id)
    }

    func testLeadsThreeSectionsAndLostReport() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let newLead = Lead(name: "Fresh Lead", phoneNumber: "0501110001", company: "MBA")
        let noAnswerLead = Lead(name: "No Answer Lead", phoneNumber: "0501110002", company: "BSc", status: .noAnswer)
        let naCall = CallLog(lead: noAnswerLead, callDate: Date(), outcome: .noAnswer)
        noAnswerLead.callLogs.append(naCall)

        let scheduledLead = Lead(name: "Scheduled Lead", phoneNumber: "0501110003", company: "BCom")
        let fu = FollowUp(lead: scheduledLead, dueDate: Date().addingTimeInterval(3600), notes: "Call tomorrow")
        scheduledLead.followUps.append(fu)

        let wrongLead = Lead(name: "Wrong Lead", phoneNumber: "0501110004", company: "BBA", status: .lost, lostReason: "Wrong Number", lostAt: Date())

        context.insert(newLead)
        context.insert(noAnswerLead)
        context.insert(naCall)
        context.insert(scheduledLead)
        context.insert(fu)
        context.insert(wrongLead)

        XCTAssertTrue(newLead.isNewLead)
        XCTAssertFalse(newLead.isNoAnswerLead)
        XCTAssertFalse(newLead.isScheduledNextTime)

        XCTAssertTrue(noAnswerLead.isNoAnswerLead)
        XCTAssertFalse(noAnswerLead.isNewLead)

        XCTAssertTrue(scheduledLead.isScheduledNextTime)
        XCTAssertFalse(scheduledLead.isNewLead)
        XCTAssertFalse(scheduledLead.isProspect)

        XCTAssertFalse(wrongLead.isInLeadsPool)
        XCTAssertFalse(wrongLead.isProspect)

        let lostReport = ReportService.buildLostLeadsReport(leads: [newLead, noAnswerLead, scheduledLead, wrongLead])
        XCTAssertEqual(lostReport.totalLostCount, 1)
        XCTAssertEqual(lostReport.wrongNumberCount, 1)
        XCTAssertEqual(lostReport.rows.first?.education, "BBA")
        XCTAssertEqual(lostReport.rows.first?.reason, "Wrong Number")
    }

    private func makeStoredZipArchive(entries: [(String, Data)]) -> Data {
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

            // Local file header
            archive.appendLittleEndian(UInt32(0x04034B50))
            archive.appendLittleEndian(UInt16(20)) // version needed
            archive.appendLittleEndian(UInt16(0))  // flags
            archive.appendLittleEndian(UInt16(0))  // method: store
            archive.appendLittleEndian(UInt16(0))  // mod time
            archive.appendLittleEndian(UInt16(0))  // mod date
            archive.appendLittleEndian(crc)
            archive.appendLittleEndian(size)
            archive.appendLittleEndian(size)
            archive.appendLittleEndian(UInt16(nameData.count))
            archive.appendLittleEndian(UInt16(0))  // extra length
            archive.append(nameData)
            archive.append(payload)

            // Central directory header
            centralDirectory.appendLittleEndian(UInt32(0x02014B50))
            centralDirectory.appendLittleEndian(UInt16(20)) // version made by
            centralDirectory.appendLittleEndian(UInt16(20)) // version needed
            centralDirectory.appendLittleEndian(UInt16(0))  // flags
            centralDirectory.appendLittleEndian(UInt16(0))  // method: store
            centralDirectory.appendLittleEndian(UInt16(0))  // mod time
            centralDirectory.appendLittleEndian(UInt16(0))  // mod date
            centralDirectory.appendLittleEndian(crc)
            centralDirectory.appendLittleEndian(size)
            centralDirectory.appendLittleEndian(size)
            centralDirectory.appendLittleEndian(UInt16(nameData.count))
            centralDirectory.appendLittleEndian(UInt16(0))  // extra length
            centralDirectory.appendLittleEndian(UInt16(0))  // comment length
            centralDirectory.appendLittleEndian(UInt16(0))  // disk number
            centralDirectory.appendLittleEndian(UInt16(0))  // internal attrs
            centralDirectory.appendLittleEndian(UInt32(0))  // external attrs
            centralDirectory.appendLittleEndian(offset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        // End of central directory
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
