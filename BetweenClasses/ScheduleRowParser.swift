import Foundation

/// Reads left-to-right English schedule rows. Never infer a weekly pattern from a calendar grid.
enum ScheduleRowParser {
    static func parse(_ lines: [ImportTextLine]) -> [ScannedMeeting] {
        let ordered = lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { lhs, rhs in
                if lhs.pageNumber != rhs.pageNumber { return lhs.pageNumber < rhs.pageNumber }
                return lhs.bounds.midY > rhs.bounds.midY
            }
        // Vision can return an entire line or one observation per table cell.
        // Compare against the first cell, so a tall cell cannot join two adjacent rows.
        var rows: [[ImportTextLine]] = []
        for line in ordered {
            if let first = rows.last?.first, first.pageNumber == line.pageNumber,
               abs(first.bounds.midY - line.bounds.midY) < min(first.bounds.height, line.bounds.height) * 0.55 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.compactMap { row in
            let cells = row.sorted { $0.bounds.minX < $1.bounds.minX }
            let source = ImportTextLine(
                text: cells.map(\.text).joined(separator: " "),
                bounds: cells.reduce(CGRect.null) { $0.union($1.bounds) },
                confidence: cells.map(\.confidence).min() ?? 0,
                pageNumber: cells[0].pageNumber
            )
            return parseRow(source)
        }
    }

    private static let clock = #"([0-9]{1,2})(?:\s*:\s*([0-9]{2}))?(?:\s*([AP])(?:\.?\s*M\.?|\b))?"#
    private static let timeRange = try! NSRegularExpression(
        pattern: #"(?i)(?<![\d:])"# + clock + #"\s*(?:-|to)\s*"# + clock + #"(?![\d:])"#
    )
    private static let dayToken = #"Su(?:n(?:day)?)?|Mo(?:n(?:day)?)?|Tu(?:e(?:s(?:day)?)?)?|We(?:d(?:nesday)?)?|Th(?:u(?:rs?(?:day)?)?)?|Fr(?:i(?:day)?)?|Sa(?:t(?:urday)?)?|[UMTWRFS]"#
    private static let writtenDayRange = #"(?i)\b("# + dayToken + #")\s+(?:through|thru|to)\s+("# + dayToken + #")\b"#
    private static let dayMatcher = try! NSRegularExpression(pattern: "(?i)" + dayToken)
    private static let dayList: NSRegularExpression = {
        // Limit compact combinations to ordered weekdays. Otherwise "West" could
        // become Wednesday + Saturday + Tuesday, or "Rm" Thursday + Monday.
        let compact = #"MTWTF|(?=[MTWRF])(?:MO?)?(?:TU?)?(?:WE?)?(?:TH|R)?(?:FR?)?"#
        let word = "(?:" + dayToken + "|" + compact + #")(?![\p{L}\d])"#
        return try! NSRegularExpression(
            pattern: #"(?i)(?<![\p{L}\d])"# + word + #"(?:[\s,./&-]+(?:and\s+)?"# + word + "){0,6}"
        )
    }()

    private static func parseRow(_ source: ImportTextLine) -> ScannedMeeting? {
        // PDF text layers occasionally collapse a whole page into a single line.
        guard source.text.utf8.count <= 1024 else { return nil }
        let text = source.text
            .replacingOccurrences(of: #"[‐‑‒–—−]"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: #"[\s|•·]+"#, with: " ", options: .regularExpression)
            // Two adjacent clock values can come from separate Start and End columns.
            .replacingOccurrences(of: #"(?i)(\d{1,2}\s*:\s*\d{2}(?:\s*[AP]\.?\s*M\.?)?) (?=\d{1,2}\s*:)"#,
                                  with: "$1 - ", options: .regularExpression)
        guard text.range(of: #"(?i)\b(student (?:id|name|number)|email|phone|address|office hours|registration|printed|generated)\b|@"#,
                         options: .regularExpression) == nil else { return nil }

        // A section number like "10-02" is not a clock range.
        let times = timeRange.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .filter { match in
                [2, 3, 5, 6].contains { match.range(at: $0).location != NSNotFound }
            }
        var draft = ScannedMeeting()
        draft.source = source
        var left: String
        var right: String
        if let time = times.first, let span = Range(time.range, in: text) {
            left = String(text[..<span.lowerBound])
            right = String(text[span.upperBound...])
            setTimes(on: &draft, match: time, text: text)
            if times.count > 1 {
                // Multiple time columns may represent a grid or two courses on one line.
                draft.warning = "Several times found on one line. Check this class and add any others."
                right = ""
            }
        } else if let tba = text.range(of: #"(?i)\b(?:TBA|TBD|arranged)\b"#, options: .regularExpression) {
            left = String(text[..<tba.lowerBound])
            right = String(text[tba.upperBound...])
        } else {
            return nil
        }

        draft.weekdays = days(in: &left, last: true)
        if draft.weekdays.isEmpty { draft.weekdays = days(in: &right, last: false) }
        if draft.weekdays.isEmpty && times.isEmpty { return nil }

        left = clean(left)
        right = clean(right)
        if let period = left.range(of: #"(?i)^period\s+\d+\b"#, options: .regularExpression) {
            draft.meetingName = String(left[period])
            left = clean(String(left[period.upperBound...]))
        }
        // Some schools print days and times first, followed by the course and a labeled room.
        if left.isEmpty {
            let room = right.range(of: #"(?i)\b(?:room|rm|location|building|bldg)\b"#, options: .regularExpression)
            let split = room?.lowerBound ?? right.endIndex
            left = clean(String(right[..<split]))
            right = clean(String(right[split...]))
        }
        parseCourse(left, into: &draft)
        guard draft.courseName.contains(where: \.isLetter),
              draft.courseName.range(of: #"(?i)^(?:course|time|days?|class|period\s*\d*|start|end|lunch|break|hours)$"#, options: .regularExpression) == nil
        else { return nil }
        draft.location = right.replacingOccurrences(of: #"(?i)^location\s*:?\s*"#, with: "", options: .regularExpression)
        if text.range(of: #"(?i)\b(?:every other|alternating|biweekly|week [AB]|[AB] weeks?|A/B)\b"#,
                      options: .regularExpression) != nil {
            draft.warning = "This may rotate. Import only if it meets every week."
        }
        if draft.warning == nil && source.confidence < 0.7 {
            draft.warning = "Some text was hard to read. Compare it with the original."
        }
        return draft
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:•|-")))
    }

    private static func parseCourse(_ text: String, into draft: inout ScannedMeeting) {
        var name = text
        if let section = name.range(of: #"(?i)(?<=\s)sec(?:tion)?(?=\b|\d)\.?\s*[:#-]?\s*[a-z0-9]+\b|(?<=\d)-\d{1,3}\b"#,
                                    options: .regularExpression) {
            draft.section = String(name[section]).replacingOccurrences(
                of: #"(?i)^(?:sec(?:tion)?\.?)?\s*[:#-]?\s*"#, with: "", options: .regularExpression
            )
            name.removeSubrange(section)
            name = clean(name)
        }
        if let kind = name.range(of: #"(?i)\s+\(?(?:lab(?:oratory)?|lec(?:ture)?|discussion|recitation|tutorial)\.?\)?$"#, options: .regularExpression) {
            let label = name[kind].filter(\.isLetter).lowercased()
            draft.meetingName = label.hasPrefix("lab") ? "Lab" : label.hasPrefix("lec") ? "Lecture" : label.capitalized
            name.removeSubrange(kind)
        }
        draft.courseName = clean(name)
    }

    private static func days(in text: inout String, last: Bool) -> Set<Int> {
        text = text.replacingOccurrences(of: writtenDayRange, with: "$1-$2", options: .regularExpression)
        let matches = dayList.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let match = last ? matches.last : matches.first, let span = Range(match.range, in: text) else { return [] }
        // A single letter inside a room or course name is not a day code.
        guard clean(String(text[..<span.lowerBound])).isEmpty ||
            (last && clean(String(text[span.upperBound...])).isEmpty) else { return [] }
        let list = String(text[span])
        let tokens = dayMatcher.matches(in: list, range: NSRange(list.startIndex..., in: list))
        let weekdays = tokens.compactMap { token -> Int? in
            let day = (list as NSString).substring(with: token.range).uppercased()
            if day.hasPrefix("SU") { return 1 }
            if day.hasPrefix("TH") { return 5 }
            return ["U": 1, "M": 2, "T": 3, "W": 4, "R": 5, "F": 6, "S": 7][String(day.prefix(1))]
        }
        text.removeSubrange(span)
        if weekdays == [2, 3, 4, 3, 6] { return [2, 3, 4, 5, 6] } // MTWTF
        if list.contains("-"), weekdays.count == 2, weekdays[0] < weekdays[1] {
            return Set(weekdays[0]...weekdays[1])
        }
        return Set(weekdays)
    }

    private static func setTimes(on draft: inout ScannedMeeting, match: NSTextCheckingResult, text: String) {
        func field(_ index: Int) -> String? {
            guard let range = Range(match.range(at: index), in: text) else { return nil }
            return String(text[range])
        }

        func minutes(_ offset: Int) -> [Int] {
            guard let hour = field(offset).flatMap(Int.init), hour < 24 else { return [] }
            let minute = field(offset + 1).flatMap(Int.init) ?? 0
            guard minute < 60 else { return [] }
            let morning = (hour % 12) * 60 + minute
            if let suffix = field(offset + 2) {
                guard (1...12).contains(hour) else { return [] }
                return [morning + (suffix.uppercased() == "P" ? 720 : 0)]
            }
            if hour == 0 || hour > 12 { return [hour * 60 + minute] }
            return [morning, morning + 720]
        }

        // For a shared suffix ("11:00–1:00 PM"), choose the shortest positive interval.
        // When neither clock resolves the meridiem, suggest daytime hours and require review.
        let starts = minutes(1)
        let ends = minutes(4)
        var bestDuration = Int.max
        for start in starts {
            for end in ends where end > start {
                let duration = end - start
                if duration < bestDuration || (duration == bestDuration && start < 19 * 60) {
                    bestDuration = duration
                    draft.startMinute = start
                    draft.endMinute = end
                }
            }
        }
        if starts.count > 1 && ends.count > 1 {
            draft.warning = "Check AM and PM. The schedule didn’t specify them."
        } else if bestDuration > 6 * 60 {
            draft.warning = "Check the start and end times."
        }
    }
}
