import Foundation
import UIKit

struct VMSnapshotMetadata: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let vmID: UUID
    var name: String
    let createdAt: Date
    let screenshotFileName: String
    let metadataFileName: String
    var deviceType: String?
    var iosVersion: String?
    var notes: String?
    var vmState: [String: String]

    init(
        id: UUID = UUID(),
        vmID: UUID,
        name: String,
        createdAt: Date = Date(),
        screenshotFileName: String,
        metadataFileName: String,
        deviceType: String? = nil,
        iosVersion: String? = nil,
        notes: String? = nil,
        vmState: [String: String] = [:]
    ) {
        self.id = id
        self.vmID = vmID
        self.name = name
        self.createdAt = createdAt
        self.screenshotFileName = screenshotFileName
        self.metadataFileName = metadataFileName
        self.deviceType = deviceType
        self.iosVersion = iosVersion
        self.notes = notes
        self.vmState = vmState
    }
}

enum SnapshotManagerError: LocalizedError {
    case imageEncodingFailed
    case documentsDirectoryUnavailable

    var errorDescription: String? {
        switch self {
        case .imageEncodingFailed:
            return "Failed to encode VM screenshot as PNG."
        case .documentsDirectoryUnavailable:
            return "Unable to locate the app Documents directory."
        }
    }
}

final class SnapshotManager: @unchecked Sendable {
    static let shared = SnapshotManager()

    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func snapshotsRootURL() throws -> URL {
        guard let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw SnapshotManagerError.documentsDirectoryUnavailable
        }
        return documentsURL.appendingPathComponent("Snapshots", isDirectory: true)
    }

    func snapshotDirectoryURL(for vmID: UUID) throws -> URL {
        try snapshotsRootURL().appendingPathComponent(vmID.uuidString, isDirectory: true)
    }

    @discardableResult
    func saveSnapshot(
        vmID: UUID,
        image: UIImage,
        name: String? = nil,
        deviceType: String? = nil,
        iosVersion: String? = nil,
        notes: String? = nil,
        vmState: [String: String] = [:]
    ) throws -> VMSnapshotMetadata {
        let directoryURL = try snapshotDirectoryURL(for: vmID)
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        guard let pngData = image.pngData() else {
            throw SnapshotManagerError.imageEncodingFailed
        }

        let snapshotID = UUID()
        let timestamp = Date()
        let screenshotFileName = "\(snapshotID.uuidString).png"
        let metadataFileName = "\(snapshotID.uuidString).json"

        let resolvedName: String
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedName = name
        } else {
            let formatter = DateFormatter()
            formatter.dateStyle = .short
            formatter.timeStyle = .medium
            resolvedName = "Snapshot \(formatter.string(from: timestamp))"
        }

        let metadata = VMSnapshotMetadata(
            id: snapshotID,
            vmID: vmID,
            name: resolvedName,
            createdAt: timestamp,
            screenshotFileName: screenshotFileName,
            metadataFileName: metadataFileName,
            deviceType: deviceType,
            iosVersion: iosVersion,
            notes: notes,
            vmState: vmState
        )

        let screenshotURL = directoryURL.appendingPathComponent(screenshotFileName)
        let metadataURL = directoryURL.appendingPathComponent(metadataFileName)

        try pngData.write(to: screenshotURL, options: .atomic)
        let metadataData = try encoder.encode(metadata)
        try metadataData.write(to: metadataURL, options: .atomic)

        return metadata
    }

    func listSnapshots(for vmID: UUID) throws -> [VMSnapshotMetadata] {
        let directoryURL = try snapshotDirectoryURL(for: vmID)
        guard fileManager.fileExists(atPath: directoryURL.path) else {
            return []
        }

        let contents = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )

        var snapshots: [VMSnapshotMetadata] = []
        for fileURL in contents where fileURL.pathExtension.lowercased() == "json" {
            let data = try Data(contentsOf: fileURL)
            let metadata = try decoder.decode(VMSnapshotMetadata.self, from: data)
            snapshots.append(metadata)
        }

        return snapshots.sorted { $0.createdAt > $1.createdAt }
    }

    func screenshotURL(for snapshot: VMSnapshotMetadata) throws -> URL {
        try snapshotDirectoryURL(for: snapshot.vmID)
            .appendingPathComponent(snapshot.screenshotFileName)
    }

    func loadScreenshot(for snapshot: VMSnapshotMetadata) -> UIImage? {
        guard let url = try? screenshotURL(for: snapshot) else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }

    func deleteSnapshot(_ snapshot: VMSnapshotMetadata) throws {
        let directoryURL = try snapshotDirectoryURL(for: snapshot.vmID)
        let screenshotURL = directoryURL.appendingPathComponent(snapshot.screenshotFileName)
        let metadataURL = directoryURL.appendingPathComponent(snapshot.metadataFileName)

        if fileManager.fileExists(atPath: screenshotURL.path) {
            try fileManager.removeItem(at: screenshotURL)
        }
        if fileManager.fileExists(atPath: metadataURL.path) {
            try fileManager.removeItem(at: metadataURL)
        }
    }

    func deleteAllSnapshots(for vmID: UUID) throws {
        let directoryURL = try snapshotDirectoryURL(for: vmID)
        if fileManager.fileExists(atPath: directoryURL.path) {
            try fileManager.removeItem(at: directoryURL)
        }
    }
}
