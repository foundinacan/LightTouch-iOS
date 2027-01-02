import Foundation
import CryptoKit
import Darwin

// MARK: - Errors

enum PreparedDeviceError: LocalizedError {
    case noBundledPack(device: String, version: String)
    case badPack(String)
    case unsupportedBoard(String)
    case unsupportedStrategy(String)
    case missingFile(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .noBundledPack(let device, let version):
            return "No prepared \(device) iOS \(version) device is bundled with this build. qemu-ios boots a prepared device folder (NAND + NOR + iBoot), not a raw IPSW; prepare one with LightTouchMac's firmwarekit and add the .itbase pack under Resources/Devices."
        case .badPack(let why):
            return "Invalid device pack: \(why)"
        case .unsupportedBoard(let board):
            return "The board \(board) is not supported by this qemu-ios build."
        case .unsupportedStrategy(let strategy):
            return "Boot strategy \(strategy) is not supported on iOS yet."
        case .missingFile(let path):
            return "Missing device file: \(path)"
        case .io(let message):
            return message
        }
    }
}

// MARK: - Board table (matches qemu-ios contrib/ios-app machine table)

struct QemuBoardInfo {
    let board: String
    let machine: String
    let hasCellular: Bool
    let hasUSBHost: Bool
    let width: Int
    let height: Int
}

let kQemuBoards: [String: QemuBoardInfo] = [
    "n45ap": QemuBoardInfo(board: "n45ap", machine: "iPod-Touch-1G", hasCellular: false, hasUSBHost: false, width: 320, height: 480),
    "m68ap": QemuBoardInfo(board: "m68ap", machine: "iPhone-2G", hasCellular: true, hasUSBHost: false, width: 320, height: 480),
    "n72ap": QemuBoardInfo(board: "n72ap", machine: "iPod-Touch", hasCellular: false, hasUSBHost: false, width: 320, height: 480),
    "n18ap": QemuBoardInfo(board: "n18ap", machine: "n18", hasCellular: false, hasUSBHost: false, width: 320, height: 480),
    "n88ap": QemuBoardInfo(board: "n88ap", machine: "n88", hasCellular: true, hasUSBHost: false, width: 320, height: 480),
    "k48ap": QemuBoardInfo(board: "k48ap", machine: "ipad1", hasCellular: false, hasUSBHost: true, width: 1024, height: 768),
    "n81ap": QemuBoardInfo(board: "n81ap", machine: "iPod-Touch-4G", hasCellular: false, hasUSBHost: true, width: 640, height: 960),
    "n90ap": QemuBoardInfo(board: "n90ap", machine: "iPhone-4", hasCellular: true, hasUSBHost: true, width: 640, height: 960),
    "n78ap": QemuBoardInfo(board: "n78ap", machine: "iPod-Touch-5G", hasCellular: false, hasUSBHost: false, width: 640, height: 1136),
    "n41ap": QemuBoardInfo(board: "n41ap", machine: "iPhone-5", hasCellular: false, hasUSBHost: false, width: 640, height: 1136),
]

extension DeviceType {
    /// The Apple board ID for this device (nil where qemu-ios has no machine).
    var boardID: String? {
        switch self {
        case .iphone2g: return "m68ap"
        case .iphone3g: return "n82ap" // not implemented by qemu-ios
        case .iphone3gs: return "n88ap"
        case .iphone4: return "n90ap"
        case .iphone5: return "n41ap"
        case .ipod1g: return "n45ap"
        case .ipod2g: return "n72ap"
        case .ipod3g: return "n18ap"
        case .ipod4g: return "n81ap"
        case .ipod5g: return "n78ap"
        case .ipad1: return "k48ap"
        }
    }
}

// MARK: - PreparedBase unpacking (format from LightTouchMac FirmwareKit)

private struct PreparedBaseIndex: Codable {
    struct FileEntry: Codable {
        var name: String
        var size: Int
        var mode: Int
        var sha256: String
    }
    struct ImageEntry: Codable {
        var name: String
        var size: Int
        var mode: Int
        var chunks: [String: String]
    }
    var format: Int
    var chunkBytes: Int
    var files: [FileEntry]
    var images: [ImageEntry]
}

struct DevicePack {
    let url: URL
    let name: String
    let board: String
    let version: String
    let build: String
}

