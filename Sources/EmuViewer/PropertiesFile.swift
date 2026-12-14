import Foundation

/// The `key = value` files that Android uses for its settings.
struct PropertiesFile {
    private let values: [String: String]

    init(_ file: URL) throws {
        self.init(text: try String(contentsOf: file, encoding: .utf8))
    }

    init(text: String) {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, !line.hasPrefix("#") else {
                continue // Blank line, comment or a key without a value.
            }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            values[key] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        self.values = values
    }

    subscript(key: String) -> String? {
        values[key]
    }
}
