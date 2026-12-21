import UIKit

/// Temporary pages kept only while the student is reviewing the import.
struct ScheduleScan {
    let lines: [ImportTextLine]
    let previews: [UIImage]
}

struct ScheduleImportDraft {
    var rows: [ScannedMeeting]
    let previews: [UIImage]
    var term = ImportTerm()

    static func make(from scan: ScheduleScan) async -> Self {
        Self(rows: ScheduleRowParser.parse(scan.lines), previews: scan.previews,
             term: ImportTerm.suggested(in: scan.lines) ?? ImportTerm())
    }
}
