import Foundation
import Compression

struct IPAMetadata: Identifiable, Codable, Hashable {
    let id: UUID
    let fileName: String
    let filePath: String
    let appName: String
    let bundleID: String
    let version: String
    let minimumOSVersion: String
    let isCompatible: Bool
    let compatibilityNote: String
    let fileSizeBytes: Int64
    let importedAt: Date
    let iconName: String?

    init(
        id: UUID,
        fileName: String,
        filePath: String,
        appName: String,
        bundleID: String,
        version: String,
        minimumOSVersion: String,
        isCompatible: Bool,
        compatibilityNote: String,
        fileSizeBytes: Int64,
        importedAt: Date,
        iconName: String? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.filePath = urlPathOrString(filePath)
        self.appName = appName
        self.bundleID = bundleID
        self.version = version
        self.minimumOSVersion = minimumOSVersion
        self.isCompatible = isCompatible
        self.compatibilityNote = compatibilityNote
        self.fileSizeBytes = fileSizeBytes
        self.importedAt = importedAt
        self.iconName = iconName
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}

private func urlPathOrString(_ value: String) -> String { value }

enum IPAParser {
    static func parse(url: URL) -> IPAMetadata {
        let fileName = url.lastPathComponent
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? Int64) ?? 0

        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let plistData = extractInfoPlist(from: data),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            return IPAMetadata(
                id: UUID(),
                fileName: fileName,
                filePath: url.path,
                appName: url.deletingPathExtension().lastPathComponent,
                bundleID: "unknown.bundle.id",
                version: "1.0",
                minimumOSVersion: "Unknown",
                isCompatible: false,
                compatibilityNote: "Could not read Payload/*.app/Info.plist",
                fileSizeBytes: size,
                importedAt: Date(),
                iconName: nil
            )
        }

        let appName = nonEmptyString(plist["CFBundleDisplayName"])
            ?? nonEmptyString(plist["CFBundleName"])
            ?? url.deletingPathExtension().lastPathComponent
        let bundleID = nonEmptyString(plist["CFBundleIdentifier"]) ?? "unknown.bundle.id"
        let version = nonEmptyString(plist["CFBundleShortVersionString"])
            ?? nonEmptyString(plist["CFBundleVersion"])
            ?? "1.0"
        let minOS = nonEmptyString(plist["MinimumOSVersion"]) ?? "3.0"
        let iconName = extractIconName(from: plist)

        let (compatible, note) = checkCompatibility(minOS: minOS)

