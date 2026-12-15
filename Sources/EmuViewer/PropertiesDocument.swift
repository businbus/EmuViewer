import Foundation

/// A `key = value` settings file that is changed one key at a time. Every other line stays as it was,
/// including comments, the order and keys that this app does not know, because Android Studio and the
/// emulator write the same file.
struct PropertiesDocument {
    private var lines: [String]

    init(text: String) {
        lines = text.components(separatedBy: "\n")
        if lines.last == "" {
            lines.removeLast() // The newline at the end of the file is added back by `text`.
        }
    }

    var text: String {
        lines.joined(separator: "\n") + "\n"
    }

    func value(for key: String) -> String? {
        guard let index = indexOfLine(for: key) else {
            return nil
        }
        return valueOfLine(lines[index])
    }

    /// Replaces the value of the key, or adds the key at the end if the file does not have it.
    mutating func set(_ key: String, to value: String) {
        let newLine = "\(key) = \(value)"
        guard let index = indexOfLine(for: key) else {
            lines.append(newLine)
            return
        }
        lines[index] = newLine
    }

    private func indexOfLine(for key: String) -> Int? {
        lines.firstIndex { line in
            guard !line.hasPrefix("#"), let separator = line.firstIndex(of: "=") else {
                return false // A comment, a blank line or a line without a value.
            }
            return line[..<separator].trimmingCharacters(in: .whitespaces) == key
        }
    }

    private func valueOfLine(_ line: String) -> String? {
        guard let separator = line.firstIndex(of: "=") else {
            return nil
        }
        return line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
    }
}
