import Foundation
import Testing

@testable import EmuViewer

@Suite struct LogcatParserTests {
    /// `#require` cannot call a mutating function, so the parser is called here first.
    private func parsed(_ parser: inout LogcatParser, _ text: String) throws -> LogcatEntry {
        let entry = parser.parse(text)
        return try #require(entry)
    }

    private let line = "12-18 12:04:31.102  2841  2900 I ActivityManager: Start proc 3120:com.example.shop/u0a182"

    @Test func readsEveryField() throws {
        var parser = LogcatParser()
        let entry = try parsed(&parser, line)
        #expect(entry.date == "12-18")
        #expect(entry.time == "12:04:31.102")
        #expect(entry.pid == 2841)
        #expect(entry.tid == 2900)
        #expect(entry.level == .info)
        #expect(entry.tag == "ActivityManager")
        #expect(entry.message == "Start proc 3120:com.example.shop/u0a182")
    }

    @Test func aMessageCanContainColons() throws {
        var parser = LogcatParser()
        let entry = try parsed(&parser, "12-18 12:04:35.911  3120  3120 E ShopApp: java.net.SocketTimeoutException: timeout")
        #expect(entry.tag == "ShopApp")
        #expect(entry.message == "java.net.SocketTimeoutException: timeout")
    }

    @Test func fatalIsAssert() throws {
        var parser = LogcatParser()
        let entry = try parsed(&parser, "12-18 12:04:35.911  3120  3120 F libc: Fatal signal 11")
        #expect(entry.level == .assert)
    }

    @Test func skipsBufferHeadersAndEmptyLines() {
        var parser = LogcatParser()
        #expect(parser.parse("--------- beginning of main") == nil)
        #expect(parser.parse("") == nil)
    }

    @Test func aLineWithoutTimeBelongsToTheLineBefore() throws {
        var parser = LogcatParser()
        _ = parser.parse("12-18 12:04:35.911  3120  3120 E ShopApp: Cart sync failed")
        let trace = try parsed(&parser, "\tat okhttp3.internal.http2.Http2Stream.waitForIo(Http2Stream.kt:312)")
        #expect(trace.tag == "ShopApp")
        #expect(trace.level == .error)
        #expect(trace.pid == 3120)
        #expect(trace.message.hasPrefix("\tat okhttp3"))
    }

    @Test func aFirstLineWithoutTimeIsAMessageFromAdb() throws {
        var parser = LogcatParser()
        let entry = try parsed(&parser, "adb: device offline")
        #expect(entry.tag == "adb")
        #expect(entry.level == .error)
    }

    @Test func idsGoUp() throws {
        var parser = LogcatParser()
        let first = try parsed(&parser, line)
        let second = try parsed(&parser, line)
        #expect(second.id == first.id + 1)
    }
}

@Suite struct LogcatFilterTests {
    private func entry(level: LogcatLevel = .info, pid: Int = 100, tag: String = "OkHttp", message: String = "GET /cart") -> LogcatEntry {
        LogcatEntry(id: 0, date: "12-18", time: "12:00:00.000", pid: pid, tid: pid, level: level, tag: tag, message: message)
    }

    @Test func levelIsAMinimum() throws {
        var filter = LogcatFilter()
        filter.minLevel = .warn
        let matcher = try filter.makeMatcher()
        #expect(!matcher.matches(entry(level: .info)))
        #expect(matcher.matches(entry(level: .warn)))
        #expect(matcher.matches(entry(level: .error)))
    }

    @Test func textSearchesTagAndMessageIgnoringCaseByDefault() throws {
        var filter = LogcatFilter()
        filter.text = "okhttp"
        let matcher = try filter.makeMatcher()
        #expect(matcher.matches(entry(tag: "OkHttp", message: "x")))
        #expect(matcher.matches(entry(tag: "Other", message: "uses OKHTTP")))
        #expect(!matcher.matches(entry(tag: "Other", message: "x")))
    }

    @Test func caseSensitiveSearch() throws {
        var filter = LogcatFilter()
        filter.text = "okhttp"
        filter.isCaseSensitive = true
        let matcher = try filter.makeMatcher()
        #expect(!matcher.matches(entry(tag: "OkHttp", message: "x")))
        #expect(matcher.matches(entry(tag: "okhttp", message: "x")))
    }

