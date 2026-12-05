import SwiftData
import SwiftUI

struct UserManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AuthSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CRMUser.name) private var users: [CRMUser]
    @State private var editingUser: CRMUser?
    @State private var showingEditor = false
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
                            Text("\(user.position) · \(user.userID) · \(user.isAdmin ? "Administrator" : "User")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") {
                            editingUser = user
                            showingEditor = true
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
                Spacer()
                Button("Add User") {
                    editingUser = nil
                    showingEditor = true
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .frame(width: 680, height: 550)
        .sheet(isPresented: $showingEditor) {
            UserEditorView(user: editingUser)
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
    @State private var permissions: Set<SidebarItem>
    @State private var errorMessage: String?

    init(user: CRMUser?) {
        self.user = user
        _name = State(initialValue: user?.name ?? "")
        _position = State(initialValue: user?.position ?? "")
        _userID = State(initialValue: user?.userID ?? "")
        _isAdmin = State(initialValue: user?.isAdmin ?? false)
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
                        Toggle("Save password in this Mac’s Keychain", isOn: $savePassword)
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
            let account = user ?? CRMUser(name: name, position: position, userID: normalizedID, isAdmin: isAdmin, permissions: permissions)
            if user == nil || !password.isEmpty { try account.setPassword(password) }
            account.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            account.position = position.trimmingCharacters(in: .whitespacesAndNewlines)
            account.userID = normalizedID
            account.isAdmin = isAdmin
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
