import AppKit
import Foundation
import Observation
import SwiftData
import SwiftUI

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum InvoiceTemplateStyle: String, CaseIterable, Identifiable {
    case classic = "Classic"
    case modern = "Modern"
    case minimal = "Minimal"

    var id: String { rawValue }
}

enum InvoiceAccentTheme: String, CaseIterable, Identifiable {
    case blue = "Blue"
    case teal = "Teal"
    case indigo = "Indigo"
    case slate = "Slate"
    case green = "Green"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: return .blue
        case .teal: return .teal
        case .indigo: return .indigo
        case .slate: return .gray
        case .green: return .green
        }
    }
}

struct CustomInvoiceTemplate: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var templateStyleRaw: String
    var accentThemeRaw: String
    var headerTitle: String
    var prefix: String
    var showLogo: Bool
    var bankDetails: String
    var footerNotes: String
}

@Observable
@MainActor
final class AppSettings {
    private enum Keys {
        static let reminderWindowDays = "settings.reminderWindowDays"
        static let notificationsEnabled = "settings.notificationsEnabled"
        static let followUpNotificationsEnabled = "settings.followUpNotificationsEnabled"
        static let paymentNotificationsEnabled = "settings.paymentNotificationsEnabled"
        static let reminderLeadMinutes = "settings.reminderLeadMinutes"
        static let defaultPaymentReminderHour = "settings.defaultPaymentReminderHour"
        static let companyName = "settings.companyName"
        static let companyLogoData = "settings.companyLogoData"
        static let useSystemTimeZone = "settings.useSystemTimeZone"
        static let appearanceMode = "settings.appearanceMode"
        static let invoiceTemplateStyle = "settings.invoiceTemplateStyle"
        static let invoiceAccentTheme = "settings.invoiceAccentTheme"
        static let invoiceHeaderTitle = "settings.invoiceHeaderTitle"
        static let invoicePrefix = "settings.invoicePrefix"
        static let invoiceFooterNotes = "settings.invoiceFooterNotes"
        static let invoiceBankDetails = "settings.invoiceBankDetails"
        static let invoiceShowLogo = "settings.invoiceShowLogo"
        static let customInvoiceTemplates = "settings.customInvoiceTemplates"
        static let closedMonthKeys = "settings.closedMonthKeys"
        static let autoCheckUpdates = "settings.autoCheckUpdates"
        static let lastUpdateCheckISO = "settings.lastUpdateCheckISO"
    }

    private let defaults: UserDefaults

    var reminderWindowDays: Int {
        didSet { defaults.set(reminderWindowDays, forKey: Keys.reminderWindowDays) }
    }

