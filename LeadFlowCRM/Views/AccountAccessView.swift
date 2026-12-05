import SwiftData
import SwiftUI

struct AccountAccessView: View {
    @Environment(AuthSession.self) private var session
    @Query private var users: [CRMUser]

    var body: some View {
        if users.isEmpty {
            AdminSetupView()
        } else if let user = session.currentUser, users.contains(where: { $0.id == user.id }) {
            ContentView()
        } else {
            LoginView(users: users)
        }
    }
}

private struct AdminSetupView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AuthSession.self) private var session
    @State private var name = ""
    @State private var position = ""
    @State private var userID = ""
    @State private var password = ""
    @State private var rememberPassword = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Set up LeadFlow CRM")
                .font(.largeTitle.bold())
            Text("Create the first administrator account to protect this CRM.")
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text("Name")
                    TextField("Name", text: $name).labelsHidden()
                }
                GridRow {
                    Text("Position")
                    TextField("Position", text: $position).labelsHidden()
                }
                GridRow {
                    Text("User ID")
                    TextField("User ID", text: $userID).labelsHidden()
                }
                GridRow {
                    Text("Password")
                    SecureField(text: $password, prompt: Text("At least 8 characters")) {
                        Text("Password")
                    }
                    .labelsHidden()
                }
            }
            .textFieldStyle(.roundedBorder)
            Toggle("Remember password", isOn: $rememberPassword)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            Button("Create Administrator") { createAdmin() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(width: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func createAdmin() {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !position.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !CRMUser.normalizedID(userID).isEmpty else {
            errorMessage = AccountError.missingFields.localizedDescription
            return
        }
        let admin = CRMUser(name: name, position: position, userID: userID, isAdmin: true, permissions: [])
        do {
            try admin.setPassword(password)
            modelContext.insert(admin)
            try modelContext.save()
            if rememberPassword {
                SavedPassword.reportErrors { try SavedPassword.save(password, for: SavedPassword.account(admin.id)) }
            }
            session.currentUser = admin
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }
}

private struct LoginView: View {
    @Environment(AuthSession.self) private var session
    let users: [CRMUser]
    @AppStorage("auth.lastUserID") private var lastUserID = ""
    @State private var userID = ""
    @State private var password = ""
    @State private var rememberPassword = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("LeadFlow CRM")
                .font(.largeTitle.bold())
            Text("Sign in to continue")
                .foregroundStyle(.secondary)
            TextField("User ID", text: $userID)
            SecureField("Password", text: $password)
            Toggle("Remember password", isOn: $rememberPassword)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            HStack {
                Button("Sign In") { signIn(password) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                if let user = users.first(where: { $0.userID == CRMUser.normalizedID(userID) }) {
                    Menu("Remembered Password") {
                        Button("Use Remembered Password") {
                            Task {
                                do {
                                    guard let saved = try await SavedPassword.loadForUse(SavedPassword.account(user.id)) else {
                                        errorMessage = "No remembered password for this user ID."
                                        return
                                    }
                                    if user.userID == CRMUser.normalizedID(userID) {
                                        password = saved
                                        errorMessage = nil
                                    }
                                } catch {
                                    errorMessage = "Could not read the remembered password: \(error.localizedDescription)"
                                }
                            }
                        }
                        Button("Forget Remembered Password", role: .destructive) {
                            SavedPassword.reportErrors { try SavedPassword.remove(SavedPassword.account(user.id)) }
                            password = ""
                        }
                    }
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .frame(width: 360)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if userID.isEmpty && !lastUserID.isEmpty {
                userID = lastUserID
            }
        }
    }

    private func signIn(_ enteredPassword: String) {
        guard session.signIn(users: users, userID: userID, password: enteredPassword),
              let user = session.currentUser else {
            errorMessage = "Invalid user ID or password."
            return
        }
        lastUserID = user.userID
        if rememberPassword {
            SavedPassword.reportErrors { try SavedPassword.save(enteredPassword, for: SavedPassword.account(user.id)) }
        }
        password = ""
    }
}
