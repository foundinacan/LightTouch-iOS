import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var jitStatus: JITStatus = JITChecker.check()
    @State private var vms: [VMInstance] = VMInstance.defaultPresets
    @State private var ipsws: [IPSWItem] = []
    @State private var importedIPAs: [IPAMetadata] = []
    @State private var isImportingIPSW = false
    @State private var isShowingCreateVM = false
    @State private var importError: String?
    @State private var activeVM: VMInstance?
    @AppStorage("slirpNetworkingEnabled") private var slirpNetworkingEnabled = true
    @State private var installBanner: String?

    private static let ipswType = UTType(filenameExtension: "ipsw") ?? .data
    private static let img3Type = UTType(filenameExtension: "img3") ?? .data

    var body: some View {
        TabView {
            devicesTab
                .tabItem {
                    Label("Devices", systemImage: "iphone.gen1")
                }

            AppLibraryView(ipas: $importedIPAs, vms: vms) { ipa, vm in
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
        .onAppear {
            jitStatus = JITChecker.check()
        }
    }

    private var devicesTab: some View {
        NavigationStack {
            List {
                jitBannerSection

                if let installBanner {
                    Section {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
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
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $isShowingCreateVM) {
                CreateVMSheet(ipsws: ipsws) { newVM in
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
                HStack(spacing: 12) {
                    Image(systemName: vm.deviceType.systemIcon)
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .frame(width: 32)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.name)
                            .font(.headline)
                        Text("\(vm.deviceType.rawValue) • iOS \(vm.iosVersion) • \(Int(vm.deviceType.resolution.width))×\(Int(vm.deviceType.resolution.height))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Launch") {
                        if let idx = vms.firstIndex(where: { $0.id == vm.id }) {
                            vms[idx].lastRunAt = Date()
                            activeVM = vms[idx]
                        } else {
                            activeVM = vm
                        }
                    }
                    .buttonStyle(.borderedProminent)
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
            if ipsws.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No IPSW or IMG3 files imported")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        isImportingIPSW = true
                    } label: {
                        Label("Import IPSW / IMG3", systemImage: "square.and.arrow.down")
                    }
                }
                .padding(.vertical, 4)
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
                    ipsws.remove(atOffsets: offsets)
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
                guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                    importError = "Unable to access Documents directory."
                    return
                }
                let firmwareDir = docs.appendingPathComponent("Firmware", isDirectory: true)
                try FileManager.default.createDirectory(at: firmwareDir, withIntermediateDirectories: true)

                let destURL = firmwareDir.appendingPathComponent(sourceURL.lastPathComponent)
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.copyItem(at: sourceURL, to: destURL)

                let attrs = try FileManager.default.attributesOfItem(atPath: destURL.path)
                let size = (attrs[.size] as? Int64) ?? 0

                let newItem = IPSWItem(
                    id: UUID(),
                    fileName: sourceURL.lastPathComponent,
                    relativePath: "Firmware/\(sourceURL.lastPathComponent)",
                    deviceType: .ipod2g,
                    iosVersion: "3.1.3",
                    fileSizeBytes: size,
                    importedAt: Date()
                )
                ipsws.append(newItem)
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

private struct CreateVMSheet: View {
    @Environment(\.dismiss) private var dismiss

    let ipsws: [IPSWItem]
    let onCreate: (VMInstance) -> Void

    @State private var name: String = ""
    @State private var selectedDevice: DeviceType = .iphone4
    @State private var selectedIOSVersion: String = DeviceType.iphone4.supportedIOSVersions.first ?? "6.1.3"
    @State private var selectedIPSWID: UUID?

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
                    }

                    Picker("iOS Version", selection: $selectedIOSVersion) {
                        ForEach(selectedDevice.supportedIOSVersions, id: \.self) { version in
                            Text("iOS \(version)").tag(version)
                        }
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let vm = VMInstance(
                            id: UUID(),
                            name: trimmed.isEmpty ? "\(selectedDevice.rawValue) (iOS \(selectedIOSVersion))" : trimmed,
                            deviceType: selectedDevice,
                            iosVersion: selectedIOSVersion,
                            ipswID: selectedIPSWID,
                            lastRunAt: nil
                        )
                        onCreate(vm)
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
