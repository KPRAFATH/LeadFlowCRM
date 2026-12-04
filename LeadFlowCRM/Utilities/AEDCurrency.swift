import Foundation

enum AEDCurrency {
    private static let uaeLocale = Locale(identifier: "en_AE")

    static func decimal(fromFils fils: Int64) -> Decimal {
        Decimal(fils) / Decimal(100)
    }

    static func formatFils(_ fils: Int64, includeZeroFils: Bool = false) -> String {
        let amount = decimal(fromFils: fils)
        let formatter = NumberFormatter()
        formatter.locale = uaeLocale
        formatter.numberStyle = .currency
        formatter.currencyCode = "AED"
        formatter.currencySymbol = "AED "
        let hasRemainderFils = (abs(fils) % 100) != 0
        if hasRemainderFils || includeZeroFils {
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
        } else {
            formatter.minimumFractionDigits = 0
            formatter.maximumFractionDigits = 0
        }
        return formatter.string(from: amount as NSDecimalNumber) ?? "AED \(amount)"
    }

    static func formatPlainAmount(_ fils: Int64) -> String {
        let dirhams = fils / 100
        let rem = abs(fils % 100)
        if rem == 0 {
            return "\(dirhams)"
        }
        return String(format: "%lld.%02lld", dirhams, rem)
    }

    /// Parses user-entered AED text (e.g. "125,000", "AED 1,500.75", "500") into exact integer fils (1 AED = 100 fils).
    /// Returns nil if invalid, negative, or has more than 2 decimal places.
    static func parseToFils(_ input: String) -> Int64? {
        var cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        cleaned = cleaned
            .replacingOccurrences(of: "د.إ", with: "")
            .replacingOccurrences(of: "AED", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Dhs.", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Dhs", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Dh", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")

        guard !cleaned.isEmpty else { return nil }

        let allowed = CharacterSet(charactersIn: "0123456789.")
        guard cleaned.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }

        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }
        if parts.count == 2 && parts[1].count > 2 {
            return nil
        }
        if parts.count == 2 && parts[0].isEmpty && parts[1].isEmpty {
            return nil
        }

        guard let decimalValue = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")) else {
            return nil
        }
        guard decimalValue >= 0 else { return nil }

        let filsDecimal = decimalValue * Decimal(100)
        var rounded = Decimal()
        var mutableFils = filsDecimal
        NSDecimalRound(&rounded, &mutableFils, 0, .plain)

        let number = NSDecimalNumber(decimal: rounded)
        return number.int64Value
    }

    /// Splits a total amount in fils across `count` installments evenly, placing any remainder fils on the final installment.
    static func splitFils(_ totalFils: Int64, into count: Int) -> [Int64] {
        guard count > 0, totalFils > 0 else { return [] }
        let c = Int64(count)
        let base = totalFils / c
        let remainder = totalFils % c
        return (0..<count).map { idx in
            idx == count - 1 ? base + remainder : base
        }
    }
}
