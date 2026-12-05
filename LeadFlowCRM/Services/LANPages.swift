import Foundation
import SwiftData

@MainActor
enum LANPages {
    private static let sections = SidebarItem.mainMenuItems

    static func staticAsset(for path: String) -> LANResponse? {
        switch path {
        case "/app.css":
            guard let data = resourceData(name: "app", ext: "css") else { return nil }
            return LANResponse(contentType: "text/css; charset=utf-8", body: data)
        case "/app.js":
            guard let data = resourceData(name: "app", ext: "js") else { return nil }
            return LANResponse(contentType: "application/javascript; charset=utf-8", body: data)
        default:
            return nil
        }
    }

    private static func resourceData(name: String, ext: String) -> Data? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "WebApp")
            ?? Bundle.main.url(forResource: name, withExtension: ext) {
            return try? Data(contentsOf: url)
        }
        return nil
    }

    static func respond(_ request: LANRequest, user: CRMUser, context: ModelContext, forms: LANFormSession) throws -> LANResponse {
        if request.path.hasPrefix("/api/") {
            return LANAPI.handle(request, user: user, context: context)
        }
        if request.path == "/", request.method == "GET" {
            if let htmlData = resourceData(name: "index", ext: "html"),
               let html = String(data: htmlData, encoding: .utf8) {
                let csrfMeta = "<meta name=\"lf-csrf\" content=\"\(forms.token)\">"
                let injected = html.replacingOccurrences(of: "<!--leadflow-csrf-meta-->", with: csrfMeta)
                let cookie = "Set-Cookie: __Host-lf_form=\(forms.token); Path=/; Secure; HttpOnly; SameSite=Strict"
                return LANResponse(
                    contentType: "text/html; charset=utf-8",
                    body: Data(injected.utf8),
                    headers: forms.setCookie ? [cookie] : []
                )
            }
            guard let index = sections.firstIndex(where: user.canAccess) else {
                return forms.page(page(title: "No sections assigned", content: "<p>Ask your administrator for access.</p>", user: user))
            }
            return .redirect("/section/\(index)")
        }
        let path = request.path.split(separator: "/", omittingEmptySubsequences: false)
        if path.count == 3, path[1] == "invoice", request.method == "GET" {
            guard user.canAccess(.invoices) else { return .init(status: "403 Forbidden", text: "You do not have access to invoices.") }
            guard let key = UUID(uuidString: String(path[2])),
                  let sale = try fetch(Sale.self, context).first(where: { $0.id == key && $0.invoiceGenerated }) else {
                return .init(status: "404 Not Found", text: "Invoice not found.")
            }
            let settings = AppSettings()
            let pdf = InvoiceGeneratorService.renderInvoicePDF(
                for: sale, companyName: settings.companyName, companyLogo: settings.companyLogoImage,
                style: settings.invoiceTemplateStyle, accentTheme: settings.invoiceAccentTheme,
                headerTitle: settings.invoiceHeaderTitle, showLogo: settings.invoiceShowLogo,
                bankDetails: settings.invoiceBankDetails, footerNotes: settings.invoiceFooterNotes
            )
            return .init(contentType: "application/pdf", body: pdf, headers: ["Content-Disposition: attachment; filename=Invoice.pdf"])
        }
        guard path.count == 3, path[1] == "section", let index = Int(path[2]), sections.indices.contains(index) else {
            return .init(status: "404 Not Found", text: "Page not found.")
        }
        let section = sections[index]
        guard user.canAccess(section) else { return .init(status: "403 Forbidden", text: "You do not have access to this section.") }
        if request.method == "POST" {
            do {
                try save(section, form: request.form, context: context)
                return .redirect("/section/\(index)")
            } catch let error as FormError {
                return forms.page(page(title: section.rawValue, content: "<section class='panel' role='alert'><p>\(escape(error.message))</p><a href='/section/\(index)'>Back to section</a></section>", user: user, active: section))
            }
        }
        return forms.page(page(title: section.rawValue, content: try render(section, user: user, context: context), user: user, active: section))
    }

    static func login(error: String = "") -> String {
        page(title: "Sign in", content: """
        <p>Use the user ID and password assigned by your administrator.</p>
        \(error.isEmpty ? "" : "<p class='error' role='alert'>\(escape(error))</p>")
        <form method="post" action="/login">
        \(LANFormSession.placeholder)
        <label>User ID <input name="user" autocomplete="username" maxlength="120" required></label>
        <label>Password <input name="password" type="password" autocomplete="current-password" maxlength="256" required></label>
        <button>Sign in</button></form>
        """)
    }

    private static func render(_ section: SidebarItem, user: CRMUser, context: ModelContext) throws -> String {
        switch section {
        case .dashboard:
            let leads = try fetch(Lead.self, context)
            let followUps = try fetch(FollowUp.self, context)
            let now = Date()
            let pool = leads.filter(\.isInLeadsPool)
            let today = followUps.filter { $0.isDueToday(reference: now) }
            let overdue = followUps.filter { $0.isOverdue(reference: now) }
            let sales = user.canAccess(.sales) || user.canAccess(.payments) ? try fetch(Sale.self, context) : []
            let salesToday = sales.filter { DubaiCalendar.isToday($0.saleDate, reference: now) }
            var cards = [
                metric("Leads Pool", String(pool.count), "\(pool.filter(\.isNewLead).count) new · \(pool.filter(\.isNoAnswerLead).count) no answer", "blue"),
                metric("Prospects", String(leads.filter(\.isProspect).count), "Documents, overview and meetings", "teal"),
                metric("Customers", String(leads.filter(\.isClient).count), "Converted leads", "green"),
                metric("Follow-ups & Meetings", String(today.count + overdue.count), "\(today.count) today · \(overdue.count) overdue", "orange")
            ]
            if user.canAccess(.sales) {
                cards.append(metric("Sales Today", money(salesToday.reduce(0) { $0 + $1.totalAmountPaise }), "\(salesToday.count) sales booked today", "blue"))
            }
            if user.canAccess(.payments) {
                let paymentsToday = try fetch(Payment.self, context).filter { DubaiCalendar.isToday($0.paymentDate, reference: now) }
                cards.append(metric("Collected Today", money(paymentsToday.reduce(0) { $0 + $1.amountPaise }), "Payments received today", "green"))
                cards.append(metric("Outstanding", money(sales.reduce(0) { $0 + $1.remainingBalancePaise }), "Remaining balance", "teal"))
            }
            let dueSales = sales.filter { $0.isPaymentOverdue(reference: now) || $0.isPaymentDueToday(reference: now) }
            func reminders(_ items: [FollowUp]) -> String {
                table(["Contact", "Due", "Notes"], items.sorted { $0.dueDate < $1.dueDate }.prefix(10).map {
                    [$0.lead?.name ?? "", date($0.dueDate), $0.notes]
                })
            }
            var panels = ""
            if user.canAccess(.followUps) {
                panels += panel("Overdue Follow-ups", reminders(overdue.filter { !$0.notes.hasPrefix("[Meeting]") }))
                    + panel("Today’s Follow-ups", reminders(today.filter { !$0.notes.hasPrefix("[Meeting]") }))
            }
            if user.canAccess(.leads) {
                panels += panel("New / Uncalled Leads", table(["Name", "Company", "Phone"], pool.filter(\.isNewLead).prefix(10).map { [$0.name, $0.company, $0.phoneNumber] }))
            }
            if user.canAccess(.payments) {
                panels += panel("Due & Overdue Payments", table(["Customer", "Invoice", "Balance"], dueSales.prefix(10).map {
                    [$0.lead?.name ?? "", $0.invoiceNumber, money($0.remainingBalancePaise)]
                }))
            }
            return "<div class='metrics'>\(cards.joined())</div><div class='dashboard-panels'>\(panels)</div>"
        case .leads, .prospects, .clients:
            let leads = try fetch(Lead.self, context).filter {
                section == .leads ? $0.isInLeadsPool : section == .prospects ? $0.isProspect : $0.isClient
            }
            let rows = leads.map { [$0.name, $0.phoneNumber, $0.email, $0.company, $0.status.rawValue, $0.notes] }
            let fields = input("name", "Name") + input("phone", "Phone") + input("email", "Email", required: false)
                + input("company", "Company", required: false) + input("notes", "Notes", required: false)
            let edit = leads.map { lead in
                let fields = input("name", "Name", value: lead.name) + input("phone", "Phone", value: lead.phoneNumber)
                    + input("email", "Email", value: lead.email, required: false)
                    + input("company", "Company", value: lead.company, required: false)
                    + input("notes", "Notes", value: lead.notes, required: false)
                    + (section == .prospects ? select("stage", "Prospect stage", ProspectStage.allCases.map { ($0.rawValue, $0.rawValue) }, selected: lead.prospectStage.rawValue) : "")
                return "<details><summary>Edit \(escape(lead.name))</summary>\(form(fields, action: "Save", id: lead.id))</details>"
            }.joined()
            return table(["Name", "Phone", "Email", "Company", "Status", "Notes"], rows)
                + (section == .leads ? panel("Add lead", form(fields, action: "Add lead")) : "") + edit
        case .followUps, .scheduleMeeting:
            let meeting = section == .scheduleMeeting
            let records = try fetch(FollowUp.self, context).filter { $0.notes.hasPrefix("[Meeting]") == meeting }
            let rows = records.map { [$0.lead?.name ?? "", date($0.dueDate), $0.status.rawValue, $0.notes] }
            let cards = records.filter { $0.status == .pending }.map {
                let body = select("status", "Status", FollowUpStatus.allCases.map { ($0.rawValue, $0.rawValue) }, selected: $0.status.rawValue)
                    + dueInput(value: dueFormatter.string(from: $0.dueDate))
                return "<details><summary>Update \(escape($0.lead?.name ?? date($0.dueDate)))</summary>\(form(body, action: "Save", id: $0.id))</details>"
            }.joined()
            let fields = try leadSelect(context) + dueInput()
                + input("notes", "Notes", required: false)
            return table(["Contact", "Due", "Status", "Notes"], rows)
                + panel(meeting ? "Schedule meeting" : "Add follow-up", form(fields, action: "Save")) + cards
        case .sales, .invoices:
            let sales = try fetch(Sale.self, context).filter { section == .sales || $0.invoiceGenerated }
            let rows = sales.map { [$0.lead?.name ?? "", date($0.saleDate), $0.invoiceNumber, money($0.totalAmountPaise), money($0.remainingBalancePaise)] }
            let actions: String
            if section == .sales {
                actions = try panel("Record sale", form(leadSelect(context) + amountInput + input("notes", "Notes", required: false), action: "Record sale"))
            } else {
                let unissued = try fetch(Sale.self, context).filter { !$0.invoiceGenerated }
                actions = panel("Issue invoice", form(select("sale", "Sale", unissued.map {
                    ($0.id.uuidString, "\($0.lead?.name ?? "Sale") · \(money($0.totalAmountPaise))")
                }), action: "Issue invoice"))
                + sales.map { "<p><a href='/invoice/\($0.id.uuidString)'>Download \(escape($0.invoiceNumber))</a></p>" }.joined()
            }
            return table(["Customer", "Date", "Invoice", "Total", "Balance"], rows) + actions
        case .payments:
            let payments = try fetch(Payment.self, context)
            let sales = try fetch(Sale.self, context).filter { $0.remainingBalancePaise > 0 }
            let rows = payments.map { [$0.sale?.lead?.name ?? "", date($0.paymentDate), money($0.amountPaise), $0.method.rawValue, $0.referenceNumber] }
            let fields = select("sale", "Sale", sales.map { ($0.id.uuidString, "\($0.lead?.name ?? "Sale") · \(money($0.remainingBalancePaise)) due") })
                + amountInput + methodSelect + input("reference", "Reference", required: false)
            return table(["Customer", "Date", "Amount", "Method", "Reference"], rows) + panel("Record payment", form(fields, action: "Record payment"))
        case .expenses:
            let expenses = try fetch(Expense.self, context)
            let accounts = try fetch(Account.self, context).filter { $0.isActive && $0.type == .expense }
            let rows = expenses.map { [date($0.date), $0.category, $0.vendor, $0.descriptionText, money($0.amountFils), money($0.balanceFils)] }
            let fields = select("account", "Expense account", accounts.map { ($0.code, "\($0.code) · \($0.name)") })
                + input("vendor", "Vendor", required: false) + input("description", "Description") + amountInput + methodSelect
            return table(["Date", "Account", "Vendor", "Description", "Total", "Due"], rows) + panel("Record paid expense", form(fields, action: "Record expense"))
        case .chartOfAccounts:
            let accounts = try fetch(Account.self, context).sorted { $0.code < $1.code }
            let rows = accounts.map { [$0.code, $0.name, $0.type.rawValue, $0.subType, money($0.openingBalanceFils), $0.isActive ? "Active" : "Inactive"] }
            let fields = input("code", "Account code") + input("name", "Name") + select("type", "Type", AccountType.allCases.map { ($0.rawValue, $0.rawValue) })
            return table(["Code", "Name", "Type", "Subtype", "Opening balance", "Status"], rows) + panel("Add account", form(fields, action: "Add account"))
        case .reports:
            let calls = try fetch(CallLog.self, context)
            let sales = try fetch(Sale.self, context)
            let payments = try fetch(Payment.self, context)
            let fields = try leadSelect(context) + select("outcome", "Outcome", CallOutcome.allCases.map { ($0.rawValue, $0.rawValue) })
                + input("notes", "Notes", required: false)
            return panel("Log call", form(fields, action: "Save call"))
                + panel("Calls", table(["Date", "Contact", "Outcome"], calls.map { [date($0.callDate), $0.lead?.name ?? "", $0.outcome.rawValue] }))
                + panel("Sales and outstanding balances", table(["Date", "Customer", "Total", "Outstanding"], sales.map {
                    [date($0.saleDate), $0.lead?.name ?? "", money($0.totalAmountPaise), money($0.remainingBalancePaise)]
                }))
                + panel("Payments received", table(["Date", "Customer", "Amount"], payments.map { [date($0.paymentDate), $0.sale?.lead?.name ?? "", money($0.amountPaise)] }))
        default:
            return ""
        }
    }

    private static func save(_ section: SidebarItem, form: [String: String], context: ModelContext) throws {
        let id = UUID(uuidString: form["id"] ?? "")
        let settings = AppSettings()
        let now = Date()
        if [.sales, .invoices, .payments, .expenses].contains(section),
           settings.isMonthClosed(String(DubaiCalendar.dayKey(for: now).prefix(7))) {
            throw FormError("The current accounting month is closed.")
        }
        func required(_ key: String) throws -> String {
            let value = (form[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.count <= 2000 else { throw FormError("Fill in the required fields.") }
            return value
        }
        func amount() throws -> Int64 {
            guard let value = AEDCurrency.parseToFils(try required("amount")), (1...100_000_000_000).contains(value) else {
                throw FormError("Enter a valid positive amount in AED.")
            }
            return value
        }
        func lead() throws -> Lead {
            guard let key = UUID(uuidString: try required("lead")), let lead = try fetch(Lead.self, context).first(where: { $0.id == key }) else {
                throw FormError("Choose an existing contact.")
            }
            return lead
        }
        func sale() throws -> Sale {
            guard let key = UUID(uuidString: try required("sale")), let sale = try fetch(Sale.self, context).first(where: { $0.id == key }) else {
                throw FormError("Choose an existing sale.")
            }
            return sale
        }
        func paymentMethod() throws -> PaymentMethod {
            guard let method = PaymentMethod(rawValue: try required("method")) else { throw FormError("Choose a payment method.") }
            return method
        }
        do {
            switch section {
            case .leads, .prospects, .clients:
                let name = try required("name")
                let phone = try required("phone")
                let leads = try fetch(Lead.self, context)
                let normalized = PhoneNumberNormalizer.normalize(phone)
                guard !normalized.isEmpty else { throw FormError("Enter a valid phone number.") }
                if let id {
                    guard let lead = leads.first(where: { $0.id == id }),
                          (section == .leads ? lead.isInLeadsPool : section == .prospects ? lead.isProspect : lead.isClient) else {
                        throw FormError("This contact no longer belongs to this section.")
                    }
                    if normalized != lead.normalizedPhone, leads.contains(where: { $0.normalizedPhone == normalized && $0.id != id }) {
                        throw FormError("Another contact already uses this phone number.")
                    }
                    lead.name = name
                    lead.updatePhoneNumber(phone)
                    lead.email = form["email"] ?? ""
                    lead.company = form["company"] ?? ""
                    lead.notes = form["notes"] ?? ""
                    if section == .prospects, let stage = ProspectStage(rawValue: form["stage"] ?? "") { lead.prospectStage = stage }
                } else {
                    guard section == .leads, form["id"] == nil else { throw FormError("Invalid contact.") }
                    guard !leads.contains(where: { $0.normalizedPhone == normalized }) else {
                        throw FormError("Another contact already uses this phone number.")
                    }
                    context.insert(Lead(name: name, phoneNumber: phone, email: form["email"] ?? "", company: form["company"] ?? "", notes: form["notes"] ?? ""))
                }
            case .followUps, .scheduleMeeting:
                let meeting = section == .scheduleMeeting
                guard let due = dueFormatter.date(from: try required("due")) else { throw FormError("Enter a valid date and time.") }
                if let id {
                    guard let entry = try fetch(FollowUp.self, context).first(where: { $0.id == id }),
                          entry.notes.hasPrefix("[Meeting]") == meeting, entry.status == .pending,
                          let status = FollowUpStatus(rawValue: form["status"] ?? "") else { throw FormError("Invalid reminder.") }
                    entry.status = status
                    entry.completedAt = status == .completed ? now : nil
                    entry.dueDate = due
                } else {
                    guard form["id"] == nil else { throw FormError("Invalid reminder.") }
                    let notes = (form["notes"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !notes.hasPrefix("[Meeting]") else { throw FormError("Use the Schedule Meeting section for meetings.") }
                    context.insert(FollowUp(lead: try lead(), dueDate: due, notes: (meeting ? "[Meeting] " : "") + notes))
                }
            case .sales:
                let contact = try lead()
                let total = try amount()
                context.insert(Sale(lead: contact, totalAmountPaise: total, notes: form["notes"] ?? ""))
                contact.status = .won
            case .invoices:
                let record = try sale()
                guard !record.invoiceGenerated else { throw FormError("This invoice has already been issued.") }
                if record.invoiceNumber.isEmpty {
                    record.invoiceNumber = InvoiceGeneratorService.suggestedInvoiceNumber(existingSales: try fetch(Sale.self, context), prefix: settings.invoicePrefix)
                }
                record.invoiceGenerated = true
                record.invoiceGeneratedAt = now
            case .payments:
                let record = try sale()
                let paid = try amount()
                guard paid <= record.remainingBalancePaise else { throw FormError("Payment exceeds the remaining balance.") }
                context.insert(Payment(sale: record, amountPaise: paid, method: try paymentMethod(), invoiceNumber: record.invoiceNumber, referenceNumber: form["reference"] ?? ""))
            case .expenses:
                let code = try required("account")
                guard let account = try fetch(Account.self, context).first(where: { $0.code == code && $0.isActive && $0.type == .expense }) else {
                    throw FormError("Choose an active expense account.")
                }
                context.insert(Expense(category: account.name, accountCode: account.code, vendor: form["vendor"] ?? "",
                                       descriptionText: try required("description"), amountFils: try amount(), paymentMethod: try paymentMethod()))
            case .chartOfAccounts:
                let code = try required("code")
                guard let type = AccountType(rawValue: try required("type")),
                      !(try fetch(Account.self, context).contains { $0.code == code }) else { throw FormError("Choose a valid type and a unique account code.") }
                context.insert(Account(code: code, name: try required("name"), type: type))
            case .reports:
                let contact = try lead()
                guard let outcome = CallOutcome(rawValue: try required("outcome")) else { throw FormError("Choose a call outcome.") }
                context.insert(CallLog(lead: contact, outcome: outcome, notes: form["notes"] ?? ""))
                contact.lastContactedAt = now
                if contact.isInLeadsPool {
                    if outcome.isConnected { contact.status = .contacted }
                    if outcome.isUnanswered { contact.status = .noAnswer }
                }
            default:
                throw FormError("This section does not accept changes.")
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private struct FormError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    private static func fetch<T: PersistentModel>(_ type: T.Type, _ context: ModelContext) throws -> [T] {
        try context.fetch(FetchDescriptor<T>())
    }

    private static func date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = DubaiCalendar.dubaiTimeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private static func money(_ fils: Int64) -> String { AEDCurrency.formatFils(fils) }

    private static var dueFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = DubaiCalendar.dubaiTimeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter
    }

    private static func dueInput(value: String = "") -> String {
        "<label>Due date and time (Dubai)<input name='due' type='datetime-local' value='\(escape(value))' required></label>"
    }

    private static func leadSelect(_ context: ModelContext) throws -> String {
        select("lead", "Contact", try fetch(Lead.self, context).sorted { $0.name < $1.name }.map { ($0.id.uuidString, $0.name) })
    }

    private static var amountInput: String { input("amount", "Amount (AED)") }
    private static var methodSelect: String {
        select("method", "Payment method", PaymentMethod.allCases.map { ($0.rawValue, $0.rawValue) })
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "'", with: "&#39;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func input(_ key: String, _ label: String, value: String = "", required: Bool = true) -> String {
        "<label>\(escape(label))<input name='\(key)' value='\(escape(value))' maxlength='2000' \(required ? "required" : "")></label>"
    }

    private static func select(_ key: String, _ label: String, _ options: [(String, String)], selected: String? = nil) -> String {
        let list = options.map { value, name in
            "<option value='\(escape(value))' \(value == selected ? "selected" : "")>\(escape(name))</option>"
        }.joined()
        return "<label>\(escape(label))<select name='\(key)' required><option value=''>Choose…</option>\(list)</select></label>"
    }

    private static func form(_ fields: String, action: String, id: UUID? = nil) -> String {
        let hidden = id.map { "<input type='hidden' name='id' value='\($0.uuidString)'>" } ?? ""
        return "<form method='post'>\(LANFormSession.placeholder)\(hidden)\(fields)<button>\(escape(action))</button></form>"
    }

    private static func panel(_ title: String, _ content: String) -> String {
        "<section class='panel'><h2>\(escape(title))</h2>\(content)</section>"
    }

    private static func metric(_ title: String, _ value: String, _ detail: String, _ color: String) -> String {
        "<div class='metric \(color)'><h2>\(escape(title))</h2><strong>\(escape(value))</strong><p>\(escape(detail))</p></div>"
    }

    private static func table(_ columns: [String], _ rows: [[String]]) -> String {
        guard !rows.isEmpty else { return "<p>No records yet.</p>" }
        let header = columns.map { "<th scope='col'>\(escape($0))</th>" }.joined()
        let body = rows.map { row in
            "<tr>" + zip(columns, row).map { label, value in
                "<td><span class='cell-label' aria-hidden='true'>\(escape(label))</span><span>\(escape(value.isEmpty ? "—" : value))</span></td>"
            }.joined() + "</tr>"
        }.joined()
        return "<div class='table' tabindex='0' role='region' aria-label='Record list'><table role='table'><thead><tr>\(header)</tr></thead><tbody>\(body)</tbody></table></div>"
    }

    private static func page(title: String, content: String, user: CRMUser? = nil, active: SidebarItem? = nil) -> String {
        let settings = AppSettings()
        let company = settings.companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        let brand = escape(company.isEmpty ? "LeadFlow CRM" : company)
        let today = escape(DubaiCalendar.formatDate(Date()))
        let signOut = """
        <form class="account" method="post" action="/logout">
        \(LANFormSession.placeholder)
        <span>\(escape(user?.name ?? ""))</span><button class="secondary">Sign Out</button></form>
        """
        let pageContents: String
        if let user {
            let links = sections.enumerated().filter { user.canAccess($0.element) }.map { index, item in
                "<a href='/section/\(index)'\(item == active ? " aria-current='page'" : "")>\(escape(item.rawValue))</a>"
            }.joined()
            pageContents = """
            <a class="skip" href="#main">Skip to content</a>
            <div class="workspace">
              <aside class="sidebar">
                <div class="brand"><strong>\(brand)</strong><span>\(today)</span></div>
                <nav class="section-list" aria-label="CRM sections">\(links)</nav>
                <div class="sidebar-foot"><strong>LeadFlow CRM</strong>\(signOut)</div>
              </aside>
              <div class="work-area">
                <header class="toolbar">
                  <details class="mobile-menu"><summary>CRM sections</summary>
                    <nav aria-label="CRM sections">\(links)</nav>\(signOut)
                  </details>
                  <h1>\(escape(title))</h1>
                </header>
                <main id="main">\(content)</main>
              </div>
            </div>
            """
        } else {
            pageContents = """
            <main class="login"><div class="panel">
              <div class="brand"><strong>\(brand)</strong></div>
              <h1>\(escape(title))</h1>\(content)
            </div></main>
            """
        }
        let appearance = settings.appearanceMode == .dark ? "dark" : settings.appearanceMode == .light ? "light" : "system"
        return """
        <!doctype html><html lang="en" data-appearance="\(appearance)"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(escape(title)) · LeadFlow CRM</title><style>\(style)</style></head><body>\(pageContents)</body></html>
        """
    }

    private static let style = """
    :root{color-scheme:light dark;font:15px -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;
      --bg:light-dark(#f5f5f7,#201f23);--panel:light-dark(#fff,#29292e);--side:light-dark(#ececf0,#28282d);
      --ink:light-dark(#202126,#f2f2f7);--muted:light-dark(#565b65,#b5b6c1);--edge:light-dark(#d9dbe2,#464751);
      --accent:light-dark(#075bad,#85bdff);--selected:light-dark(#dceafb,#273e58)}
    [data-appearance=light]{color-scheme:light}[data-appearance=dark]{color-scheme:dark}
    *,*::before,*::after{box-sizing:border-box} body{margin:0;background:var(--bg);color:var(--ink);line-height:1.45}
    h1,h2,p{margin:0} h1{font-size:clamp(1.25rem,2vw,1.65rem);line-height:1.2} h2{font-size:1rem}
    :focus-visible{outline:2px solid var(--accent);outline-offset:2px} a{color:var(--accent)}
    .skip{position:absolute;left:1rem;top:-6rem;z-index:5;background:var(--panel);padding:.75rem}.skip:focus{top:1rem}
    .workspace{display:grid;grid-template-columns:14.5rem minmax(0,1fr);min-height:100vh}
    .sidebar{position:sticky;top:0;height:100vh;display:flex;flex-direction:column;overflow:auto;
      background:var(--side);padding:1rem .75rem;border-inline-end:1px solid var(--edge)}
    .brand{display:grid;gap:.125rem;padding:.4rem .65rem .95rem;overflow-wrap:anywhere}
    .brand strong{font-size:1.15rem}.brand span,.account span{color:var(--muted);font-size:.87rem}
    nav{display:grid;gap:.18rem} nav a{display:flex;align-items:center;min-height:2.35rem;
      padding:.4rem .65rem;text-decoration:none;color:inherit;border-radius:.45rem}
    nav a:hover,nav a[aria-current=page]{background:var(--selected);color:var(--accent)}
    nav a[aria-current=page]{font-weight:650}
    .sidebar-foot{margin-top:auto;padding:1rem .65rem 0}.sidebar-foot>strong{font-size:.85rem}
    .account{display:flex;align-items:center;justify-content:space-between;gap:.5rem;margin-top:.55rem}
    .account span{overflow-wrap:anywhere;min-width:0}.account button{flex-shrink:0;font-size:.85rem}
    .work-area{min-width:0}.toolbar{background:var(--panel);border-block-end:1px solid var(--edge);padding:1rem 1.45rem}
    main{display:grid;gap:1rem;max-width:100rem;margin:auto;padding:1.25rem 1.45rem;min-width:0}
    .panel,.metric,main>details,.table{background:var(--panel);border:1px solid var(--edge);border-radius:.65rem;min-width:0}
    .panel,.metric,main>details{padding:.9rem 1rem}.panel{display:grid;gap:.75rem}
    .metrics,.dashboard-panels{display:grid;gap:.8rem;min-width:0}
    .metrics{grid-template-columns:repeat(auto-fit,minmax(min(100%,13.7rem),1fr))}
    .dashboard-panels{grid-template-columns:repeat(auto-fit,minmax(min(100%,26rem),1fr));align-items:start}
    .metric{border-inline-start:3px solid var(--accent)}
    .metric.teal{border-inline-start-color:#00877d}.metric.green{border-inline-start-color:#308443}
    .metric.orange{border-inline-start-color:#c46710}.metric strong{display:block;margin:.28rem 0;font-size:1.55rem;overflow-wrap:anywhere}
    .metric p,.panel p{color:var(--muted);font-size:.9rem}
    form:not(.account){display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,12rem),1fr));align-items:end;gap:.85rem}
    label{display:grid;gap:.25rem;min-width:0;font-weight:550}
    input,select,button{font:inherit;min-height:2.4rem;padding:.4rem .65rem;border-radius:.4rem}
    input,select{width:100%;min-width:0;max-width:100%;background:var(--panel);color:var(--ink);border:1px solid var(--edge)}
    button{background:#1266bf;color:#fff;border:1px solid transparent;cursor:pointer;font-weight:600}
    button:hover{background:#08539f}.secondary{background:var(--panel);color:var(--ink);border-color:var(--edge)}
    .secondary:hover{background:var(--selected)} form:not(.account)>button{justify-self:start}
    summary{cursor:pointer;font-weight:600}main details form{margin-top:.85rem}
    .table{max-width:100%;overflow:auto}
    table{border-collapse:collapse;width:100%;text-align:left;font-variant-numeric:tabular-nums}
    th,td{padding:.65rem .75rem;vertical-align:top;overflow-wrap:anywhere}
    th{color:var(--muted);font-weight:600;background:var(--side)}tbody tr+tr td{border-block-start:1px solid var(--edge)}
    .cell-label,.mobile-menu{display:none}
    .login{display:grid;place-items:center;min-height:100vh;min-height:100svh}
    .login .panel{width:min(100%,25rem);padding:clamp(1rem,5vw,2rem)}
    .login .brand{padding:0;color:var(--muted)}.login form:not(.account){grid-template-columns:minmax(0,1fr)}
    .login .error{color:light-dark(#a32222,#ffaaaa)}
    @media(max-width:52rem){
      .workspace{display:block}.sidebar{display:none}.mobile-menu{display:block;min-width:0}
      .toolbar{display:grid;gap:.6rem;padding:.8rem 1rem}.mobile-menu>summary{width:fit-content;padding:.35rem 0;color:var(--accent)}
      .mobile-menu nav{padding-block:.35rem}.mobile-menu nav a{min-height:2.75rem}
      main{padding:1rem}input,select,button{min-height:2.75rem}input,select{font-size:16px}
    }
    @media(max-width:36rem){
      main{gap:.8rem}.table{border:0;background:transparent;overflow:visible}
      table,tbody{display:block}
      thead{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}
      tbody{display:grid;gap:.65rem}
      tbody tr{display:grid;gap:.25rem;border:1px solid var(--edge);border-radius:.6rem;background:var(--panel);padding:.7rem .8rem}
      tbody td{display:grid;grid-template-columns:minmax(0,5.3rem) minmax(0,1fr);gap:.75rem;padding:.2rem 0}
      tbody tr+tr td{border:0}.cell-label{display:block;color:var(--muted);font-size:.85rem;font-weight:550}
      .panel .table{margin-inline:0} form:not(.account)>button{width:100%}
    }
    """
}
