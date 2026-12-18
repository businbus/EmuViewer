import Foundation

/// What the user typed or picked in the filter bar.
struct LogcatFilter: Equatable {
    var minLevel: LogcatLevel = .verbose
    var text = ""
    var usesRegex = false
    var isCaseSensitive = false
    /// The process ids of the chosen app. Nil shows every app.
    var pids: Set<Int>?

    /// Builds the thing that tests entries. It throws when the text is a regex that does not compile.
    func makeMatcher() throws -> LogcatMatcher {
        guard usesRegex, !text.isEmpty else {
            return LogcatMatcher(filter: self, regex: nil)
        }
        let options: NSRegularExpression.Options = isCaseSensitive ? [] : [.caseInsensitive]
        do {
            return LogcatMatcher(filter: self, regex: try NSRegularExpression(pattern: text, options: options))
        } catch {
            throw AppError("regex ไม่ถูกต้อง: \(error.localizedDescription)")
        }
    }
}

/// A filter that is ready to test many entries. The regex is compiled once, not for every line.
struct LogcatMatcher {
    let filter: LogcatFilter
    let regex: NSRegularExpression?

    func matches(_ entry: LogcatEntry) -> Bool {
        guard entry.level >= filter.minLevel else {
            return false
        }
        if let pids = filter.pids, !pids.contains(entry.pid) {
            return false
        }
        guard !filter.text.isEmpty else {
            return true
        }
        return textMatches(entry.tag) || textMatches(entry.message)
    }

    private func textMatches(_ value: String) -> Bool {
        if let regex {
            return regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
        }
        let options: String.CompareOptions = filter.isCaseSensitive ? [] : [.caseInsensitive]
        return value.range(of: filter.text, options: options) != nil
    }
}
