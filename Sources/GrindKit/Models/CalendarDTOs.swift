import Foundation

// MARK: - §4.2 Calendar / streak (heatmap source of truth)

public struct UserCalendarData: Decodable, Sendable {
    public let matchedUser: CalendarUser?
}

public struct CalendarUser: Decodable, Sendable {
    public let userCalendar: UserCalendar
}

public struct UserCalendar: Decodable, Sendable {
    public let activeYears: [Int]
    public let streak: Int
    public let totalActiveDays: Int
    /// A **JSON-encoded string** mapping `"<unix seconds>": count`, where the
    /// seconds are **UTC midnight** (§4.2). It is intentionally kept raw here;
    /// callers use `submissionMap()` to double-decode it.
    public let submissionCalendar: String
}

public enum CalendarDecodingError: Error, Sendable, Equatable {
    case notUTF8
    case nonIntegerKey(String)
}

public extension UserCalendar {
    /// Second decode pass: the raw `submissionCalendar` string → `[unixSeconds: count]`.
    /// Fails loudly (§12) rather than swallowing a malformed key with `?? 0`.
    ///
    /// Note the seam: keys are UTC-midnight timestamps. `HeatmapView` (M2) maps
    /// them into the user's *local* calendar grid — do not treat these as local.
    func submissionMap() throws -> [Int: Int] {
        guard let data = submissionCalendar.data(using: .utf8) else {
            throw CalendarDecodingError.notUTF8
        }
        let raw = try JSONDecoder().decode([String: Int].self, from: data)
        var result: [Int: Int] = [:]
        result.reserveCapacity(raw.count)
        for (key, value) in raw {
            guard let seconds = Int(key) else {
                throw CalendarDecodingError.nonIntegerKey(key)
            }
            result[seconds] = value
        }
        return result
    }
}
