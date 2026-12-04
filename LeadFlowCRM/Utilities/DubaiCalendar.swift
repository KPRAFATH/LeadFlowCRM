import Foundation

enum DateRangePreset: String, CaseIterable, Identifiable, Sendable {
    case today = "Today"
    case yesterday = "Yesterday"
    case last7Days = "Last 7 Days"
    case last30Days = "Last 30 Days"
    case thisMonth = "This Month"
    case allTime = "All Time"
    case custom = "Custom"

    var id: String { rawValue }
}

enum DubaiCalendar {
    static let useSystemTimeZoneKey = "settings.useSystemTimeZone"
    static let dubaiTimeZone: TimeZone = TimeZone(identifier: "Asia/Dubai") ?? TimeZone(secondsFromGMT: 14400)!

    static var useSystemTimeZone: Bool {
        get {
            if UserDefaults.standard.object(forKey: useSystemTimeZoneKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: useSystemTimeZoneKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: useSystemTimeZoneKey) }
    }

    static var timeZone: TimeZone {
        useSystemTimeZone ? TimeZone.autoupdatingCurrent : dubaiTimeZone
    }

    static var shortTimeZoneLabel: String {
        if useSystemTimeZone {
            return TimeZone.autoupdatingCurrent.abbreviation() ?? "Local"
        }
        return "GST"
    }

    static var displayTimeZoneDescription: String {
        if useSystemTimeZone {
            let tz = TimeZone.autoupdatingCurrent
            let name = tz.localizedName(for: .standard, locale: .current) ?? "System Timezone"
            return "System (\(name))"
        }
        return "Gulf Standard Time (UTC+04:00)"
    }

    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.locale = useSystemTimeZone ? Locale.current : Locale(identifier: "en_AE")
        return cal
    }

    static func startOfDay(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    static func endOfDay(for date: Date) -> Date {
        let start = startOfDay(for: date)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: start) else {
            return start.addingTimeInterval(86399.999)
        }
        return nextDay.addingTimeInterval(-0.001)
    }

    static func endOfWindow(days: Int, reference: Date = Date()) -> Date {
        let start = startOfDay(for: reference)
        let safeDays = max(0, days)
        guard let targetDay = calendar.date(byAdding: .day, value: safeDays, to: start) else {
            return endOfDay(for: reference)
        }
        return endOfDay(for: targetDay)
    }

    static func isToday(_ date: Date, reference: Date = Date()) -> Bool {
        calendar.isDate(date, inSameDayAs: reference)
    }

    /// Date-level overdue check in Asia/Dubai: true only if the calendar day of `dueDate` is strictly before `reference`'s calendar day.
    static func isDateOverdue(_ dueDate: Date, reference: Date = Date()) -> Bool {
        startOfDay(for: dueDate) < startOfDay(for: reference)
    }

    static func dayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func dateFromDayKey(_ key: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: key)
    }

    static func notificationDate(forDueDate dueDate: Date, hour: Int) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: dueDate)
        comps.hour = min(max(hour, 0), 23)
        comps.minute = 0
        comps.second = 0
        return calendar.date(from: comps) ?? dueDate
    }

    static func range(for preset: DateRangePreset, reference: Date = Date()) -> (start: Date, end: Date)? {
        let cal = calendar
        let todayStart = startOfDay(for: reference)
        let todayEnd = endOfDay(for: reference)

        switch preset {
        case .today:
            return (todayStart, todayEnd)
        case .yesterday:
            guard let yest = cal.date(byAdding: .day, value: -1, to: todayStart) else { return nil }
            return (yest, endOfDay(for: yest))
        case .last7Days:
            guard let start = cal.date(byAdding: .day, value: -6, to: todayStart) else { return nil }
            return (start, todayEnd)
        case .last30Days:
            guard let start = cal.date(byAdding: .day, value: -29, to: todayStart) else { return nil }
            return (start, todayEnd)
        case .thisMonth:
            let comps = cal.dateComponents([.year, .month], from: reference)
            guard let start = cal.date(from: comps) else { return nil }
            return (start, todayEnd)
        case .allTime, .custom:
            return nil
        }
    }

    static func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = timeZone
        f.locale = Locale(identifier: "en_AE")
        f.dateFormat = "dd MMM yyyy"
        return f.string(from: date)
    }

    static func formatDateTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = timeZone
        f.locale = Locale(identifier: "en_AE")
        f.dateFormat = "dd MMM yyyy, h:mm a"
        return f.string(from: date)
    }

    static func formatTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = timeZone
        f.locale = Locale(identifier: "en_AE")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }

    static func formatISO8601(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = timeZone
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    static func parseFlexibleDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: trimmed) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) { return d }

        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
            "dd-MM-yyyy HH:mm",
            "dd-MM-yyyy",
            "dd/MM/yyyy HH:mm",
            "dd/MM/yyyy",
            "MM/dd/yyyy",
            "dd MMM yyyy",
            "dd-MMM-yyyy"
        ]

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for fmt in formats {
            formatter.dateFormat = fmt
            if let d = formatter.date(from: trimmed) {
                return d
            }
        }
        return nil
    }
}
