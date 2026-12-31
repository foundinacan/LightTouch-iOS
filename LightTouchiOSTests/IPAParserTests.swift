import XCTest
@testable import LightTouchiOS

final class IPAParserTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("IPAParserTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    // MARK: - 32-bit Compatibility Checks

    func testCheckCompatibility_32BitIOSVersions() {
        for version in ["2.0", "3.1.3", "4.3", "5.1.1", "6.1.6", "7.0", "7.1.2"] {
            let (compatible, note) = IPAParser.checkCompatibility(minOS: version)
            XCTAssertTrue(compatible, "Expected \(version) to be compatible")
            XCTAssertEqual(note, "Compatible (32-bit iOS \(version))")
        }
    }

    func testCheckCompatibility_iPhoneOS1x() {
        for version in ["1.0", "1.1.4"] {
            let (compatible, note) = IPAParser.checkCompatibility(minOS: version)
            XCTAssertTrue(compatible, "Expected \(version) to be compatible")
            XCTAssertEqual(note, "Compatible (iPhone OS \(version))")
        }
    }

    func testCheckCompatibility_64BitAndUnsupportedVersions() {
        for version in ["8.0", "9.3.5", "12.0", "17.4"] {
            let (compatible, note) = IPAParser.checkCompatibility(minOS: version)
            XCTAssertFalse(compatible, "Expected \(version) to be incompatible")
            XCTAssertEqual(note, "Requires iOS \(version) (64-bit / unsupported)")
        }
    }

    func testCheckCompatibility_InvalidOrEmptyMinOS() {
        for version in ["", "Unknown", "abc.def"] {
            let (compatible, note) = IPAParser.checkCompatibility(minOS: version)
            XCTAssertFalse(compatible)
            XCTAssertEqual(note, "Unknown MinimumOSVersion")
        }
    }

    // MARK: - MinimumOSVersion & Info.plist Parsing

    func testParse_ValidIPAWith32BitMinOS() throws {
        let plist: [String: Any] = [
            "CFBundleDisplayName": "RetroGame",
            "CFBundleIdentifier": "com.example.retrogame",
            "CFBundleShortVersionString": "1.2.3",
            "MinimumOSVersion": "4.2",
            "CFBundleIconFile": "Icon.png"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let zipData = makeStoredZip(entryName: "Payload/RetroGame.app/Info.plist", payload: plistData)

        let ipaURL = tempDir.appendingPathComponent("RetroGame.ipa")
        try zipData.write(to: ipaURL)

        let metadata = IPAParser.parse(url: ipaURL)
        XCTAssertEqual(metadata.fileName, "RetroGame.ipa")
        XCTAssertEqual(metadata.appName, "RetroGame")
        XCTAssertEqual(metadata.bundleID, "com.example.retrogame")
        XCTAssertEqual(metadata.version, "1.2.3")
        XCTAssertEqual(metadata.minimumOSVersion, "4.2")
        XCTAssertTrue(metadata.isCompatible)
        XCTAssertEqual(metadata.compatibilityNote, "Compatible (32-bit iOS 4.2)")
        XCTAssertEqual(metadata.iconName, "Icon.png")
        XCTAssertEqual(metadata.fileSizeBytes, Int64(zipData.count))
    }

    func testParse_MissingMinimumOSVersionDefaultsTo3_0() throws {
        let plist: [String: Any] = [
            "CFBundleName": "LegacyApp",
            "CFBundleIdentifier": "com.example.legacy",
            "CFBundleVersion": "10"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let zipData = makeStoredZip(entryName: "Payload/LegacyApp.app/Info.plist", payload: plistData)

        let ipaURL = tempDir.appendingPathComponent("LegacyApp.ipa")
        try zipData.write(to: ipaURL)

        let metadata = IPAParser.parse(url: ipaURL)
        XCTAssertEqual(metadata.appName, "LegacyApp")
        XCTAssertEqual(metadata.version, "10")
        XCTAssertEqual(metadata.minimumOSVersion, "3.0")
        XCTAssertTrue(metadata.isCompatible)
    }

    func testParse_IncompatibleMinimumOSVersion() throws {
        let plist: [String: Any] = [
            "CFBundleDisplayName": "ModernApp",
            "CFBundleIdentifier": "com.example.modern",
            "CFBundleShortVersionString": "5.0",
            "MinimumOSVersion": "15.0"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let zipData = makeStoredZip(entryName: "Payload/ModernApp.app/Info.plist", payload: plistData)

        let ipaURL = tempDir.appendingPathComponent("ModernApp.ipa")
        try zipData.write(to: ipaURL)

        let metadata = IPAParser.parse(url: ipaURL)
        XCTAssertEqual(metadata.minimumOSVersion, "15.0")
        XCTAssertFalse(metadata.isCompatible)
        XCTAssertEqual(metadata.compatibilityNote, "Requires iOS 15.0 (64-bit / unsupported)")
    }

    // MARK: - Malformed & Empty Data Handling

    func testParse_MissingFileReturnsFallbackMetadata() {
        let missingURL = tempDir.appendingPathComponent("DoesNotExist.ipa")
        let metadata = IPAParser.parse(url: missingURL)

        XCTAssertEqual(metadata.fileName, "DoesNotExist.ipa")
        XCTAssertEqual(metadata.appName, "DoesNotExist")
        XCTAssertEqual(metadata.bundleID, "unknown.bundle.id")
        XCTAssertEqual(metadata.minimumOSVersion, "Unknown")
        XCTAssertFalse(metadata.isCompatible)
        XCTAssertEqual(metadata.compatibilityNote, "Could not read Payload/*.app/Info.plist")
        XCTAssertEqual(metadata.fileSizeBytes, 0)
    }

    func testParse_EmptyFileReturnsFallbackMetadata() throws {
        let emptyURL = tempDir.appendingPathComponent("Empty.ipa")
        try Data().write(to: emptyURL)

        let metadata = IPAParser.parse(url: emptyURL)
        XCTAssertEqual(metadata.appName, "Empty")
        XCTAssertEqual(metadata.minimumOSVersion, "Unknown")
        XCTAssertFalse(metadata.isCompatible)
        XCTAssertEqual(metadata.fileSizeBytes, 0)
    }

    func testParse_CorruptNonZipDataReturnsFallbackMetadata() throws {
        let corruptURL = tempDir.appendingPathComponent("Corrupt.ipa")
        let corruptData = Data("not a valid zip archive at all".utf8)
        try corruptData.write(to: corruptURL)

        let metadata = IPAParser.parse(url: corruptURL)
        XCTAssertFalse(metadata.isCompatible)
        XCTAssertEqual(metadata.minimumOSVersion, "Unknown")
        XCTAssertEqual(metadata.compatibilityNote, "Could not read Payload/*.app/Info.plist")
        XCTAssertEqual(metadata.fileSizeBytes, Int64(corruptData.count))
    }

    func testParse_ZipWithoutInfoPlistReturnsFallbackMetadata() throws {
        let zipData = makeStoredZip(entryName: "Payload/NoPlist.app/README.txt", payload: Data("hello".utf8))
        let ipaURL = tempDir.appendingPathComponent("NoPlist.ipa")
        try zipData.write(to: ipaURL)

        let metadata = IPAParser.parse(url: ipaURL)
        XCTAssertFalse(metadata.isCompatible)
        XCTAssertEqual(metadata.minimumOSVersion, "Unknown")
        XCTAssertEqual(metadata.compatibilityNote, "Could not read Payload/*.app/Info.plist")
    }

    // MARK: - Helpers

    /// Builds a minimal uncompressed (method 0) ZIP archive with a single entry,
    /// including a Local File Header, Central Directory Header, and EOCD record.
    private func makeStoredZip(entryName: String, payload: Data) -> Data {
        let nameData = Data(entryName.utf8)
        var data = Data()

        // Local File Header (30 bytes + name)
        let localHeaderOffset: UInt32 = 0
        data.appendUInt32LE(0x0403_4B50)
        data.appendUInt16LE(20) // version needed
        data.appendUInt16LE(0)  // flags
        data.appendUInt16LE(0)  // compression method: stored
        data.appendUInt16LE(0)  // mod time
        data.appendUInt16LE(0)  // mod date
        data.appendUInt32LE(0)  // crc32 (unused by IPAParser)
        data.appendUInt32LE(UInt32(payload.count))
        data.appendUInt32LE(UInt32(payload.count))
        data.appendUInt16LE(UInt16(nameData.count))
        data.appendUInt16LE(0)  // extra len
        data.append(nameData)
        data.append(payload)

        // Central Directory Header (46 bytes + name)
        let cdOffset = UInt32(data.count)
        data.appendUInt32LE(0x0201_4B50)
        data.appendUInt16LE(20) // version made by
        data.appendUInt16LE(20) // version needed
        data.appendUInt16LE(0)  // flags
        data.appendUInt16LE(0)  // compression method: stored
        data.appendUInt16LE(0)  // mod time
        data.appendUInt16LE(0)  // mod date
        data.appendUInt32LE(0)  // crc32
        data.appendUInt32LE(UInt32(payload.count))
        data.appendUInt32LE(UInt32(payload.count))
        data.appendUInt16LE(UInt16(nameData.count))
        data.appendUInt16LE(0)  // extra len
        data.appendUInt16LE(0)  // comment len
        data.appendUInt16LE(0)  // disk number
        data.appendUInt16LE(0)  // internal attrs
        data.appendUInt32LE(0)  // external attrs
        data.appendUInt32LE(localHeaderOffset)
        data.append(nameData)

        let cdSize = UInt32(data.count) - cdOffset

        // End of Central Directory (22 bytes)
        data.appendUInt32LE(0x0605_4B50)
        data.appendUInt16LE(0)  // disk number
        data.appendUInt16LE(0)  // cd start disk
        data.appendUInt16LE(1)  // entries on disk
        data.appendUInt16LE(1)  // total entries
        data.appendUInt32LE(cdSize)
        data.appendUInt32LE(cdOffset)
        data.appendUInt16LE(0)  // comment len

        return data
    }
}

private extension Data {
    mutating func appendUInt16LE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
