import Foundation
import CoreGraphics
import Darwin

enum DeviceType: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case iphone2g = "iPhone 2G"
    case iphone3g = "iPhone 3G"
    case iphone3gs = "iPhone 3GS"
    case iphone4 = "iPhone 4"
    case iphone5 = "iPhone 5"
    case ipod1g = "iPod touch 1G"
    case ipod2g = "iPod touch 2G"
    case ipod3g = "iPod touch 3G"
    case ipod4g = "iPod touch 4G"
    case ipod5g = "iPod touch 5G"
    case ipad1 = "iPad 1"

    var id: String { rawValue }

    var resolution: CGSize {
        switch self {
        case .iphone4, .ipod4g:
            return CGSize(width: 640, height: 960)
        case .iphone5, .ipod5g:
            return CGSize(width: 640, height: 1136)
        case .ipad1:
            return CGSize(width: 1024, height: 768)
        default:
            return CGSize(width: 320, height: 480)
        }
    }

    var aspectRatio: CGFloat {
        resolution.width / resolution.height
    }

    var isRetina: Bool {
        self == .iphone4 || self == .ipod4g
    }

    var socName: String {
        switch self {
        case .iphone2g, .iphone3g, .ipod1g:
            return "S5L8900 (ARM11)"
        case .ipod2g:
            return "S5L8720 (ARM11)"
        case .iphone3gs, .ipod3g:
            return "S5L8920 / S5L8922 (Cortex-A8)"
        case .iphone4, .ipod4g, .ipad1:
            return "Apple A4 (S5L8930)"
        case .iphone5, .ipod5g:
            return "Apple A6 (S5L8950)"
        }
    }

    var defaultRAMMB: Int {
        switch self {
        case .iphone2g, .iphone3g, .ipod1g, .ipod2g:
            return 128
        case .iphone3gs, .ipod3g, .ipod4g, .ipad1:
            return 256
        case .iphone4, .iphone5, .ipod5g:
            return 512
        }
    }

    var defaultCPUCores: Int {
        1
    }

    static let availableRAMOptionsMB: [Int] = [128, 256, 512, 1024]
    static let availableCPUCoreOptions: [Int] = [1, 2]

    var supportedIOSVersions: [String] {
        switch self {
        case .iphone2g:
            return ["1.0", "1.1.4", "2.2.1", "3.1.3"]
        case .ipod1g:
            return ["1.1.4", "2.2.1", "3.1.3"]
        case .iphone3g, .ipod2g:
            return ["2.2.1", "3.1.3", "4.2.1"]
        case .iphone3gs:
            return ["3.1.3", "4.3.5", "5.1.1", "6.1.6"]
        case .ipod3g:
            return ["3.1.3", "4.3.5", "5.1.1"]
        case .iphone4:
            return ["4.3.5", "5.1.1", "6.1.3", "7.1.2"]
        case .ipod4g:
            return ["4.3.5", "5.1.1", "6.1.6"]
        case .iphone5:
            return ["6.1.4", "7.1.2", "8.4.1"]
        case .ipod5g:
            return ["6.1.3", "7.1.2", "8.4.1", "9.3.5"]
        case .ipad1:
            return ["3.2.2", "4.3.5", "5.1.1"]
        }
    }

    var systemIcon: String {
        switch self {
        case .ipod1g, .ipod2g, .ipod3g, .ipod4g, .ipod5g:
            return "ipodtouch"
        case .ipad1:
            return "ipad"
        default:
            return "iphone.gen1"
        }
    }
}

struct IPSWItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var fileName: String
    var relativePath: String
    var deviceType: DeviceType
    var iosVersion: String
    var fileSizeBytes: Int64
    var importedAt: Date

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}

struct VMInstance: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var deviceType: DeviceType
    var iosVersion: String
    var ipswID: UUID?
    var lastRunAt: Date?
    var ramMB: Int
    var cpuCores: Int

    init(
        id: UUID = UUID(),
        name: String,
        deviceType: DeviceType,
        iosVersion: String,
        ipswID: UUID? = nil,
        lastRunAt: Date? = nil,
        ramMB: Int? = nil,
        cpuCores: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.deviceType = deviceType
        self.iosVersion = iosVersion
        self.ipswID = ipswID
        self.lastRunAt = lastRunAt
        self.ramMB = ramMB ?? deviceType.defaultRAMMB
        self.cpuCores = cpuCores ?? deviceType.defaultCPUCores
    }

    enum CodingKeys: String, CodingKey {
        case id, name, deviceType, iosVersion, ipswID, lastRunAt, ramMB, cpuCores
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        deviceType = try container.decode(DeviceType.self, forKey: .deviceType)
        iosVersion = try container.decode(String.self, forKey: .iosVersion)
        ipswID = try container.decodeIfPresent(UUID.self, forKey: .ipswID)
        lastRunAt = try container.decodeIfPresent(Date.self, forKey: .lastRunAt)
        ramMB = try container.decodeIfPresent(Int.self, forKey: .ramMB) ?? deviceType.defaultRAMMB
        cpuCores = try container.decodeIfPresent(Int.self, forKey: .cpuCores) ?? deviceType.defaultCPUCores
    }

    /// No pre‑made VMs — the app starts with an empty list so the user can
    /// import firmware or create a new VM from scratch.
    static let defaultPresets: [VMInstance] = []
}

enum JITStatus: Equatable, Sendable {
    case active
    case unavailable
    case unknown

    var title: String {
        switch self {
        case .active:
            return "JIT Active"
        case .unavailable:
            return "JIT Not Active"
        case .unknown:
            return "JIT Status Unknown"
        }
    }

    var detail: String {
        switch self {
        case .active:
            return "Dynamic code generation is enabled for full-speed qemu-ios emulation."
        case .unavailable:
            return "Enable JIT via SideStore, StikJIT, or AltJIT for playable speeds. Interpreter fallback is slow."
        case .unknown:
            return "Could not query csops(CS_OPS_STATUS)."
        }
    }
}

enum JITChecker {
    private typealias CsopsFunc = @convention(c) (pid_t, UInt32, UnsafeMutableRawPointer?, Int) -> Int32

    static func check() -> JITStatus {
        #if targetEnvironment(simulator)
        return .active
        #else
        guard let handle = dlopen(nil, RTLD_LAZY) else {
            return .unknown
        }
        defer { dlclose(handle) }
        guard let sym = dlsym(handle, "csops") else {
            return .unknown
        }
        let csops = unsafeBitCast(sym, to: CsopsFunc.self)
        var flags: UInt32 = 0
        let csOpsStatus: UInt32 = 0
        let csDebugged: UInt32 = 0x1000_0000
        let result = csops(getpid(), csOpsStatus, &flags, MemoryLayout<UInt32>.size)
        if result == 0 {
            return (flags & csDebugged) != 0 ? .active : .unavailable
        }
        return .unknown
        #endif
    }
}
