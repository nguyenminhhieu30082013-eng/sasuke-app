import SwiftUI
import WebKit
import UIKit
import Security

private enum SASUKENativeSessionVault {
    private static let service = "com.yangjiii.3105.native-session"
    private static let account = "worker-token"
    private static let expiryKey = "sasuke.native.key-expires-at"
    private static let unlimitedKey = "sasuke.native.key-unlimited"
    private static let userKey = "sasuke.native.key-user"
    private static let durationMsKey = "sasuke.native.key-duration-ms"
    private static let durationValueKey = "sasuke.native.key-duration-value"
    private static let durationUnitKey = "sasuke.native.key-duration-unit"

    static func save(token: String) {
        guard let data = token.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: expiryKey)
        UserDefaults.standard.removeObject(forKey: unlimitedKey)
        UserDefaults.standard.removeObject(forKey: userKey)
        UserDefaults.standard.removeObject(forKey: durationMsKey)
        UserDefaults.standard.removeObject(forKey: durationValueKey)
        UserDefaults.standard.removeObject(forKey: durationUnitKey)
    }

    static func saveMetadata(_ payload: [String: Any]) {
        if let expiry = payload["keyExpiresAt"] as? NSNumber {
            UserDefaults.standard.set(expiry.doubleValue, forKey: expiryKey)
        } else {
            UserDefaults.standard.removeObject(forKey: expiryKey)
        }
        UserDefaults.standard.set(payload["unlimited"] as? Bool ?? false, forKey: unlimitedKey)
        if let user = payload["user"] as? String {
            UserDefaults.standard.set(user, forKey: userKey)
        }
        if let durationMs = payload["durationMs"] as? NSNumber {
            UserDefaults.standard.set(durationMs.doubleValue, forKey: durationMsKey)
        }
        if let duration = payload["duration"] as? NSNumber {
            UserDefaults.standard.set(duration.intValue, forKey: durationValueKey)
        }
        if let unit = payload["durationUnit"] as? String {
            UserDefaults.standard.set(unit, forKey: durationUnitKey)
        }
    }

    static func metadata() -> [String: Any] {
        let defaults = UserDefaults.standard
        let expiry = defaults.object(forKey: expiryKey) as? Double
        return [
            "keyExpiresAt": expiry as Any? ?? NSNull(),
            "unlimited": defaults.bool(forKey: unlimitedKey),
            "user": defaults.string(forKey: userKey) ?? "𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽",
            "durationMs": defaults.object(forKey: durationMsKey) ?? NSNull(),
            "duration": defaults.object(forKey: durationValueKey) ?? NSNull(),
            "durationUnit": defaults.string(forKey: durationUnitKey) ?? "days"
        ]
    }
}

