import SwiftUI
import UniformTypeIdentifiers
import PatchCore

struct PatchCoreManagerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showingPackagePicker = false
    @State private var showingFolderPicker = false
    @State private var importedPackageURL: URL?
    @State private var payload: PatchPackagePayload?
    @State private var targetRoot: URL?
    @State private var status = "Chọn gói 5013PATCH để xem thông tin."
    @State private var isWorking = false
    @State private var alertMessage: String?
    private let purple = Color(red: 0.66, green: 0.33, blue: 0.97)

    private var appSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SASUKE", isDirectory: true)
    }

    private func makeService(root: URL) throws -> PatchWorkspaceService {
        let backupRoot = appSupport.appendingPathComponent("5013Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backupRoot, withIntermediateDirectories: true)
        return PatchWorkspaceService(backupRoot: backupRoot) { _ in root }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard
                        actionCard(
                            icon: "doc.badge.plus",
                            title: "NẠP GÓI PATCH",
                            detail: importedPackageURL?.lastPathComponent ?? "Chọn tệp 5013PATCH từ ứng dụng Tệp",
                            action: { showingPackagePicker = true }
                        )
                        actionCard(
                            icon: "folder",
                            title: "CHỌN THƯ MỤC ĐÍCH",
                            detail: targetRoot?.lastPathComponent ?? "Chọn thư mục mà bạn có quyền truy cập",
                            action: { showingFolderPicker = true }
                        )
                        if let payload {
                            VStack(alignment: .leading, spacing: 10) {
                                sectionLabel("THÔNG TIN GÓI")
                                infoRow("Tên gói", payload.project.name)
                                infoRow("Tác giả", payload.project.author)
                                infoRow("Phiên bản schema", String(payload.schemaVersion))
                                infoRow("Số quy tắc", String(payload.project.rules.count))
                                infoRow("Bundle ID", payload.project.bundleIdentifiers.joined(separator: ", "))
                                infoRow("Định dạng", "5013PATCH đã giải mã")
                            }
                            .padding(15)
                            .panelStyle(purple: purple)

                            Button(action: applyPatch) {
                                Label("ÁP DỤNG PATCH", systemImage: "arrow.down.doc.fill")
                                    .font(.system(size: 14, weight: .heavy))
                                    .frame(maxWidth: .infinity)
                                    .padding(15)
                                    .background(purple.gradient, in: RoundedRectangle(cornerRadius: 15))
                                    .foregroundStyle(.white)
                            }
                            .disabled(targetRoot == nil || isWorking)
                            .opacity(targetRoot == nil || isWorking ? 0.45 : 1)

                            Button(action: restorePatch) {
                                Label("KHÔI PHỤC BẢN SAO LƯU", systemImage: "arrow.uturn.backward")
                                    .font(.system(size: 13, weight: .bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(14)
                                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 15))
                                    .overlay(RoundedRectangle(cornerRadius: 15).stroke(purple.opacity(0.5)))
                                    .foregroundStyle(.white)
                            }
                            .disabled(targetRoot == nil || isWorking)
                            .opacity(targetRoot == nil || isWorking ? 0.45 : 1)
                        }
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .foregroundStyle(.orange)
                            Text("PatchCore chỉ thao tác trên thư mục bạn tự chọn và được iOS cấp quyền. Ứng dụng iOS không thể tự truy cập sandbox riêng của game khác. Gói 3105PATCH mã hóa hiện chưa được core này giải mã.")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.72))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(13)
                        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange.opacity(0.35)))
                        Text(status)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if isWorking {
                            ProgressView().tint(purple).frame(maxWidth: .infinity)
                        }
                    }
                    .padding(17)
                }
            }
            .navigationTitle("5013 PATCH CORE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }.foregroundStyle(purple)
                }
            }
            .fileImporter(isPresented: $showingPackagePicker, allowedContentTypes: [.data], allowsMultipleSelection: false, onCompletion: importPackage)
            .fileImporter(isPresented: $showingFolderPicker, allowedContentTypes: [.folder], allowsMultipleSelection: false, onCompletion: selectTargetFolder)
            .alert("SASUKE PatchCore", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("Đóng", role: .cancel) { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
        }
        .tint(purple)
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 25))
                    .foregroundStyle(purple)
                Text("SASUKE")
                    .font(.system(size: 20, weight: .black, design: .serif).italic())
                    .foregroundStyle(.white)
                Spacer()
                Text("CORE 5013")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(1)
                    .foregroundStyle(purple)
            }
            Text("Quản lý gói patch, áp dụng có sao lưu và khôi phục bằng PatchCore.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.7))
            Text("SOURCE: 5013-patch-core-ios16-27.3.zip")
                .font(.system(size: 9, weight: .heavy))
                .tracking(1.0)
                .foregroundStyle(purple.opacity(0.9))
        }
        .padding(16)
        .panelStyle(purple: purple)
    }

    private func actionCard(icon: String, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(purple.opacity(0.28), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                    Text(detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.62)).lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(purple)
            }
            .padding(13)
            .panelStyle(purple: purple)
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
    }

    private func sectionLabel(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 10, weight: .heavy))
            .tracking(1.4)
            .foregroundStyle(purple)
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(key).foregroundStyle(.white.opacity(0.55))
            Spacer(minLength: 10)
            Text(value.isEmpty ? "—" : value)
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
        }
        .font(.system(size: 11, weight: .medium))
    }

    private func importPackage(_ result: Result<[URL], Error>) {
        do {
            guard let source = try result.get().first else { return }
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            let folder = appSupport.appendingPathComponent("ImportedPatches", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(UUID().uuidString + "-" + source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: destination)
            let fallbackRoot = targetRoot ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let service = try makeService(root: fallbackRoot)
            let decoded = try service.decodePackage(destination)
            importedPackageURL = destination
            payload = decoded
            status = "Đã đọc gói 5013PATCH thành công. Hãy chọn thư mục đích."
        } catch {
            payload = nil
            importedPackageURL = nil
            status = "Không thể đọc gói patch."
            alertMessage = error.localizedDescription
        }
    }

    private func selectTargetFolder(_ result: Result<[URL], Error>) {
        do {
            guard let folder = try result.get().first else { return }
            targetRoot = folder
            status = "Đã chọn thư mục đích: " + folder.lastPathComponent
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func applyPatch() {
        guard let payload, let root = targetRoot else { return }
        isWorking = true
        status = "Đang áp dụng patch và tạo journal..."
        Task { @MainActor in
            let scoped = root.startAccessingSecurityScopedResource()
            defer {
                if scoped { root.stopAccessingSecurityScopedResource() }
                isWorking = false
            }
            do {
                let service = try makeService(root: root)
                try service.apply(payload: payload) { progress in
                    DispatchQueue.main.async {
                        status = "Đang xử lý \(progress.completed)/\(progress.total): \(progress.relativePath ?? "—")"
                    }
                }
                status = "Áp dụng hoàn tất. Bản gốc và journal đã được lưu để khôi phục."
            } catch {
                status = "Áp dụng thất bại."
                alertMessage = error.localizedDescription
            }
        }
    }

    private func restorePatch() {
        guard let payload, let root = targetRoot else { return }
        isWorking = true
        status = "Đang kiểm tra journal để khôi phục..."
        Task { @MainActor in
            let scoped = root.startAccessingSecurityScopedResource()
            defer {
                if scoped { root.stopAccessingSecurityScopedResource() }
                isWorking = false
            }
            do {
                let service = try makeService(root: root)
                let receipt = try service.latestReceipt(projectID: payload.project.id)
                try service.restore(receipt: receipt)
                status = "Khôi phục hoàn tất."
            } catch {
                status = "Không thể khôi phục patch."
                alertMessage = error.localizedDescription
            }
        }
    }
}

private extension View {
    func panelStyle(purple: Color) -> some View {
        background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .background(purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(purple.opacity(0.42), lineWidth: 1))
    }
}
