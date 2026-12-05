import AppKit
import CommonCrypto
import Foundation
import LocalAuthentication
import Observation
import Security
import SwiftData

@Model
final class CRMUser {
    @Attribute(.unique) var userID: String
    var id: UUID = UUID()
    var name: String
    var position: String
    var isAdmin: Bool
    var canUploadLeads: Bool = false
    var permissionsRaw: String
    private var passwordSalt: Data
    private var passwordHash: Data
    var credentialVersion: Data { passwordSalt }

    init(name: String, position: String, userID: String, isAdmin: Bool, canUploadLeads: Bool = false, permissions: Set<SidebarItem>) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.position = position.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userID = Self.normalizedID(userID)
        self.isAdmin = isAdmin
        self.canUploadLeads = isAdmin ? true : canUploadLeads
        self.permissionsRaw = permissions.map(\.rawValue).sorted().joined(separator: "|")
        self.passwordSalt = Data()
        self.passwordHash = Data()
    }

    static func normalizedID(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var permissions: Set<SidebarItem> {
        get { Set(permissionsRaw.split(separator: "|").compactMap { SidebarItem(rawValue: String($0)) }) }
        set { permissionsRaw = newValue.map(\.rawValue).sorted().joined(separator: "|") }
    }

    var canImportLeads: Bool {
        isAdmin || (canAccess(.leads) && canUploadLeads)
    }

    func canViewLead(_ lead: Lead) -> Bool {
        isAdmin || lead.assignedUserID == userID
    }

    func canAccess(_ item: SidebarItem) -> Bool {
        if isAdmin { return true }
        switch item {
        case .settings: return false
        case .calls: return permissions.contains(.reports)
        case .salesAndPayments: return permissions.contains(.invoices) && permissions.contains(.payments)
        default: return permissions.contains(item)
        }
    }

    func setPassword(_ password: String) throws {
        guard password.count >= 8 else { throw AccountError.shortPassword }
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
        guard status == errSecSuccess else { throw AccountError.passwordStorage }
        passwordSalt = salt
        passwordHash = Self.deriveKey(password, salt: salt)
    }

    func verifies(_ password: String) -> Bool {
        guard !passwordHash.isEmpty else { return false }
        let candidate = Self.deriveKey(password, salt: passwordSalt)
        return zip(candidate, passwordHash).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0 && candidate.count == passwordHash.count
    }

    private static func deriveKey(_ password: String, salt: Data) -> Data {
        var key = Data(count: 32)
        let keyLength = key.count
        password.withCString { passwordBytes in
            salt.withUnsafeBytes { saltBytes in
                key.withUnsafeMutableBytes { keyBytes in
                    _ = CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2), passwordBytes, password.utf8.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 120_000,
                        keyBytes.bindMemory(to: UInt8.self).baseAddress, keyLength
                    )
                }
            }
        }
        return key
    }
}

enum AccountError: LocalizedError {
    case shortPassword
    case passwordStorage
    case duplicateID
    case missingFields

    var errorDescription: String? {
        switch self {
        case .shortPassword: return "Password must have at least 8 characters."
        case .passwordStorage: return "Could not create a secure password."
        case .duplicateID: return "This user ID is already in use."
        case .missingFields: return "Enter a name, position, and user ID."
        }
    }
}

@MainActor
enum SavedPassword {
    static func account(_ id: UUID) -> String { "account:\(id.uuidString)" }
    static func certificate(_ url: URL) -> String { "certificate:\(url.standardizedFileURL.path)" }

    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.leadflow.crm.saved-passwords",
         kSecAttrAccount as String: key]
    }

    static func loadForUse(_ key: String) async throws -> String? {
        let context = LAContext()
        guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Use a saved LeadFlow CRM password") else {
            return nil
        }
        return try load(key)
    }

    private static func load(_ key: String) throws -> String? {
        var item: CFTypeRef?
        var search = query(key)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = item as? Data, let password = String(data: data, encoding: .utf8) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecDecode))
        }
        return password
    }

    static func save(_ password: String, for key: String) throws {
        let search = query(key)
        let data = Data(password.utf8)
        let status = SecItemUpdate(search as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = search
            item[kSecValueData as String] = data
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    static func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    static func reportErrors(_ operation: () throws -> Void) {
        do { try operation() }
        catch {
            let alert = NSAlert()
            alert.messageText = "LeadFlow CRM could not update the saved password"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private static func check(_ status: OSStatus) throws {
        if status != errSecSuccess {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}

@Observable
@MainActor
final class AuthSession {
    var currentUser: CRMUser?

    func signIn(users: [CRMUser], userID: String, password: String) -> Bool {
        guard let user = users.first(where: { $0.userID == CRMUser.normalizedID(userID) }),
              user.verifies(password) else { return false }
        currentUser = user
        return true
    }

    func signOut() {
        currentUser = nil
    }
}
