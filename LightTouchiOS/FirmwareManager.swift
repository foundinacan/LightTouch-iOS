import Foundation
import Combine

/// A firmware image that the app can fetch automatically.
struct RemoteFirmware: Equatable {
    let fileName: String
    let url: URL
    let deviceType: DeviceType
    let iosVersion: String
    let expectedSize: Int64?

    var displayName: String {
        "\(deviceType.rawValue) (iOS \(iosVersion))"
    }

    var formattedSize: String? {
        expectedSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
    }

    /// Smallest firmware matching the first default VM preset (iPhone 2G, iOS 1.0, ~95 MB).
    static let defaultFirstLaunch = FirmwareCatalog.firmware(for: .iphone2g, iosVersion: "1.0")!
}

/// Direct download URLs for every device / iOS version offered by the app.
enum FirmwareCatalog {
    static let all: [RemoteFirmware] = [
        // iPhone 2G
        entry(.iphone2g, "1.0", 95_604_348, "https://secure-appldnld.apple.com/iPhone/061-3538.20070629.B7vXa/iPhone1,1_1.0_1A543a_Restore.ipsw"),
        entry(.iphone2g, "1.1.4", 169_946_442, "https://secure-appldnld.apple.com/iPhone/061-4313.20080226.Sw39i/iPhone1,1_1.1.4_4A102_Restore.ipsw"),
        entry(.iphone2g, "2.2.1", 257_593_705, "https://secure-appldnld.apple.com/iPhone/061-5830.20090127.Mmni6/iPhone1,1_2.2.1_5H11_Restore.ipsw"),
        entry(.iphone2g, "3.1.3", 238_319_275, "https://secure-appldnld.apple.com/iPhone/061-7481.20100202.4orot/iPhone1,1_3.1.3_7E18_Restore.ipsw"),

        // iPhone 3G
        entry(.iphone3g, "2.2.1", 258_359_073, "https://secure-appldnld.apple.com/iPhone/061-5828.20090127.aQLi8/iPhone1,2_2.2.1_5H11_Restore.ipsw"),
        entry(.iphone3g, "3.1.3", 239_139_281, "https://secure-appldnld.apple.com/iPhone/061-7468.20100202.pbnrt/iPhone1,2_3.1.3_7E18_Restore.ipsw"),
        entry(.iphone3g, "4.2.1", 338_579_762, "https://secure-appldnld.apple.com/iPhone4/061-9853.20101122.Vfgt5/iPhone1,2_4.2.1_8C148_Restore.ipsw"),

        // iPhone 3GS
        entry(.iphone3gs, "3.1.3", 305_122_343, "https://secure-appldnld.apple.com/iPhone/061-7472.20100202.8tugj/iPhone2,1_3.1.3_7E18_Restore.ipsw"),
        entry(.iphone3gs, "4.3.5", 440_577_895, "https://secure-appldnld.apple.com/iPhone4/041-1965.20110721.gxUB5/iPhone2,1_4.3.5_8L1_Restore.ipsw"),
        entry(.iphone3gs, "5.1.1", 720_391_327, "https://secure-appldnld.apple.com/iOS5.1.1/041-4347.20120427.o2yov/iPhone2,1_5.1.1_9B206_Restore.ipsw"),
        entry(.iphone3gs, "6.1.6", 822_970_962, "https://secure-appldnld.apple.com/iOS6.1/091-3457.20140221.Btt3e/iPhone2,1_6.1.6_10B500_Restore.ipsw"),

        // iPhone 4 (GSM)
        entry(.iphone4, "4.3.5", 698_976_299, "https://secure-appldnld.apple.com/iPhone4/041-1966.20110721.V3Ufe/iPhone3,1_4.3.5_8L1_Restore.ipsw"),
        entry(.iphone4, "5.1.1", 821_442_817, "https://secure-appldnld.apple.com/iOS5.1.1/041-4293.20120427.3DRyb/iPhone3,1_5.1.1_9B206_Restore.ipsw"),
        entry(.iphone4, "6.1.3", 938_891_219, "https://secure-appldnld.apple.com/iOS6.1/091-2610.20130319.Bedr4/iPhone3,1_6.1.3_10B329_Restore.ipsw"),
        entry(.iphone4, "7.1.2", 1_204_958_925, "https://secure-appldnld.apple.com/iOS7.1/031-4812.20140627.cq6y8/iPhone3,1_7.1.2_11D257_Restore.ipsw"),

        // iPod touch 1G (iPod touch shipped with 1.1; 1.0 is not an official firmware)
        entry(.ipod1g, "1.1.4", 173_519_589, "https://secure-appldnld.apple.com/iPod/SBML/osx/bundles/061-4312.20080226.Btu45/iPod1,1_1.1.4_4A102_Restore.ipsw"),
        entry(.ipod1g, "2.2.1", 260_166_688, "https://archive.org/download/iOS_Firmware_Exhibit_Collection/iPod1%2C1_2.2.1_5H11_Restore.ipsw"),
        entry(.ipod1g, "3.1.3", 235_678_189, "https://archive.org/download/iOS_Firmware_Exhibit_Collection/iPod1%2C1_3.1.3_7E18_Restore.ipsw"),

        // iPod touch 2G
        entry(.ipod2g, "2.2.1", 291_140_244, "https://secure-appldnld.apple.com/iPhone/061-5863.20090127.rt56K/iPod2,1_2.2.1_5H11a_Restore.ipsw"),
        entry(.ipod2g, "3.1.3", 263_275_211, "https://archive.org/download/iOS_Firmware_Exhibit_Collection/iPod2%2C1_3.1.3_7E18_Restore.ipsw"),
        entry(.ipod2g, "4.2.1", 363_553_480, "https://secure-appldnld.apple.com/iPhone4/061-9855.20101122.Lrft6/iPod2,1_4.2.1_8C148_Restore.ipsw"),

        // iPod touch 3G
        entry(.ipod3g, "3.1.3", 295_870_806, "https://secure-appldnld.apple.com/iPhone/061-7473.20100202.4i44t/iPod3,1_3.1.3_7E18_Restore.ipsw"),
        entry(.ipod3g, "4.3.5", 429_429_273, "https://secure-appldnld.apple.com/iPhone4/041-1964.20110721.P9Cg3/iPod3,1_4.3.5_8L1_Restore.ipsw"),
        entry(.ipod3g, "5.1.1", 687_617_414, "https://secure-appldnld.apple.com/iOS5.1.1/041-4300.20120427.WvgGq/iPod3,1_5.1.1_9B206_Restore.ipsw"),

        // iPod touch 4G
        entry(.ipod4g, "4.3.5", 682_069_297, "https://secure-appldnld.apple.com/iPhone4/041-1963.20110721.Huant/iPod4,1_4.3.5_8L1_Restore.ipsw"),
        entry(.ipod4g, "5.1.1", 786_429_365, "https://secure-appldnld.apple.com/iOS5.1.1/041-4298.20120427.Tzr8w/iPod4,1_5.1.1_9B206_Restore.ipsw"),
        entry(.ipod4g, "6.1.6", 888_894_104, "https://secure-appldnld.apple.com/iOS6.1/031-3211.20140221.Placef/iPod4,1_6.1.6_10B500_Restore.ipsw")
    ]

