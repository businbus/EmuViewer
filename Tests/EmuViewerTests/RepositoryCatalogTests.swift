import Foundation
import Testing
@testable import EmuViewer

struct RepositoryCatalogTests {
    private static let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <sdk:sdk-repository xmlns:sdk="http://schemas.android.com/sdk/android/repo/repository2/03">
      <remotePackage path="platform-tools">
        <revision><major>37</major></revision>
        <channelRef ref="channel-2"/>
        <archives>
          <archive><complete><size>1</size><checksum type="sha1">aa</checksum><url>dev-darwin.zip</url></complete><host-os>macosx</host-os></archive>
        </archives>
      </remotePackage>
      <remotePackage path="platform-tools">
        <revision><major>36</major></revision>
        <channelRef ref="channel-0"/>
        <archives>
          <archive><complete><size>16602139</size><checksum type="sha1">bb</checksum><url>stable-linux.zip</url></complete><host-os>linux</host-os></archive>
          <archive><complete><size>16602139</size><checksum type="sha1">cc</checksum><url>stable-darwin.zip</url></complete><host-os>macosx</host-os></archive>
        </archives>
      </remotePackage>
      <remotePackage path="cmdline-tools;latest">
        <channelRef ref="channel-0"/>
        <archives>
          <archive><complete><size>10</size><checksum type="sha1">d1</checksum><url>intel.zip</url></complete><host-os>macosx</host-os><host-arch>x64</host-arch></archive>
          <archive><complete><size>148818148</size><checksum type="sha1">d2</checksum><url>arm.zip</url></complete><host-os>macosx</host-os><host-arch>aarch64</host-arch></archive>
        </archives>
      </remotePackage>
      <remotePackage obsolete="true" path="platform-tools-old">
        <channelRef ref="channel-0"/>
      </remotePackage>
      <remotePackage path="system-images;android-35;default;arm64-v8a">
        <type-details><api-level>35</api-level><tag><id>default</id></tag><abi>arm64-v8a</abi></type-details>
        <channelRef ref="channel-0"/>
        <archives><archive><complete><size>769099654</size><checksum type="sha1">e1</checksum><url>img35.zip</url></complete></archive></archives>
      </remotePackage>
      <remotePackage path="system-images;android-37.0;default;arm64-v8a">
        <channelRef ref="channel-0"/>
        <archives><archive><complete><size>825000000</size><checksum type="sha1">e2</checksum><url>img37.zip</url></complete></archive></archives>
      </remotePackage>
      <remotePackage path="system-images;android-35-ext14;default;arm64-v8a">
        <channelRef ref="channel-0"/>
        <archives><archive><complete><size>1</size><checksum type="sha1">e3</checksum><url>ext.zip</url></complete></archive></archives>
      </remotePackage>
      <remotePackage path="system-images;android-35;google_apis_playstore;arm64-v8a">
        <channelRef ref="channel-0"/>
        <archives><archive><complete><size>1706000000</size><checksum type="sha1">e4</checksum><url>play35.zip</url></complete></archive></archives>
      </remotePackage>
      <remotePackage path="system-images;android-35;default;x86_64">
        <channelRef ref="channel-0"/>
        <archives><archive><complete><size>5</size><checksum type="sha1">e5</checksum><url>x86.zip</url></complete></archive></archives>
      </remotePackage>
    </sdk:sdk-repository>
    """

    private func catalog() throws -> RepositoryCatalog {
        RepositoryCatalog(packages: try RepositoryCatalog.parse(Data(Self.xml.utf8)))
    }

    @Test func obsoletePackagesAreLeftOut() throws {
        #expect(try catalog().package(path: "platform-tools-old") == nil)
    }

    @Test func theStableChannelIsPreferred() throws {
        let package = try #require(try catalog().package(path: "platform-tools"))
        #expect(package.channel == 0)
    }

    @Test func theDownloadForThisMacIsChosen() throws {
        let catalog = try catalog()
        let tools = try #require(catalog.package(path: "platform-tools"))
        #expect(catalog.archive(of: tools)?.fileName == "stable-darwin.zip")
        #expect(catalog.size(of: .platformTools) == 16_602_139)
        #if arch(arm64)
        #expect(catalog.archive(of: try #require(catalog.package(path: "cmdline-tools;latest")))?.fileName == "arm.zip")
        #endif
    }

    @Test func androidsWithoutGooglePlayAreTheDefaultImagesOfThisMacsCPU() throws {
        let choices = try catalog().androidChoices(googlePlay: false)

        #expect(choices.map(\.api) == [37, 35]) // No extension image, and no image for another CPU.
        #expect(choices.last?.imageID == "android-35/default/\(RepositoryCatalog.imageABI)")
        #expect(choices.last?.sizeBytes == 769_099_654)
    }

    @Test func androidsWithGooglePlayAreTheirOwnList() throws {
        #expect(try catalog().androidChoices(googlePlay: true).map(\.api) == [35])
    }

    @Test func sizesAreShownLikeGoogleCountsThem() {
        #expect(769_099_654.megabytesText == "769 MB")
        #expect(148_818_148.megabytesText == "149 MB")
    }

    @Test func brokenXMLIsAnError() {
        #expect(throws: AppError.self) { try RepositoryCatalog.parse(Data("<remotePackage".utf8)) }
    }
}
