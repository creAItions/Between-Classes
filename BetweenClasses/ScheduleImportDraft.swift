import Foundation

/// Each fragment uses Vision's normalized, bottom-left coordinate system on a one-based page.
struct ImportTextLine: Sendable {
    let text: String
    let bounds: CGRect
    var confidence: Float = 1
    var pageNumber: Int = 1
}

struct ScannedMeeting: Identifiable {
    let id = UUID()
    var courseName = ""
    var section = ""
    var meetingName = "Class"
    var weekdays: Set<Int> = []
    var startMinute: Int?
    var endMinute: Int?
    var location = ""
    var warning: String?
    var source: ImportTextLine?
    var isIncluded = true
    var isReviewed = false

    var missingField: String? {
        if courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Add a course name" }
        if weekdays.isEmpty || !weekdays.allSatisfy({ (1...7).contains($0) }) { return "Choose the days" }
        guard let startMinute, let endMinute,
              (0..<1440).contains(startMinute), (0..<1440).contains(endMinute)
        else { return "Set both times" }
        return startMinute < endMinute ? nil : "End time must be later on the same day"
    }

    var isReady: Bool {
        missingField == nil && (warning == nil || isReviewed)
    }
}

struct ImportTerm {
    var existingID: UUID?
    var name = ""
    var start: Date = .now
    var end: Date?
}

extension ImportTerm {
    /// Only use a clearly labeled range with two years. Numeric month/day
    /// order varies by school, so ambiguous dates stay with the reviewer.
    static func suggested(in lines: [ImportTextLine]) -> ImportTerm? {
        let date = #"(?:\d{4}-\d{2}-\d{2}|[A-Za-z]{3,9} \d{1,2}, \d{4})"#
        let pattern = #"(?i)^\s*(?:term|semester)(?: dates)?\s*:?\s*("# + date + #")\s*(?:[-–—]|to)\s*("# + date + #")\s*$"#
        guard let matcher = try? NSRegularExpression(pattern: pattern) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.isLenient = false
        func parse(_ text: String) -> Date? {
            formatter.dateFormat = text.contains("-") ? "yyyy-MM-dd" : "MMM d, yyyy"
            return formatter.date(from: text)
        }

        var result: ImportTerm?
        for line in lines where line.confidence >= 0.9 {
            let text = line.text as NSString
            guard let match = matcher.firstMatch(in: line.text, range: NSRange(location: 0, length: text.length)),
                  let start = parse(text.substring(with: match.range(at: 1))),
                  let end = parse(text.substring(with: match.range(at: 2))),
                  end > start else { continue }
            if let result, result.start != start || result.end != end { return nil }
            result = ImportTerm(start: start, end: end)
        }
        return result
    }
}