    static func firmware(for device: DeviceType, iosVersion: String) -> RemoteFirmware? {
        all.first { $0.deviceType == device && $0.iosVersion == iosVersion }
    }

    private static func entry(_ device: DeviceType, _ version: String, _ size: Int64, _ urlString: String) -> RemoteFirmware {
        let url = URL(string: urlString)!
        let name = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        return RemoteFirmware(
            fileName: name,
            url: url,
            deviceType: device,
            iosVersion: version,
            expectedSize: size
        )
    }
}

enum FirmwareManagerError: LocalizedError {
    case documentsDirectoryUnavailable
    case invalidResponse
    case httpStatus(Int)
    case truncatedDownload(expected: Int64, received: Int64)

    var errorDescription: String? {
        switch self {
        case .documentsDirectoryUnavailable:
            return "Unable to locate the app Documents directory."
        case .invalidResponse:
            return "The firmware server returned an invalid response."
        case .httpStatus(let code):
            return "The firmware server returned HTTP \(code)."
        case .truncatedDownload(let expected, let received):
            return "Download was incomplete (expected \(expected) bytes, got \(received))."
        }
    }
}

/// Persists the firmware library under Documents/Firmware and handles
/// automatic first-launch and on-demand IPSW downloads for every device.
final class FirmwareManager: ObservableObject {
    @Published private(set) var ipsws: [IPSWItem] = []
    @Published private(set) var isDownloading = false
    @Published private(set) var downloadProgress: Double?
    @Published private(set) var statusMessage: String?
    @Published private(set) var downloadError: String?
    @Published private(set) var activeFirmware: RemoteFirmware?
    @Published private(set) var failedFirmware: RemoteFirmware?

