import Foundation
import UIKit
import Combine
import CoreGraphics

/// Owns the QemuBridge session for one EmulatorView: prepares/unpacks the
/// device, builds the qemu-ios argv, renders the framebuffer callbacks,
/// forwards touch/buttons, and collects console logs.
final class EmulatorController: ObservableObject {
    @Published private(set) var framebufferImage: UIImage?
    @Published private(set) var isRunning = false
    @Published private(set) var paused = false
    @Published private(set) var statusMessage = "Starting emulator..."
    @Published private(set) var consoleLogs: [String] = []
    @Published private(set) var fps: Int = 0
    @Published private(set) var engineLinked = false

    private let bridge = QemuBridge.shared
    private let vm: VMInstance
    private let networkEnabled: Bool
    private let ipswPath: String?

    private var fpsTimer: Timer?
    private var framesThisSecond = 0
    private var started = false
    private var stopped = false

    init(vm: VMInstance, networkEnabled: Bool, ipswPath: String? = nil) {
        self.vm = vm
        self.networkEnabled = networkEnabled
        self.ipswPath = ipswPath
    }

    func start() {
        guard !started else { return }
        started = true
        engineLinked = bridge.isQemuLinked

        log("[qemu-ios] Initializing \(Date().formatted(date: .omitted, time: .standard))")
        if networkEnabled {
            log("[slirp] User-mode networking enabled")
        }

        bridge.onFramebufferUpdate = { [weak self] data, width, height in
            guard let self, !self.stopped else { return }
            if let image = EmulatorController.makeImage(from: data, width: width, height: height) {
                self.framebufferImage = image
                self.framesThisSecond += 1
            }
        }
        bridge.onStateChange = { [weak self] running, message in
            guard let self, !self.stopped else { return }
            self.isRunning = running
            if let message {
                self.statusMessage = message
                self.log("[vm] \(message)")
            }
            if !running {
                self.paused = false
            }
        }
        bridge.onConsoleLog = { [weak self] line in
            self?.log(line)
        }

        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.fps = self.framesThisSecond
            self.framesThisSecond = 0
        }
        RunLoop.main.add(timer, forMode: .common)
        fpsTimer = timer

        let hasBundledPack = PreparedDevice.hasBundledDevice(for: vm)
        statusMessage = "Preparing \(vm.deviceType.rawValue) iOS \(vm.iosVersion)…"
        log("[qemu-ios] Firmware: bundled prepared device pack; IPSW file: \(ipswPath.map { ($0 as NSString).lastPathComponent } ?? "none")")
        log("[qemu-ios] JIT enabled by user choice: \(bridge.isJITEnabled), willUseJIT: \(bridge.willUseJIT), backend: \(bridge.engineBackendDescription)")
        log("[qemu-ios] Has bundled device pack: \(hasBundledPack)")
        if bridge.isQemuLinked {
            log("[qemu-ios] Engine dylibs available; selected backend: \(bridge.engineBackendDescription)")
        } else {
            log("[error] No libqemu-arm-*.dylib in Frameworks — build the qemu-ios dylibs first")
        }

