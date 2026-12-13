import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var appState: AppState
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @State private var carrierPickerMode: CarrierPickerMode?
    @State private var carrierRevision = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        AppLogo()

                        VStack(alignment: .leading, spacing: 3) {
                            Text("SASUKE SBX").font(.headline)
                            Text(language.text("common.version", appVersion))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Picker(language.text("settings.language"), selection: $languageCode) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.displayName).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } header: { Text(language.text("settings.language")) }

                Section {
                    LabeledContent(language.text("sandbox.status")) {
                        Text(appState.exploitStatus.displayText)
                            .foregroundStyle(appState.exploitStatus.isSuccess ? Color.green : Color.secondary)
                    }
                    Button(language.text("sandbox.retry")) {
                        appState.retry()
                    }
                    .disabled(appState.exploitRunning || appState.exploitStatus.isSuccess)
                    if let error = appState.exploitErrorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    }
                } header: { Text(language.text("sandbox.title")) } footer: {
                    Text(language.text("sandbox.footer"))
                }

                Section {
                    Button {
                        openCarrierPicker(.folder)
                    } label: {
                        Label(language.text("settings.carrier_pick_folder"), systemImage: "folder.badge.plus")
                    }
                    Button {
                        openCarrierPicker(.file)
                    } label: {
                        Label(language.text("settings.carrier_pick_file"), systemImage: "doc.badge.plus")
                    }
                    Button {
                        openFilesApp()
                    } label: {
                        Label(language.text("settings.carrier_open_files"), systemImage: "folder")
                    }
                    Text(carrierStatusText)
                        .font(.caption)
                        .foregroundStyle(carrierStatusColor)
                    if SandboxEscape.hasSavedCarrierBookmark {
                        Button(role: .destructive) {
                            SandboxEscape.clearCarrierBookmark()
                            appState.exploitErrorMessage = nil
                            carrierRevision += 1
                        } label: {
                            Text(language.text("settings.carrier_clear"))
                        }
                    }
                } header: {
                    Text(language.text("settings.carrier_title"))
                } footer: {
                    Text(language.text("settings.carrier_footer"))
                }

                Section {
                    LabeledContent(language.text("dashboard.hardware_model"), value: AppInfo.displayMachineName)
                    LabeledContent(language.text("settings.ios_version"), value: "\(AppInfo.osVersion) (\(AppInfo.osBuild))")
                } header: { Text(language.text("common.device")) }

                Section {
                    HStack {
                        Text(language.text("settings.current_version"))
                        Spacer()
                        Text(language.text(appState.isSupported ? "settings.supported" : "settings.unsupported"))
                            .foregroundStyle(appState.isSupported ? Color.green : Color.red)
                    }
                    LabeledContent("hotd0g", value: ExploitSupportPolicy.upstreamHotd0gRange)
                } header: {
                    Text(language.text("settings.verified_versions"))
                } footer: {
                    Text(language.text("settings.supported_versions_footer"))
                }

            }
            .tint(AppTheme.accent)
            .navigationTitle(language.text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(language.text("common.done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(item: $carrierPickerMode) { mode in
                CarrierDocumentPicker(
                    contentTypes: mode.contentTypes
                ) { url in
                    carrierPickerMode = nil
                    if let url {
                        handleCarrierURL(url)
                    }
                }
            }
        }
    }

    // MARK: - Carrier picker

    private var carrierStartDirectory: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    private func openCarrierPicker(_ mode: CarrierPickerMode) {
        _ = ensureCarrierSampleFile()
        carrierPickerMode = mode
    }

    @discardableResult
    private func ensureCarrierSampleFile() -> URL? {
        guard let directory = carrierStartDirectory else { return nil }
        let url = directory.appendingPathComponent("carrier-3105.txt")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? Data("3105 carrier\n".utf8).write(to: url, options: .atomic)
        }
        return url
    }

    private func openFilesApp() {
        guard let url = URL(string: "shareddocuments://") else { return }
        UIApplication.shared.open(url)
    }

    private func handleCarrierURL(_ url: URL) {
        let started = url.startAccessingSecurityScopedResource()
        defer {
            if started { url.stopAccessingSecurityScopedResource() }
        }
        // Full bookmarks carry the FileProvider record; the minimal flavour is
        // a second chance for iOS builds that refuse the full one.
        let optionSets: [URL.BookmarkCreationOptions] = [[], .minimalBookmark]
        var lastError: Error?
        for options in optionSets {
            do {
                let data = try url.bookmarkData(
                    options: options,
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )
                if SandboxEscape.setCarrierBookmark(data) {
                    appState.exploitErrorMessage = nil
                    carrierRevision += 1
                    log("settings: carrier saved (kind=\(SandboxEscape.carrierKind))")
                    appState.retry()
                    return
                }
            } catch {
                lastError = error
            }
        }
        appState.exploitErrorMessage = lastError?.localizedDescription
            ?? language.text("settings.carrier_error")
    }

    private var carrierStatusText: String {
        _ = carrierRevision
        switch SandboxEscape.carrierKind {
        case 1:
            return language.text("settings.carrier_kind_fp")
        case 2:
            return language.text("settings.carrier_kind_local")
        default:
            return SandboxEscape.hasSavedCarrierBookmark
                ? language.text("settings.carrier_saved")
                : language.text("settings.carrier_missing")
        }
    }

    private var carrierStatusColor: Color {
        switch SandboxEscape.carrierKind {
        case 1: return .green
        case 2: return .orange
        default: return .secondary
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "AppReleaseDisplayVersion") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "1.0"
    }
}

private enum CarrierPickerMode: String, Identifiable {
    case folder
    case file

    var id: String { rawValue }

    var contentTypes: [UTType] {
        switch self {
        case .folder:
            return [.folder]
        case .file:
            return [.data, .content]
        }
    }
}

private struct CarrierDocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: contentTypes,
            asCopy: false
        )
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: (URL?) -> Void

        init(onPick: @escaping (URL?) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}