    private let fileManager = FileManager.default
    private let defaults = UserDefaults.standard
    private let autoDownloadKey = "didAutoDownloadDefaultIPSW"
    private let indexFileName = "library.json"

    private var session: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private var queuedFirmware: RemoteFirmware?
    private var hasPrepared = false

    private var firmwareDirectoryURL: URL? {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Firmware", isDirectory: true)
    }

    private var indexFileURL: URL? {
        firmwareDirectoryURL?.appendingPathComponent(indexFileName)
    }

    // MARK: - First launch

    /// Loads the persisted library and kicks off the default IPSW download on first launch.
    func prepareForLaunch() {
        guard !hasPrepared else { return }
        hasPrepared = true

        loadLibrary()

        if ipsws.contains(where: { $0.fileName == RemoteFirmware.defaultFirstLaunch.fileName }) {
            defaults.set(true, forKey: autoDownloadKey)
            return
        }

        guard !defaults.bool(forKey: autoDownloadKey) else { return }
        startDownload(RemoteFirmware.defaultFirstLaunch)
    }

    // MARK: - Catalog lookups

    func downloadedFirmware(for device: DeviceType, iosVersion: String) -> IPSWItem? {
        if let remote = FirmwareCatalog.firmware(for: device, iosVersion: iosVersion) {
            return ipsws.first { $0.fileName == remote.fileName }
        }
        return ipsws.first { $0.deviceType == device && $0.iosVersion == iosVersion }
    }

    func hasFirmware(for device: DeviceType, iosVersion: String) -> Bool {
        downloadedFirmware(for: device, iosVersion: iosVersion) != nil
    }

    // MARK: - Downloading

    /// Starts (or queues) a download for the given device/version if it is not already in the library.
    /// Returns `true` if a download was started/queued, or `false` if unavailable or already downloaded.
    @discardableResult
    func downloadFirmware(for device: DeviceType, iosVersion: String) -> Bool {
        guard let remote = FirmwareCatalog.firmware(for: device, iosVersion: iosVersion) else {
            downloadError = "No downloadable IPSW is available for \(device.rawValue) iOS \(iosVersion). Import one manually."
            failedFirmware = nil
            return false
        }
        if ipsws.contains(where: { $0.fileName == remote.fileName }) {
            return false
        }
        if isDownloading {
            if activeFirmware == remote || queuedFirmware == remote {
                return true
            }
            queuedFirmware = remote
            return true
        }
        startDownload(remote)
        return true
    }

    /// Manually (re)start the default firmware download.
    func downloadDefaultFirmware() {
        _ = downloadFirmware(for: .iphone2g, iosVersion: "1.0")
    }

    /// Retries whichever firmware download last failed.
    func retryFailedDownload() {
        guard !isDownloading else { return }
        if let failed = failedFirmware {
            startDownload(failed)
        } else {
            downloadDefaultFirmware()
        }
    }

    private func startDownload(_ firmware: RemoteFirmware) {
        guard !isDownloading else { return }
        guard let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            downloadError = FirmwareManagerError.documentsDirectoryUnavailable.localizedDescription
            return
        }
        let firmwareDir = docs.appendingPathComponent("Firmware", isDirectory: true)
        do {
            try fileManager.createDirectory(at: firmwareDir, withIntermediateDirectories: true)
        } catch {
            downloadError = error.localizedDescription
            return
        }

        activeFirmware = firmware
        failedFirmware = nil
        isDownloading = true
        downloadError = nil
        downloadProgress = 0
        let sizeText = firmware.formattedSize.map { " (\($0))" } ?? ""
        statusMessage = "Downloading \(firmware.fileName)\(sizeText)..."