        let startTime = Date()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                self.log("[qemu-ios] START timestamp: \(startTime.formatted())")
                let deviceDir = try PreparedDevice.ensureDevice(for: self.vm) { progress in
                    DispatchQueue.main.async {
                        guard !self.stopped else { return }
                        self.statusMessage = String(format: "Preparing device… %d%%", Int(progress * 100))
                    }
                }
                guard !self.stopped else { return }
                let prepTime = Date()
                self.log("[qemu-ios] Device preparation took \(prepTime.timeIntervalSince(startTime))s, path: \(deviceDir.path)")
                do {
                    let boot = try PreparedDevice.bootConfiguration(
                        for: self.vm,
                        deviceDir: deviceDir,
                        useJIT: bridge.willUseJIT,
                        networkEnabled: self.networkEnabled
                    )
                    self.log("[qemu-ios] Boot config took \(Date().timeIntervalSince(prepTime))s, argv: \(boot.argv.joined(separator: " "))")
                    let vmStartStart = Date()
                    try self.bridge.startVM(withArguments: boot.argv, environment: boot.environment)
                    let vmStartEnd = Date()
                    self.isRunning = self.bridge.isRunning
                    self.engineLinked = self.bridge.isQemuLinked
                    self.log("[qemu-ios] startVM completed in \(vmStartEnd.timeIntervalSince(vmStartStart))s, isRunning: \(self.isRunning)")
                    if self.isRunning {
                        self.statusMessage = "Booting \(self.vm.deviceType.rawValue) iOS \(self.vm.iosVersion)… (\(self.bridge.engineBackendDescription))"
                    }
                } catch {
                    self.isRunning = false
                    self.statusMessage = error.localizedDescription
                    self.log("[error] startVM failed: \(error.localizedDescription)")
                }
            } catch {
                DispatchQueue.main.async {
                    guard !self.stopped else { return }
                    self.isRunning = false
                    self.statusMessage = error.localizedDescription
                    self.log("[error] \(error.localizedDescription)")
                }
            }
        }
    }

    func stop() {
        guard started, !stopped else { return }
        stopped = true
        fpsTimer?.invalidate()
        fpsTimer = nil
        bridge.stopVM()
        bridge.onFramebufferUpdate = nil
        bridge.onStateChange = nil
        bridge.onConsoleLog = nil
        isRunning = false
        paused = false
        statusMessage = "Stopped"
    }

    func togglePause() {
        guard isRunning else { return }
        if paused {
            bridge.resumeVM()
            paused = false
            log("[vm] Resumed")
        } else {
            bridge.pauseVM()
            paused = true
            log("[vm] Paused")
        }
    }

    func touch(normalizedX: Double, normalizedY: Double, down: Bool) {
        guard isRunning else { return }
        bridge.sendTouch(
            atX: CGFloat(min(max(normalizedX, 0), 1)),
            y: CGFloat(min(max(normalizedY, 0), 1)),
            isDown: down
        )
    }

    func pressHome() {
        guard isRunning else { return }
        bridge.pressHomeButton(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.bridge.pressHomeButton(false)
        }
    }

    func pressPower() {
        guard isRunning else { return }
        bridge.pressPowerButton(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.bridge.pressPowerButton(false)
        }
    }

    func captureScreenshot() -> UIImage? {
        bridge.captureScreenshot() ?? framebufferImage
    }

    func saveScreenshot() -> Bool {
        guard let image = captureScreenshot(), let data = image.pngData() else { return false }
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return false
        }
        let dir = docs.appendingPathComponent("Screenshots", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let url = dir.appendingPathComponent("LightTouch-\(formatter.string(from: Date())).png")
            try data.write(to: url, options: .atomic)
            log("[display] Screenshot saved to \(url.lastPathComponent)")
            return true
        } catch {
            log("[display] Screenshot failed: \(error.localizedDescription)")
            return false
        }
    }

    func saveSnapshot() -> String? {
        guard let image = captureScreenshot() else { return nil }
        do {
            let metadata = try SnapshotManager.shared.saveSnapshot(
                vmID: vm.id,
                image: image,
                deviceType: vm.deviceType.rawValue,
                iosVersion: vm.iosVersion,
                notes: "Captured from emulator"
            )
            log("[vm] Snapshot saved: \(metadata.name)")
            return metadata.name
        } catch {
            log("[vm] Snapshot failed: \(error.localizedDescription)")
            return nil
        }
    }

    func log(_ message: String) {
        consoleLogs.append(message)
        if consoleLogs.count > 500 {
            consoleLogs.removeFirst(consoleLogs.count - 500)
        }
    }

    /// qemu-ios publishes tightly packed BGRA bytes.
    private static func makeImage(from data: Data, width: Int, height: Int) -> UIImage? {
        guard width > 0, height > 0, data.count >= width * height * 4 else { return nil }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
            .union(.byteOrder32Little)
        guard let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}