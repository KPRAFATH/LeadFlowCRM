import Foundation

struct ParsedTable: Sendable {
    let headers: [String]
    let rows: [[String]]
}

enum CSVParser {
    static func parse(data: Data) throws -> ParsedTable {
        var text: String
        if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
        } else if let latin1 = String(data: data, encoding: .isoLatin1) {
            text = latin1
        } else {
            throw NSError(
                domain: "LeadFlowCRM.CSVParser",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to decode CSV file as UTF-8 or Latin-1 text."]
            )
        }

        // Strip UTF-8 BOM if present
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }

        let allRows = parseRows(from: text)
        guard let firstRow = allRows.first else {
            return ParsedTable(headers: [], rows: [])
        }

        let headers = firstRow.enumerated().map { idx, raw -> String in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Column \(idx + 1)" : trimmed
        }

        let bodyRows = Array(allRows.dropFirst()).filter { row in
            row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }

        let normalizedRows = bodyRows.map { row -> [String] in
            if row.count < headers.count {
                return row + Array(repeating: "", count: headers.count - row.count)
            }
            return row
        }

        return ParsedTable(headers: headers, rows: normalizedRows)
    }

    static func parseRows(from text: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false

        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let ch = scalars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < scalars.count && scalars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                        i += 1
                        continue
                    }
                } else {
                    currentField.unicodeScalars.append(ch)
                    i += 1
                    continue
                }
            } else {
                if ch == "\"" && currentField.isEmpty {
                    inQuotes = true
                    i += 1
                    continue
                } else if ch == "," {
                    currentRow.append(currentField)
                    currentField = ""
                    i += 1
                    continue
                } else if ch == "\r" {
                    if i + 1 < scalars.count && scalars[i + 1] == "\n" {
                        i += 2
                    } else {
                        i += 1
                    }
                    currentRow.append(currentField)
                    rows.append(currentRow)
                    currentRow = []
                    currentField = ""
                    continue
                } else if ch == "\n" {
                    currentRow.append(currentField)
                    rows.append(currentRow)
                    currentRow = []
                    currentField = ""
                    i += 1
                    continue
                } else {
                    currentField.unicodeScalars.append(ch)
                    i += 1
                    continue
                }
            }
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            rows.append(currentRow)
        }

        return rows
    }

    static func encodeCSV(headers: [String], rows: [[String]], includeUTF8BOM: Bool = true) -> String {
        var lines: [String] = []
        lines.append(headers.map(escapeField).joined(separator: ","))
        for row in rows {
            lines.append(row.map(escapeField).joined(separator: ","))
        }
        let body = lines.joined(separator: "\r\n") + "\r\n"
        return includeUTF8BOM ? "\u{FEFF}" + body : body
    }

    static func escapeField(_ value: String) -> String {
        let needsQuotes = value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r")
        if !needsQuotes {
            return value
        }
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}
