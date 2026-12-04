import Foundation

enum PhoneNumberNormalizer {
    /// Normalizes a phone number for duplicate detection and search.
    /// Strips punctuation/whitespace; supports UAE (+971 / 00971 / local 05X/04X 10-digit) numbers as well as international formats.
    static func normalize(_ raw: String) -> String {
        let digits = raw.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }

        // UAE formats: +971501234567 (12 digits), 00971501234567 (14 digits), 0501234567 (10 digits starting with 0)
        if digits.count == 14 && digits.hasPrefix("00971") {
            return String(digits.dropFirst(5))
        }
        if digits.count == 12 && digits.hasPrefix("971") {
            return String(digits.dropFirst(3))
        }
        if digits.count == 10 && digits.hasPrefix("0") {
            return String(digits.dropFirst(1))
        }
        // UAE landline +971 4 123 4567 (11 digits) or 04 123 4567 (9 digits starting with 0)
        if digits.count == 11 && digits.hasPrefix("971") {
            return String(digits.dropFirst(3))
        }
        if digits.count == 9 && digits.hasPrefix("0") {
            return String(digits.dropFirst(1))
        }

        return digits
    }

    static func isValid(_ raw: String) -> Bool {
        let normalized = normalize(raw)
        return normalized.count >= 7 && normalized.count <= 15
    }

    static func validationError(for raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Phone number is required."
        }
        let normalized = normalize(trimmed)
        if normalized.count < 7 {
            return "Phone number must contain at least 7 digits."
        }
        if normalized.count > 15 {
            return "Phone number cannot exceed 15 digits."
        }
        return nil
    }
}