        return IPAMetadata(
            id: UUID(),
            fileName: fileName,
            filePath: url.path,
            appName: appName,
            bundleID: bundleID,
            version: version,
            minimumOSVersion: minOS,
            isCompatible: compatible,
            compatibilityNote: note,
            fileSizeBytes: size,
            importedAt: Date(),
            iconName: iconName
        )
    }

    static func checkCompatibility(minOS: String) -> (Bool, String) {
        let parts = minOS.split(separator: ".").compactMap { Int($0) }
        guard let major = parts.first else {
            return (false, "Unknown MinimumOSVersion")
        }
        if major >= 2 && major <= 7 {
            return (true, "Compatible (32-bit iOS \(minOS))")
        } else if major < 2 {
            return (true, "Compatible (iPhone OS \(minOS))")
        } else {
            return (false, "Requires iOS \(minOS) (64-bit / unsupported)")
        }
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let str = value as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func extractIconName(from plist: [String: Any]) -> String? {
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            if let icons = plist[key] as? [String: Any],
               let primary = icons["CFBundlePrimaryIcon"] as? [String: Any] {
                if let name = nonEmptyString(primary["CFBundleIconName"]) {
                    return name
                }
                if let files = primary["CFBundleIconFiles"] as? [String],
                   let first = files.compactMap({ nonEmptyString($0) }).first {
                    return first
                }
            }
        }
        if let files = plist["CFBundleIconFiles"] as? [String],
           let first = files.compactMap({ nonEmptyString($0) }).first {
            return first
        }
        if let file = nonEmptyString(plist["CFBundleIconFile"]) {
            return file
        }
        return nil
    }

    private static func isTargetInfoPlist(_ name: String) -> Bool {
        name.hasPrefix("Payload/")
            && name.hasSuffix(".app/Info.plist")
            && name.components(separatedBy: "/").count == 3
    }

    /// Pure-Swift ZIP reader: prefers Central Directory (handles data descriptors), falls back to local header scan.
    private static func extractInfoPlist(from zipData: Data) -> Data? {
        if let data = extractInfoPlistFromCentralDirectory(zipData) {
            return data
        }
        return extractInfoPlistFromLocalHeaders(zipData)
    }

    private static func extractInfoPlistFromCentralDirectory(_ zipData: Data) -> Data? {
        let count = zipData.count
        guard count >= 22 else { return nil }

        // Search backwards for End of Central Directory signature (0x06054B50)
        let minOffset = max(0, count - 65_557)
        var eocdOffset: Int?
        var pos = count - 22
        while pos >= minOffset {
            if zipData.readUInt32LE(at: pos) == 0x0605_4B50 {
                eocdOffset = pos
                break
            }
            pos -= 1
        }
        guard let eocd = eocdOffset else { return nil }

        let cdSize = Int(zipData.readUInt32LE(at: eocd + 12))
        let cdOffset = Int(zipData.readUInt32LE(at: eocd + 16))
        guard cdOffset >= 0, cdSize >= 0, cdOffset <= count - cdSize else { return nil }

        var offset = cdOffset
        let cdEnd = cdOffset + cdSize
        while offset + 46 <= cdEnd {
            guard zipData.readUInt32LE(at: offset) == 0x0201_4B50 else { break }

            let compressionMethod = zipData.readUInt16LE(at: offset + 10)
            let compressedSize = Int(zipData.readUInt32LE(at: offset + 20))
            let uncompressedSize = Int(zipData.readUInt32LE(at: offset + 24))
            let fileNameLen = Int(zipData.readUInt16LE(at: offset + 28))
            let extraLen = Int(zipData.readUInt16LE(at: offset + 30))
            let commentLen = Int(zipData.readUInt16LE(at: offset + 32))
            let localHeaderOffset = Int(zipData.readUInt32LE(at: offset + 42))

            let nameStart = offset + 46
            let nextOffset = nameStart + fileNameLen + extraLen + commentLen
            guard nextOffset <= cdEnd else { break }

            let nameData = zipData.subdata(in: nameStart..<(nameStart + fileNameLen))
            if let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1),
               isTargetInfoPlist(name),
               localHeaderOffset + 30 <= count,
               zipData.readUInt32LE(at: localHeaderOffset) == 0x0403_4B50 {
                let localNameLen = Int(zipData.readUInt16LE(at: localHeaderOffset + 26))
                let localExtraLen = Int(zipData.readUInt16LE(at: localHeaderOffset + 28))
                let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
                if compressedSize >= 0, dataStart <= count - compressedSize {
                    let payload = zipData.subdata(in: dataStart..<(dataStart + compressedSize))
                    if compressionMethod == 0 {
                        return payload
                    } else if compressionMethod == 8 {
                        return decompressDeflate(payload, expectedSize: max(uncompressedSize, 65_536))
                    }
                }
            }

            offset = nextOffset
        }
        return nil
    }

    private static func extractInfoPlistFromLocalHeaders(_ zipData: Data) -> Data? {
        var offset = 0
        let count = zipData.count

        while offset + 30 <= count {
            let sig = zipData.readUInt32LE(at: offset)
            guard sig == 0x0403_4B50 else { break } // PK\x03\x04

            let flags = zipData.readUInt16LE(at: offset + 6)
            if (flags & 0x0008) != 0 {
                // Data descriptor present; local header sizes are 0, cannot reliably scan sequentially
                break
            }

            let compressionMethod = zipData.readUInt16LE(at: offset + 8)
            let compressedSize = Int(zipData.readUInt32LE(at: offset + 18))
            let uncompressedSize = Int(zipData.readUInt32LE(at: offset + 22))
            let fileNameLen = Int(zipData.readUInt16LE(at: offset + 26))
            let extraLen = Int(zipData.readUInt16LE(at: offset + 28))

            let nameStart = offset + 30
            let dataStart = nameStart + fileNameLen + extraLen
            guard compressedSize >= 0, dataStart <= count - compressedSize else { break }

            let nameData = zipData.subdata(in: nameStart..<(nameStart + fileNameLen))
            if let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1),
               isTargetInfoPlist(name) {
                let payload = zipData.subdata(in: dataStart..<(dataStart + compressedSize))
                if compressionMethod == 0 {
                    return payload
                } else if compressionMethod == 8 {
                    return decompressDeflate(payload, expectedSize: max(uncompressedSize, 65_536))
                }
            }

            offset = dataStart + compressedSize
        }
        return nil
    }

    private static func decompressDeflate(_ data: Data, expectedSize: Int) -> Data? {
        var bufferSize = max(expectedSize, 65_536)
        let maxBufferSize = 16 * 1024 * 1024

        while bufferSize <= maxBufferSize {
            let destBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
            let decodedCount = data.withUnsafeBytes { rawBuffer -> Int in
                guard let baseAddress = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    destBuffer,
                    bufferSize,
                    baseAddress,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
            if decodedCount > 0 && decodedCount < bufferSize {
                let result = Data(bytes: destBuffer, count: decodedCount)
                destBuffer.deallocate()
                return result
            }
            destBuffer.deallocate()
            bufferSize *= 2
        }
        return nil
    }
}

private extension Data {
    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
