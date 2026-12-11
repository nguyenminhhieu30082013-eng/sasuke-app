import SwiftUI
import UniformTypeIdentifiers

/// A sandbox-safe FFVN data workspace.
/// It reads and edits only copies that the user explicitly imports into SASUKE.
struct SASUKEFilesHub: View {
    @State private var selectedSection = 0

    var body: some View {
        VStack(spacing: 12) {
            Picker("Khu vực tệp", selection: $selectedSection) {
                Text("WQ FILES").tag(0)
                Text("FFVN READER").tag(1)
            }
            .pickerStyle(.segmented)
            .tint(.neon)

            Group {
                if selectedSection == 0 {
                    WQFilesSafeManager()
                } else {
                    FFVNDataReaderView()
                }
            }
        }
    }
}

private struct FFVNDataReaderView: View {
    @State private var importing = false
    @State private var files: [URL] = []
    @State private var selectedURL: URL?
    @State private var editorText = ""
    @State private var status = "Chọn tệp hoặc thư mục dữ liệu FFVN đã xuất."
    @State private var alertText: String?
    @State private var isEditing = false

    private let fm = FileManager.default
    private var importRoot: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FFVNImports", isDirectory: true)
    }

    private let textExtensions: Set<String> = [
        "txt", "json", "xml", "plist", "strings", "csv", "tsv",
        "cfg", "ini", "log", "md", "yaml", "yml", "toml",
        "lua", "js", "swift", "h", "m", "mm", "html", "css"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text("FFVN DATA READER")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Text("Nhập bản sao lưu hoặc tệp đã xuất từ ứng dụng Files/WQ. SASUKE không tự truy cập sandbox của Free Fire.")
                    .font(.system(size: 11))
                    .foregroundColor(.subText)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    importing = true
                } label: {
                    Label("Nhập tệp / thư mục FFVN", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(LinearGradient(colors: [.neonDeep, .sharRed.opacity(0.85)], startPoint: .leading, endPoint: .trailing))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .foregroundColor(.white)
            }
            .padding(13)
            .glass()

            HStack {
                Text("DỮ LIỆU ĐÃ NHẬP")
                    .font(.system(size: 10, weight: .bold))
                    .kerning(1.2)
                    .foregroundColor(.neonSoft)
                Spacer()
                Button("Làm mới") { reloadFiles() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.neonSoft)
            }

            if files.isEmpty {
                Text("Chưa có dữ liệu. Hãy nhập một thư mục đã xuất hoặc các tệp được chia sẻ từ WQ/Files.")
                    .font(.system(size: 11))
                    .foregroundColor(.subText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .glass()
            } else {
                VStack(spacing: 0) {
                    ForEach(files, id: \.path) { url in
                        Button {
                            openFile(url)
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "doc.text")
                                    .foregroundColor(.neonSoft)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(url.lastPathComponent)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(relativeName(url))
                                        .font(.system(size: 9))
                                        .foregroundColor(.subText)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if selectedURL == url {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.okGreen)
                                }
                            }
                            .padding(9)
                            .contentShape(Rectangle())
                        }
                        Divider().overlay(Color.neon.opacity(0.15))
                    }
                }
                .padding(10)
                .glass()
                .frame(maxHeight: 220)
            }

            if let selectedURL {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedURL.lastPathComponent)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                            Text(status)
                                .font(.system(size: 9))
                                .foregroundColor(.subText)
                        }
                        Spacer()
                        Button(isEditing ? "Hủy sửa" : "Chỉnh sửa") {
                            if isEditing {
                                openFile(selectedURL)
                            } else {
                                isEditing = true
                            }
                        }
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.neonSoft)
                    }

                    if isEditing {
                        TextEditor(text: $editorText)
                            .font(.system(size: 10, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .foregroundColor(.white)
                            .frame(minHeight: 190)
                            .padding(5)
                            .background(Color.black.opacity(0.35))
                            .clipShape(RoundedRectangle(cornerRadius: 10))

                        Button {
                            saveEditedFile()
                        } label: {
                            Label("Lưu thay đổi vào bản sao SASUKE", systemImage: "square.and.arrow.down.fill")
                                .font(.system(size: 11, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.neonDeep)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .foregroundColor(.white)
                    } else {
                        ScrollView {
                            Text(editorText.isEmpty ? "Không có nội dung văn bản để hiển thị." : editorText)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.white.opacity(0.92))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(9)
                        }
                        .frame(minHeight: 150, maxHeight: 260)
                        .background(Color.black.opacity(0.35))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(12)
                .glass()
            }

            Text("Chỉ chỉnh sửa bản sao nằm trong Documents/FFVNImports. Tệp gốc bên ngoài không bị thay đổi. Định dạng nhị phân hoặc không nhận diện sẽ không được mở bằng trình soạn thảo văn bản.")
                .font(.system(size: 9))
                .foregroundColor(.subText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { reloadFiles() }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: [.item, .folder],
            allowsMultipleSelection: true
        ) { result in
            importSelection(result)
        }
        .alert("FFVN Data Reader", isPresented: Binding(
            get: { alertText != nil },
            set: { if !$0 { alertText = nil } }
        )) {
            Button("Đóng", role: .cancel) { alertText = nil }
        } message: {
            Text(alertText ?? "")
        }
    }

    private func importSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            alertText = "Không nhập được dữ liệu: \(error.localizedDescription)"
        case .success(let urls):
            do {
                try fm.createDirectory(at: importRoot, withIntermediateDirectories: true)
                var imported = 0
                for source in urls {
                    let access = source.startAccessingSecurityScopedResource()
                    defer { if access { source.stopAccessingSecurityScopedResource() } }
                    let destination = uniqueDestination(for: source.lastPathComponent)
                    try fm.copyItem(at: source, to: destination)
                    imported += 1
                }
                reloadFiles()
                status = "Đã nhập \(imported) mục vào bản sao cục bộ."
                alertText = "Đã nhập \(imported) mục. Dữ liệu gốc không bị thay đổi."
            } catch {
                alertText = "Lỗi sao chép dữ liệu: \(error.localizedDescription)"
                reloadFiles()
            }
        }
    }

    private func uniqueDestination(for name: String) -> URL {
        let initial = importRoot.appendingPathComponent(name)
        if !fm.fileExists(atPath: initial.path) { return initial }
        let base = initial.deletingPathExtension().lastPathComponent
        let ext = initial.pathExtension
        var index = 2
        while true {
            let candidateName = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            let candidate = importRoot.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    private func reloadFiles() {
        do {
            try fm.createDirectory(at: importRoot, withIntermediateDirectories: true)
            var found: [URL] = []
            if let enumerator = fm.enumerator(at: importRoot, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                for case let url as URL in enumerator {
                    let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                    if values?.isRegularFile == true { found.append(url) }
                    if found.count >= 500 { break }
                }
            }
            files = found.sorted { relativeName($0).localizedCaseInsensitiveCompare(relativeName($1)) == .orderedAscending }
        } catch {
            status = "Không liệt kê được dữ liệu: \(error.localizedDescription)"
        }
    }

    private func relativeName(_ url: URL) -> String {
        url.path.replacingOccurrences(of: importRoot.path + "/", with: "")
    }

    private func openFile(_ url: URL) {
        selectedURL = url
        isEditing = false
        do {
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            let size = values.fileSize ?? 0
            guard size <= 2 * 1024 * 1024 else {
                editorText = ""
                status = "Tệp vượt giới hạn xem văn bản 2 MB."
                return
            }
            guard textExtensions.contains(url.pathExtension.lowercased()) else {
                editorText = ""
                status = "Định dạng chưa được hỗ trợ để đọc dạng văn bản."
                return
            }
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) else {
                editorText = ""
                status = "Tệp không phải UTF-8; chưa thể mở bằng trình soạn thảo."
                return
            }
            editorText = text
            status = "Đã đọc \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))."
        } catch {
            editorText = ""
            status = "Lỗi đọc tệp: \(error.localizedDescription)"
        }
    }

    private func saveEditedFile() {
        guard let url = selectedURL else { return }
        let ext = url.pathExtension.lowercased()
        let data = Data(editorText.utf8)

        if ext == "json" {
            do {
                _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            } catch {
                alertText = "JSON không hợp lệ; chưa lưu thay đổi."
                return
            }
        } else if ext == "plist" || ext == "xml" {
            var format = PropertyListSerialization.PropertyListFormat.xml
            do {
                _ = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
            } catch {
                if ext == "plist" {
                    alertText = "Property List không hợp lệ; chưa lưu thay đổi."
                    return
                }
            }
        }

        do {
            try data.write(to: url, options: .atomic)
            isEditing = false
            status = "Đã lưu thay đổi vào bản sao SASUKE."
            reloadFiles()
            alertText = "Đã lưu thành công. Tệp gốc bên ngoài không bị thay đổi."
        } catch {
            alertText = "Không lưu được tệp: \(error.localizedDescription)"
        }
    }
}