    var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: Keys.notificationsEnabled) }
    }

    var followUpNotificationsEnabled: Bool {
        didSet { defaults.set(followUpNotificationsEnabled, forKey: Keys.followUpNotificationsEnabled) }
    }

    var paymentNotificationsEnabled: Bool {
        didSet { defaults.set(paymentNotificationsEnabled, forKey: Keys.paymentNotificationsEnabled) }
    }

    var reminderLeadMinutes: Int {
        didSet { defaults.set(reminderLeadMinutes, forKey: Keys.reminderLeadMinutes) }
    }

    var defaultPaymentReminderHour: Int {
        didSet { defaults.set(defaultPaymentReminderHour, forKey: Keys.defaultPaymentReminderHour) }
    }

    var companyName: String {
        didSet { defaults.set(companyName, forKey: Keys.companyName) }
    }

    var companyLogoData: Data? {
        didSet { defaults.set(companyLogoData, forKey: Keys.companyLogoData) }
    }

    var useSystemTimeZone: Bool {
        didSet {
            defaults.set(useSystemTimeZone, forKey: Keys.useSystemTimeZone)
            DubaiCalendar.useSystemTimeZone = useSystemTimeZone
        }
    }

    var appearanceMode: AppAppearanceMode {
        didSet { defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }

    var invoiceTemplateStyle: InvoiceTemplateStyle {
        didSet { defaults.set(invoiceTemplateStyle.rawValue, forKey: Keys.invoiceTemplateStyle) }
    }

    var invoiceAccentTheme: InvoiceAccentTheme {
        didSet { defaults.set(invoiceAccentTheme.rawValue, forKey: Keys.invoiceAccentTheme) }
    }

    var invoiceHeaderTitle: String {
        didSet { defaults.set(invoiceHeaderTitle, forKey: Keys.invoiceHeaderTitle) }
    }

    var invoicePrefix: String {
        didSet { defaults.set(invoicePrefix, forKey: Keys.invoicePrefix) }
    }

    var invoiceFooterNotes: String {
        didSet { defaults.set(invoiceFooterNotes, forKey: Keys.invoiceFooterNotes) }
    }

    var invoiceBankDetails: String {
        didSet { defaults.set(invoiceBankDetails, forKey: Keys.invoiceBankDetails) }
    }

    var invoiceShowLogo: Bool {
        didSet { defaults.set(invoiceShowLogo, forKey: Keys.invoiceShowLogo) }
    }

    var closedMonthKeys: [String] {
        didSet { defaults.set(closedMonthKeys, forKey: Keys.closedMonthKeys) }
    }

    var autoCheckUpdates: Bool {
        didSet { defaults.set(autoCheckUpdates, forKey: Keys.autoCheckUpdates) }
    }

    var lastUpdateCheckISO: String {
        didSet { defaults.set(lastUpdateCheckISO, forKey: Keys.lastUpdateCheckISO) }
    }

    var customInvoiceTemplates: [CustomInvoiceTemplate] {
        didSet {
            if let encoded = try? JSONEncoder().encode(customInvoiceTemplates) {
                defaults.set(encoded, forKey: Keys.customInvoiceTemplates)
            }
        }
    }

    func addInvoiceTemplate(_ template: CustomInvoiceTemplate) {
        customInvoiceTemplates.append(template)
        applyInvoiceTemplate(template)
    }

    func applyInvoiceTemplate(_ template: CustomInvoiceTemplate) {
        invoiceTemplateStyle = InvoiceTemplateStyle(rawValue: template.templateStyleRaw) ?? .classic
        invoiceAccentTheme = InvoiceAccentTheme(rawValue: template.accentThemeRaw) ?? .blue
        invoiceHeaderTitle = template.headerTitle
        invoicePrefix = template.prefix
        invoiceShowLogo = template.showLogo
        invoiceBankDetails = template.bankDetails
        invoiceFooterNotes = template.footerNotes
    }

    func deleteInvoiceTemplate(id: UUID) {
        customInvoiceTemplates.removeAll { $0.id == id }
    }

    func isMonthClosed(_ key: String) -> Bool {
        closedMonthKeys.contains(key)
    }

    func closeMonth(_ key: String) {
        if !closedMonthKeys.contains(key) {
            closedMonthKeys.append(key)
            closedMonthKeys.sort(by: >)
        }
    }

    func reopenMonth(_ key: String) {
        closedMonthKeys.removeAll { $0 == key }
    }

    var companyLogoImage: NSImage? {
        guard let companyLogoData else { return nil }
        return NSImage(data: companyLogoData)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedWindow = defaults.integer(forKey: Keys.reminderWindowDays)
        self.reminderWindowDays = storedWindow > 0 ? storedWindow : 3

        if defaults.object(forKey: Keys.notificationsEnabled) == nil {
            self.notificationsEnabled = true
        } else {
            self.notificationsEnabled = defaults.bool(forKey: Keys.notificationsEnabled)
        }

        if defaults.object(forKey: Keys.followUpNotificationsEnabled) == nil {
            self.followUpNotificationsEnabled = true
        } else {
            self.followUpNotificationsEnabled = defaults.bool(forKey: Keys.followUpNotificationsEnabled)
        }

        if defaults.object(forKey: Keys.paymentNotificationsEnabled) == nil {
            self.paymentNotificationsEnabled = true
        } else {
            self.paymentNotificationsEnabled = defaults.bool(forKey: Keys.paymentNotificationsEnabled)
        }

        if defaults.object(forKey: Keys.reminderLeadMinutes) == nil {
            self.reminderLeadMinutes = 15
        } else {
            self.reminderLeadMinutes = defaults.integer(forKey: Keys.reminderLeadMinutes)
        }

        if defaults.object(forKey: Keys.defaultPaymentReminderHour) == nil {
            self.defaultPaymentReminderHour = 10
        } else {
            self.defaultPaymentReminderHour = defaults.integer(forKey: Keys.defaultPaymentReminderHour)
        }

        self.companyName = defaults.string(forKey: Keys.companyName) ?? ""
        self.companyLogoData = defaults.data(forKey: Keys.companyLogoData)
        if defaults.object(forKey: Keys.useSystemTimeZone) == nil {
            self.useSystemTimeZone = true
        } else {
            self.useSystemTimeZone = defaults.bool(forKey: Keys.useSystemTimeZone)
        }

        self.appearanceMode = AppAppearanceMode(rawValue: defaults.string(forKey: Keys.appearanceMode) ?? "") ?? .system
        self.invoiceTemplateStyle = InvoiceTemplateStyle(rawValue: defaults.string(forKey: Keys.invoiceTemplateStyle) ?? "") ?? .classic
        self.invoiceAccentTheme = InvoiceAccentTheme(rawValue: defaults.string(forKey: Keys.invoiceAccentTheme) ?? "") ?? .blue
        self.invoiceHeaderTitle = defaults.string(forKey: Keys.invoiceHeaderTitle) ?? "INVOICE"
        self.invoicePrefix = defaults.string(forKey: Keys.invoicePrefix) ?? "INV-"
        self.invoiceFooterNotes = defaults.string(forKey: Keys.invoiceFooterNotes) ?? "Thank you for your business!"
        self.invoiceBankDetails = defaults.string(forKey: Keys.invoiceBankDetails) ?? ""
        if defaults.object(forKey: Keys.invoiceShowLogo) == nil {
            self.invoiceShowLogo = true
        } else {
            self.invoiceShowLogo = defaults.bool(forKey: Keys.invoiceShowLogo)
        }
        self.closedMonthKeys = defaults.stringArray(forKey: Keys.closedMonthKeys) ?? []
        if let data = defaults.data(forKey: Keys.customInvoiceTemplates),
           let decoded = try? JSONDecoder().decode([CustomInvoiceTemplate].self, from: data) {
            self.customInvoiceTemplates = decoded
        } else {
            self.customInvoiceTemplates = []
        }
        if defaults.object(forKey: Keys.autoCheckUpdates) == nil {
            self.autoCheckUpdates = true
        } else {
            self.autoCheckUpdates = defaults.bool(forKey: Keys.autoCheckUpdates)
        }
        self.lastUpdateCheckISO = defaults.string(forKey: Keys.lastUpdateCheckISO) ?? ""
        DubaiCalendar.useSystemTimeZone = self.useSystemTimeZone
    }

    static func processedLogoData(from url: URL) throws -> Data {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        let rawData = try Data(contentsOf: url)
        guard let image = NSImage(data: rawData) else {
            throw NSError(
                domain: "LeadFlowCRM.Settings",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The selected file is not a valid image."]
            )
        }
        return resizedPNGData(from: image, maxDimension: 512) ?? rawData
    }

    func setCompanyLogo(from url: URL) throws {
        companyLogoData = try Self.processedLogoData(from: url)
    }

    func clearCompanyLogo() {
        companyLogoData = nil
    }

    private static func resizedPNGData(from image: NSImage, maxDimension: CGFloat) -> Data? {
        let orig = image.size
        guard orig.width > 0, orig.height > 0 else { return nil }
        let scale = min(1.0, maxDimension / max(orig.width, orig.height))
        let targetSize = NSSize(width: round(orig.width * scale), height: round(orig.height * scale))

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(targetSize.width),
            pixelsHigh: Int(targetSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: targetSize), from: .zero, operation: .copy, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - Software Update Service

struct SoftwareUpdateInfo: Equatable {
    let currentVersion: String
    let latestVersion: String
    let releaseName: String
    let releaseNotes: String
    let publishedAt: String
    let updateAvailable: Bool
    let assetName: String
    let assetSize: Int64
    let downloadURL: String
}

private final class UpdateDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let result: CheckedContinuation<(URL, URLResponse), Error>
    private let onProgress: @MainActor @Sendable (Int) -> Void

    private init(result: CheckedContinuation<(URL, URLResponse), Error>, onProgress: @escaping @MainActor @Sendable (Int) -> Void) {
        self.result = result
        self.onProgress = onProgress
    }

    static func run(_ request: URLRequest, onProgress: @escaping @MainActor @Sendable (Int) -> Void) async throws -> (URL, URLResponse) {
        try await withCheckedThrowingContinuation { result in
            let delegate = UpdateDownload(result: result, onProgress: onProgress)
            let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
            session.downloadTask(with: request).resume()
            session.finishTasksAndInvalidate()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            guard let response = downloadTask.response else { throw URLError(.badServerResponse) }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: location, to: file)
            result.resume(returning: (file, response))
        } catch {
            result.resume(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { result.resume(throwing: error) }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let percent = min(100, Int(100 * Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        Task { @MainActor in onProgress(percent) }
    }
}

@Observable
@MainActor
final class SoftwareUpdateService {
    private static let repoOwner = "kprafath"
    private static let repoName = "LeadFlowCRM"

    var isChecking = false
    var isInstalling = false
    var latestInfo: SoftwareUpdateInfo?
    var errorMessage: String?
    var statusMessage: String?
    var showUpdatePrompt = false
    private var announcedVersion: String?
    private(set) var isDownloading = false
    private(set) var downloadPercent: Int?

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    func checkForUpdates(settings: AppSettings, notifications: NotificationService, silent: Bool = false) async {
        guard !isChecking, !isInstalling else { return }
        isChecking = true
        if !silent {
            errorMessage = nil
            statusMessage = "Checking for updates..."
        }
        defer { isChecking = false }

        let urlString = "https://api.github.com/repos/\(Self.repoOwner)/\(Self.repoName)/releases/latest"
        guard let url = URL(string: urlString) else {
            if !silent { errorMessage = "Invalid update endpoint." }
            return
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("LeadFlowCRM/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let info: SoftwareUpdateInfo
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let tagName = json["tag_name"] as? String ?? ""
                let latestVersion = Self.stripVersionPrefix(tagName)
                guard !latestVersion.isEmpty else {
                    if !silent { errorMessage = "Latest update is missing a version tag." }
                    return
                }
                let assets = json["assets"] as? [[String: Any]] ?? []
                let macAsset = Self.selectMacOSAsset(from: assets)
                let isNewer = Self.compareVersions(latestVersion, currentVersion) > 0
                info = SoftwareUpdateInfo(
                    currentVersion: currentVersion,
                    latestVersion: latestVersion,
                    releaseName: (json["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "LeadFlow CRM v\(latestVersion)",
                    releaseNotes: json["body"] as? String ?? "",
                    publishedAt: json["published_at"] as? String ?? "",
                    updateAvailable: isNewer,
                    assetName: macAsset?["name"] as? String ?? "",
                    assetSize: (macAsset?["size"] as? NSNumber)?.int64Value ?? 0,
                    downloadURL: macAsset?["browser_download_url"] as? String ?? ""
                )
            } else {
                // Fallback to GitHub web release endpoint to avoid API rate limits (HTTP 403)
                guard let fallbackInfo = try await fetchLatestReleaseFromWeb() else {
                    let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if !silent {
                        errorMessage = statusCode == 404
                            ? "No published updates found yet."
                            : "Could not reach update server (HTTP \(statusCode))."
                    }
                    return
                }
                info = fallbackInfo
            }

            latestInfo = info
            errorMessage = nil
            settings.lastUpdateCheckISO = ISO8601DateFormatter().string(from: Date())

            if info.updateAvailable {
                statusMessage = "Update v\(info.latestVersion) is available."
                if announcedVersion != info.latestVersion {
                    announcedVersion = info.latestVersion
                    showUpdatePrompt = true
                    if settings.notificationsEnabled {
                        await notifications.announceUpdate(version: info.latestVersion)
                    }
                }
            } else {
                showUpdatePrompt = false
                statusMessage = "LeadFlow CRM v\(currentVersion) is up to date."
            }
        } catch {
            if !silent {
                errorMessage = "Update check failed: \(error.localizedDescription)"
            }
        }
    }

    private func fetchLatestReleaseFromWeb() async throws -> SoftwareUpdateInfo? {
        guard let latestURL = URL(string: "https://github.com/\(Self.repoOwner)/\(Self.repoName)/releases/latest") else {
            return nil
        }
        var req = URLRequest(url: latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("LeadFlowCRM/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String else {
            return nil
        }

        let latestVersion = Self.stripVersionPrefix(tagName)
        guard !latestVersion.isEmpty else { return nil }

        var assetName = "\(Self.repoName)-\(latestVersion).dmg"
        var downloadURL = "https://github.com/\(Self.repoOwner)/\(Self.repoName)/releases/download/\(tagName)/\(assetName)"

        if let assetsURL = URL(string: "https://github.com/\(Self.repoOwner)/\(Self.repoName)/releases/expanded_assets/\(tagName)") {
            var assetsReq = URLRequest(url: assetsURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            assetsReq.setValue("LeadFlowCRM/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            if let (htmlData, assetsResp) = try? await URLSession.shared.data(for: assetsReq),
               let assetsHTTP = assetsResp as? HTTPURLResponse,
               (200...299).contains(assetsHTTP.statusCode),
               let html = String(data: htmlData, encoding: .utf8) {
                let pattern = #"href="(/[^"]+/releases/download/[^"]+\.(?:dmg|zip|pkg))""#
                if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                    let nsHTML = html as NSString
                    let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
                    let discoveredAssets: [[String: Any]] = matches.compactMap { match in
                        guard match.numberOfRanges > 1 else { return nil }
                        let href = nsHTML.substring(with: match.range(at: 1))
                        let name = URL(fileURLWithPath: href).lastPathComponent
                        return [
                            "name": name,
                            "browser_download_url": "https://github.com\(href)"
                        ]
                    }
                    if let best = Self.selectMacOSAsset(from: discoveredAssets),
                       let bestName = best["name"] as? String,
                       let bestURL = best["browser_download_url"] as? String {
                        assetName = bestName
                        downloadURL = bestURL
                    }
                }
            }
        }

        let isNewer = Self.compareVersions(latestVersion, currentVersion) > 0
        return SoftwareUpdateInfo(
            currentVersion: currentVersion,
            latestVersion: latestVersion,
            releaseName: "LeadFlow CRM v\(latestVersion)",
            releaseNotes: "",
            publishedAt: "",
            updateAvailable: isNewer,
            assetName: assetName,
            assetSize: 0,
            downloadURL: downloadURL
        )
    }

    func downloadAndInstallUpdate(context: ModelContext, appState: AppState) async {
        guard let info = latestInfo,
              info.updateAvailable,
              let url = URL(string: info.downloadURL),
              url.scheme?.lowercased() == "https",
              !isInstalling else {
            return
        }

        isInstalling = true
        errorMessage = nil
        statusMessage = "Creating safety backup..."
        defer { isInstalling = false }

        do {
            // 1. Pre-update safety backup in Application Support
            let fm = FileManager.default
            if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
                let backupsDir = appSupport.appendingPathComponent("LeadFlowCRM/Backups", isDirectory: true)
                try fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
                let backupData = try BackupService.exportBackupData(context: context)
                let stamp = DubaiCalendar.dayKey(for: Date())
                let backupURL = backupsDir.appendingPathComponent("safety_pre_update_\(stamp).json")
                try backupData.write(to: backupURL, options: .atomic)
            }

            // 2. Download update package
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 180)
            req.setValue("LeadFlowCRM/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (tempFileURL, resp) = try await downloadPackage(req, info: info)
            defer { try? fm.removeItem(at: tempFileURL) }
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                statusMessage = nil
                errorMessage = "Failed to download update package."
                return
            }
            statusMessage = "Preparing v\(info.latestVersion) for installation..."

            let fileName = info.assetName.isEmpty ? url.lastPathComponent : info.assetName
            let targetAppURL = Bundle.main.bundleURL
            let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

            // 3. If running unsandboxed in a writable folder, swap & relaunch; inside App Sandbox open the DMG/ZIP installer
            if !isSandboxed,
               targetAppURL.pathExtension.lowercased() == "app",
               fm.isWritableFile(atPath: targetAppURL.deletingLastPathComponent().path) {
                let stageDir = fm.temporaryDirectory.appendingPathComponent("lf_update_\(UUID().uuidString)", isDirectory: true)
                try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
                let archiveURL = stageDir.appendingPathComponent(fileName)
                try fm.moveItem(at: tempFileURL, to: archiveURL)

                let extractDir = stageDir.appendingPathComponent("extracted", isDirectory: true)
                try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

                if fileName.lowercased().hasSuffix(".dmg") {
                    let mountDir = stageDir.appendingPathComponent("mnt", isDirectory: true)
                    try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)
                    let attach = Process()
                    attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                    attach.arguments = ["attach", "-nobrowse", "-quiet", "-mountpoint", mountDir.path, archiveURL.path]
                    try attach.run()
                    attach.waitUntilExit()
                    guard attach.terminationStatus == 0, let dmgApp = Self.findAppBundle(in: mountDir) else {
                        let detach = Process()
                        detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                        detach.arguments = ["detach", mountDir.path, "-quiet"]
                        try? detach.run()
                        detach.waitUntilExit()
                        throw NSError(domain: "LeadFlowCRM.Update", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to read .app from DMG."])
                    }
                    let copyProc = Process()
                    copyProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    copyProc.arguments = [dmgApp.path, extractDir.appendingPathComponent(dmgApp.lastPathComponent).path]
                    try copyProc.run()
                    copyProc.waitUntilExit()
                    let detach = Process()
                    detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                    detach.arguments = ["detach", mountDir.path, "-quiet"]
                    try? detach.run()
                    detach.waitUntilExit()
                } else {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    proc.arguments = ["-xk", archiveURL.path, extractDir.path]
                    try proc.run()
                    proc.waitUntilExit()
                }

                guard let newAppURL = Self.findAppBundle(in: extractDir) else {
                    throw NSError(domain: "LeadFlowCRM.Update", code: 2, userInfo: [NSLocalizedDescriptionKey: "Update archive did not contain a valid .app bundle."])
                }

                let stripXattr = Process()
                stripXattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                stripXattr.arguments = ["-dr", "com.apple.quarantine", newAppURL.path]
                try? stripXattr.run()
                stripXattr.waitUntilExit()

                let backupAppURL = stageDir.appendingPathComponent("PreviousApp.app")
                let script = """
                pid="$1"; src="$2"; dst="$3"; bak="$4"; tmp="$5"
                i=0
                while kill -0 "$pid" 2>/dev/null && [ $i -lt 50 ]; do
                  sleep 0.2
                  i=$((i+1))
                done
                rm -rf "$bak"
                if mv "$dst" "$bak" && /usr/bin/ditto "$src" "$dst"; then
                  /usr/bin/xattr -dr com.apple.quarantine "$dst" 2>/dev/null || true
                  rm -rf "$tmp"
                  /usr/bin/open "$dst"
                else
                  [ -e "$bak" ] && [ ! -e "$dst" ] && mv "$bak" "$dst"
                  /usr/bin/open "$dst"
                fi
                """
                let updater = Process()
                updater.executableURL = URL(fileURLWithPath: "/bin/sh")
                updater.arguments = [
                    "-c", script, "lf-updater",
                    String(ProcessInfo.processInfo.processIdentifier),
                    newAppURL.path,
                    targetAppURL.path,
                    backupAppURL.path,
                    stageDir.path
                ]
                updater.standardOutput = FileHandle.nullDevice
                updater.standardError = FileHandle.nullDevice
                try updater.run()

                statusMessage = "Installing v\(info.latestVersion) and relaunching..."
                appState.showToast("Installing v\(info.latestVersion) and restarting...")
                NSApplication.shared.terminate(nil)
            } else {
                let destURL = fm.temporaryDirectory.appendingPathComponent(fileName)
                try? fm.removeItem(at: destURL)
                try fm.moveItem(at: tempFileURL, to: destURL)
                NSWorkspace.shared.open(destURL)
                statusMessage = "Downloaded \(fileName). Drag LeadFlowCRM.app to Applications to finish updating."
                appState.showToast("Update downloaded. Opened installer.")
            }
        } catch {
            statusMessage = nil
            errorMessage = "Update installation failed: \(error.localizedDescription)"
        }
    }

    private func downloadPackage(_ request: URLRequest, info: SoftwareUpdateInfo) async throws -> (URL, URLResponse) {
        downloadPercent = nil
        isDownloading = true
        statusMessage = "Downloading v\(info.latestVersion)..."
        defer { isDownloading = false }
        return try await UpdateDownload.run(request) { [weak self] percent in
            guard let self, self.isDownloading else { return }
            if percent > (self.downloadPercent ?? -1) { self.downloadPercent = percent }
        }
    }

    private static func findAppBundle(in root: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        while let item = enumerator.nextObject() as? URL {
            if item.lastPathComponent == "__MACOSX" {
                enumerator.skipDescendants()
                continue
            }
            if item.pathExtension.lowercased() == "app" {
                enumerator.skipDescendants()
                let infoPlist = item.appendingPathComponent("Contents/Info.plist")
                if fm.fileExists(atPath: infoPlist.path) {
                    return item
                }
            }
        }
        return nil
    }

    private static func selectMacOSAsset(from assets: [[String: Any]]) -> [String: Any]? {
        var best: ([String: Any], Int)?
        for asset in assets {
            guard let name = (asset["name"] as? String)?.lowercased() else { continue }
            var score = 0
            if name.hasSuffix(".dmg") { score += 100 }
            else if name.hasSuffix(".zip") { score += 80 }
            else if name.hasSuffix(".pkg") { score += 60 }
            if name.contains("mac") || name.contains("arm64") || name.contains("universal") || name.contains("leadflow") {
                score += 10
            }
            if score > 0, (best == nil || score > best!.1) {
                best = (asset, score)
            }
        }
        return best?.0
    }

    static func stripVersionPrefix(_ version: String) -> String {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("v") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> Int {
        let a = stripVersionPrefix(lhs).split(separator: ".").compactMap { Int($0) }
        let b = stripVersionPrefix(rhs).split(separator: ".").compactMap { Int($0) }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av < bv ? -1 : 1 }
        }
        return 0
    }
}
