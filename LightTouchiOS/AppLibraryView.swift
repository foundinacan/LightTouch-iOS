import SwiftUI
import UniformTypeIdentifiers

struct AppLibraryView: View {
    @Binding var ipas: [IPAMetadata]
    let vms: [VMInstance]
    var onInstallToVM: (IPAMetadata, VMInstance) -> Void

    @State private var isImportingIPA = false
    @State private var selectedIPAForInstall: IPAMetadata?
    @State private var importError: String?
    @State private var deleteError: String?
    @State private var searchText = ""

    private static let ipaType = UTType(filenameExtension: "ipa") ?? .data

    private var filteredIPAs: [IPAMetadata] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return ipas }
        return ipas.filter {
            $0.appName.localizedCaseInsensitiveContains(query) ||
            $0.bundleID.localizedCaseInsensitiveContains(query) ||
            $0.version.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if ipas.isEmpty {
                    ContentUnavailableView(
                        "No IPAs Imported",
                        systemImage: "square.stack.3d.up.slash",
                        description: Text("Import a decrypted 32-bit .ipa or download one from the Discover tab.")
                    )
                } else if filteredIPAs.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    ForEach(filteredIPAs) { ipa in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(ipa.appName)
                                    .font(.headline)
                                Spacer()
                                Text(ipa.isCompatible ? "32-bit OK" : "Unsupported")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(ipa.isCompatible ? Color.green.opacity(0.18) : Color.red.opacity(0.18))
                                    .foregroundStyle(ipa.isCompatible ? .green : .red)
                                    .clipShape(Capsule())
                            }

                            Text("\(ipa.bundleID) • v\(ipa.version) • \(ipa.formattedSize)")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Text(ipa.compatibilityNote)
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            HStack {
                                Spacer()
                                Button {
                                    selectedIPAForInstall = ipa
                                } label: {
                                    Label("Install to VM", systemImage: "iphone.and.arrow.forward")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(!ipa.isCompatible || vms.isEmpty)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete(perform: deleteIPAs)
                }
            }
            .navigationTitle("Apps")
            .searchable(text: $searchText, prompt: "Search apps or bundle IDs")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isImportingIPA = true
                    } label: {
                        Label("Import IPA", systemImage: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $isImportingIPA,
                allowedContentTypes: [Self.ipaType, .data],
                allowsMultipleSelection: false
            ) { result in
                handleIPAImport(result)
            }
            .confirmationDialog(
                "Install \(selectedIPAForInstall?.appName ?? "App") to VM",
                isPresented: Binding(
                    get: { selectedIPAForInstall != nil },
                    set: { if !$0 { selectedIPAForInstall = nil } }
                ),
                titleVisibility: .visible
            ) {
                ForEach(vms) { vm in
                    Button("\(vm.name) (iOS \(vm.iosVersion))") {
                        if let ipa = selectedIPAForInstall {
                            onInstallToVM(ipa, vm)
                        }
                        selectedIPAForInstall = nil
                    }
                }
                Button("Cancel", role: .cancel) {
                    selectedIPAForInstall = nil
                }
            }
            .alert("Import Failed", isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
            .alert("Delete Failed", isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteError ?? "")
            }
        }
    }

    private func deleteIPAs(at offsets: IndexSet) {
        let targets = offsets.map { filteredIPAs[$0] }
        var removedIDs = Set<UUID>()

        for ipa in targets {
            do {
                if FileManager.default.fileExists(atPath: ipa.filePath) {
                    try FileManager.default.removeItem(atPath: ipa.filePath)
                }
                removedIDs.insert(ipa.id)
            } catch {
                deleteError = "Could not delete \(ipa.fileName): \(error.localizedDescription)"
            }
        }

        if !removedIDs.isEmpty {
            ipas.removeAll { removedIDs.contains($0.id) }
        }
    }

    private func handleIPAImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            guard let sourceURL = urls.first else { return }
            guard sourceURL.pathExtension.lowercased() == "ipa" else {
                importError = "Selected file is not a .ipa archive."
                return
            }

            let didStart = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if didStart { sourceURL.stopAccessingSecurityScopedResource() }
            }

            guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                importError = "Unable to locate the app Documents directory."
                return
            }

            do {
                let ipasDir = docs.appendingPathComponent("IPAs", isDirectory: true)
                try FileManager.default.createDirectory(at: ipasDir, withIntermediateDirectories: true)

                let destURL = ipasDir.appendingPathComponent(sourceURL.lastPathComponent)
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.copyItem(at: sourceURL, to: destURL)

                let meta = IPAParser.parse(url: destURL)
                ipas.removeAll { $0.filePath == destURL.path }
                ipas.append(meta)
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}