enum PreparedDevice {
    static let chunkBytes = 1 << 20

    // MARK: Pack discovery

    static func bundledPacks() -> [DevicePack] {
        let fm = FileManager.default
        var searchRoots: [URL] = []
        if let res = Bundle.main.resourceURL {
            searchRoots.append(res.appendingPathComponent("Devices", isDirectory: true))
            searchRoots.append(res.appendingPathComponent("Resources/Devices", isDirectory: true))
            searchRoots.append(res)
            searchRoots.append(res.appendingPathComponent("Resources", isDirectory: true))
        }
        searchRoots.append(Bundle.main.bundleURL.appendingPathComponent("Devices", isDirectory: true))
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            searchRoots.append(docs.appendingPathComponent("Devices", isDirectory: true))
            searchRoots.append(docs.appendingPathComponent("ImportedPacks", isDirectory: true))
        }

        var packs: [DevicePack] = []
        var seen = Set<String>()
        for root in searchRoots {
            guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for name in names where name.hasSuffix(".itbase") {
                let url = root.appendingPathComponent(name, isDirectory: true)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
                let key = url.standardizedFileURL.path
                if seen.contains(key) { continue }
                seen.insert(key)
                let lockURL = url.appendingPathComponent("files/device.lock.json")
                guard let data = try? Data(contentsOf: lockURL),
                      let lock = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let board = lock["board"] as? String
                else { continue }
                let version = lock["product_version"] as? String ?? "?"
                let build = lock["build"] as? String ?? "?"
                packs.append(DevicePack(url: url, name: name, board: board, version: version, build: build))
            }
        }
        return packs.sorted { $0.name < $1.name }
    }

    static func bundledPack(for vm: VMInstance) -> DevicePack? {
        guard let board = vm.deviceType.boardID else { return nil }
        return bundledPacks().first { $0.board == board && $0.version == vm.iosVersion }
    }

    static func hasBundledDevice(for vm: VMInstance) -> Bool {
        guard let board = vm.deviceType.boardID else { return false }
        if deviceDirectory(for: vm) != nil { return true }
        return bundledPacks().contains { $0.board == board && $0.version == vm.iosVersion }
    }

    static func deviceDirectory(for vm: VMInstance) -> URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let board = vm.deviceType.boardID else { return nil }
        let dir = docs.appendingPathComponent("Devices", isDirectory: true)
            .appendingPathComponent("\(board)-\(vm.iosVersion)", isDirectory: true)
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent("device.lock.json").path) {
            return dir
        }
        return nil
    }

    // MARK: Ensure a prepared device exists

    static func ensureDevice(for vm: VMInstance, progress: @escaping (Double) -> Void) throws -> URL {
        if let existing = deviceDirectory(for: vm) {
            return existing
        }
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first,
              let board = vm.deviceType.boardID else {
            throw PreparedDeviceError.io("Documents directory unavailable")
        }
        let devicesDir = docs.appendingPathComponent("Devices", isDirectory: true)
        try fm.createDirectory(at: devicesDir, withIntermediateDirectories: true)
        let finalDir = devicesDir.appendingPathComponent("\(board)-\(vm.iosVersion)", isDirectory: true)
        let staging = devicesDir.appendingPathComponent(".unpack-\(UUID().uuidString)", isDirectory: true)
        do {
            if let pack = bundledPack(for: vm) {
                try unpack(pack.url, into: staging, progress: progress)
            } else if let remote = try downloadRemotePack(for: vm, progress: progress) {
                defer { try? fm.removeItem(at: remote) }
                try unpack(remote, into: staging, progress: { p in progress(0.5 + p * 0.5) })
            } else {
                throw PreparedDeviceError.noBundledPack(device: vm.deviceType.rawValue, version: vm.iosVersion)
            }
            if fm.fileExists(atPath: finalDir.path) {
                try? fm.removeItem(at: finalDir)
            }
            try fm.moveItem(at: staging, to: finalDir)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        return finalDir
    }

    /// Downloads a packed .itbase directory from the GitHub repo when no local pack exists.
    /// Returns the local pack directory URL, or nil if not available.
    private static func downloadRemotePack(for vm: VMInstance, progress: @escaping (Double) -> Void) throws -> URL? {
        guard let board = vm.deviceType.boardID else { return nil }
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let packsDir = docs.appendingPathComponent("DownloadedPacks", isDirectory: true)
        let packName = "\(board)-\(canonicalBuild(for: vm)).itbase"
        let localPack = packsDir.appendingPathComponent(packName, isDirectory: true)
        let indexURL = localPack.appendingPathComponent("index.json")
        if fm.fileExists(atPath: indexURL.path) {
            // Already downloaded.
            return localPack
        }

        let base = "https://raw.githubusercontent.com/foundinacan/LightTouch-iOS/main/DevicePacks/\(packName)"
        // Probe index.json first.
        guard let indexData = try? downloadData(from: "\(base)/index.json") else {
            return nil
        }
        guard let index = try? JSONDecoder().decode(PreparedBaseIndex.self, from: indexData) else {
            return nil
        }
        try fm.createDirectory(at: localPack.appendingPathComponent("files", isDirectory: true), withIntermediateDirectories: true)

        let total = Double(index.files.count + index.images.reduce(0) { $0 + $1.chunks.count } + 1)
        var done: Double = 0
        progress(0)

        // Save index.json
        try indexData.write(to: indexURL, options: .atomic)
        done += 1; progress(min(0.49, (done / max(total, 1)) * 0.5))

        // Download file entries
        for f in index.files {
            guard !f.name.hasPrefix("/"), !f.name.split(separator: "/", omittingEmptySubsequences: false).contains("..") else {
                throw PreparedDeviceError.badPack("bad path \(f.name)")
            }
            let data = try downloadData(from: "\(base)/files/\(f.name)")
            guard data.count == f.size, sha256Hex(data) == f.sha256 else {
                throw PreparedDeviceError.badPack("\(f.name) differs from its index")
            }
            let url = localPack.appendingPathComponent("files/\(f.name)")
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            done += 1; progress(min(0.49, (done / max(total, 1)) * 0.5))
        }

        // Download chunks
        for image in index.images {
            let rel = (image.name as NSString).deletingPathExtension
            let chunkDir = localPack.appendingPathComponent(rel, isDirectory: true)
            try fm.createDirectory(at: chunkDir, withIntermediateDirectories: true)
            for (number, hash) in image.chunks.sorted(by: { $0.key < $1.key }) {
                let data = try downloadData(from: "\(base)/\(rel)/\(number).z")
                let name = chunkDir.appendingPathComponent("\(number).z")
                try data.write(to: name, options: .atomic)
                // Verify compressed chunk by inflating length/hash via unpack later; keep simple here.
                _ = hash
                done += 1; progress(min(0.49, (done / max(total, 1)) * 0.5))
            }
        }
        return localPack
    }

    private static func canonicalBuild(for vm: VMInstance) -> String {
        // Map known device+version to build IDs we host.
        if let board = vm.deviceType.boardID {
            let key = "\(board)-\(vm.iosVersion)"
            let map: [String: String] = [
                "m68ap-1.0": "1A543a",
                "n45ap-3.1.3": "7E18",
                "n72ap-3.1.3": "7E18",
            ]
            if let b = map[key] { return b }
        }
        // Fallback: use version as-is (may not match).
        return vm.iosVersion
    }

    private static func downloadData(from urlString: String) throws -> Data {
        guard let url = URL(string: urlString) else {
            throw PreparedDeviceError.io("Bad URL: \(urlString)")
        }
        let sem = DispatchSemaphore(value: 0)
        var result: Result<Data, Error> = .failure(PreparedDeviceError.io("Download failed"))
        let task = URLSession.shared.dataTask(with: url) { data, response, error in
            defer { sem.signal() }
            if let error = error {
                result = .failure(error)
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                result = .failure(PreparedDeviceError.io("HTTP \(http.statusCode) for \(urlString)"))
                return
            }
            guard let data = data else {
                result = .failure(PreparedDeviceError.io("Empty response: \(urlString)"))
                return
            }
            result = .success(data)
        }
        task.resume()
        sem.wait()
        return try result.get()
    }

    static func unpack(_ itbase: URL, into directory: URL, progress: (Double) -> Void) throws {
        let fm = FileManager.default
        let indexURL = itbase.appendingPathComponent("index.json")
        guard let indexData = try? Data(contentsOf: indexURL),
              let index = try? JSONDecoder().decode(PreparedBaseIndex.self, from: indexData) else {
            throw PreparedDeviceError.badPack("\(itbase.lastPathComponent) has no valid index.json")
        }
        guard index.format == 2, index.chunkBytes == chunkBytes else {
            throw PreparedDeviceError.badPack("unsupported pack format \(index.format) / chunk \(index.chunkBytes)")
        }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let total = Double(index.files.count + index.images.reduce(0) { $0 + $1.chunks.count })
        var done: Double = 0
        progress(0)

        for f in index.files {
            guard !f.name.hasPrefix("/"), !f.name.split(separator: "/", omittingEmptySubsequences: false).contains("..") else {
                throw PreparedDeviceError.badPack("bad path \(f.name)")
            }
            let data = try Data(contentsOf: itbase.appendingPathComponent("files/\(f.name)"), options: .mappedIfSafe)
            guard data.count == f.size, sha256Hex(data) == f.sha256 else {
                throw PreparedDeviceError.badPack("\(f.name) differs from its index")
            }
            let url = directory.appendingPathComponent(f.name)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            chmod(url.path, mode_t(f.mode))
            done += 1
            progress(done / max(total, 1))
        }

        for image in index.images {
            guard !image.name.hasPrefix("/"), !image.name.split(separator: "/", omittingEmptySubsequences: false).contains("..") else {
                throw PreparedDeviceError.badPack("bad image path \(image.name)")
            }
            let url = directory.appendingPathComponent(image.name)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let fd = open(url.path, O_RDWR | O_CREAT | O_EXCL, 0o600)
            guard fd >= 0, ftruncate(fd, off_t(image.size)) == 0 else {
                if fd >= 0 { close(fd) }
                throw PreparedDeviceError.io("\(url.path): \(String(cString: strerror(errno)))")
            }
            defer { close(fd) }
            let chunkDir = itbase.appendingPathComponent((image.name as NSString).deletingPathExtension, isDirectory: true)
            let chunks = image.chunks.sorted { $0.key < $1.key }
            for batchStart in stride(from: 0, to: chunks.count, by: 64) {
                let slice = Array(chunks[batchStart..<min(batchStart + 64, chunks.count)])
                try inflateBatch(slice, image: image, chunkDir: chunkDir, fd: fd)
                done += Double(slice.count)
                progress(done / max(total, 1))
            }
            guard fsync(fd) == 0 else {
                throw PreparedDeviceError.io("\(url.path): \(String(cString: strerror(errno)))")
            }
            chmod(url.path, mode_t(image.mode))
        }
        progress(1)
    }

    private final class FailureBox: @unchecked Sendable {
        private let lock = NSLock()
        private var error: Error?
        func set(_ error: Error) {
            lock.lock(); if self.error == nil { self.error = error }; lock.unlock()
        }
        func get() -> Error? {
            lock.lock(); defer { lock.unlock() }; return error
        }
    }

    private static func inflateBatch(_ chunks: [(key: String, value: String)],
                                     image: PreparedBaseIndex.ImageEntry,
                                     chunkDir: URL,
                                     fd: Int32) throws {
        let failure = FailureBox()
        DispatchQueue.concurrentPerform(iterations: chunks.count) { k in
            do {
                let (number, hash) = chunks[k]
                guard let index = Int(number), index >= 0, index * chunkBytes < image.size else {
                    throw PreparedDeviceError.badPack("\(image.name) chunk \(number) outside image")
                }
                let length = min(chunkBytes, image.size - index * chunkBytes)
                let packed = try Data(contentsOf: chunkDir.appendingPathComponent("\(number).z"))
                var raw = [UInt8](repeating: 0, count: length)
                var dstLen = length
                let rc: Int32 = packed.withUnsafeBytes { src in
                    raw.withUnsafeMutableBytes { dst in
                        Int32(lt_zlib_uncompress(src.baseAddress, packed.count, dst.baseAddress, &dstLen))
                    }
                }
                guard rc == 0, dstLen == length else {
                    throw PreparedDeviceError.badPack("\(image.name) chunk \(number) failed to inflate")
                }
                let data = Data(raw)
                guard sha256Hex(data) == hash else {
                    throw PreparedDeviceError.badPack("\(image.name) chunk \(number) checksum mismatch")
                }
                let written: Int = data.withUnsafeBytes { ptr in
                    pwrite(fd, ptr.baseAddress, length, off_t(index * chunkBytes))
                }
                guard written == length else {
                    throw PreparedDeviceError.io("\(image.name): \(String(cString: strerror(errno)))")
                }
            } catch {
                failure.set(error)
            }
        }
        if let error = failure.get() { throw error }
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: State + boot recipe

    private static func copyFileCloneOrCopy(_ src: URL, _ dst: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: dst.path) { try? fm.removeItem(at: dst) }
        if lt_clone_or_copy(src.path, dst.path) == 0 { return }
        try fm.copyItem(at: src, to: dst)
    }

    static func prepareState(base: URL, board: String) throws -> URL {
        let fm = FileManager.default
        let state = base.appendingPathComponent("state", isDirectory: true)
        try fm.createDirectory(at: state, withIntermediateDirectories: true)

        let nor = state.appendingPathComponent("nor.bin")
        if !fm.fileExists(atPath: nor.path) {
            try copyFileCloneOrCopy(base.appendingPathComponent("nor.bin"), nor)
            chmod(nor.path, 0o644)
        }

        let writesNANDInPlace = board == "n72ap" || board == "m68ap" || board == "n45ap"
        if writesNANDInPlace {
            let live = state.appendingPathComponent("nand", isDirectory: true)
            if !fm.fileExists(atPath: live.path) {
                let staged = state.appendingPathComponent(".nand-staging", isDirectory: true)
                try? fm.removeItem(at: staged)
                try fm.createDirectory(at: staged, withIntermediateDirectories: false)
                let names = try fm.contentsOfDirectory(atPath: base.appendingPathComponent("nand").path)
                for name in names {
                    let target = staged.appendingPathComponent(name)
                    try copyFileCloneOrCopy(base.appendingPathComponent("nand/\(name)"), target)
                    chmod(target.path, 0o644)
                }
                try fm.moveItem(at: staged, to: live)
            }
        } else {
            try fm.createDirectory(at: state.appendingPathComponent("overlay", isDirectory: true),
                                   withIntermediateDirectories: true)
        }
        return state
    }

    static func bootConfiguration(for vm: VMInstance,
                                  deviceDir: URL,
                                  useJIT: Bool,
                                  networkEnabled: Bool) throws -> (argv: [String], environment: [String: String]) {
        let lockURL = deviceDir.appendingPathComponent("device.lock.json")
        guard let lockData = try? Data(contentsOf: lockURL),
              let lock = try? JSONSerialization.jsonObject(with: lockData) as? [String: Any],
              let board = lock["board"] as? String else {
            throw PreparedDeviceError.missingFile(lockURL.path)
        }
        guard let info = kQemuBoards[board] else {
            throw PreparedDeviceError.unsupportedBoard(board)
        }
        let productVersion = lock["product_version"] as? String ?? vm.iosVersion
        let configuration = try bootConfiguration(board: board,
                                                  info: info,
                                                  lock: lock,
                                                  productVersion: productVersion,
                                                  deviceDir: deviceDir,
                                                  useJIT: useJIT,
                                                  networkEnabled: networkEnabled)
        return configuration
    }

    private static func bootConfiguration(board: String,
                                          info: QemuBoardInfo,
                                          lock: [String: Any],
                                          productVersion: String,
                                          deviceDir: URL,
                                          useJIT: Bool,
                                          networkEnabled: Bool) throws -> (argv: [String], environment: [String: String]) {
        let fm = FileManager.default
        let strategy = (lock["boot_strategy"] as? String) ?? ((board == "m68ap" || board == "n45ap") ? "s5l8900" : "kboot")
        let machineOptions = (lock["machine"] as? [String: Any] ?? [:]).mapValues { "\($0)" }
        let dieID = (lock["identity"] as? [String: Any])?["die_id"] as? String

        let state = try prepareState(base: deviceDir, board: board)
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw PreparedDeviceError.io("Documents directory unavailable")
        }
        let logs = docs.appendingPathComponent("Logs", isDirectory: true)
        try fm.createDirectory(at: logs, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let serialLog = logs.appendingPathComponent("serial-\(formatter.string(from: Date())).log")

        func escape(_ value: String) -> String {
            value.replacingOccurrences(of: ",", with: ",,")
        }
        func devicePath(_ name: String) -> String {
            escape(deviceDir.appendingPathComponent(name).path)
        }
        func statePath(_ name: String) -> String {
            escape(state.appendingPathComponent(name).path)
        }
        let options = machineOptions.sorted { $0.key < $1.key }
            .map { ",\($0.key)=\(escape($0.value))" }
            .joined()

        func bootromPath(_ name: String) throws -> String {
            var candidates: [URL] = []
            if let res = Bundle.main.resourceURL {
                candidates.append(res.appendingPathComponent(name))
                candidates.append(res.appendingPathComponent("Resources/\(name)"))
                candidates.append(res.appendingPathComponent("Devices/\(name)"))
                candidates.append(res.appendingPathComponent("Bootrom/\(name)"))
            }
            candidates.append(Bundle.main.bundleURL.appendingPathComponent(name))
            for url in candidates where fm.fileExists(atPath: url.path) { return url.path }
            throw PreparedDeviceError.missingFile(name)
        }

        var argv: [String] = ["qemu-system-arm"]
        var environment: [String: String] = [:]

        switch strategy {
        case "iboot":
            var machine = "\(info.machine),boot-args=amfi_allow_any_signature=1 cs_enforcement_disable=1"
            machine += ",direct-iboot=\(devicePath("iBoot.bin")),direct-llb=,bootrom=\(escape(try bootromPath("bootrom_240_4")))"
            machine += ",nand=\(statePath("nand")),nor=\(devicePath("nor.bin")),nor-rw=\(statePath("nor.bin")),wifi=on"
            if fm.fileExists(atPath: deviceDir.appendingPathComponent("gid-blobs.bin").path) {
                machine += ",gid-blobs=\(devicePath("gid-blobs.bin"))"
            }
            machine += options + ",amc-mode=handshake"
            argv += ["-M", machine, "-m", "128M"]
            if productVersion == "3.1.3" {
                environment["IT_TVOUT_READY"] = "1"
            }

        case "kboot":
            var machine = "\(info.machine),kboot=\(devicePath("kboot.bin")),nor-rw=\(statePath("nor.bin"))"
            machine += ",nand=\(devicePath("nand")),nand-overlay=\(statePath("overlay"))"
            if let dieID, !dieID.isEmpty {
                machine += ",die-id=\(escape(dieID))"
            }
            if info.hasCellular {
                machine += ",baseband=on"
            }
            machine += options
            argv += ["-M", machine]

        case "s5l8900":
            // Match LightTouchMac BootRecipe.iPod1G: the S5L8900 iPhone-2G/iPod-Touch-1G
            // qemu machine does not support a boot-args property (boot args come from NOR/iBoot),
            // and its default RAM is already 128 MiB.
            var machine = "\(info.machine),bootrom=\(escape(try bootromPath("bootrom_s5l8900")))"
            machine += ",iboot=\(devicePath("iBoot.bin"))"
            machine += ",nand=\(statePath("nand"))\(options)"
            argv += ["-M", machine, "-drive", "if=pflash,format=raw,file=\(statePath("nor.bin"))"]

        default:
            throw PreparedDeviceError.unsupportedStrategy(strategy)
        }

        // Do not force split-wx: on iOS 26+ forced split-wx makes JIT region
        // allocation fatal when no debugger has blessed JIT (and LiveContainer
        // JIT-less launches don't have one). The qemu-ios iOS build picks the
        // right TCG backend for the loaded dylib (TCI interp or JIT).
        argv += ["-accel", "tcg,tb-size=256",
                 "-display", "none", "-no-shutdown", "-audio", "driver=none",
                 "-serial", "file:\(escape(serialLog.path))"]
        if networkEnabled {
            argv += ["-netdev", "user,id=wifi0,restrict=on,lan=off"]
            if info.hasCellular {
                argv += ["-netdev", "user,id=cell0,restrict=on,lan=off"]
            }
        } else if strategy != "s5l8900" {
            // Keep older machine behavior explicit when networking is off.
            // S5L8900 (iPhone 2G / iPod1G) matches LightTouchMac: no -nic none.
            argv += ["-nic", "none"]
        }
        return (argv, environment)
    }
}
