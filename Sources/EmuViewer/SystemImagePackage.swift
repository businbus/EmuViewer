import CryptoKit
import Foundation

/// One system image as Google's list describes it, and what is needed to install it without sdkmanager:
/// where to download it, how to check it, the license it needs, and the `package.xml` that Android Studio
/// and sdkmanager look for in the image's folder.
struct SystemImagePackage: Equatable {
    let path: String // For example "system-images;android-37.0;default;arm64-v8a".
    let zipURL: URL
    let sha1: String
    let sizeBytes: Int
    let licenseID: String
    let licenseText: String
    /// The `package.xml` to write next to the unpacked image.
    let packageXML: String

    /// The folder below the SDK folder, for example "system-images/android-37.0/default/arm64-v8a".
    var relativeFolder: String {
        path.replacing(";", with: "/")
    }

    /// The address of the list that holds this image: "default" images and Google Play ones are in two lists.
    static func listAddress(for path: String) -> String? {
        let parts = path.split(separator: ";").map(String.init)
        guard parts.count == 4, parts[0] == "system-images" else {
            return nil
        }
        switch parts[2] {
        case "default":
            return RepositoryCatalog.baseURL + "sys-img/android/sys-img2-3.xml"
        case "google_apis_playstore":
            return RepositoryCatalog.baseURL + "sys-img/google_apis_playstore/sys-img2-3.xml"
        default:
            return nil
        }
    }

    /// Reads the package out of the text of Google's list. Returns nil if the list has no such package.
    static func parse(path: String, listText: String, listAddress: String) -> SystemImagePackage? {
        guard let block = element("remotePackage", startingWith: "path=\"\(path)\"", in: listText),
              let licenseRef = attribute("ref", ofTag: "uses-license", in: block),
              let license = licenseElement(id: licenseRef, in: listText),
              let sha1 = text(of: "checksum", in: block),
              let sizeText = text(of: "size", in: block), let size = Int(sizeText),
              let fileName = text(of: "url", in: block),
              let zipURL = URL(string: listAddress)?.deletingLastPathComponent().appending(path: fileName) else {
            return nil
        }
        let namespace = rootNamespace(prefix: "sys-img", in: listText) ?? ""
        return SystemImagePackage(
            path: path, zipURL: zipURL, sha1: sha1, sizeBytes: size, licenseID: licenseRef,
            licenseText: unescaped(license.text),
            packageXML: localPackageXML(path: path, remoteBlock: block, license: license.element, sysImgNamespace: namespace))
    }

    // MARK: package.xml

    private static func localPackageXML(path: String, remoteBlock: String, license: String, sysImgNamespace: String) -> String {
        var inner = remoteBlock
        for removed in [("<channelRef", "/>"), ("<archives>", "</archives>")] {
            inner = removing(from: removed.0, to: removed.1, in: inner)
        }
        // What is left is the type-details, revision, display name, license reference and dependencies.
        let body = inner
            .replacing("<remotePackage path=\"\(path)\">", with: "<localPackage path=\"\(path)\" obsolete=\"false\">")
            .replacing("</remotePackage>", with: "</localPackage>")
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <ns2:repository xmlns:ns2="http://schemas.android.com/repository/android/common/02" \
        xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:sys-img="\(sysImgNamespace)">
        \(license)
        \(body)
        </ns2:repository>
        """
    }

    // MARK: Licenses

    /// What is written into `licenses/<id>`: the hash of the text the user accepted.
    /// This is our own hash. sdkmanager and Android Studio keep theirs in the same file and do not know this one.
    static func licenseHash(_ text: String) -> String {
        let normalized = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Insecure.SHA1.hash(data: Data(normalized.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func isLicenseAccepted(in sdk: AndroidSDK) -> Bool {
        let file = sdk.folder.appending(path: "licenses/\(licenseID)")
        guard let content = try? String(contentsOf: file, encoding: .utf8) else {
            return false
        }
        return content.split(whereSeparator: \.isNewline).contains { $0.trimmingCharacters(in: .whitespaces) == Self.licenseHash(licenseText) }
    }

    /// Only for a license that the user has just accepted in the window.
    func recordLicenseAccepted(in sdk: AndroidSDK) throws {
        let folder = sdk.folder.appending(path: "licenses")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: licenseID)
        let existing = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let separator = existing.isEmpty || existing.hasSuffix("\n") ? "" : "\n"
        try (existing + separator + Self.licenseHash(licenseText) + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    // MARK: A small reader for the parts of the list that are needed

    /// The text from the tag that starts with `opening` up to its closing tag, including both.
    private static func element(_ name: String, startingWith attributeText: String, in text: String) -> String? {
        guard let start = text.range(of: "<\(name) \(attributeText)"), let end = text.range(of: "</\(name)>", range: start.upperBound..<text.endIndex) else {
            return nil
        }
        return String(text[start.lowerBound..<end.upperBound])
    }

    private static func text(of tag: String, in block: String) -> String? {
        // The opening tag may carry attributes, as in <checksum type="sha1">.
        guard let opening = block.range(of: "<\(tag)"), let openingEnd = block.range(of: ">", range: opening.upperBound..<block.endIndex),
              let end = block.range(of: "</\(tag)>", range: openingEnd.upperBound..<block.endIndex) else {
            return nil
        }
        return String(block[openingEnd.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func attribute(_ name: String, ofTag tag: String, in block: String) -> String? {
        guard let tagStart = block.range(of: "<\(tag) "), let valueStart = block.range(of: "\(name)=\"", range: tagStart.upperBound..<block.endIndex),
              let valueEnd = block.range(of: "\"", range: valueStart.upperBound..<block.endIndex) else {
            return nil
        }
        return String(block[valueStart.upperBound..<valueEnd.lowerBound])
    }

    private static func licenseElement(id: String, in text: String) -> (element: String, text: String)? {
        guard let start = text.range(of: "<license id=\"\(id)\""), let end = text.range(of: "</license>", range: start.upperBound..<text.endIndex),
              let openingEnd = text.range(of: ">", range: start.upperBound..<end.lowerBound) else {
            return nil
        }
        return (String(text[start.lowerBound..<end.upperBound]), String(text[openingEnd.upperBound..<end.lowerBound]))
    }

    private static func rootNamespace(prefix: String, in text: String) -> String? {
        guard let start = text.range(of: "xmlns:\(prefix)=\""), let end = text.range(of: "\"", range: start.upperBound..<text.endIndex) else {
            return nil
        }
        return String(text[start.upperBound..<end.lowerBound])
    }

    private static func removing(from opening: String, to closing: String, in text: String) -> String {
        guard let start = text.range(of: opening), let end = text.range(of: closing, range: start.upperBound..<text.endIndex) else {
            return text
        }
        var result = text
        result.removeSubrange(start.lowerBound..<end.upperBound)
        return result
    }

    private static func unescaped(_ text: String) -> String {
        text.replacing("&lt;", with: "<").replacing("&gt;", with: ">").replacing("&quot;", with: "\"")
            .replacing("&apos;", with: "'").replacing("&amp;", with: "&")
    }
}
