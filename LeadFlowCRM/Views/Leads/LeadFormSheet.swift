import SwiftData
import SwiftUI

struct LeadFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AuthSession.self) private var authSession

    @Query(sort: \CRMUser.name) private var users: [CRMUser]

    let existingLead: Lead?

    @State private var name = ""
    @State private var phoneNumber = ""
    @State private var email = ""
    @State private var company = ""
    @State private var job = ""
    @State private var nationality = ""
    @State private var ageCategory = ""
    @State private var salaryText = ""
    @State private var leadSource = ""
    @State private var productOrService = ""
    @State private var status: LeadStatus = .newUncalled
    @State private var assignedUserID = ""
    @State private var createdAt = Date()
    @State private var notes = ""

    @State private var validationError: String?
    @State private var duplicateLeadFound: Lead?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existingLead == nil ? "New Lead" : (existingLead?.isClient == true ? "Edit Customer" : "Edit Lead"))
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Contact Details") {
                    TextField("Name *", text: $name)
                    TextField("Phone Number *", text: $phoneNumber)
                    TextField("Email", text: $email)
                    TextField("Education", text: $company)
                    TextField("Job / Occupation", text: $job)
                    TextField("Nationality", text: $nationality)
                    Picker("Age Category", selection: $ageCategory) {
                        Text("Not Set").tag("")
                        Text("Under 18").tag("Under 18")
                        Text("18–24").tag("18–24")
                        Text("25–34").tag("25–34")
                        Text("35–44").tag("35–44")
                        Text("45–54").tag("45–54")
                        Text("55+").tag("55+")
                    }
                    TextField("Monthly Salary (AED)", text: $salaryText)
                        .monospacedDigit()
                    if let parsedSalary = AEDCurrency.parseToFils(salaryText), parsedSalary > 0 {
                        Text("Formatted: \(AEDCurrency.formatFils(parsedSalary))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Lead Info") {
                    TextField("Lead Source (e.g. Website, Referral, LinkedIn)", text: $leadSource)
                    TextField("Product or Service", text: $productOrService)
                    if existingLead != nil {
                        Picker("Status", selection: $status) {
                            ForEach(LeadStatus.allCases) { st in
                                Text(st.rawValue).tag(st)
                            }
                        }
                    }
                    if existingLead != nil {
                        DatePicker("Created Date", selection: $createdAt, displayedComponents: [.date, .hourAndMinute])
                            .environment(\.timeZone, DubaiCalendar.timeZone)
                    }
                    if authSession.currentUser?.isAdmin == true {
                        Picker("Assigned To", selection: $assignedUserID) {
                            Text("Unassigned").tag("")
                            ForEach(users) { user in
                                Text("\(user.name) (\(user.userID))").tag(user.userID)
                            }
                        }
                    }
                }

                Section("Notes") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 80)
                }

                if let validationError {
                    Text(validationError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button(existingLead == nil ? "Create Lead" : "Save Changes") {
                    attemptSave()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 520, height: 670)
        .onAppear {
            if let lead = existingLead {
                name = lead.name
                phoneNumber = lead.phoneNumber
                email = lead.email
                company = lead.company
                job = lead.job
                nationality = lead.nationality
                ageCategory = lead.ageCategory
                salaryText = lead.salaryFils.map { AEDCurrency.formatPlainAmount($0) } ?? ""
                leadSource = lead.leadSource
                productOrService = lead.productOrService
                status = lead.status
                assignedUserID = lead.assignedUserID
                createdAt = lead.createdAt
                notes = lead.notes
            } else if let current = authSession.currentUser, !current.isAdmin {
                assignedUserID = current.userID
            }
        }
        .confirmationDialog(
            "Duplicate Phone Number Found",
            isPresented: Binding(
                get: { duplicateLeadFound != nil },
                set: { if !$0 { duplicateLeadFound = nil } }
            ),
            presenting: duplicateLeadFound
        ) { dup in
            Button("Update Existing Lead (\(dup.name))") {
                updateExistingLead(dup)
            }
            Button("Skip (Cancel)") {
                duplicateLeadFound = nil
                dismiss()
            }
            Button("Save as Separate Lead") {
                saveLeadDirectly()
            }
        } message: { dup in
            Text("A lead named \"\(dup.name)\" already has phone number \(dup.phoneNumber). Would you like to update the existing lead or skip?")
        }
    }

    private func attemptSave() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty {
            validationError = "Lead name is required."
            return
        }
        if let phoneErr = PhoneNumberNormalizer.validationError(for: phoneNumber) {
            validationError = phoneErr
            return
        }
        let trimmedSalary = salaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSalary.isEmpty && AEDCurrency.parseToFils(trimmedSalary) == nil {
            validationError = "Please enter a valid salary amount in AED (e.g. 15,000)."
            return
        }
        validationError = nil

        let normalized = PhoneNumberNormalizer.normalize(phoneNumber)
        let allLeads = (try? modelContext.fetch(FetchDescriptor<Lead>())) ?? []
        if let dup = allLeads.first(where: { $0.normalizedPhone == normalized && $0.id != existingLead?.id }) {
            duplicateLeadFound = dup
            return
        }

        saveLeadDirectly()
    }

    private func updateExistingLead(_ target: Lead) {
        target.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.updatePhoneNumber(phoneNumber)
        if !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !company.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.company = company.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !job.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.job = job.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !nationality.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.nationality = nationality.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !ageCategory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.ageCategory = ageCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let trimmedSalary = salaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSalary.isEmpty, let parsedSalary = AEDCurrency.parseToFils(trimmedSalary) {
            target.salaryFils = parsedSalary
        }
        if !leadSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.leadSource = leadSource.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !productOrService.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.productOrService = productOrService.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.notes = notes
        }
        target.status = status
        try? modelContext.save()
        appState.openLead(target)
        appState.showToast("Updated existing lead \(target.name).")
        dismiss()
    }

    private func saveLeadDirectly() {
        let trimmedSalary = salaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedSalary: Int64? = trimmedSalary.isEmpty ? nil : AEDCurrency.parseToFils(trimmedSalary)

        if let lead = existingLead {
            let wasClient = lead.isClient
            let wasProspect = lead.isProspect
            lead.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            lead.updatePhoneNumber(phoneNumber)
            lead.email = email.trimmingCharacters(in: .whitespacesAndNewlines)
            lead.company = company.trimmingCharacters(in: .whitespacesAndNewlines)
            lead.job = job.trimmingCharacters(in: .whitespacesAndNewlines)
            lead.nationality = nationality.trimmingCharacters(in: .whitespacesAndNewlines)
            lead.ageCategory = ageCategory.trimmingCharacters(in: .whitespacesAndNewlines)
            lead.salaryFils = parsedSalary
            lead.leadSource = leadSource.trimmingCharacters(in: .whitespacesAndNewlines)
            lead.productOrService = productOrService.trimmingCharacters(in: .whitespacesAndNewlines)
            let wasLost = lead.status == .lost
            lead.status = status
            if status == .lost && !wasLost {
                if lead.lostReason.isEmpty {
                    lead.lostReason = "Lost"
                }
                if lead.lostAt == nil {
                    lead.lostAt = Date()
                }
            }
            lead.createdAt = createdAt
            lead.notes = notes
            if authSession.currentUser?.isAdmin == true {
                let target = users.first(where: { $0.userID == assignedUserID })
                lead.assignedUserID = target?.userID ?? ""
                lead.assignedUserName = target?.name ?? ""
            }
            try? modelContext.save()
            if !wasClient && lead.isClient {
                if appState.selectedLeadID == lead.id { appState.selectedLeadID = nil }
                if appState.selectedProspectID == lead.id { appState.selectedProspectID = nil }
                appState.openClient(lead)
                appState.showToast("\(lead.name) moved to Customers.")
            } else if status == .lost && !wasLost {
                if appState.selectedLeadID == lead.id { appState.selectedLeadID = nil }
                if appState.selectedProspectID == lead.id { appState.selectedProspectID = nil }
                appState.showToast("\(lead.name) moved to Reports → Lost.")
            } else if !wasProspect && !lead.isClient && lead.isProspect {
                if appState.selectedLeadID == lead.id { appState.selectedLeadID = nil }
                appState.openProspect(lead)
                appState.showToast("\(lead.name) moved to Prospects.")
            } else {
                appState.showToast(lead.isClient ? "Customer updated." : (lead.isProspect ? "Prospect updated." : "Lead updated."))
            }
        } else {
            let target = users.first(where: { $0.userID == assignedUserID })
            let lead = Lead(
                name: name,
                phoneNumber: phoneNumber,
                email: email,
                company: company,
                job: job,
                nationality: nationality,
                ageCategory: ageCategory,
                salaryFils: parsedSalary,
                leadSource: leadSource,
                productOrService: productOrService,
                notes: notes,
                status: status,
                assignedUserID: target?.userID ?? assignedUserID,
                assignedUserName: target?.name ?? (authSession.currentUser?.isAdmin == false ? authSession.currentUser?.name ?? "" : ""),
                createdAt: createdAt
            )
            modelContext.insert(lead)
            try? modelContext.save()
            appState.openLead(lead)
            appState.showToast("Lead created.")
        }
        dismiss()
    }
}
