import SwiftUI
import UniformTypeIdentifiers

/// SASUKE's sandbox-safe file manager. It manages only app-owned Documents
/// and files the user explicitly imports through the document picker.
struct WQFilesSafeManager: View {
    @State private var currentFolder: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    @State private var entries: [URL] = []
    @State private var searchText = ""
    @State private var importing = false
    @State private var creatingFolder = false
    @State private var renaming: URL?
    @State private var nameInput = ""
    @State private var previewURL: URL?
    @State private var previewText = ""
    @State private var alertText: String?
    @State private var selectedForShare: URL?
    @Environment(\.dismiss) private var dismiss

    private let fm = FileManager.default
    private var root: URL { fm.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    private var filteredEntries: [URL] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return entries }
        return entries.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageTitle(text: "Kho tệp SASUKE")
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(.neonSoft)
                TextField("Tìm tệp hoặc thư mục", text: $searchText)
                    .font(.system(size: 12)).autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundColor(.subText)
                }
                Button { reload() } label: { Image(systemName: "arrow.clockwise") }
                    .foregroundColor(.neonSoft).accessibilityLabel("Làm mới")
            }
            .padding(10)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(spacing: 10) {
                HStack {
                    Button { goUp() } label: {
                        Label("Thư mục cha", systemImage: "arrow.up")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .disabled(currentFolder.standardizedFileURL == root.standardizedFileURL)
                    Spacer()
                    Button { creatingFolder = true; nameInput = "" } label: {
                        Label("Thư mục mới", systemImage: "folder.badge.plus")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .foregroundColor(.neonSoft)

                HStack(spacing: 8) {
                    Image(systemName: "folder.fill").foregroundColor(.neonSoft)
                    Text(relativePath).font(.system(size: 11, design: .monospaced))
                        .lineLimit(1).foregroundColor(.subText)
                    Spacer()
                    Button { importing = true } label: {
                        Image(systemName: "square.and.arrow.down").font(.system(size: 16, weight: .bold))
                    }
                    .accessibilityLabel("Nhập tệp")
                }
                .padding(10)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                if entries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "folder").font(.system(size: 30)).foregroundColor(.neonSoft)
                        Text("Thư mục trống").font(.system(size: 13, weight: .semibold))
                        Text("Nhập tệp hoặc tạo thư mục mới.")
                            .font(.system(size: 11)).foregroundColor(.subText)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                } else {
                    ForEach(filteredEntries, id: \.path) { url in
                        entryRow(url)
                        Divider().overlay(Color.neon.opacity(0.14))
                    }
                }
                Text("SASUKE chỉ quản lý dữ liệu trong sandbox của chính ứng dụng và tệp bạn chủ động chọn. Không thể tự truy cập vùng riêng tư của ứng dụng khác.")
                    .font(.system(size: 10)).foregroundColor(.subText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .glass()
        }
        .onAppear { copyBundledLocalizationIfAvailable(); copyBundledWQArchiveIfAvailable(); reload() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            importResult(result)
        }
        .alert("Thư mục mới", isPresented: $creatingFolder) {
            TextField("Tên thư mục", text: $nameInput)
            Button("Hủy", role: .cancel) {}
            Button("Tạo") { createFolder() }
        } message: { Text("Tạo trong thư mục hiện tại.") }
        .alert("Đổi tên", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Tên mới", text: $nameInput)
            Button("Hủy", role: .cancel) { renaming = nil }
            Button("Lưu") { renameItem() }
        }
        .alert("Thông báo", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("Đóng", role: .cancel) { alertText = nil }
        } message: { Text(alertText ?? "") }
        .sheet(item: Binding(get: { previewURL.map(PreviewItem.init(url:)) }, set: { previewURL = $0?.url })) { item in
            NavigationView {
                ScrollView {
                    Text(previewText.isEmpty ? "Không có bản xem trước dạng văn bản. Bạn có thể xuất tệp để mở bằng ứng dụng phù hợp." : previewText)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .background(Color(red: 0.04, green: 0.01, blue: 0.08))
                .navigationTitle(item.url.lastPathComponent)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Đóng") { previewURL = nil } } }
            }
            .preferredColorScheme(.dark)
        }
    }

    private func copyBundledLocalizationIfAvailable() {
        guard let bundled = Bundle.main.url(forResource: "Localizable", withExtension: "strings") else { return }
        let destination = root.appendingPathComponent("Localizable.strings")
        guard !fm.fileExists(atPath: destination.path) else { return }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            try fm.copyItem(at: bundled, to: destination)
        } catch {
            alertText = "Không thể đưa Localizable.strings vào Kho tệp: \\(error.localizedDescription)"
        }
    }

    /// Copies the WQ archive into SASUKE's Documents for browsing/export only.
    /// The archive is not executed and does not grant access to other apps' containers.
    private func copyBundledWQArchiveIfAvailable() {
        guard let bundled = Bundle.main.url(forResource: "WQFiles-main", withExtension: "zip") else { return }
        let destination = root.appendingPathComponent("WQFiles-main.zip")
        guard !fm.fileExists(atPath: destination.path) else { return }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            try fm.copyItem(at: bundled, to: destination)
        } catch {
            alertText = "Không thể đưa WQFiles-main.zip vào Kho tệp: \\(error.localizedDescription)"
        }
    }

    private var relativePath: String {
        let path = currentFolder.standardizedFileURL.path
        let base = root.standardizedFileURL.path
        return path == base ? "Documents" : "Documents/" + path.replacingOccurrences(of: base + "/", with: "")
    }

    @ViewBuilder private func entryRow(_ url: URL) -> some View {
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        HStack(spacing: 9) {
            Image(systemName: isDirectory ? "folder.fill" : "doc.fill")
                .foregroundColor(.neonSoft).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(isDirectory ? "Thư mục" : fileSize(url))
                    .font(.system(size: 10)).foregroundColor(.subText)
            }
            Spacer(minLength: 2)
            if isDirectory {
                Button { currentFolder = url; reload() } label: {
                    Image(systemName: "folder.badge.arrow.forward").padding(5)
                }
            } else {
                Button { showPreview(url) } label: { Image(systemName: "eye").padding(5) }
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up").padding(5) }
            }
            Menu {
                Button("Đổi tên", systemImage: "pencil") {
                    renaming = url
                    nameInput = url.lastPathComponent
                }
                if !isDirectory {
                    Button("Xem nội dung", systemImage: "doc.text.magnifyingglass") { showPreview(url) }
                }
                Button(role: .destructive) { deleteItem(url) } label: { Label("Xóa", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").padding(6)
            }
        }
        .font(.system(size: 13))
        .foregroundColor(.white)
        .contentShape(Rectangle())
    }

    private func reload() {
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let urls = try fm.contentsOfDirectory(at: currentFolder, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles])
            entries = urls.sorted {
                let a = (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                let b = (try? $1.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if a != b { return a }
                return $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
            }
        } catch { alertText = "Không đọc được thư mục: \(error.localizedDescription)" }
    }

    private func goUp() {
        guard currentFolder.standardizedFileURL != root.standardizedFileURL else { return }
        let parent = currentFolder.deletingLastPathComponent().standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        guard parent.path == rootPath || parent.path.hasPrefix(rootPath + "/") else { return }
        currentFolder = parent
        reload()
    }

    private func importResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            var count = 0
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let destination = uniqueURL(for: url.lastPathComponent)
                do { try fm.copyItem(at: url, to: destination); count += 1 }
                catch { alertText = "Không nhập được \(url.lastPathComponent): \(error.localizedDescription)" }
            }
            reload()
            if count > 0 { alertText = "Đã nhập \(count) mục." }
        case .failure(let error):
            alertText = "Lỗi nhập tệp: \(error.localizedDescription)"
        }
    }

    private func uniqueURL(for name: String) -> URL {
        let first = currentFolder.appendingPathComponent(name)
        if !fm.fileExists(atPath: first.path) { return first }
        let base = first.deletingPathExtension().lastPathComponent
        let ext = first.pathExtension
        var n = 2
        while true {
            let candidate = currentFolder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    private func createFolder() {
        let name = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
            alertText = "Tên thư mục không hợp lệ."; return
        }
        do { try fm.createDirectory(at: currentFolder.appendingPathComponent(name), withIntermediateDirectories: false); reload() }
        catch { alertText = "Không tạo được thư mục: \(error.localizedDescription)" }
    }

    private func renameItem() {
        guard let old = renaming else { return }
        let name = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
            alertText = "Tên mới không hợp lệ."; renaming = nil; return
        }
        let target = old.deletingLastPathComponent().appendingPathComponent(name)
        guard !fm.fileExists(atPath: target.path) else {
            alertText = "Đã tồn tại mục có tên này."; renaming = nil; return
        }
        do { try fm.moveItem(at: old, to: target); renaming = nil; reload() }
        catch { renaming = nil; alertText = "Không đổi tên được: \(error.localizedDescription)" }
    }

    private func deleteItem(_ url: URL) {
        do { try fm.removeItem(at: url); reload() }
        catch { alertText = "Không xóa được: \(error.localizedDescription)" }
    }

    private func showPreview(_ url: URL) {
        previewURL = url
        let ext = url.pathExtension.lowercased()
        guard ["txt", "json", "xml", "plist", "md", "log", "csv", "strings", "swift", "html"].contains(ext) else {
            previewText = "Định dạng này chưa hỗ trợ xem trước."
            return
        }

        do {
            let data = try Data(contentsOf: url)
            if ext == "json", let object = try? JSONSerialization.jsonObject(with: data),
               let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
               let formatted = String(data: pretty, encoding: .utf8) {
                previewText = formatted
                return
            }
            if ext == "strings" || ext == "plist" {
                var format = PropertyListSerialization.PropertyListFormat.binary
                if let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format),
                   let values = object as? [String: Any] {
                    previewText = values.keys.sorted().map { key in
                        let value = values[key] ?? ""
                        return "\(key) = \(value);"
                    }.joined(separator: "\\n")
                    if previewText.isEmpty { previewText = "Tệp không có mục dữ liệu dạng khóa–giá trị." }
                    return
                }
            }

            if let text = String(data: data, encoding: .utf8) {
                previewText = text
            } else {
                previewText = "Không giải mã được nội dung UTF-8 hoặc property list của tệp này."
            }
        } catch {
            previewText = "Không đọc được tệp: \\(error.localizedDescription)"
        }
    }

    private func fileSize(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

private struct PreviewItem: Identifiable {
    let url: URL
    var id: String { url.path }
}
