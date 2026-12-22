import Foundation

enum OceanDate {
    static func dateString(_ date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
    static func full(_ date: Date) -> String { dateString(date, format: "M/d HH:mm") }
    static func day(_ date: Date) -> String { dateString(date, format: "M/d") }
    static func time(_ date: Date) -> String { dateString(date, format: "HH:mm") }

    /// Prefer the selected time; otherwise use the first upcoming forecast or the last available time.
    static func selectedTime(in times: [Date], preferred: Date?) -> Date? {
        if let preferred, times.contains(preferred) { return preferred }
        return times.first(where: { $0 >= Date() }) ?? times.last
    }
}
