import Foundation

/// How serious a logcat line is. The order is the order of the filter: Verbose is the least serious.
enum LogcatLevel: Int, CaseIterable, Comparable, Identifiable {
    case verbose, debug, info, warn, error, assert

    var id: Int { rawValue }

    /// The letter that `adb logcat` prints.
    var letter: String {
        switch self {
        case .verbose: "V"
        case .debug: "D"
        case .info: "I"
        case .warn: "W"
        case .error: "E"
        case .assert: "A"
        }
    }

    var title: String {
        switch self {
        case .verbose: "Verbose"
        case .debug: "Debug"
        case .info: "Info"
        case .warn: "Warn"
        case .error: "Error"
        case .assert: "Assert"
        }
    }

    /// Fatal (F) is what older Android versions call Assert.
    init?(letter: Character) {
        switch letter {
        case "V": self = .verbose
        case "D": self = .debug
        case "I": self = .info
        case "W": self = .warn
        case "E": self = .error
        case "A", "F": self = .assert
        default: return nil
        }
    }

    static func < (left: LogcatLevel, right: LogcatLevel) -> Bool {
        left.rawValue < right.rawValue
    }
}

/// One line of logcat.
struct LogcatEntry: Identifiable, Equatable {
    let id: Int
    let date: String // Month and day, "12-18".
    let time: String // "12:04:31.102".
    let pid: Int
    let tid: Int
    let level: LogcatLevel
    let tag: String
    let message: String

    /// The line as `adb logcat -v threadtime` prints it. Used for copying and saving.
    var plainText: String {
        "\(date) \(time) \(pid) \(tid) \(level.letter) \(tag): \(message)"
    }
}

/// An entry as the list shows it. A tag that is the same as the line above is left out, as in Android Studio,
/// so the eye finds where a tag changes. Which line is above depends on the filter, so this is not part of the entry.
struct LogcatLine: Identifiable, Equatable {
    let entry: LogcatEntry
    let repeatsTag: Bool

    var id: LogcatEntry.ID { entry.id }
}

/// Turns the lines of `adb logcat -v threadtime` into entries.
///
/// A message with several lines (a stack trace) comes as several lines, and only the first has the time and the tag.
/// The others become entries of their own with the same time, tag and level as the first, so each can be filtered.
struct LogcatParser {
    /// A computed property, because a stored Regex is not Sendable and a static one must be.
    private static var lineFormat: Regex<(Substring, Substring, Substring, Substring, Substring, Substring, Substring, Substring)> {
        /^(\d\d-\d\d) (\d\d:\d\d:\d\d\.\d{3})\s+(\d+)\s+(\d+)\s+([VDIWEAF])\s+(.*?)\s*: (.*)$/
    }

    private var nextID = 0
    private var previous: LogcatEntry?

    /// Nil for lines that are not log lines, such as "--------- beginning of main", and for empty lines.
    mutating func parse(_ line: String) -> LogcatEntry? {
        guard !line.isEmpty, !line.hasPrefix("--------- beginning of") else {
            return nil
        }
        if let entry = parseLogLine(line) {
            previous = entry
            return entry
        }
        return continuation(line)
    }

    private mutating func parseLogLine(_ line: String) -> LogcatEntry? {
        guard let match = try? Self.lineFormat.firstMatch(in: line) else {
            return nil
        }
        let output = match.output
        guard let level = LogcatLevel(letter: Character(String(output.5))), let pid = Int(output.3), let tid = Int(output.4) else {
            return nil
        }
        defer { nextID += 1 }
        return LogcatEntry(
            id: nextID, date: String(output.1), time: String(output.2), pid: pid, tid: tid,
            level: level, tag: String(output.6), message: String(output.7))
    }

    /// A line without a time belongs to the line before it. With nothing before it, it is a message from adb itself
    /// (for example "device offline"), and it is kept so the user can read it.
    private mutating func continuation(_ line: String) -> LogcatEntry {
        defer { nextID += 1 }
        guard let previous else {
            return LogcatEntry(id: nextID, date: "", time: "", pid: 0, tid: 0, level: .error, tag: "adb", message: line)
        }
        return LogcatEntry(
            id: nextID, date: previous.date, time: previous.time, pid: previous.pid, tid: previous.tid,
            level: previous.level, tag: previous.tag, message: line)
    }
}

/// Finds the JSON inside a log message and makes it readable.
enum LogcatJSON {
    struct Found {
        let prefix: String // The text before the JSON, such as ":" or "Socket sent:". Empty when there is none.
        let object: Any
    }

    /// Nil when the message has no JSON in it. A JSON that logcat cut off cannot be read, so it gives nil too.
    static func find(in message: String) -> Found? {
        guard let start = message.firstIndex(where: { $0 == "{" || $0 == "[" }),
            let end = message.lastIndex(where: { $0 == "}" || $0 == "]" }), start < end,
            let object = try? JSONSerialization.jsonObject(with: Data(message[start...end].utf8))
        else {
            return nil
        }
        return Found(prefix: message[..<start].trimmingCharacters(in: .whitespaces), object: object)
    }

    /// The message with its JSON laid out on several lines, or nil when the message has no JSON in it.
    static func pretty(_ message: String) -> String? {
        guard let found = find(in: message),
            let data = try? JSONSerialization.data(withJSONObject: found.object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
            let text = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        // Text such as "Socket sent:" stays on top. A bare ":" says nothing, so it is left out.
        let prefixSaysSomething = found.prefix.contains { $0.isLetter || $0.isNumber }
        return prefixSaysSomething ? "\(found.prefix)\n\(text)" : text
    }
}