    @Test func regexSearch() throws {
        var filter = LogcatFilter()
        filter.text = "^GET /(cart|shop)$"
        filter.usesRegex = true
        let matcher = try filter.makeMatcher()
        #expect(matcher.matches(entry(message: "GET /cart")))
        #expect(!matcher.matches(entry(message: "POST /cart")))
    }

    @Test func aBrokenRegexThrows() {
        var filter = LogcatFilter()
        filter.text = "("
        filter.usesRegex = true
        #expect(throws: AppError.self) { try filter.makeMatcher() }
    }

    @Test func onlyTheProcessesOfTheChosenApp() throws {
        var filter = LogcatFilter()
        filter.pids = [100, 101]
        let matcher = try filter.makeMatcher()
        #expect(matcher.matches(entry(pid: 101)))
        #expect(!matcher.matches(entry(pid: 999)))
    }

    @Test func noPidsMeansEveryApp() throws {
        let matcher = try LogcatFilter().makeMatcher()
        #expect(matcher.matches(entry(pid: 999)))
    }
}

@MainActor
@Suite struct LogcatSessionTests {
    /// A stand-in for adb: `logcat` prints three lines, `pidof` answers 100, `pm list` lists two apps.
    private func fakeAdb() throws -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: "fake-adb-\(UUID().uuidString)")
        let script = """
            #!/bin/sh
            case "$3" in
              logcat)
                echo "--------- beginning of main"
                echo "12-18 12:00:00.001   100   100 I ShopApp: hello"
                echo "12-18 12:00:00.002   200   200 E Other: broken"
                echo "12-18 12:00:00.003   100   100 W ShopApp: careful"
                ;;
              shell)
                case "$4" in
                  pidof) echo 100 ;;
                  pm) printf 'package:com.b\\npackage:com.a\\n' ;;
                esac
                ;;
            esac
            """
        try script.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    @Test func readsLinesFiltersThemAndFindsApps() async throws {
        let session = LogcatSession(adb: try fakeAdb(), findSerial: { _ in "emulator-5554" })
        session.start(deviceID: "any")
        await waitUntil { session.state == .ended }
        #expect(session.totalCount == 3)
        #expect(session.visible.count == 3)
        #expect(session.packages == ["com.a", "com.b"])

        session.filter.minLevel = .warn
        #expect(session.visible.map(\.entry.tag) == ["Other", "ShopApp"])

        session.filter.minLevel = .verbose
        session.selectedPackage = "com.a"
        await waitUntil { session.filter.pids == [100] }
        #expect(session.visible.map(\.entry.message) == ["hello", "careful"])
        #expect(session.visible.map(\.repeatsTag) == [false, true]) // Same tag as the line above.

        session.clear()
        #expect(session.visible.isEmpty)
        session.stop()
    }

    @Test func waitsWhileTheDeviceHasNoAdbName() async throws {
        let session = LogcatSession(adb: try fakeAdb(), findSerial: { _ in nil })
        session.start(deviceID: "any")
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(session.state == .waitingForDevice)
        session.stop()
    }
}

@Suite struct LogcatJSONTests {
    @Test func laysOutJSONAndKeepsTheTextBeforeIt() throws {
        let text = try #require(LogcatJSON.pretty(#": {"status":1,"data":{"id":"a/b"}}"#))
        #expect(text.hasPrefix("{\n")) // A bare ":" in front is left out.
        #expect(text.contains("\"id\" : \"a/b\""))
    }

    @Test func keepsWordsInFrontOfTheJSON() throws {
        let text = try #require(LogcatJSON.pretty(#"Socket sent: {"lang":"en"}"#))
        #expect(text.hasPrefix("Socket sent:\n{\n"))
    }

    @Test func aMessageWithoutJSONGivesNil() {
        #expect(LogcatJSON.pretty("Legacy socket state: CONNECTED") == nil)
    }

    @Test func aCutOffJSONGivesNil() {
        #expect(LogcatJSON.pretty(#"{"facility_id":"27526ac9-9c70-451d-89d6-"#) == nil)
    }

    @Test func bracketsInPlainTextGiveNil() {
        #expect(LogcatJSON.pretty("took [12 ms] for {job}") == nil)
    }
}
