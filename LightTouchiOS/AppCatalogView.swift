import SwiftUI

struct CatalogAppItem: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let developer: String
    let version: String
    let minOS: String
    let description: String
    let downloadURL: String

    static let curatedFallback: [CatalogAppItem] = [
        CatalogAppItem(
            id: "super-monkey-ball-lite",
            name: "Classic Open-Source Demo",
            developer: "LightTouch Community",
            version: "1.0",
            minOS: "3.1.3",
            description: "Sample 32-bit iPhone OS 3.x test bundle.",
            downloadURL: "https://example.com/demo.ipa"
        ),
        CatalogAppItem(
            id: "retro-tetris",
            name: "Retro Blocks (32-bit)",
            developer: "OpenPreservation",
            version: "1.2",
            minOS: "4.0",
            description: "Classic falling-blocks game for iPhone OS 3–6.",
            downloadURL: "https://example.com/retro-blocks.ipa"
        )
    ]
}

struct AppCatalogView: View {
    @Binding var importedIPAs: [IPAMetadata]
    @AppStorage("customRepoURLs") private var customRepoURLsData: Data = Data()
    @State private var catalog: [CatalogAppItem] = CatalogAppItem.curatedFallback
    @State private var isLoading = false
    @State private var downloadProgress: Double?
    @State private var showDownloadSheet = false
    @State private var showAddRepoSheet = false
    @State private var customURLText = ""
    @State private var newRepoURLText = ""
    @State private var statusMessage: String?

    private var customRepoURLs: [String] {
        (try? JSONDecoder().decode([String].self, from: customRepoURLsData)) ?? []
    }