/// The branded dashboard is the new front end. The original 3105 screens remain
/// available from the dashboard's native action bridge without replacing their logic.
struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var patchDraftCoordinator: PatchDraftCoordinator
    @EnvironmentObject private var patchStore: PatchProjectStore
    @State private var isCheckingSavedSession = true
    @State private var isAuthorized = false
    @State private var keyExpiresAt: Double?
    @State private var keyUnlimited = false
    @State private var keyUser = "𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽"
    @State private var showingNativeTools = false
    @State private var showingSettings = false
    @State private var showingLogs = false
    @State private var nativeSection: AppSection = .files
    @State private var authError: String?
    @State private var didCheckSavedSession = false
    @State private var patchRefreshToken = 0
    @State private var patchStatus = ""

    private let workerBaseURL = "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev"

    var body: some View {
        Group {
            if isCheckingSavedSession {
                ZStack {
                    Color.black.ignoresSafeArea()
                    ProgressView("Đang kiểm tra phiên SASUKE...")
                        .tint(.purple)
                        .foregroundStyle(.white)
                }
            } else if isAuthorized {
                SasukeDashboardWebView(
                    patchRefreshToken: patchRefreshToken,
                    patchStatus: patchStatus,
                    keyExpiresAt: keyExpiresAt,
                    keyUnlimited: keyUnlimited,
                    keyUser: keyUser,
                    sandboxStatus: appState.exploitRunning ? "Đang chạy..." : appState.exploitStatus.displayText,
                    onAction: handleNativeAction
                )
                .ignoresSafeArea()
            } else {
                TBLWorkerLoginPage(
                    onAuthInfo: handleWorkerAuthInfo,
                    onVerified: { isAuthorized = true },
                    onFailure: { message in authError = message }
                )
                .overlay(alignment: .bottom) {
                    if let authError {
                        Text(authError)
                            .font(.footnote)
                            .foregroundStyle(.white)
                            .padding(12)
                            .frame(maxWidth: .infinity)
                            .background(Color.black.opacity(0.88))
                    }
                }
                .ignoresSafeArea()
            }
        }
        .background(Color.black)
        .onAppear(perform: restoreSavedSessionIfNeeded)
        .onAppear(perform: handleIncomingImport)
        .onChange(of: patchDraftCoordinator.importRequest?.id) { _ in
            handleIncomingImport()
        }
        .sheet(isPresented: $showingNativeTools) {
            VStack(spacing: 0) {
                HStack {
                    Text(nativeSection.rawValue == AppSection.files.rawValue ? "TRÌNH QUẢN LÝ TỆP" : "KHO PATCH SASUKE")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                    Spacer()
                    Button("Đóng") { showingNativeTools = false }
                        .fontWeight(.semibold)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.black.opacity(0.94))
                ThreeOneOSFiveContentView(initialSection: nativeSection)
                    .id(nativeSection.rawValue)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $showingLogs) { LogView() }
    }

    private func installBundledPatches() {
        let fileManager = FileManager.default
        guard let bundlePatchDirectory = Bundle.main.resourceURL?.appendingPathComponent("SASUKE-Patches", isDirectory: true),
              let applicationSupport = try? fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
              ) else {
            print("SASUKE bundled patch directory unavailable")
            return
        }

        // Use the exact root scanned by the original 3105 PatchProjectLibrary.
        // PatchProjectLibrary.packageRootURL() resolves to Application Support/PatchProjects.
        let destinationDirectory = applicationSupport.appendingPathComponent("PatchProjects", isDirectory: true)
        do {
            try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        } catch {
            print("SASUKE bundled patch directory error: \(error.localizedDescription)")
            return
        }

        let bundledFiles: [URL]
        do {
            bundledFiles = try fileManager.contentsOfDirectory(
                at: bundlePatchDirectory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ).filter { $0.pathExtension.lowercased() == "3105" }
        } catch {
            print("SASUKE bundled patch listing error: \(error.localizedDescription)")
            return
        }

        // Import each package independently. One damaged or protected
        // destination must not stop the remaining bundled patches from
        // reaching the library, and an atomic write avoids the old
        // remove-then-copy failure on files that are still protected.
        var importedCount = 0
        var failedNames: [String] = []
        for sourceURL in bundledFiles {
            do {
                let bundledData = try Data(contentsOf: sourceURL, options: .mappedIfSafe)
                let destinationURL = destinationDirectory.appendingPathComponent(sourceURL.lastPathComponent)
                if let existingData = try? Data(contentsOf: destinationURL, options: .mappedIfSafe),
                   existingData == bundledData {
                    importedCount += 1
                    continue
                }
                try bundledData.write(
                    to: destinationURL,
                    options: [.atomic, .completeFileProtection]
                )
                importedCount += 1
            } catch {
                failedNames.append(sourceURL.lastPathComponent)
                print("SASUKE bundled patch install error for \(sourceURL.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !failedNames.isEmpty {
            print("SASUKE bundled patch install incomplete: \(failedNames.joined(separator: ", "))")
        } else {
            print("SASUKE bundled patches ready: \(importedCount)")
        }
    }

    private func handleIncomingImport() {
        guard let request = patchDraftCoordinator.takeImportRequest() else { return }
        // Import exactly once at the dashboard root. The native Installed
        // screen is opened as a progress/result surface, and the store alert
        // modifier inside ThreeOneOSFiveContentView shows success or failure.
        nativeSection = .installed
        installBundledPatches()
        showingNativeTools = true
        patchStore.importPackage(from: request.source)
    }

    private func restoreAllPatches() {
        installBundledPatches()
        let items = PatchProjectLibrary.load()
        patchStatus = "Đang khôi phục các patch đang áp dụng..."
        Task.detached(priority: .userInitiated) {
            var restoredCount = 0
            var failures: [String] = []
            for item in items {
                guard let project = item.project,
                      let receipt = DevicePatchService.latestReceipt(projectID: project.id) else { continue }
                do {
                    try DevicePatchService.restore(receipt: receipt)
                    restoredCount += 1
                } catch {
                    failures.append(project.name + ": " + error.localizedDescription)
                }
            }
            await MainActor.run {
                if failures.isEmpty {
                    patchStatus = restoredCount > 0
                        ? "✓ Đã khôi phục \(restoredCount) patch."
                        : "Không có patch đang áp dụng để khôi phục."
                } else {
                    patchStatus = "Đã khôi phục \(restoredCount) patch; lỗi: " + failures.joined(separator: "; ")
                }
            }
        }
    }

    private func restorePatch(named name: String) {
        installBundledPatches()
        let items = PatchProjectLibrary.load()
        guard let project = items.first(where: {
            let projectName = $0.project?.name ?? ""
            return projectName == name || projectName + ".3105" == name
        })?.project else {
            patchStatus = "Không tìm thấy gói patch: " + name
            return
        }
        guard let receipt = DevicePatchService.latestReceipt(projectID: project.id) else {
            patchStatus = project.name + " chưa được bật."
            return
        }
        patchStatus = "Đang tắt " + project.name + "..."
        Task.detached(priority: .userInitiated) {
            do {
                try DevicePatchService.restore(receipt: receipt)
                await MainActor.run {
                    patchStatus = "✓ Đã tắt " + project.name + "."
                }
            } catch {
                await MainActor.run {
                    patchStatus = "Không thể tắt " + project.name + ": " + error.localizedDescription
                }
            }
        }
    }

    private func applyPatch(named name: String) {
        guard !name.isEmpty else {
            patchStatus = "Không xác định được file patch."
            return
        }
        installBundledPatches()
        guard let item = PatchProjectLibrary.load().first(where: {
            $0.packageURL.lastPathComponent == name
        }) else {
            patchStatus = "Không tìm thấy patch: \(name)"
            return
        }
        guard let baseProject = item.project else {
            patchStatus = "Patch bị khóa hoặc không đọc được nội dung."
            return
        }

        patchStatus = "Đang kiểm tra \(baseProject.name)..."
        Task.detached(priority: .userInitiated) {
            do {
                // Tapping an active mod turns it off.
                if let receipt = DevicePatchService.latestReceipt(projectID: baseProject.id) {
                    try DevicePatchService.restore(receipt: receipt)
                    await MainActor.run {
                        patchStatus = "✓ Đã tắt: \(baseProject.name)"
                    }
                    return
                }

                // A path can only hold one patch. Restore active packages that
                // write the same targets before applying the selected one.
                let selectedTargets = ContentView.patchTargets(of: baseProject)
                for other in PatchProjectLibrary.load() where other.id != baseProject.id {
                    guard let otherProject = other.project,
                          !ContentView.patchTargets(of: otherProject).isDisjoint(with: selectedTargets),
                          let receipt = DevicePatchService.latestReceipt(projectID: other.id)
                    else { continue }
                    try DevicePatchService.restore(receipt: receipt)
                }

                let project = item.summary.schemaVersion >= 2 && item.canInspectContents
                    ? try PatchProjectLibrary.synchronizeWorkspace(item: item)
                    : baseProject
                _ = try DevicePatchService.apply(project: project)
                await MainActor.run {
                    patchStatus = "✓ Đã áp dụng: \(baseProject.name)"
                }
            } catch let error as PatchPackageError {
                let message: String
                if case .targetAppUnavailable(let bundleID) = error {
                    if !SandboxEscape.hasSandboxAccess() {
                        message = "Không đọc được \(bundleID): sandbox chưa chạy (\(SandboxEscape.lastErrorDetail())). Mở Tệp → Free Fire VN hoặc chạy lại sandbox rồi thử lại."
                    } else {
                        message = "Không tìm thấy container \(bundleID). Kiểm tra Free Fire VN đã cài và đã mở ít nhất một lần."
                    }
                } else {
                    message = error.localizedDescription
                }
                log("patch: apply \(baseProject.name) failed: \(message)")
                await MainActor.run {
                    patchStatus = "Không áp dụng được: \(message)"
                }
            } catch {
                await MainActor.run {
                    patchStatus = "Áp dụng thất bại: \(error.localizedDescription)"
                }
            }
        }
    }

    private static func patchTargets(of project: PatchProject) -> Set<String> {
        var targets = Set<String>()
        for rule in project.rules {
            targets.insert(rule.bundleID + "\0" + rule.relativePath)
        }
        for directory in project.directories {
            targets.insert(directory.bundleID + "\0" + directory.relativePath)
        }
        return targets
    }

    private func restoreSavedSessionIfNeeded() {
        guard !didCheckSavedSession else { return }
        didCheckSavedSession = true
        guard let token = SASUKENativeSessionVault.load() else {
            isCheckingSavedSession = false
            return
        }

        guard let url = URL(string: workerBaseURL + "/api/native/session") else {
            isCheckingSavedSession = false
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let payload = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                if status == 200, let payload, payload["ok"] as? Bool == true {
                    applyKeyMetadata(payload)
                    isAuthorized = true
                } else if status == 401 {
                    SASUKENativeSessionVault.clear()
                    authError = "Phiên KEY đã hết hạn hoặc bị thu hồi. Vui lòng xác thực lại."
                } else if error != nil {
                    authError = "Không thể kiểm tra phiên đã lưu. Hãy kết nối mạng để xác thực."
                }
                isCheckingSavedSession = false
            }
        }.resume()
    }

    private func handleWorkerAuthInfo(_ payload: [String: Any]) {
        applyKeyMetadata(payload)
        guard let key = payload["key"] as? String, !key.isEmpty,
              let deviceID = payload["deviceId"] as? String, !deviceID.isEmpty,
              let url = URL(string: workerBaseURL + "/api/native/verify") else { return }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["key": key, "deviceId": deviceID])

        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let data,
                  let nativePayload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  nativePayload["ok"] as? Bool == true,
                  let token = nativePayload["token"] as? String,
                  !token.isEmpty else { return }

            SASUKENativeSessionVault.save(token: token)
            SASUKENativeSessionVault.saveMetadata(nativePayload)
            DispatchQueue.main.async { applyKeyMetadata(nativePayload) }
        }.resume()
    }

    private func applyKeyMetadata(_ payload: [String: Any]) {
        if let expiry = payload["keyExpiresAt"] as? NSNumber {
            keyExpiresAt = expiry.doubleValue
        } else if let expiry = payload["expiresAt"] as? NSNumber {
            keyExpiresAt = expiry.doubleValue
        } else {
            keyExpiresAt = nil
        }
        keyUnlimited = payload["unlimited"] as? Bool ?? (keyExpiresAt == nil)
        if let user = payload["user"] as? String, !user.isEmpty { keyUser = user }
        // Duration is server-defined; the absolute expiry timestamp remains authoritative.
        if payload["durationMs"] is NSNumber || payload["durationUnit"] is String {
            SASUKENativeSessionVault.saveMetadata(payload)
        }
    }

    private func handleNativeAction(_ action: String, payload: [String: Any] = [:]) {
        switch action {
        case "switchHaptic":
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case "logoutKey":
            SASUKENativeSessionVault.clear()
            isAuthorized = false
        case "openFiles", "openFreeFire":
            nativeSection = .files
            showingNativeTools = true
        case "applyPatch":
            applyPatch(named: payload["name"] as? String ?? "")
        case "restorePatches":
            restoreAllPatches()
        case "restorePatch":
            restorePatch(named: payload["name"] as? String ?? "")
        case "refreshPatches":
            installBundledPatches()
            patchRefreshToken += 1
        case "openPatches", "openPatchCenter":
            nativeSection = .installed
            installBundledPatches()
            showingNativeTools = true
        case "openSettings":
            showingSettings = true
        case "openLogs":
            showingLogs = true
        case "retrySandbox":
            appState.retry()
        case "refreshSandbox":
            appState.refreshStatus()
        case "openZalo":
            if let url = URL(string: "https://zalo.me/84362627341") {
                UIApplication.shared.open(url)
            }
        default:
            break
        }
    }
}

