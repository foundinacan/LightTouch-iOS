import SwiftUI
import UIKit

struct EmulatorView: View {
    let vm: VMInstance
    let jitStatus: JITStatus
    let networkEnabled: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @StateObject private var controller: EmulatorController
    @State private var isLandscape = false
    @State private var showOverlay = true
    @State private var showConsoleSheet = false
    @State private var showAppsSheet = false
    @State private var showAppsPanel = true
    @State private var localIPAs: [IPAMetadata] = []
    @State private var statusToast: String?
    @State private var touchLocation: CGPoint?

    init(vm: VMInstance, jitStatus: JITStatus, networkEnabled: Bool = true, ipswPath: String? = nil) {
        self.vm = vm
        self.jitStatus = jitStatus
        self.networkEnabled = networkEnabled
        _controller = StateObject(
            wrappedValue: EmulatorController(vm: vm, networkEnabled: networkEnabled, ipswPath: ipswPath)
        )
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 12) {
                topBar

                if let statusToast {
                    Text(statusToast)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(.white)
                }

                Spacer()

                HStack(spacing: 20) {
                    classicBezel

                    if horizontalSizeClass == .regular && showAppsPanel {
                        quickInstallPanel
                            .frame(width: 280)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }

                Spacer()

                bottomControls
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .onAppear {
            loadLocalIPAs()
            controller.start()
        }
        .onDisappear {
            controller.stop()
        }
        .task(id: statusToast) {
            guard statusToast != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled {
                statusToast = nil
            }
        }
        .sheet(isPresented: $showAppsSheet) {
            NavigationStack {
                quickInstallList
                    .navigationTitle("Quick-Install Apps")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showAppsSheet = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showConsoleSheet) {
            NavigationStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(controller.consoleLogs.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.caption.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding()
                }
                .navigationTitle("VM Console Log")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { showConsoleSheet = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.name)
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("\(vm.deviceType.rawValue) • iOS \(vm.iosVersion)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
            }

            Spacer()

            if showOverlay {
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.isRunning && !controller.paused ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(controller.paused ? "PAUSED" : (controller.isRunning ? "RUNNING" : "STOPPED"))
                    Image(systemName: networkEnabled ? "wifi" : "wifi.slash")
                        .foregroundStyle(networkEnabled ? .green : .white.opacity(0.75))
                    Text("\(controller.fps) FPS")
                    Text("•")
                    Text(jitStatus == .active ? "JIT" : "INT")
                        .foregroundStyle(jitStatus == .active ? .green : .orange)
                }
                .font(.caption.monospacedDigit().weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.16), in: Capsule())
                .foregroundStyle(.white)
            }

            Button {
                if horizontalSizeClass == .regular {
                    withAnimation { showAppsPanel.toggle() }
                } else {
                    loadLocalIPAs()
                    showAppsSheet = true
                }
            } label: {
                Label("Apps", systemImage: "square.stack.3d.up.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.white.opacity(0.18))
            .foregroundStyle(.white)
            .controlSize(.small)

            Button {
                showOverlay.toggle()
            } label: {
                Image(systemName: showOverlay ? "eye.fill" : "eye.slash")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.16), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var quickInstallPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Quick-Install Apps")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    loadLocalIPAs()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(.gray)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            quickInstallList
                .scrollContentBackground(.hidden)
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(white: 0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
        )
    }

    private var quickInstallList: some View {
        List {
            if !localIPAs.isEmpty {
                Section("Documents/IPAs") {
                    ForEach(localIPAs.filter { $0.isCompatible }) { ipa in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ipa.appName)
                                    .font(.subheadline.weight(.medium))
                                Text("v\(ipa.version) • iOS \(ipa.minimumOSVersion)+")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Install") {
                                installIPA(path: ipa.filePath, name: ipa.appName)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }
                    }
                }
            }

            Section("Classic Quick-Install") {
                ForEach(CatalogAppItem.curatedFallback) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline.weight(.medium))
                            Text("v\(item.version) • iOS \(item.minOS)+")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Install") {
                            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                                let path = docs.appendingPathComponent("IPAs/\(item.id).ipa").path
                                installIPA(path: path, name: item.name)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        }
    }

    private func loadLocalIPAs() {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        let ipasDir = docs.appendingPathComponent("IPAs", isDirectory: true)
        guard let urls = try? FileManager.default.contentsOfDirectory(at: ipasDir, includingPropertiesForKeys: nil) else {
            return
        }
        localIPAs = urls
            .filter { $0.pathExtension.lowercased() == "ipa" }
            .map { IPAParser.parse(url: $0) }
    }

    private func installIPA(path: String, name: String) {
        do {
            try QemuBridge.shared.installIPA(path, toVM: vm.id.uuidString)
            statusToast = "Installed \(name)"
            controller.log("[ipa] Installed \(name) into VM \(vm.id.uuidString)")
        } catch {
            statusToast = "Install failed: \(error.localizedDescription)"
            controller.log("[ipa] Error installing \(name): \(error.localizedDescription)")
        }
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    private var classicBezel: some View {
        let bezelLayout = isLandscape
            ? AnyLayout(HStackLayout(spacing: 18))
            : AnyLayout(VStackLayout(spacing: 18))

        return bezelLayout {
            Capsule()
                .fill(Color.white.opacity(0.18))
                .frame(width: isLandscape ? 6 : 48, height: isLandscape ? 48 : 6)

            GeometryReader { geo in
                ZStack {
                    Color(white: 0.08)

                    if let image = controller.framebufferImage {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.medium)
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    } else {
                        VStack(spacing: 10) {
                            if controller.isRunning {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "power")
                                    .font(.system(size: 40))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            Text(controller.statusMessage)
                                .font(.caption.monospaced())
                                .foregroundStyle(.white.opacity(0.7))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                        }
                    }

                    if controller.engineLinked == false && controller.isRunning {
                        VStack {
                            Spacer()
                            Text("Preview framebuffer — QEMU engine not linked")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.8))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.55), in: Capsule())
                                .padding(.bottom, 8)
                        }
                    }

                    if let point = touchLocation {
                        Circle()
                            .fill(Color.white.opacity(0.35))
                            .frame(width: 28, height: 28)
                            .position(point)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard geo.size.width > 0, geo.size.height > 0 else { return }
                            let clampedX = max(0, min(geo.size.width, value.location.x))
                            let clampedY = max(0, min(geo.size.height, value.location.y))
                            touchLocation = CGPoint(x: clampedX, y: clampedY)
                            let normX = clampedX / geo.size.width
                            let normY = clampedY / geo.size.height
                            controller.touch(normalizedX: Double(normX), normalizedY: Double(normY), down: true)
                        }
                        .onEnded { value in
                            guard geo.size.width > 0, geo.size.height > 0 else { return }
                            let normX = max(0, min(geo.size.width, value.location.x)) / geo.size.width
                            let normY = max(0, min(geo.size.height, value.location.y)) / geo.size.height
                            controller.touch(normalizedX: Double(normX), normalizedY: Double(normY), down: false)
                            touchLocation = nil
                        }
                )
            }
            .aspectRatio(
                isLandscape ? (1.0 / vm.deviceType.aspectRatio) : vm.deviceType.aspectRatio,
                contentMode: .fit
            )
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
            )

            Button {
                triggerHaptic(.medium)
                controller.pressHome()
                controller.log("[hid] Home button pressed")
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.16), Color(white: 0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 52, height: 52)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                        )

                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.white.opacity(0.55), lineWidth: 1.5)
                        .frame(width: 18, height: 18)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 20)
        .background(
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(Color(white: 0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 36, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1.5)
                )
        )
    }

    private var bottomControls: some View {
        HStack(spacing: 10) {
            Button {
                showConsoleSheet = true
            } label: {
                Label("Console", systemImage: "terminal.fill")
                    .labelStyle(.iconOnly)
            }
            .help("Console")

            Button {
                triggerHaptic(.light)
                if controller.saveScreenshot() {
                    statusToast = "Screenshot saved"
                } else {
                    statusToast = "Screenshot failed"
                }
            } label: {
                Label("Screenshot", systemImage: "camera.fill")
                    .labelStyle(.iconOnly)
            }
            .help("Screenshot")

            Button {
                triggerHaptic(.light)
                if let name = controller.saveSnapshot() {
                    statusToast = "Snapshot saved: \(name)"
                } else {
                    statusToast = "Snapshot failed"
                }
            } label: {
                Label("Snapshot", systemImage: "square.and.arrow.down.on.square.fill")
                    .labelStyle(.iconOnly)
            }
            .help("Save snapshot")

            Button {
                triggerHaptic(.light)
                touchLocation = nil
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    isLandscape.toggle()
                }
                controller.log("[display] Orientation: \(isLandscape ? "Landscape" : "Portrait")")
            } label: {
                Label("Rotate", systemImage: isLandscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                    .labelStyle(.iconOnly)
            }
            .help("Toggle orientation")

            Spacer()

            Button {
                triggerHaptic(.light)
                controller.pressPower()
                controller.log("[hid] Power button pressed")
            } label: {
                Label("Power", systemImage: "power")
                    .labelStyle(.iconOnly)
            }
            .help("Power")

            Button {
                triggerHaptic(.light)
                controller.togglePause()
            } label: {
                Label(controller.paused ? "Resume" : "Pause", systemImage: controller.paused ? "play.fill" : "pause.fill")
            }
            .disabled(!controller.isRunning)

            Button(role: .destructive) {
                triggerHaptic(.heavy)
                controller.stop()
                dismiss()
            } label: {
                Label("Stop", systemImage: "xmark.circle.fill")
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.white.opacity(0.18))
        .foregroundStyle(.white)
        .controlSize(.regular)
        .font(.body.weight(.semibold))
    }
}

#Preview {
    EmulatorView(vm: VMInstance.defaultPresets[0], jitStatus: .unavailable)
}
