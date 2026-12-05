import SwiftData
import SwiftUI

struct UserManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AuthSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CRMUser.name) private var users: [CRMUser]
    private enum UserEditorTarget: Identifiable {
        case add
        case edit(CRMUser)

        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let user): return user.id.uuidString
            }
        }
    }

    @State private var editorTarget: UserEditorTarget?
    @State private var showingLeadAllocation = false
    @State private var deletingUser: CRMUser?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Users & Permissions").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding()
            Divider()
            List {
                ForEach(users) { user in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(user.name).font(.headline)
                            Text("\(user.position) · \(user.userID) · \(user.isAdmin ? "Administrator" : "User")\(user.canImportLeads && !user.isAdmin ? " · Lead Upload" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") {
                            editorTarget = .edit(user)
                        }
                        Button("Delete", role: .destructive) { deletingUser = user }
                            .disabled(user.id == session.currentUser?.id || (user.isAdmin && users.filter(\.isAdmin).count == 1))
                    }
                    .padding(.vertical, 4)
                }
            }
            if let errorMessage { Text(errorMessage).foregroundStyle(.red).padding() }
            Divider()
            HStack {
                Button("Allocate Leads") {
                    showingLeadAllocation = true
                }
                .buttonStyle(.bordered)
                Spacer()
                Button("Add User") {
                    editorTarget = .add
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .frame(width: 680, height: 550)
        .sheet(item: $editorTarget) { target in
            switch target {
            case .add:
                UserEditorView(user: nil)
            case .edit(let user):
                UserEditorView(user: user)
            }
        }
        .sheet(isPresented: $showingLeadAllocation) {
            LeadAllocationView()
        }
        .confirmationDialog("Delete this user?", isPresented: Binding(
            get: { deletingUser != nil }, set: { if !$0 { deletingUser = nil } }
        )) {
            Button("Delete User", role: .destructive) {
                guard let user = deletingUser,
                      user.id != session.currentUser?.id,
                      !user.isAdmin || users.filter(\.isAdmin).count > 1 else { return }
                let key = SavedPassword.account(user.id)
                modelContext.delete(user)
                do {
                    try modelContext.save()
                    SavedPassword.reportErrors { try SavedPassword.remove(key) }
                }
                catch { modelContext.rollback(); errorMessage = error.localizedDescription }
                deletingUser = nil
            }
        }
    }
}

private struct UserEditorView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var users: [CRMUser]
    let user: CRMUser?
    @State private var name: String
    @State private var position: String
    @State private var userID: String
    @State private var password = ""
    @State private var savePassword = false
    @State private var isAdmin: Bool
    @State private var canUploadLeads: Bool
    @State private var permissions: Set<SidebarItem>
    @State private var errorMessage: String?

    init(user: CRMUser?) {
        self.user = user
        _name = State(initialValue: user?.name ?? "")
        _position = State(initialValue: user?.position ?? "")
        _userID = State(initialValue: user?.userID ?? "")
        _isAdmin = State(initialValue: user?.isAdmin ?? false)
        _canUploadLeads = State(initialValue: user?.canUploadLeads ?? false)
        _permissions = State(initialValue: user?.permissions ?? [])
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(user == nil ? "Add User" : "Edit User").font(.title2.bold())
                Spacer()
                Button("Cancel") { dismiss() }
            }
            .padding()
            Divider()
            Form {
                Section("Account") {
                    TextField("Name", text: $name)
                    TextField("Position", text: $position)
                    TextField("User ID", text: $userID)
                    SecureField(user == nil ? "Password (at least 8 characters)" : "New password (leave blank to keep current)", text: $password)
                    if !password.isEmpty {
                        Toggle("Remember password", isOn: $savePassword)
                    }
                    Toggle("Administrator", isOn: $isAdmin)
                }
                Section("Allowed Sections") {
                    ForEach(SidebarItem.mainMenuItems) { item in
                        Toggle(item.rawValue, isOn: Binding(
                            get: { permissions.contains(item) },
                            set: { allowed in
                                if allowed { permissions.insert(item) } else { permissions.remove(item) }
                            }
                        ))
                        .disabled(isAdmin)
                    }
                    if isAdmin { Text("Administrators can access every section and manage users.").foregroundStyle(.secondary) }
                }
                Section("Lead Access") {
                    Toggle("Allow Lead Upload / Import (Excel / CSV)", isOn: Binding(
                        get: { isAdmin || canUploadLeads },
                        set: { canUploadLeads = $0 }
                    ))
                    .disabled(isAdmin)
                }
            }
            .formStyle(.grouped)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red).padding(.horizontal) }
            Divider()
            HStack {
                Spacer()
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 520, height: 620)
    }

    private func save() {
        let normalizedID = CRMUser.normalizedID(userID)
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !position.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !normalizedID.isEmpty else {
            errorMessage = AccountError.missingFields.localizedDescription
            return
        }
        guard !users.contains(where: { $0.userID == normalizedID && $0.id != user?.id }) else {
            errorMessage = AccountError.duplicateID.localizedDescription
            return
        }
        guard !(user?.isAdmin == true && !isAdmin && users.filter(\.isAdmin).count == 1) else {
            errorMessage = "At least one administrator is required."
            return
        }
        do {
            let account = user ?? CRMUser(name: name, position: position, userID: normalizedID, isAdmin: isAdmin, canUploadLeads: canUploadLeads, permissions: permissions)
            if user == nil || !password.isEmpty { try account.setPassword(password) }
            account.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            account.position = position.trimmingCharacters(in: .whitespacesAndNewlines)
            account.userID = normalizedID
            account.isAdmin = isAdmin
            account.canUploadLeads = isAdmin ? true : canUploadLeads
            account.permissions = permissions
            if user == nil { modelContext.insert(account) }
            try modelContext.save()
            if !password.isEmpty {
                let key = SavedPassword.account(account.id)
                SavedPassword.reportErrors {
                    if savePassword { try SavedPassword.save(password, for: key) }
                    else { try SavedPassword.remove(key) }
                }
            }
            dismiss()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }
}

