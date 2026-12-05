import Darwin
import Foundation
import Network
import Observation
import Security
import SwiftData

@Observable @MainActor
final class LANHosting {
    private(set) var url: URL?
    private(set) var message = ""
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

    func start(address: String, certificate: URL, password: String, context: ModelContext, admin: CRMUser?) {
        guard admin?.isAdmin == true, listener == nil else { return }
        guard #available(macOS 15, *) else {
            message = "Browser hosting requires macOS 15 or newer on the host Mac."
            return
        }
        do {
            let parts = address.split(separator: ".", omittingEmptySubsequences: false)
            let octets = parts.compactMap { UInt8($0) }
            guard parts.count == 4, octets.count == 4, octets.map({ String($0) }).joined(separator: ".") == address,
                  octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1])) ||
                  (octets[0] == 192 && octets[1] == 168) else {
                message = "Enter this Mac’s private IPv4 address from System Settings → Network."
                return
            }
            guard let subnet = Self.localSubnet(address) else {
                message = "That IPv4 address is not assigned to an active interface on this Mac."
                return
            }
            let data = try Data(contentsOf: certificate)
            var items: CFArray?
            let options: [String: Any] = [kSecImportExportPassphrase as String: password, kSecImportToMemoryOnly as String: true]
            guard SecPKCS12Import(data as CFData, options as CFDictionary, &items) == errSecSuccess,
                  let item = (items as? [[String: Any]])?.first,
                  let rawIdentity = item[kSecImportItemIdentity as String],
                  CFGetTypeID(rawIdentity as CFTypeRef) == SecIdentityGetTypeID(),
                  let identity = sec_identity_create(rawIdentity as! SecIdentity) else {
                message = "Could not read the HTTPS certificate and private key. Check the .p12 file and password."
                return
            }
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity)
            sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
            sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
            let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
            let port = NWEndpoint.Port(rawValue: 8443)!
            parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address), port: port)
            let listener = try NWListener(using: parameters)
            let origin = "https://\(address):8443"
            let run = UUID()
            generation = run
            self.listener = listener
            message = "Starting HTTPS hosting…"
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    guard let self, self.generation == run else { return }
                    switch state {
                    case .ready:
                        self.url = URL(string: origin)
                        self.message = "Available while LeadFlow CRM is open and this Mac is awake."
                    case .failed(let error), .waiting(let error):
                        self.stop()
                        self.message = "Hosting could not start: \(error.localizedDescription)"
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    guard let self, self.generation == run, self.connections.count < 32,
                          case .hostPort(let host, _) = connection.endpoint,
                          case .ipv4(let remote) = host,
                          let remoteAddress = Self.addressBits(remote.debugDescription),
                          remoteAddress & subnet.mask == subnet.network else {
                        connection.cancel()
                        return
                    }
                    let id = UUID()
                    self.connections[id] = connection
                    connection.start(queue: .main)
                    self.receive(id, buffer: Data(), origin: origin, context: context)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.close(id) }
                }
            }
            listener.start(queue: .main)
        } catch {
            message = "Hosting could not start: \(error.localizedDescription)"
        }
    }

    private static func addressBits(_ address: String) -> UInt32? {
        var value = in_addr()
        return inet_pton(AF_INET, address, &value) == 1 ? value.s_addr : nil
    }

    private static func localSubnet(_ address: String) -> (network: UInt32, mask: UInt32)? {
        guard let address = addressBits(address) else { return nil }
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return nil }
        defer { freeifaddrs(interfaces) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = interfaces
        while let item = cursor {
            let entry = item.pointee
            cursor = entry.ifa_next
            guard entry.ifa_flags & UInt32(IFF_UP) != 0,
                  let local = entry.ifa_addr, local.pointee.sa_family == UInt8(AF_INET),
                  let mask = entry.ifa_netmask else { continue }
            let ip = UnsafeRawPointer(local).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr
            guard ip == address else { continue }
            let maskBits = UnsafeRawPointer(mask).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr
            guard maskBits != 0 else { return nil }
            return (ip & maskBits, maskBits)
        }
        return nil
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
        message = "Hosting stopped."
    }

    private func close(_ id: UUID) {
        connections.removeValue(forKey: id)?.cancel()
    }

    private func receive(_ id: UUID, buffer: Data, origin: String, context: ModelContext) {
        connections[id]?.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, complete, error in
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
        if request.method == "POST", request.headers["origin"] != origin {
            return .init(status: "403 Forbidden", text: "This request must come from the LeadFlow CRM page.")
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
                    return .init(html: LANPages.login(error: "Invalid user ID or password."))
                }
                guard sessions.count < 256 else {
                    return .init(status: "503 Service Unavailable", text: "Too many active sessions. Try again later.")
                }
                var bytes = [UInt8](repeating: 0, count: 32)
                let count = bytes.count
                guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else {
                    return .init(status: "503 Service Unavailable", text: "Could not create a session.")
                }
                if let previousToken = request.token { sessions.removeValue(forKey: previousToken) }
                let token = Data(bytes).base64EncodedString()
                sessions[token] = Session(user: user.id, credential: user.credentialVersion, expires: now.addingTimeInterval(8 * 3600))
                return .redirect("/", cookie: "lf_session=\(token); Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=28800")
            }
            if request.method == "POST", request.path == "/logout" {
                if let token = request.token { sessions.removeValue(forKey: token) }
                return .redirect("/", cookie: "lf_session=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0")
            }
            guard let token = request.token, let session = sessions[token] else {
                return .init(html: LANPages.login())
            }
            let userKey = session.user
            guard let user = try context.fetch(FetchDescriptor<CRMUser>(predicate: #Predicate { $0.id == userKey })).first,
                  user.credentialVersion == session.credential else {
                sessions.removeValue(forKey: token)
                return .init(html: LANPages.login())
            }
            return try LANPages.respond(request, user: user, context: context)
        } catch {
            return .init(status: "500 Internal Server Error", text: "LeadFlow CRM could not complete the request.")
        }
    }
}

struct LANRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    var token: String? {
        headers["cookie"]?.split(separator: ";").lazy.map {
            $0.trimmingCharacters(in: .whitespaces)
        }.first { $0.hasPrefix("lf_session=") }.map { String($0.dropFirst("lf_session=".count)) }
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
        guard data.count <= 40_960 else { throw invalid }
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            if data.count > 8192 { throw invalid }
            return nil
        }
        guard end.lowerBound <= 8192, let header = String(data: data[..<end.lowerBound], encoding: .utf8) else { throw invalid }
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
              let length = Int(headers["content-length"] ?? "0"), (0...32768).contains(length),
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
                      "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
                      "Referrer-Policy: no-referrer"] + headers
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
