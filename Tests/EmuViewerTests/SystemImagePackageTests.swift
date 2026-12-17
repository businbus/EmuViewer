import Foundation
import Testing
@testable import EmuViewer

@MainActor
@Suite struct SystemImagePackageTests {
    private static let path = "system-images;android-37.0;default;arm64-v8a"
    private static let address = "https://dl.google.com/android/repository/sys-img/android/sys-img2-3.xml"

    private static let list = """
    <?xml version='1.0' encoding='utf-8'?>
    <sys-img:sdk-sys-img xmlns:sys-img="http://schemas.android.com/sdk/android/repo/sys-img2/03" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <license id="android-sdk-license" type="text">Terms and Conditions
    This is the "License" &amp; more.

    January 16, 2019</license>
      <channel id="channel-0">stable</channel>
      <remotePackage path="system-images;android-36;default;arm64-v8a">
        <revision><major>1</major></revision>
        <uses-license ref="android-sdk-license"/>
        <archives><archive><complete><size>1</size><checksum type="sha1">aaaa</checksum><url>other.zip</url></complete></archive></archives>
      </remotePackage>
      <remotePackage path="system-images;android-37.0;default;arm64-v8a">
        <type-details xsi:type="sys-img:sysImgDetailsType">
          <api-level>37.0</api-level>
          <abi>arm64-v8a</abi>
        </type-details>
        <revision>
          <major>6</major>
        </revision>
        <display-name>ARM 64 v8a System Image</display-name>
        <uses-license ref="android-sdk-license"/>
        <channelRef ref="channel-0"/>
        <archives>
          <archive>
            <complete>
              <size>865756849</size>
              <checksum type="sha1">f94cb780748169b5944b7c2e5c0693e5077ec8c4</checksum>
              <url>arm64-v8a-37.0_r06.zip</url>
            </complete>
          </archive>
        </archives>
      </remotePackage>
    </sys-img:sdk-sys-img>
    """

    private func package() throws -> SystemImagePackage {
        try #require(SystemImagePackage.parse(path: Self.path, listText: Self.list, listAddress: Self.address))
    }

    @Test func readsTheRightPackageFromTheList() throws {
        let package = try package()
        #expect(package.sha1 == "f94cb780748169b5944b7c2e5c0693e5077ec8c4")
        #expect(package.sizeBytes == 865_756_849)
        #expect(package.zipURL.absoluteString == "https://dl.google.com/android/repository/sys-img/android/arm64-v8a-37.0_r06.zip")
        #expect(package.relativeFolder == "system-images/android-37.0/default/arm64-v8a")
        #expect(package.licenseText.contains("\"License\" & more."))
    }

    @Test func aPackageThatIsNotInTheListIsNotInvented() {
        let missing = SystemImagePackage.parse(path: "system-images;android-99;default;arm64-v8a", listText: Self.list, listAddress: Self.address)
        #expect(missing == nil)
    }

    @Test func packageXMLIsALocalPackageWithoutTheDownloadParts() throws {
        let xml = try package().packageXML
        #expect(xml.contains("<localPackage path=\"\(Self.path)\" obsolete=\"false\">"))
        #expect(xml.contains("<uses-license ref=\"android-sdk-license\"/>"))
        #expect(xml.contains("<license id=\"android-sdk-license\""))
        #expect(xml.contains("<display-name>ARM 64 v8a System Image</display-name>"))
        #expect(!xml.contains("channelRef"))
        #expect(!xml.contains("<archives>"))
        #expect(!xml.contains("remotePackage"))
        #expect((try? XMLDocument(xmlString: xml)) != nil, "package.xml must be well formed")
    }

    @Test func aLicenseIsAcceptedOnlyAfterTheUserAcceptedIt() throws {
        let sdk = try TemporarySDK()
        let package = try package()
        #expect(!package.isLicenseAccepted(in: sdk.value))
        try package.recordLicenseAccepted(in: sdk.value)
        #expect(package.isLicenseAccepted(in: sdk.value))
    }

    @Test func recordingAcceptanceKeepsTheHashesThatAreAlreadyThere() throws {
        let sdk = try TemporarySDK()
        let file = sdk.folder.appending(path: "licenses/android-sdk-license")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "24333f8a63b6825ea9c5514f83c2829b004d1fee".write(to: file, atomically: true, encoding: .utf8) // No newline at the end.

        try package().recordLicenseAccepted(in: sdk.value)

        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines.first == "24333f8a63b6825ea9c5514f83c2829b004d1fee")
    }

    @Test func theImageIsPlacedWhereSdkmanagerPutsItWithItsPackageXML() throws {
        let sdk = try TemporarySDK()
        let unpacked = sdk.folder.appending(path: "unpacked")
        try FileManager.default.createDirectory(at: unpacked.appending(path: "arm64-v8a"), withIntermediateDirectories: true)
        try "x".write(to: unpacked.appending(path: "arm64-v8a/system.img"), atomically: true, encoding: .utf8)

        try AndroidInstaller.placeImage(from: unpacked, package: package(), into: sdk.value)

        let image = sdk.folder.appending(path: "system-images/android-37.0/default/arm64-v8a")
        #expect(FileManager.default.fileExists(atPath: image.appending(path: "system.img").path))
        #expect(FileManager.default.fileExists(atPath: image.appending(path: "package.xml").path))
    }
}
