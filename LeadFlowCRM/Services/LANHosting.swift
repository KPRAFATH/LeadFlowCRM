import Darwin
import Foundation
import Network
import Observation
import OSLog
import Security
import SwiftData

@Observable @MainActor
final class LANHosting {
    private(set) var url: URL?
    private(set) var message = ""
    private(set) var isStarting = false
    private(set) var failed = false
    private let logger = Logger(subsystem: "com.leadflow.crm", category: "OfficeHosting")
    private var listener: NWListener?
    private var generation = UUID()
    private var connections: [UUID: NWConnection] = [:]
    private var sessions: [String: Session] = [:]
    private var failedLogins: [Date] = []
    private struct Session {
        let user: UUID
        let credential: Data
        let expires: Date
    }

    func start(address: String, certificate: URL?, password: String, context: ModelContext, admin: CRMUser?,
               port: NWEndpoint.Port = 8443, certificateAccepted: () -> Void = {}) {
        guard admin?.isAdmin == true else { report("Sign in as an administrator to start hosting."); return }
        guard listener == nil else { return }
        failed = false
        guard #available(macOS 15, *) else {
            report("Browser hosting requires macOS 15 or newer on the host Mac.")
            return
        }
        do {
            let parts = address.split(separator: ".", omittingEmptySubsequences: false)
            let octets = parts.compactMap { UInt8($0) }
            guard parts.count == 4, octets.count == 4, octets.map({ String($0) }).joined(separator: ".") == address,
                  octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1])) ||
                  (octets[0] == 192 && octets[1] == 168) else {
                report("Enter this Mac’s private IPv4 address or choose one under Detected addresses.")
                return
            }
            guard let subnet = Self.localSubnet(address) else {
                report("That address is not active on this Mac. Choose its current address under Detected addresses.")
                return
            }
            guard let certificate else {
                report("Choose your HTTPS certificate file (.p12) before starting hosting.")
                return
            }
            let data: Data
            do { data = try Data(contentsOf: certificate) }
            catch { report("Could not open the HTTPS certificate. Select the .p12 file again. \(error.localizedDescription)"); return }
            var items: CFArray?
            let options: [String: Any] = [kSecImportExportPassphrase as String: password, kSecImportToMemoryOnly as String: true]
            let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)
            guard status == errSecSuccess else {
                report(status == errSecAuthFailed
                    ? "The certificate password doesn’t match this .p12 file. Enter its export password and try again."
                    : "macOS could not import this .p12 file (\(status)). Check that it contains the HTTPS certificate and private key.")
                return
            }
            guard let item = (items as? [[String: Any]])?.first,
                  let rawIdentity = item[kSecImportItemIdentity as String],
                  CFGetTypeID(rawIdentity as CFTypeRef) == SecIdentityGetTypeID(),
                  let identity = Self.tlsIdentity(rawIdentity as! SecIdentity, item: item) else {
                report("The .p12 file does not contain a usable HTTPS identity. Choose the host certificate bundled with its private key.")
                return
            }
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity)
            sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
            sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
            let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
            parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address), port: port)
            let listener = try NWListener(using: parameters)
            let origin = "https://\(address):\(port.rawValue)"
            let run = UUID()
            generation = run
            self.listener = listener
            isStarting = true
            message = "Starting HTTPS hosting…"
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    guard let self, self.generation == run else { return }
                    switch state {
                    case .ready:
                        self.isStarting = false
                        self.failed = false
                        self.url = URL(string: origin)
                        self.message = "Available while LeadFlow CRM is open and this Mac is awake."
                    case .waiting(let error):
                        self.url = nil
                        self.isStarting = true
                        self.report("Waiting for the local network. \(Self.explanation(error, port: port))")
                    case .failed(let error):
                        self.stop()
                        self.report(Self.explanation(error, port: port))
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    guard let self, self.generation == run, self.connections.count < 32,
                          case .hostPort(let host, _) = connection.endpoint,
                          case .ipv4(let remote) = host,
                          remote.rawValue.withUnsafeBytes({ $0.loadUnaligned(as: UInt32.self) }) & subnet.mask == subnet.network else {
                        connection.cancel()
                        return
                    }
                    let id = UUID()
                    self.connections[id] = connection
                    connection.start(queue: .main)
                    self.receive(id, buffer: Data(), origin: origin, context: context)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.close(id) }
                }
            }
            listener.start(queue: .main)
            certificateAccepted()
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                guard let self, self.generation == run, self.isStarting else { return }
                let detail = self.failed ? self.message : "Hosting did not start. Check System Settings → Privacy & Security → Local Network."
                self.stop()
                self.report(detail)
            }
        } catch {
            report(Self.explanation(error, port: port))
        }
    }

    private static func tlsIdentity(_ identity: SecIdentity, item: [String: Any]) -> sec_identity_t? {
        if let chain = item[kSecImportItemCertChain as String] as? [SecCertificate], chain.count > 1,
           let withChain = sec_identity_create_with_certificates(identity, chain as CFArray) {
            return withChain
        }
        return sec_identity_create(identity)
    }

    private func report(_ text: String) {
        message = text
        failed = true
        logger.error("\(text, privacy: .private)")
    }

    private static func explanation(_ error: Error, port: NWEndpoint.Port) -> String {
        if let network = error as? NWError {
            switch network {
            case .posix(.EADDRINUSE): return "Port \(port.rawValue) is in use. Stop the other hosting app, then try again."
            case .posix(.EADDRNOTAVAIL): return "This Mac’s network address changed. Choose its current address and try again."
            case .posix(.EACCES), .posix(.EPERM), .dns(-65570):
                return "Allow LeadFlow CRM in System Settings → Privacy & Security → Local Network, then retry."
            default: break
            }
        }
        return "Hosting could not start: \(error.localizedDescription)"
    }

    static func detectedAddresses() -> [String] {
        interfaceAddresses().keys.sorted()
    }

    private static func addressBits(_ address: String) -> UInt32? {
        var value = in_addr()
        return inet_pton(AF_INET, address, &value) == 1 ? value.s_addr : nil
    }

    private static func localSubnet(_ address: String) -> (network: UInt32, mask: UInt32)? {
        guard let bits = addressBits(address), let mask = interfaceAddresses()[address] else { return nil }
        return (bits & mask, mask)
    }

    private static func interfaceAddresses() -> [String: UInt32] {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return [:] }
        defer { freeifaddrs(interfaces) }
        var results: [String: UInt32] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = interfaces
        while let item = cursor {
            let entry = item.pointee
            cursor = entry.ifa_next
            guard entry.ifa_flags & UInt32(IFF_UP) != 0,
                  entry.ifa_flags & UInt32(IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  let local = entry.ifa_addr, local.pointee.sa_family == UInt8(AF_INET),
                  let mask = entry.ifa_netmask else { continue }
            var ip = UnsafeRawPointer(local).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
            let bytes = withUnsafeBytes(of: &ip) { Array($0) }
            guard bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1])) ||
                  (bytes[0] == 192 && bytes[1] == 168) else { continue }
            let maskBits = UnsafeRawPointer(mask).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr
            if maskBits != 0 { results[bytes.map { String($0) }.joined(separator: ".")] = maskBits }
        }
        return results
    }

    func stop() {
        generation = UUID()
        listener?.cancel()
        listener = nil
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
        sessions.removeAll()
        failedLogins.removeAll()
        url = nil
        isStarting = false
        failed = false
        message = "Hosting stopped."
    }

    private func close(_ id: UUID) {
        connections.removeValue(forKey: id)?.cancel()
    }

    private func receive(_ id: UUID, buffer: Data, origin: String, context: ModelContext) {
        connections[id]?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, complete, error in
            MainActor.assumeIsolated {
                guard let self, let connection = self.connections[id] else { return }
                let next = buffer + (data ?? Data())
                do {
                    if let request = try LANRequest.parse(next) {
                        let response = self.respond(request, origin: origin, context: ModelContext(context.container))
                        connection.send(content: response.wire, completion: .contentProcessed { [weak self] _ in
                            MainActor.assumeIsolated { self?.close(id) }
                        })
                    } else if complete || error != nil {
                        self.close(id)
                    } else {
                        self.receive(id, buffer: next, origin: origin, context: context)
                    }
                } catch {
                    connection.send(content: LANResponse(status: "400 Bad Request", text: "Invalid request.").wire,
                                    completion: .contentProcessed { [weak self] _ in
                        MainActor.assumeIsolated { self?.close(id) }
                    })
                }
            }
        }
    }

    private func respond(_ request: LANRequest, origin: String, context: ModelContext) -> LANResponse {
        guard request.headers["host"] == String(origin.dropFirst(8)) else {
            return .init(status: "400 Bad Request", text: "Open the HTTPS address shown on the host Mac.")
        }
        let savedFormToken = request.cookie("__Host-lf_form").flatMap { value -> String? in
            guard let bytes = Data(base64Encoded: value), bytes.count == 32,
                  bytes.base64EncodedString() == value else { return nil }
            return value
        }
        if request.method == "POST" {
            let reportedOrigin = request.headers["origin"]
            let fetchSite = request.headers["sec-fetch-site"]
            let csrfMatches = savedFormToken != nil && (
                request.form["_lf_form"] == savedFormToken ||
                request.headers["x-lf-csrf"] == savedFormToken
            )
            guard csrfMatches,
                  reportedOrigin == nil || reportedOrigin == "null" || reportedOrigin == origin,
                  fetchSite == nil || fetchSite == "same-origin" else {
                if request.path.hasPrefix("/api/") {
                    return LANResponse(status: "403 Forbidden", contentType: "application/json; charset=utf-8", body: Data("{\"ok\":false,\"error\":\"Session expired. Refresh the page.\"}".utf8))
                }
                return .init(status: "403 Forbidden", text: "Open the LeadFlow CRM link again to refresh the page before submitting the form. Cookies must be enabled.")
            }
        }
        guard let formToken = savedFormToken ?? Self.randomToken() else {
            return .init(status: "503 Service Unavailable", text: "LeadFlow CRM could not prepare this page. Try again.")
        }
        let forms = LANFormSession(token: formToken, setCookie: savedFormToken == nil)
        if request.method == "GET", let staticAsset = LANPages.staticAsset(for: request.path) {
            return staticAsset
        }
        do {
            let now = Date()
            sessions = sessions.filter { $0.value.expires > now }
            if request.method == "POST", request.path == "/login" {
                failedLogins.removeAll { now.timeIntervalSince($0) > 60 }
                guard failedLogins.count < 12 else {
                    return .init(status: "429 Too Many Requests", text: "Wait a minute before trying to sign in again.")
                }
                let form = request.form
                let userID = CRMUser.normalizedID(form["user"] ?? "")
                let password = form["password"] ?? ""
                let user = try context.fetch(FetchDescriptor<CRMUser>(predicate: #Predicate { $0.userID == userID })).first
                guard let user, password.utf8.count <= 1024, user.verifies(password) else {
                    failedLogins.append(now)
                    return forms.page(LANPages.login(error: "Invalid user ID or password."))
                }
                guard sessions.count < 256 else {
                    return .init(status: "503 Service Unavailable", text: "Too many active sessions. Try again later.")
                }
                guard let token = Self.randomToken() else {
                    return .init(status: "503 Service Unavailable", text: "Could not create a session.")
                }
                if let previousToken = request.token { sessions.removeValue(forKey: previousToken) }
                sessions[token] = Session(user: user.id, credential: user.credentialVersion, expires: now.addingTimeInterval(8 * 3600))
                return .redirect("/", cookie: "lf_session=\(token); Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=28800")
            }
            if request.method == "POST", request.path == "/logout" {
                if let token = request.token { sessions.removeValue(forKey: token) }
                return .redirect("/", cookie: "lf_session=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0")
            }
            guard let token = request.token, let session = sessions[token] else {
                if request.path.hasPrefix("/api/") {
                    return LANResponse(status: "401 Unauthorized", contentType: "application/json; charset=utf-8", body: Data("{\"ok\":false,\"error\":\"Authentication required.\"}".utf8))
                }
                return forms.page(LANPages.login())
            }
            let userKey = session.user
            guard let user = try context.fetch(FetchDescriptor<CRMUser>(predicate: #Predicate { $0.id == userKey })).first,
                  user.credentialVersion == session.credential else {
                sessions.removeValue(forKey: token)
                if request.path.hasPrefix("/api/") {
                    return LANResponse(status: "401 Unauthorized", contentType: "application/json; charset=utf-8", body: Data("{\"ok\":false,\"error\":\"Authentication required.\"}".utf8))
                }
                return forms.page(LANPages.login())
            }
            return try LANPages.respond(request, user: user, context: context, forms: forms)
        } catch {
            return .init(status: "500 Internal Server Error", text: "LeadFlow CRM could not complete the request.")
        }
    }

    private static func randomToken() -> String? {
        var bytes = [UInt8](repeating: 0, count: 32)
        let count = bytes.count
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else { return nil }
        return Data(bytes).base64EncodedString()
    }
}

struct LANFormSession {
    let token: String
    let setCookie: Bool
    static let placeholder = "<!--leadflow-form-token-->"

    func page(_ html: String) -> LANResponse {
        let input = "<input type='hidden' name='_lf_form' value='\(token)'>"
        let cookie = "Set-Cookie: __Host-lf_form=\(token); Path=/; Secure; HttpOnly; SameSite=Strict"
        return LANResponse(contentType: "text/html; charset=utf-8",
                           body: Data(html.replacingOccurrences(of: Self.placeholder, with: input).utf8),
                           headers: setCookie ? [cookie] : [])
    }
}

struct LANRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    var token: String? { cookie("lf_session") }

    func cookie(_ name: String) -> String? {
        let prefix = name + "="
        return headers["cookie"]?.split(separator: ";").lazy.map {
            $0.trimmingCharacters(in: .whitespaces)
        }.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }

    var form: [String: String] {
        guard headers["content-type"] == "application/x-www-form-urlencoded",
              let encoded = String(data: body, encoding: .utf8) else { return [:] }
        var fields: [String: String] = [:]
        for item in encoded.split(separator: "&") {
            let pair = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            if pair.count == 2, let key = pair[0].removingPercentEncoding,
               let value = pair[1].replacingOccurrences(of: "+", with: " ").removingPercentEncoding {
                fields[key] = value
            }
        }
        return fields
    }

    static func parse(_ data: Data) throws -> Self? {
        let invalid = URLError(.cannotParseResponse)
        guard data.count <= 4_210_688 else { throw invalid }
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            if data.count > 16384 { throw invalid }
            return nil
        }
        guard end.lowerBound <= 16384, let header = String(data: data[..<end.lowerBound], encoding: .utf8) else { throw invalid }
        let lines = header.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count == 3, ["GET", "POST"].contains(first[0]), first[1].hasPrefix("/"),
              first[2] == "HTTP/1.1" else { throw invalid }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { throw invalid }
            let key = parts[0].lowercased()
            guard headers[key] == nil else { throw invalid }
            headers[key] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil,
              let length = Int(headers["content-length"] ?? "0"), (0...4_194_304).contains(length),
              first[0] == "POST" || length == 0 else { throw invalid }
        let body = data[end.upperBound...]
        guard body.count <= length else { throw invalid }
        guard body.count == length else { return nil }
        return Self(method: String(first[0]), path: String(first[1]), headers: headers, body: Data(body))
    }
}

struct LANResponse {
    let wire: Data

    init(status: String = "200 OK", contentType: String, body: Data, headers: [String] = []) {
        let fields = ["HTTP/1.1 \(status)", "Content-Type: \(contentType)", "Content-Length: \(body.count)",
                      "Connection: close", "Cache-Control: no-store", "X-Content-Type-Options: nosniff",
                      "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
                      "Referrer-Policy: same-origin"] + headers
        wire = Data((fields.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
    }

    init(status: String, text: String) {
        self.init(status: status, contentType: "text/plain; charset=utf-8", body: Data(text.utf8))
    }

    init(html: String) {
        self.init(contentType: "text/html; charset=utf-8", body: Data(html.utf8))
    }

    static func redirect(_ path: String, cookie: String? = nil) -> Self {
        Self(status: "303 See Other", contentType: "text/plain", body: Data(),
             headers: ["Location: \(path)"] + (cookie.map { ["Set-Cookie: \($0)"] } ?? []))
    }
}