private struct GitHubPatchFile: Decodable {
    let name: String
    let type: String
    let download_url: String?
}

private struct TBLWorkerLoginPage: UIViewRepresentable {
    let onAuthInfo: ([String: Any]) -> Void
    let onVerified: () -> Void
    let onFailure: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onAuthInfo: onAuthInfo, onVerified: onVerified, onFailure: onFailure)
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: Self.authCaptureScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(context.coordinator, name: "sasukeKeyAuth")

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 9 / 255, green: 10 / 255, blue: 13 / 255, alpha: 1)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.load(URLRequest(url: URL(string: "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    private static let authCaptureScript = #"""
    (function () {
      if (!window.fetch || !window.webkit || !window.webkit.messageHandlers || !window.webkit.messageHandlers.sasukeKeyAuth) return;
      var originalFetch = window.fetch;
      window.fetch = function (input, init) {
        var rawURL = typeof input === 'string' ? input : (input && input.url) || '';
        var parsedBody = null;
        try { if (init && typeof init.body === 'string') parsedBody = JSON.parse(init.body); } catch (_) {}
        var isVerify = false;
        try { var u = new URL(rawURL, location.href); isVerify = u.origin === location.origin && u.pathname === '/api/verify'; } catch (_) {}
        var promise = originalFetch.apply(this, arguments);
        if (!isVerify) return promise;
        return promise.then(function (response) {
          response.clone().json().then(function (data) {
            if (data && data.ok === true && parsedBody) {
              window.webkit.messageHandlers.sasukeKeyAuth.postMessage({
                key: parsedBody.key || '',
                deviceId: parsedBody.deviceId || '',
                keyExpiresAt: data.expiresAt === undefined ? null : data.expiresAt,
                unlimited: !!data.unlimited,
                activatedAt: data.activatedAt || null,
                durationDays: data.durationDays || 0,
                durationMs: data.durationMs === undefined ? null : data.durationMs,
                duration: data.duration === undefined ? null : data.duration,
                durationUnit: data.durationUnit || 'days',
                user: data.user || null
              });
            }
          }).catch(function () {});
          return response;
        });
      };
    })();
    """#

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let onAuthInfo: ([String: Any]) -> Void
        private let onVerified: () -> Void
        private let onFailure: (String) -> Void
        private var didVerify = false

        init(onAuthInfo: @escaping ([String: Any]) -> Void, onVerified: @escaping () -> Void, onFailure: @escaping (String) -> Void) {
            self.onAuthInfo = onAuthInfo
            self.onVerified = onVerified
            self.onFailure = onFailure
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "sasukeKeyAuth",
                  message.frameInfo.isMainFrame,
                  message.frameInfo.securityOrigin.host == "tinhbatluc-key.hk5ypn8wvy-437.workers.dev",
                  let payload = message.body as? [String: Any],
                  let key = payload["key"] as? String, !key.isEmpty,
                  let deviceID = payload["deviceId"] as? String,
                  deviceID.range(of: "^[a-fA-F0-9]{48,128}$", options: .regularExpression) != nil else { return }
            onAuthInfo(payload)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url,
                  url.host == "tinhbatluc-key.hk5ypn8wvy-437.workers.dev" else {
                decisionHandler(.allow)
                return
            }
            if url.path == "/repo" {
                decisionHandler(.cancel)
                if !didVerify {
                    didVerify = true
                    DispatchQueue.main.async { self.onVerified() }
                }
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onFailure("Không tải được trang xác thực: " + error.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            onFailure("Không kết nối được trang xác thực: " + error.localizedDescription)
        }
    }
}

private struct SasukeDashboardWebView: UIViewRepresentable {
    let patchRefreshToken: Int
    let patchStatus: String
    let keyExpiresAt: Double?
    let keyUnlimited: Bool
    let keyUser: String
    let sandboxStatus: String
    let onAction: (String, [String: Any]) -> Void

    private static func availablePatchFiles() -> [String] {
        let fm = FileManager.default
        var names = Set<String>()
        if let support = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) {
            let folder = support.appendingPathComponent("PatchProjects", isDirectory: true)
            let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
            names.formUnion(files.filter { $0.pathExtension.lowercased() == "3105" }.map { $0.lastPathComponent })
        }
        if let bundle = Bundle.main.resourceURL?.appendingPathComponent("SASUKE-Patches", isDirectory: true) {
            let files = (try? fm.contentsOfDirectory(at: bundle, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
            names.formUnion(files.filter { $0.pathExtension.lowercased() == "3105" }.map { $0.lastPathComponent })
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onAction: onAction) }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "sasukeBridge")
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isUserInteractionEnabled = true
        webView.isOpaque = false
        webView.backgroundColor = UIColor.black
        webView.scrollView.isUserInteractionEnabled = true
        webView.scrollView.isScrollEnabled = true
        webView.scrollView.delaysContentTouches = false
        webView.scrollView.panGestureRecognizer.cancelsTouchesInView = false
        webView.scrollView.backgroundColor = UIColor.black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        context.coordinator.webView = webView

        if let htmlURL = Bundle.main.url(forResource: "sasuke_dashboard", withExtension: "html") {
            webView.loadFileURL(htmlURL, allowingReadAccessTo: htmlURL.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onAction = onAction
        var payload: [String: Any] = [
            "user": keyUser,
            "unlimited": keyUnlimited,
            "sandboxStatus": sandboxStatus,
            "iosVersion": UIDevice.current.systemVersion,
            "freeFireBundleID": "com.garena.ffvn",
            "patches": Self.availablePatchFiles().map { ["name": $0, "displayName": URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent] },
            "patchStatus": patchStatus
        ]
        if let keyExpiresAt {
            payload["keyExpiresAt"] = NSNumber(value: keyExpiresAt)
        } else {
            payload["keyExpiresAt"] = NSNull()
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed]),
              let json = String(data: data, encoding: .utf8) else { return }
        context.coordinator.updateState(json)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var onAction: (String, [String: Any]) -> Void
        weak var webView: WKWebView?
        private var latestStateJSON = "{}"

        init(onAction: @escaping (String, [String: Any]) -> Void) { self.onAction = onAction }

        func updateState(_ json: String) {
            latestStateJSON = json
            applyStateIfReady()
        }

        private func applyStateIfReady() {
            let script = "window.sasukeUpdateNativeState && window.sasukeUpdateNativeState(" + latestStateJSON + ");"
            webView?.evaluateJavaScript(script, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            applyStateIfReady()
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "sasukeBridge", message.frameInfo.isMainFrame,
                  let payload = message.body as? [String: Any],
                  let action = payload["action"] as? String else { return }
            let allowed = ["switchHaptic", "openFiles", "openFreeFire", "openPatches", "openPatchCenter", "refreshPatches", "applyPatch", "restorePatches", "restorePatch", "openSettings", "openLogs", "retrySandbox", "refreshSandbox", "openZalo", "logoutKey"]
            guard allowed.contains(action) else { return }
            DispatchQueue.main.async { self.onAction(action, payload) }
        }
    }
}