    private func saveCustomRepoURLs(_ urls: [String]) {
        if let data = try? JSONEncoder().encode(urls) {
            customRepoURLsData = data
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if isLoading || statusMessage != nil {
                    Section {
                        if isLoading {
                            VStack(alignment: .leading, spacing: 6) {
                                if let progress = downloadProgress {
                                    ProgressView(value: progress) {
                                        Text(statusMessage ?? "Downloading...")
                                            .font(.caption)
                                    } currentValueLabel: {
                                        Text("\(Int(progress * 100))%")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                } else {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                            .controlSize(.small)
                                        Text(statusMessage ?? "Working...")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        } else if let statusMessage {
                            Text(statusMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Custom Repositories") {
                    if customRepoURLs.isEmpty {
                        Text("No custom repo URLs saved.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(customRepoURLs, id: \.self) { repoURL in
                            HStack {
                                Text(repoURL)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button("Fetch") {
                                    Task { await fetchRepo(from: repoURL) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(isLoading)
                            }
                        }
                        .onDelete { indexSet in
                            var updated = customRepoURLs
                            updated.remove(atOffsets: indexSet)
                            saveCustomRepoURLs(updated)
                        }
                    }

                    Button {
                        newRepoURLText = ""
                        showAddRepoSheet = true
                    } label: {
                        Label("Add Repo URL", systemImage: "plus.circle")
                    }
                    .disabled(isLoading)
                }

                Section("Curated Classic & Open-Source IPAs") {
                    ForEach(catalog) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "app.badge.fill")
                                .font(.title2)
                                .foregroundStyle(.tint)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name)
                                    .font(.headline)
                                Text("\(item.developer) • v\(item.version) • iOS \(item.minOS)+")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(item.description)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button("Get") {
                                Task { await downloadIPA(from: item.downloadURL, suggestedName: "\(item.id).ipa") }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(isLoading)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Discover")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showDownloadSheet = true
                    } label: {
                        Label("Download URL", systemImage: "link.badge.plus")
                    }
                    .disabled(isLoading)
                }
            }
            .sheet(isPresented: $showDownloadSheet) {
                NavigationStack {
                    Form {
                        Section("Direct .ipa URL") {
                            TextField("https://example.com/app.ipa", text: $customURLText)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .navigationTitle("Download IPA")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showDownloadSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Download") {
                                let urlStr = customURLText.trimmingCharacters(in: .whitespacesAndNewlines)
                                showDownloadSheet = false
                                Task { await downloadIPA(from: urlStr, suggestedName: nil) }
                            }
                            .disabled(customURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
                        }
                    }
                }
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showAddRepoSheet) {
                NavigationStack {
                    Form {
                        Section("Catalog JSON URL") {
                            TextField("https://example.com/catalog.json", text: $newRepoURLText)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .navigationTitle("Add Custom Repo")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showAddRepoSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                let urlStr = newRepoURLText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if let url = validatedHTTPURL(from: urlStr) {
                                    var updated = customRepoURLs
                                    if !updated.contains(url.absoluteString) {
                                        updated.append(url.absoluteString)
                                        saveCustomRepoURLs(updated)
                                    }
                                    showAddRepoSheet = false
                                    Task { await fetchRepo(from: url.absoluteString) }
                                } else {
                                    statusMessage = "Invalid repo URL: \(urlStr)"
                                    showAddRepoSheet = false
                                }
                            }
                            .disabled(newRepoURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
    }

    private func validatedHTTPURL(from urlString: String) -> URL? {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              url.host != nil else {
            return nil
        }
        return url
    }

    @MainActor
    private func fetchRepo(from urlString: String) async {
        guard let url = validatedHTTPURL(from: urlString) else {
            statusMessage = "Invalid repo URL: \(urlString)"
            return
        }
        isLoading = true
        downloadProgress = nil
        statusMessage = "Fetching \(url.host ?? urlString)..."
        defer { isLoading = false }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                statusMessage = "Repo fetch failed: HTTP \(http.statusCode)"
                return
            }
            let items = try JSONDecoder().decode([CatalogAppItem].self, from: data)
            let existingIDs = Set(CatalogAppItem.curatedFallback.map(\.id))
            let merged = CatalogAppItem.curatedFallback + items.filter { !existingIDs.contains($0.id) }
            catalog = merged
            statusMessage = "Loaded \(items.count) app(s) from \(url.host ?? "repo")."
        } catch {
            statusMessage = "Repo fetch failed: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func downloadIPA(from urlString: String, suggestedName: String?) async {
        guard let url = validatedHTTPURL(from: urlString) else {
            statusMessage = "Invalid URL: \(urlString)"
            return
        }
        isLoading = true
        downloadProgress = nil
        statusMessage = "Downloading \(url.lastPathComponent.isEmpty ? "IPA" : url.lastPathComponent)..."
        defer {
            isLoading = false
            downloadProgress = nil
        }

        do {
            let (asyncBytes, response) = try await URLSession.shared.bytes(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                statusMessage = "Download failed: HTTP \(http.statusCode)"
                return
            }

            guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                statusMessage = "Download failed: Documents directory unavailable."
                return
            }
            let ipasDir = docs.appendingPathComponent("IPAs", isDirectory: true)
            try FileManager.default.createDirectory(at: ipasDir, withIntermediateDirectories: true)

            let rawName = suggestedName ?? url.lastPathComponent
            let baseName = (rawName.isEmpty || rawName == "/") ? "downloaded.ipa" : rawName
            let fileName = baseName.lowercased().hasSuffix(".ipa") ? baseName : "\(baseName).ipa"
            let destURL = ipasDir.appendingPathComponent(fileName)
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ipa")

            FileManager.default.createFile(atPath: tempURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tempURL)
            defer {
                try? handle.close()
                try? FileManager.default.removeItem(at: tempURL)
            }

            let expectedLength = response.expectedContentLength
            var received: Int64 = 0
            var buffer = Data()
            buffer.reserveCapacity(65_536)

            for try await byte in asyncBytes {
                buffer.append(byte)
                received += 1
                if buffer.count >= 65_536 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                    if expectedLength > 0 {
                        downloadProgress = min(Double(received) / Double(expectedLength), 1.0)
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            try handle.close()

            if expectedLength > 0 {
                downloadProgress = 1.0
            }

            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: destURL)

            let meta = IPAParser.parse(url: destURL)
            importedIPAs.append(meta)
            statusMessage = "Saved \(meta.appName) to Documents/IPAs/"
        } catch {
            statusMessage = "Download failed: \(error.localizedDescription)"
        }
    }
}
