import AppKit
import Foundation
import UniformTypeIdentifiers

enum MacFilePicker {
    @MainActor
    static func pickSpreadsheetFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Select Excel (.xlsx) or CSV (.csv) File"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        var types: [UTType] = [.commaSeparatedText]
        if let xlsxType = UTType(filenameExtension: "xlsx") {
            types.append(xlsxType)
        }
        panel.allowedContentTypes = types

        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    @MainActor
    static func pickJSONBackupFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Select LeadFlow CRM Backup (.json)"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.json]

        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    @MainActor
    static func pickImageFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Select Company Logo Image"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .webP, .image]

        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    @MainActor
    static func saveCSVFile(defaultFileName: String, content: String) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export CSV"
        panel.nameFieldStringValue = defaultFileName.hasSuffix(".csv") ? defaultFileName : "\(defaultFileName).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        guard let data = content.data(using: .utf8) else {
            throw NSError(
                domain: "LeadFlowCRM.FilePicker",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Failed to encode CSV text as UTF-8."]
            )
        }
        try data.write(to: url, options: .atomic)
        return url
    }

    @MainActor
    static func saveJSONFile(defaultFileName: String, data: Data) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export Backup"
        panel.nameFieldStringValue = defaultFileName.hasSuffix(".json") ? defaultFileName : "\(defaultFileName).json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        try data.write(to: url, options: .atomic)
        return url
    }

    @MainActor
    static func saveXLSXFile(defaultFileName: String, data: Data) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export Excel Backup"
        panel.nameFieldStringValue = defaultFileName.hasSuffix(".xlsx") ? defaultFileName : "\(defaultFileName).xlsx"
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx") ?? .data]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        try data.write(to: url, options: .atomic)
        return url
    }

    @MainActor
    static func savePDFFile(defaultFileName: String, data: Data) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = "Save Invoice PDF"
        panel.nameFieldStringValue = defaultFileName.hasSuffix(".pdf") ? defaultFileName : "\(defaultFileName).pdf"
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        try data.write(to: url, options: .atomic)
        return url
    }

    static func readData(fromSecurityScopedURL url: URL) throws -> Data {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        return try Data(contentsOf: url)
    }
}
