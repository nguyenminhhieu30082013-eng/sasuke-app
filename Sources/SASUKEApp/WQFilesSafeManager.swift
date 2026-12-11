import SwiftUI
import UniformTypeIdentifiers

/// Safe file workspace for documents the user explicitly imports into SASUKE.
/// iOS does not grant this app automatic access to another app's private container.
struct WQFilesSafeManager: View {
    @State private var files: [URL] = []
    @State private var showingImporter = false
    @State private var message = ""

    private var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WQImports", isDirectory: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("WQ FILES")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                    Text("Quản lý bản sao tệp do bạn chọn và nhập vào SASUKE.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 25))
                    .foregroundColor(.purple)
            }

            Button {
                showingImporter = true
            } label: {
                Label("Nhập tệp từ iPhone", systemImage: "square.and.arrow.down")
                    .font(.system(size: 13, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color.purple.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .foregroundColor(.white)

            if files.isEmpty {
                Text("Chưa có tệp. Hãy chọn tệp đã xuất hoặc được chia sẻ từ ứng dụng Files.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 10)
            } else {
                ForEach(files, id: \.path) { url in
                    HStack(spacing: 8) {
                        Image(systemName: "doc.fill")
                            .foregroundColor(.purple)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(sizeDescription(for: url))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 4)
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                                .padding(6)
                        }
                        Button(role: .destructive) {
                            remove(url)
                        } label: {
                            Image(systemName: "trash")
                                .padding(6)
                        }
                        .buttonStyle(.plain)
                    }
                    Divider().overlay(Color.purple.opacity(0.2))
                }
            }

            if !message.isEmpty {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(.purple.opacity(0.95))
            }

            Text("SASUKE chỉ thao tác trên tệp bạn đã chọn và bản sao lưu trong vùng riêng của ứng dụng; không tự truy cập sandbox riêng của Free Fire.")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color.black.opacity(0.24))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .onAppear(perform: reload)
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            importSelection(result)
        }
    }

    private func reload() {
        do {
            try FileManager.default.createDirectory(
                at: folder,
                withIntermediateDirectories: true
            )
            files = try FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            ).sorted {
                $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
            }
        } catch {
            message = "Không đọc được kho tệp: \(error.localizedDescription)"
        }
    }

    private func importSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            var imported = 0
            for source in urls {
                let hasAccess = source.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess { source.stopAccessingSecurityScopedResource() }
                }

                let destination = uniqueDestination(for: source.lastPathComponent)
                do {
                    try FileManager.default.copyItem(at: source, to: destination)
                    imported += 1
                } catch {
                    message = "Không nhập được \(source.lastPathComponent): \(error.localizedDescription)"
                }
            }
            reload()
            if imported > 0 {
                message = "Đã nhập \(imported) mục vào kho WQ FILES của SASUKE."
            }
        case .failure(let error):
            message = "Lỗi nhập tệp: \(error.localizedDescription)"
        }
    }

    private func uniqueDestination(for name: String) -> URL {
        let original = folder.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: original.path) {
            return original
        }

        let base = original.deletingPathExtension().lastPathComponent
        let ext = original.pathExtension
        var index = 2
        while true {
            let candidateName = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            let candidate = folder.appendingPathComponent(candidateName)
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }

    private func sizeDescription(for url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if values?.isDirectory == true { return "Thư mục" }
        let size = Int64(values?.fileSize ?? 0)
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
            message = "Đã xóa \(url.lastPathComponent)."
            reload()
        } catch {
            message = "Không xóa được tệp: \(error.localizedDescription)"
        }
    }
}