struct LeadAllocationView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CRMUser.name) private var users: [CRMUser]
    @Query(sort: \Lead.createdAt, order: .reverse) private var leads: [Lead]

    @State private var selectedUserID = ""
    @State private var filterMode: AllocationFilter = .unassigned
    @State private var searchText = ""
    @State private var selectedLeadIDs: Set<UUID> = []
    @State private var statusMessage: String?

    enum AllocationFilter: String, CaseIterable, Identifiable {
        case unassigned = "Unassigned"
        case pool = "Leads Pool"
        case allActive = "All Active"
        var id: String { rawValue }
    }

    private var filteredLeads: [Lead] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return leads.filter { lead in
            guard lead.status != .lost && !lead.isClient else { return false }
            switch filterMode {
            case .unassigned:
                if !lead.assignedUserID.isEmpty { return false }
            case .pool:
                if !lead.isInLeadsPool { return false }
            case .allActive:
                break
            }
            if !q.isEmpty && !SearchableLeadPicker.matches(lead, query: q) { return false }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Lead Allocation").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding()
            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Picker("Assign To", selection: $selectedUserID) {
                        Text("Unassigned").tag("")
                        ForEach(users) { user in
                            Text("\(user.name) (\(user.userID))").tag(user.userID)
                        }
                    }
                    .frame(maxWidth: 280)

                    Picker("Filter", selection: $filterMode) {
                        ForEach(AllocationFilter.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack {
                    TextField("Search leads by name, phone, source...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                    Button("Select All (\(filteredLeads.count))") {
                        selectedLeadIDs = Set(filteredLeads.map(\.id))
                    }
                    .disabled(filteredLeads.isEmpty)
                    Button("Clear") {
                        selectedLeadIDs.removeAll()
                    }
                    .disabled(selectedLeadIDs.isEmpty)
                }
            }
            .padding()

            Divider()

            List {
                ForEach(filteredLeads) { lead in
                    HStack {
                        Toggle(isOn: Binding(
                            get: { selectedLeadIDs.contains(lead.id) },
                            set: { on in
                                if on { selectedLeadIDs.insert(lead.id) } else { selectedLeadIDs.remove(lead.id) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lead.name).font(.headline)
                                Text("\(lead.phoneNumber) · \(lead.leadSource.isEmpty ? "No Source" : lead.leadSource) · Assigned: \(lead.assignedUserName.isEmpty ? "Unassigned" : lead.assignedUserName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(.green)
                    .padding(.horizontal)
                    .padding(.top, 6)
            }

            Divider()
            HStack {
                Text("\(selectedLeadIDs.count) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Allocate Selected") {
                    allocateSelected()
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedLeadIDs.isEmpty)
            }
            .padding()
        }
        .frame(width: 720, height: 600)
        .onAppear {
            if selectedUserID.isEmpty, let firstStaff = users.first(where: { !$0.isAdmin }) ?? users.first {
                selectedUserID = firstStaff.userID
            }
        }
    }

    private func allocateSelected() {
        let targetUser = users.first(where: { $0.userID == selectedUserID })
        let targetID = targetUser?.userID ?? ""
        let targetName = targetUser?.name ?? ""
        var count = 0
        for lead in leads where selectedLeadIDs.contains(lead.id) {
            lead.assignedUserID = targetID
            lead.assignedUserName = targetName
            count += 1
        }
        try? modelContext.save()
        selectedLeadIDs.removeAll()
        statusMessage = targetID.isEmpty
            ? "Unassigned \(count) lead(s)."
            : "Allocated \(count) lead(s) to \(targetName)."
    }
}