        let delegate = FirmwareDownloadDelegate(
            onProgress: { [weak self] written, expected in
                DispatchQueue.main.async {
                    guard let self, self.isDownloading, self.activeFirmware == firmware else { return }
                    if expected > 0 {
                        self.downloadProgress = min(Double(written) / Double(expected), 1.0)
                        let receivedText = ByteCountFormatter.string(fromByteCount: written, countStyle: .file)
                        let expectedText = ByteCountFormatter.string(fromByteCount: expected, countStyle: .file)
                        self.statusMessage = "Downloading \(firmware.fileName) (\(receivedText) / \(expectedText))"
                    } else {
                        let receivedText = ByteCountFormatter.string(fromByteCount: written, countStyle: .file)
                        self.statusMessage = "Downloading \(firmware.fileName) (\(receivedText))"
                    }
                }
            },
            onComplete: { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let payload):
                    do {
                        let item = try self.finalizeDownload(firmware: firmware, tempURL: payload.location, response: payload.response)
                        DispatchQueue.main.async {
                            self.finishSuccess(item: item, firmware: firmware)
                        }
                    } catch {
                        DispatchQueue.main.async {
                            self.finishFailure(error, firmware: firmware)
                        }
                    }
                case .failure(let error):
                    DispatchQueue.main.async {
                        self.finishFailure(error, firmware: firmware)
                    }
                }
            }
        )

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60 * 60
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        self.session = session
        let task = session.downloadTask(with: firmware.url)
        self.downloadTask = task
        task.resume()
    }

    /// Runs on the URLSession delegate queue. Moves the temporary file into Documents/Firmware.
    private func finalizeDownload(firmware: RemoteFirmware, tempURL: URL, response: URLResponse) throws -> IPSWItem {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw FirmwareManagerError.httpStatus(http.statusCode)
        }
        guard let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw FirmwareManagerError.documentsDirectoryUnavailable
        }
        let firmwareDir = docs.appendingPathComponent("Firmware", isDirectory: true)
        try fileManager.createDirectory(at: firmwareDir, withIntermediateDirectories: true)
        let destURL = firmwareDir.appendingPathComponent(firmware.fileName)

        let receivedSize = (try? fileManager.attributesOfItem(atPath: tempURL.path))?[.size].flatMap { ($0 as? NSNumber)?.int64Value } ?? 0
        let expectedSize = response.expectedContentLength > 0 ? response.expectedContentLength : (firmware.expectedSize ?? -1)
        if expectedSize > 0 && receivedSize != expectedSize {
            throw FirmwareManagerError.truncatedDownload(expected: expectedSize, received: receivedSize)
        }

        if fileManager.fileExists(atPath: destURL.path) {
            try fileManager.removeItem(at: destURL)
        }
        try fileManager.moveItem(at: tempURL, to: destURL)

        let attrs = try fileManager.attributesOfItem(atPath: destURL.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? receivedSize

        return IPSWItem(
            id: UUID(),
            fileName: firmware.fileName,
            relativePath: "Firmware/\(firmware.fileName)",
            deviceType: firmware.deviceType,
            iosVersion: firmware.iosVersion,
            fileSizeBytes: size,
            importedAt: Date()
        )
    }

    private func finishSuccess(item: IPSWItem, firmware: RemoteFirmware) {
        ipsws.removeAll { $0.fileName == item.fileName }
        ipsws.append(item)
        saveLibrary()

        isDownloading = false
        downloadProgress = nil
        statusMessage = "Downloaded \(firmware.displayName) firmware"
        downloadError = nil
        activeFirmware = nil
        failedFirmware = nil
        session?.finishTasksAndInvalidate()
        session = nil
        downloadTask = nil

        if firmware == RemoteFirmware.defaultFirstLaunch {
            defaults.set(true, forKey: autoDownloadKey)
        }

        startNextQueuedIfNeeded()
    }

    private func finishFailure(_ error: Error, firmware: RemoteFirmware) {
        isDownloading = false
        downloadProgress = nil
        statusMessage = nil
        downloadError = "\(firmware.displayName): \(error.localizedDescription)"
        failedFirmware = firmware
        activeFirmware = nil
        session?.invalidateAndCancel()
        session = nil
        downloadTask = nil

        startNextQueuedIfNeeded()
    }

    private func startNextQueuedIfNeeded() {
        guard let next = queuedFirmware else { return }
        queuedFirmware = nil
        startDownload(next)
    }

    // MARK: - Library management

    func importFirmware(from sourceURL: URL) throws -> IPSWItem {
        guard let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw FirmwareManagerError.documentsDirectoryUnavailable
        }
        let firmwareDir = docs.appendingPathComponent("Firmware", isDirectory: true)
        try fileManager.createDirectory(at: firmwareDir, withIntermediateDirectories: true)

        let fileName = sourceURL.lastPathComponent
        let destURL = firmwareDir.appendingPathComponent(fileName)
        if fileManager.fileExists(atPath: destURL.path) {
            try fileManager.removeItem(at: destURL)
        }
        try fileManager.copyItem(at: sourceURL, to: destURL)

        let attrs = try fileManager.attributesOfItem(atPath: destURL.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let parsed = FirmwareNameParser.parse(fileName: fileName)

        let item = IPSWItem(
            id: UUID(),
            fileName: fileName,
            relativePath: "Firmware/\(fileName)",
            deviceType: parsed.deviceType,
            iosVersion: parsed.iosVersion,
            fileSizeBytes: size,
            importedAt: Date()
        )
        ipsws.removeAll { $0.fileName == fileName }
        ipsws.append(item)
        saveLibrary()
        return item
    }

    func removeIPSWs(at offsets: IndexSet) {
        let targets = offsets.map { ipsws[$0] }
        for item in targets {
            if let url = firmwareDirectoryURL?.appendingPathComponent(item.fileName),
               fileManager.fileExists(atPath: url.path) {
                try? fileManager.removeItem(at: url)
            }
        }
        ipsws.remove(atOffsets: offsets)
        saveLibrary()
    }

    private func loadLibrary() {
        guard let firmwareDir = firmwareDirectoryURL, let indexURL = indexFileURL else { return }
        try? fileManager.createDirectory(at: firmwareDir, withIntermediateDirectories: true)

        var loaded: [IPSWItem] = []
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode([IPSWItem].self, from: data) {
            loaded = decoded.filter { item in
                fileManager.fileExists(atPath: firmwareDir.appendingPathComponent(item.fileName).path)
            }
        }

        // Recover the default firmware if the file landed on disk but the index write was interrupted.
        let defaultFirmware = RemoteFirmware.defaultFirstLaunch
        if !loaded.contains(where: { $0.fileName == defaultFirmware.fileName }) {
            let defaultURL = firmwareDir.appendingPathComponent(defaultFirmware.fileName)
            if let attrs = try? fileManager.attributesOfItem(atPath: defaultURL.path) {
                let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                if size > 0 {
                    loaded.append(IPSWItem(
                        id: UUID(),
                        fileName: defaultFirmware.fileName,
                        relativePath: "Firmware/\(defaultFirmware.fileName)",
                        deviceType: defaultFirmware.deviceType,
                        iosVersion: defaultFirmware.iosVersion,
                        fileSizeBytes: size,
                        importedAt: Date()
                    ))
                }
            }
        }

        ipsws = loaded
        if !loaded.isEmpty {
            saveLibrary()
        }
    }

    private func saveLibrary() {
        guard let indexURL = indexFileURL else { return }
        do {
            try fileManager.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(ipsws)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            // Persisting is best-effort; the in-memory library still works.
        }
    }
}

