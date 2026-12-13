import SwiftUI
import UIKit

@main
struct ThreeOneOSFiveApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var patchDraftCoordinator = PatchDraftCoordinator()
    @StateObject private var fileOperationCoordinator = FileOperationCoordinator()
    @StateObject private var patchStore = PatchProjectStore()
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @Environment(\.scenePhase) private var scenePhase

    init() {
        setupLogCapture()
        SandboxEscape.loadSavedCarrierBookmark()
        log("app: 3105 sandbox launching — iOS \(AppInfo.osVersion) (\(AppInfo.osBuild)) \(AppInfo.machineName)")
    }

    private var language: AppLanguage {
        AppLanguage(rawValue: languageCode) ?? .english
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(patchDraftCoordinator)
                .environmentObject(fileOperationCoordinator)
                .environmentObject(patchStore)
                .environment(\.appLanguage, language)
                .environment(\.locale, language.locale)
                .onAppear { appState.detectSupport() }
                .onChange(of: scenePhase) { phase in
                    appState.handleScenePhase(phase)
                }
                .onOpenURL { url in
                    patchDraftCoordinator.presentImport(url)
                }
        }
    }
}

class AppState: ObservableObject {
    @Published var exploitStatus: ExploitStatus = .notStarted
    @Published var unsupportedMessage: String?
    @Published var exploitRunning = false
    @Published var exploitErrorMessage: String?

    private var autoRunAttempted = false
    private var hasDetectedSupport = false

    var isSupported: Bool { unsupportedMessage == nil }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            // Allow one fresh escape attempt when the app comes back.
            autoRunAttempted = false
        case .active:
            guard hasDetectedSupport else { return }
            refreshStatus()
            maybeAutoRun()
        default:
            break
        }
    }

    func detectSupport() {
        hasDetectedSupport = true
        let v = AppInfo.versionTuple
        let supported = ExploitSupportPolicy.isSupported(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild
        )
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--simulate-access") {
            exploitStatus = .success(method: "Simulator preview")
        }
#endif

        unsupportedMessage = supported ? nil : "iOS \(AppInfo.osVersion) (\(AppInfo.osBuild))"
        if let unsupportedMessage {
            exploitStatus = .unsupported(unsupportedMessage)
            return
        }

        refreshStatus()
        maybeAutoRun()
    }

    private func maybeAutoRun() {
        guard !exploitRunning,
              !exploitStatus.isSuccess,
              autoRunAttempted == false,
              unsupportedMessage == nil else { return }
        autoRunAttempted = true
        log("app: starting sandbox escape automatically")
        runEscapeIfNeeded()
    }

    func refreshStatus() {
        guard !exploitRunning, unsupportedMessage == nil else { return }
        if SandboxEscape.hasSandboxAccess() {
            if !exploitStatus.isSuccess {
                exploitStatus = .success(method: SandboxEscape.lastMethod)
                log("app: existing sandbox access is still active; skipping escape")
            }
        } else if exploitStatus.isSuccess {
            exploitStatus = .notStarted
            log("app: sandbox access is no longer active")
        }
    }

    func runEscapeIfNeeded() {
        refreshStatus()
        guard !exploitRunning,
              !exploitStatus.isSuccess else { return }
        exploitRunning = true
        exploitStatus = .notStarted
        exploitErrorMessage = nil
        log("app: running sandbox escape on background...")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = SandboxEscape.run()
            DispatchQueue.main.async {
                self.exploitRunning = false
                if ok {
                    self.exploitStatus = .success(method: SandboxEscape.lastMethod)
                    self.exploitErrorMessage = nil
                    ContainerStore.invalidateContainerIndex()
                    log("app: sandbox escape success — access verified")
                } else {
                    let detail = SandboxEscape.lastErrorDetail()
                    self.exploitStatus = .failed(method: "sandbox", code: -1)
                    self.exploitErrorMessage = Self.friendlySandboxError(detail)
                    ContainerStore.invalidateContainerIndex()
                    log("app: sandbox escape failed — \(detail); tap Retry to run it again")
                }
            }
        }
    }

    private static func friendlySandboxError(_ detail: String) -> String {
        let code = UserDefaults.standard.string(forKey: AppLanguage.storageKey)
            ?? AppLanguage.english.rawValue
        let language = AppLanguage(rawValue: code) ?? .english
        if detail.localizedCaseInsensitiveContains("no carrier") {
            return language.text("sandbox.error.no_carrier")
        }
        if detail.localizedCaseInsensitiveContains("application-identifier")
            || detail.localizedCaseInsensitiveContains("signing identifier")
            || detail.localizedCaseInsensitiveContains("Match provisioning identifier") {
            return language.text("sandbox.error.signature")
        }
        if detail.localizedCaseInsensitiveContains("VoiceShortcuts connect failed")
            || detail.localizedCaseInsensitiveContains("self bookmark probe") {
            return language.text("sandbox.error.xpc")
        }
        if detail.localizedCaseInsensitiveContains("no app container is readable") {
            return language.text("sandbox.error.no_access")
        }
        return detail
    }

    func retry() {
        guard !exploitRunning else { return }
        exploitStatus = .notStarted
        autoRunAttempted = true
        runEscapeIfNeeded()
    }
}
