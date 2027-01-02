import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var jitStatus: JITStatus = JITChecker.check()
    @State private var vms: [VMInstance] = VMInstance.defaultPresets
    @StateObject private var firmware = FirmwareManager()
    @State private var importedIPAs: [IPAMetadata] = []
    @State private var isImportingIPSW = false
    @State private var isImportingPack = false
    @State private var importError: String?
    @State private var isShowingCreateVM = false
    @State private var activeVM: VMInstance?
    @AppStorage("slirpNetworkingEnabled") private var slirpNetworkingEnabled = true
    @State private var installBanner: String?
    @State private var bannerIsDownload = false
    @State private var showRelaunchAlert = false

    private static let ipswType = UTType(filenameExtension: "ipsw") ?? .data
    private static let img3Type = UTType(filenameExtension: "img3") ?? .data

    private var ipsws: [IPSWItem] { firmware.ipsws }

    var body: some View {
        TabView {
            devicesTab
                .tabItem {
                    Label("Devices", systemImage: "iphone.gen1")
                }

            AppLibraryView(ipas: $importedIPAs, vms: vms) { ipa, vm in
                bannerIsDownload = false
                installBanner = "Staged \(ipa.appName) for \(vm.name)"
            }
            .tabItem {
                Label("Apps", systemImage: "square.stack.3d.up.fill")
            }

            AppCatalogView(importedIPAs: $importedIPAs)
                .tabItem {
                    Label("Discover", systemImage: "safari.fill")
                }

            settingsTab
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
        }
        .fullScreenCover(item: $activeVM) { vm in
            EmulatorView(vm: vm, jitStatus: jitStatus, networkEnabled: slirpNetworkingEnabled)
        }
        .alert("Relaunch Required", isPresented: $showRelaunchAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("qemu-ios can only boot one VM per app launch. Close LightTouch from the app switcher and reopen it to boot another device.")
        }
        .alert("Import Error", isPresented: .constant(importError != nil)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "Unknown error during launch")
        }
        .onAppear {
            jitStatus = JITChecker.check()
        }
        .task {
            do {
                try await firmware.prepareForLaunch()
                importError = nil
            } catch {
                importError = "Firmware prep failed: \(error.localizedDescription)"
            }
        }
        .onChange(of: firmware.ipsws) { _, items in
            for idx in vms.indices {
                if let match = items.first(where: {
                    $0.deviceType == vms[idx].deviceType && $0.iosVersion == vms[idx].iosVersion
                }) {
                    vms[idx].ipswID = match.id
                }
            }
        }
    }

    private var devicesTab: some View {
        NavigationStack {
            List {
                jitBannerSection

                if let installBanner {
                    Section {
                        HStack {
                            if bannerIsDownload {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                            Text(installBanner)
                                .font(.caption)
                            Spacer()
                            Button("Dismiss") {
                                self.installBanner = nil
                            }
                            .font(.caption2)
                        }
                    }
                }

                vmLibrarySection
                ipswLibrarySection
            }
            .navigationTitle("LightTouch iOS")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            isShowingCreateVM = true
                        } label: {
                            Label("New Virtual Machine", systemImage: "plus.rectangle.on.rectangle")
                        }

                        Button {
                            isImportingIPSW = true
                        } label: {
                            Label("Import IPSW / IMG3", systemImage: "square.and.arrow.down")
                        }

                        Button {
                            isImportingPack = true
                        } label: {
                            Label("Import Device Pack (.itbase)", systemImage: "shippingbox")
                        }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $isShowingCreateVM) {
                CreateVMSheet(ipsws: ipsws, firmware: firmware) { newVM in
                    vms.append(newVM)
                }
            }
            .fileImporter(
                isPresented: $isImportingIPSW,
                allowedContentTypes: [Self.ipswType, Self.img3Type, .data],
                allowsMultipleSelection: false
            ) { result in
                handleIPSWImport(result)
            }
            .fileImporter(
                isPresented: $isImportingPack,
                allowedContentTypes: [.folder, .package],
                allowsMultipleSelection: false
            ) { result in
                handlePackImport(result)
            }
            .alert("Import Failed", isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
        }
    }

    private var settingsTab: some View {
        NavigationStack {
            Form {
                Section("Emulation & Networking") {
                    Toggle("SLiRP User-Mode Networking", isOn: $slirpNetworkingEnabled)
                    HStack {
                        Text("JIT Status")
                        Spacer()
                        Text(jitStatus.title)
                            .foregroundStyle(jitStatus == .active ? .green : .orange)
                    }
                }
                Section("Storage") {
                    Text("IPAs: Documents/IPAs/")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Firmware: Documents/Firmware/")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }

    private var jitBannerSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: jitStatus == .active ? "bolt.fill" : "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(jitStatus == .active ? .green : .orange)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    Text(jitStatus.title)
                        .font(.headline)
                    Text(jitStatus.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    jitStatus = JITChecker.check()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 4)
        }
    }

    private var vmLibrarySection: some View {
        Section("Devices") {
            ForEach(vms) { vm in
                let packReady = PreparedDevice.hasBundledDevice(for: vm)
                let boardSupported = vm.deviceType.boardID.flatMap { kQemuBoards[$0] } != nil
                HStack(spacing: 12) {
                    Image(systemName: vm.deviceType.systemIcon)
                        .font(.title2)
                        .foregroundStyle(packReady ? .green : .secondary)
                        .frame(width: 32)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(vm.name)
                            .font(.headline)
                        Text("\(vm.deviceType.rawValue) • iOS \(vm.iosVersion) • \(Int(vm.deviceType.resolution.width))×\(Int(vm.deviceType.resolution.height))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(packReady ? "Ready to boot" : (boardSupported ? "Needs prepared device pack (.itbase)" : "No qemu-ios machine for this device yet"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(packReady ? .green : .orange)
                    }

                    Spacer()

                    Button(packReady ? "Launch" : "Info") {
                        if QemuBridge.shared.hasStartedEngine {
                            showRelaunchAlert = true
                            return
                        }
                        let target: VMInstance
                        if let idx = vms.firstIndex(where: { $0.id == vm.id }) {
                            vms[idx].lastRunAt = Date()
                            target = vms[idx]
                        } else {
                            target = vm
                        }
                        if !PreparedDevice.hasBundledDevice(for: target) {
                            if firmware.downloadedFirmware(for: target.deviceType, iosVersion: target.iosVersion) == nil {
                                if firmware.downloadFirmware(for: target.deviceType, iosVersion: target.iosVersion) {
                                    bannerIsDownload = true
                                    installBanner = "Downloading IPSW for \(target.deviceType.rawValue) iOS \(target.iosVersion)... (IPSW alone is not bootable; a prepared .itbase pack is still required)"
                                }
                            }
                            let bundled = PreparedDevice.bundledPacks().map { "\($0.board) iOS \($0.version)" }.joined(separator: ", ")
                            importError = "No prepared device pack (.itbase) is available for \(target.deviceType.rawValue) iOS \(target.iosVersion). Bundled/imported packs: \(bundled.isEmpty ? "none" : bundled). qemu-ios needs a prepared NAND+NOR+iBoot .itbase (not just an IPSW). You can import a .itbase via the + menu."
                            return
                        }
                        activeVM = target
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(packReady ? .accentColor : .gray)
                    .controlSize(.small)
                }
                .padding(.vertical, 4)
            }
            .onDelete { offsets in
                vms.remove(atOffsets: offsets)
            }
        }
    }

    private var ipswLibrarySection: some View {
        Section("IPSW & Firmware Library") {
            if firmware.isDownloading {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(firmware.statusMessage ?? "Downloading firmware...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let progress = firmware.downloadProgress {
                        ProgressView(value: progress) {
                            EmptyView()
                        } currentValueLabel: {
                            Text("\(Int(progress * 100))%")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
            } else if let error = firmware.downloadError {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Firmware download failed", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        firmware.retryFailedDownload()
                    } label: {
                        Label("Retry Download", systemImage: "arrow.clockwise")
                    }
                }
                .padding(.vertical, 4)
            }

            if ipsws.isEmpty {
                if !firmware.isDownloading {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No IPSW or IMG3 files imported")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button {
                            isImportingIPSW = true
                        } label: {
                            Label("Import IPSW / IMG3", systemImage: "square.and.arrow.down")
                        }
                        if firmware.downloadError == nil {
                            Button {
                                firmware.downloadDefaultFirmware()
                            } label: {
                                Label(
                                    "Download \(RemoteFirmware.defaultFirstLaunch.displayName) IPSW",
                                    systemImage: "arrow.down.circle"
                                )
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                ForEach(ipsws) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.fileName)
                                .font(.subheadline.weight(.medium))
                            Text("\(item.deviceType.rawValue) • iOS \(item.iosVersion) • \(item.formattedSize)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .onDelete { offsets in
                    firmware.removeIPSWs(at: offsets)
                }
            }
        }
    }

    private func handleIPSWImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            guard let sourceURL = urls.first else { return }
            let didStart = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if didStart { sourceURL.stopAccessingSecurityScopedResource() }
            }

            do {
                _ = try firmware.importFirmware(from: sourceURL)
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    private func handlePackImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            guard let sourceURL = urls.first else { return }
            let didStart = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if didStart { sourceURL.stopAccessingSecurityScopedResource() }
            }
            do {
                let fm = FileManager.default
                guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
                    throw NSError(domain: "LightTouch", code: 1, userInfo: [NSLocalizedDescriptionKey: "Documents unavailable"])
                }
                let destDir = docs.appendingPathComponent("Devices", isDirectory: true)
                try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
                let dest = destDir.appendingPathComponent(sourceURL.lastPathComponent, isDirectory: true)
                if fm.fileExists(atPath: dest.path) {
                    try fm.removeItem(at: dest)
                }
                try fm.copyItem(at: sourceURL, to: dest)
                bannerIsDownload = false
                installBanner = "Imported device pack \(sourceURL.lastPathComponent)"
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

private struct CreateVMSheet: View {
    @Environment(\.dismiss) private var dismiss

    let ipsws: [IPSWItem]
    @ObservedObject var firmware: FirmwareManager
    let onCreate: (VMInstance) -> Void

    @State private var name: String = ""
    @State private var selectedDevice: DeviceType = .iphone4
    @State private var selectedIOSVersion: String = DeviceType.iphone4.supportedIOSVersions.first ?? "6.1.3"
    @State private var selectedIPSWID: UUID?

    private var matchingRemote: RemoteFirmware? {
        FirmwareCatalog.firmware(for: selectedDevice, iosVersion: selectedIOSVersion)
    }

    private var matchingIPSW: IPSWItem? {
        if let remote = matchingRemote {
            return ipsws.first { $0.fileName == remote.fileName }
        }
        return ipsws.first { $0.deviceType == selectedDevice && $0.iosVersion == selectedIOSVersion }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Virtual Machine") {
                    TextField("VM Name (optional)", text: $name)

                    Picker("Device", selection: $selectedDevice) {
                        ForEach(DeviceType.allCases) { device in
                            Label(device.rawValue, systemImage: device.systemIcon)
                                .tag(device)
                        }
                    }
                    .onChange(of: selectedDevice) { _, newDevice in
                        if !newDevice.supportedIOSVersions.contains(selectedIOSVersion) {
                            selectedIOSVersion = newDevice.supportedIOSVersions.first ?? "3.1.3"
                        }
                        syncSelection()
                    }

                    Picker("iOS Version", selection: $selectedIOSVersion) {
                        ForEach(selectedDevice.supportedIOSVersions, id: \.self) { version in
                            Text("iOS \(version)").tag(version)
                        }
                    }
                    .onChange(of: selectedIOSVersion) { _, _ in
                        syncSelection()
                    }
                }

                Section("Firmware (IPSW / IMG3)") {
                    Picker("IPSW", selection: $selectedIPSWID) {
                        Text("None (Boot without IPSW)").tag(UUID?.none)
                        ForEach(ipsws) { item in
                            Text("\(item.fileName) (iOS \(item.iosVersion))")
                                .tag(UUID?.some(item.id))
                        }
                    }

                    if let remote = matchingRemote {
                        if let installed = matchingIPSW {
                            Label("\(remote.displayName) firmware ready (\(installed.formattedSize))", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        } else if firmware.isDownloading && firmware.activeFirmware == remote {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text(firmware.statusMessage ?? "Downloading \(remote.fileName)...")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if let progress = firmware.downloadProgress {
                                    ProgressView(value: progress)
                                }
                            }
                        } else {
                            Button {
                                _ = firmware.downloadFirmware(for: selectedDevice, iosVersion: selectedIOSVersion)
                            } label: {
                                Label(
                                    "Download \(remote.displayName) IPSW\(remote.formattedSize.map { " (\($0))" } ?? "")",
                                    systemImage: "arrow.down.circle"
                                )
                            }
                        }
                    } else {
                        Text("No downloadable IPSW for this device/version. Import one manually.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Hardware Summary") {
                    LabeledContent("SoC", value: selectedDevice.socName)
                    LabeledContent(
                        "Resolution",
                        value: "\(Int(selectedDevice.resolution.width))×\(Int(selectedDevice.resolution.height))"
                    )
                }
            }
            .navigationTitle("New Virtual Machine")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                syncSelection()
            }
            .onChange(of: firmware.ipsws) { _, _ in
                syncSelection()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let resolvedIPSWID = selectedIPSWID ?? matchingIPSW?.id
                        if matchingIPSW == nil && matchingRemote != nil {
                            _ = firmware.downloadFirmware(for: selectedDevice, iosVersion: selectedIOSVersion)
                        }
                        let vm = VMInstance(
                            id: UUID(),
                            name: trimmed.isEmpty ? "\(selectedDevice.rawValue) (iOS \(selectedIOSVersion))" : trimmed,
                            deviceType: selectedDevice,
                            iosVersion: selectedIOSVersion,
                            ipswID: resolvedIPSWID,
                            lastRunAt: nil
                        )
                        onCreate(vm)
                        dismiss()
                    }
                }
            }
        }
    }

    private func syncSelection() {
        selectedIPSWID = matchingIPSW?.id
    }
}

#Preview {
    ContentView()
}
