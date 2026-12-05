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
    @State private var userID = ""
    @State private var password = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("LeadFlow CRM")
                .font(.largeTitle.bold())
            Text("Sign in to continue")
                .foregroundStyle(.secondary)
            TextField("User ID", text: $userID)
            SecureField("Password", text: $password)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            Button("Sign In") {
                if session.signIn(users: users, userID: userID, password: password) {
                    password = ""
                    errorMessage = nil
                } else {
                    errorMessage = "Invalid user ID or password."
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .textFieldStyle(.roundedBorder)
        .frame(width: 360)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