private enum FirmwareNameParser {
    /// Parses names like `iPhone1,1_1.0_1A543a_Restore.ipsw` or `iPod2,1_3.1.3_7E18_Restore.ipsw`.
    static func parse(fileName: String) -> (deviceType: DeviceType, iosVersion: String) {
        let components = fileName.split(separator: "_").map(String.init)
        let deviceType: DeviceType
        switch components.first {
        case "iPhone1,1": deviceType = .iphone2g
        case "iPhone1,2": deviceType = .iphone3g
        case "iPhone2,1": deviceType = .iphone3gs
        case "iPhone3,1": deviceType = .iphone4
        case "iPod1,1": deviceType = .ipod1g
        case "iPod2,1": deviceType = .ipod2g
        case "iPod3,1": deviceType = .ipod3g
        case "iPod4,1": deviceType = .ipod4g
        default: deviceType = .ipod2g
        }
        let version = components.count > 1 ? components[1] : "3.1.3"
        return (deviceType, version)
    }
}

private final class FirmwareDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    typealias CompletionPayload = (location: URL, response: URLResponse)

    private let onProgress: (Int64, Int64) -> Void
    private let onComplete: (Result<CompletionPayload, Error>) -> Void
    private var completed = false

    init(
        onProgress: @escaping (Int64, Int64) -> Void,
        onComplete: @escaping (Result<CompletionPayload, Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onComplete = onComplete
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard !completed else { return }
        completed = true
        if let response = downloadTask.response {
            onComplete(.success((location, response)))
        } else {
            onComplete(.failure(FirmwareManagerError.invalidResponse))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !completed else { return }
        completed = true
        onComplete(.failure(error ?? URLError(.unknown)))
    }
}
