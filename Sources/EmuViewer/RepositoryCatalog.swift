import Foundation

/// One file of a package that Google offers for download.
struct RemoteArchive: Equatable {
    let size: Int
    let sha1: String
    let fileName: String
    let hostOS: String?
    let hostArch: String?
}

/// A package in Google's list: a tool or a system image.
struct RemotePackage: Equatable {
    let path: String // For example "platform-tools" or "system-images;android-35;default;arm64-v8a".
    let channel: Int // 0 is stable.
    let archives: [RemoteArchive]
}

/// Google's own list of what can be installed, with the real download sizes.
struct RepositoryCatalog {
    static let baseURL = "https://dl.google.com/android/repository/"
    static let lists = ["repository2-3.xml", "sys-img/android/sys-img2-3.xml", "sys-img/google_apis_playstore/sys-img2-3.xml"]
    private static let timeout: TimeInterval = 60

    #if arch(arm64)
    static let hostArch = "aarch64"
    static let imageABI = "arm64-v8a"
    #else
    static let hostArch = "x64"
    static let imageABI = "x86_64"
    #endif

    let packages: [RemotePackage]

    // MARK: Loading

    static func load() async throws -> RepositoryCatalog {
        var packages: [RemotePackage] = []
        for list in lists {
            packages += try parse(try await download(list))
        }
        return RepositoryCatalog(packages: packages)
    }

    private static func download(_ list: String) async throws -> Data {
        guard let url = URL(string: baseURL + list) else {
            throw AppError("ที่อยู่รายการของ Google ไม่ถูกต้อง: \(list)")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
            throw AppError("Google ไม่ส่งรายการ \(list) มาให้")
        }
        return data
    }

    // MARK: Parsing

    static func parse(_ data: Data) throws -> [RemotePackage] {
        let reader = RepositoryReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else {
            throw AppError("อ่านรายการของ Google ไม่ได้: \(parser.parserError?.localizedDescription ?? "รูปแบบไม่ถูกต้อง")")
        }
        return reader.packages
    }

    // MARK: Looking up

    /// The stable version of a package. Google lists a few tools once for each release channel.
    func package(path: String) -> RemotePackage? {
        packages.filter { $0.path == path }.min { $0.channel < $1.channel }
    }

    /// The download for this Mac. Tools are listed for several systems, system images only once.
    func archive(of package: RemotePackage) -> RemoteArchive? {
        let usable = package.archives.filter { $0.hostOS == nil || $0.hostOS == "macosx" }
        return usable.first { $0.hostArch == Self.hostArch } ?? usable.first { $0.hostArch == nil }
    }

    func size(of tool: SDKTool) -> Int? {
        package(path: tool.packagePath).flatMap(archive(of:))?.size
    }

    /// The Androids that can be installed: with Google Play, or without any Google services.
    func androidChoices(googlePlay: Bool) -> [AndroidChoice] {
        let tag = googlePlay ? "google_apis_playstore" : "default"
        let pattern = "^system-images;android-(\\d+)(\\.\\d+)?;\(tag);\(Self.imageABI)$"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [] // The pattern above is fixed, so this cannot happen.
        }
        var choices: [Int: AndroidChoice] = [:]
        for package in packages where package.channel == 0 {
            let range = NSRange(package.path.startIndex..., in: package.path)
            guard let match = regex.firstMatch(in: package.path, range: range),
                  let apiRange = Range(match.range(at: 1), in: package.path),
                  let api = Int(package.path[apiRange]),
                  let archive = archive(of: package) else {
                continue // Not a plain release: a preview, an extension or another kind of image.
            }
            choices[api] = AndroidChoice(packagePath: package.path, api: api, sizeBytes: archive.size)
        }
        return choices.values.sorted { $0.api > $1.api }
    }
}

/// One Android version that can be installed.
struct AndroidChoice: Identifiable, Hashable {
    let packagePath: String
    let api: Int
    let sizeBytes: Int

    var id: String { packagePath }

    /// The same image as the folder inside system-images, which is how an installed one is recognised.
    var imageID: String {
        packagePath.replacing("system-images;", with: "").replacing(";", with: "/")
    }

    var name: String {
        AndroidRelease.shortName(api: api)
    }
}

extension Int {
    /// Download sizes as Google and the Mac count them, in millions of bytes: 769099654 is "769 MB".
    var megabytesText: String {
        "\((Double(self) / 1_000_000).rounded().formatted(.number.precision(.fractionLength(0)))) MB"
    }
}

/// Reads Google's XML, which has one `remotePackage` for each tool or image.
private final class RepositoryReader: NSObject, XMLParserDelegate {
    private(set) var packages: [RemotePackage] = []

    private var elements: [String] = []
    private var text = ""

    private var path = ""
    private var isObsolete = false
    private var channel = 0
    private var archives: [RemoteArchive] = []
    private var isInPackage = false

    private var isInArchive = false
    private var isInComplete = false
    private var size = 0
    private var sha1 = ""
    private var fileName = ""
    private var hostOS: String?
    private var hostArch: String?

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String]
    ) {
        elements.append(name)
        text = ""
        switch name {
        case "remotePackage":
            path = attributes["path"] ?? ""
            isObsolete = attributes["obsolete"] == "true"
            channel = 0
            archives = []
            isInPackage = true
        case "channelRef" where isInPackage:
            channel = Int((attributes["ref"] ?? "").replacing("channel-", with: "")) ?? 0
        case "archive":
            isInArchive = true
            size = 0
            sha1 = ""
            fileName = ""
            hostOS = nil
            hostArch = nil
        case "complete":
            isInComplete = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "size" where isInComplete:
            size = Int(value) ?? 0
        case "checksum" where isInComplete:
            sha1 = value
        case "url" where isInComplete:
            fileName = value
        case "host-os" where isInArchive:
            hostOS = value
        case "host-arch" where isInArchive:
            hostArch = value
        case "complete":
            isInComplete = false
        case "archive":
            archives.append(RemoteArchive(size: size, sha1: sha1, fileName: fileName, hostOS: hostOS, hostArch: hostArch))
            isInArchive = false
        case "remotePackage":
            if !isObsolete {
                packages.append(RemotePackage(path: path, channel: channel, archives: archives))
            }
            isInPackage = false
        default:
            break
        }
        elements.removeLast()
        text = ""
    }
}
