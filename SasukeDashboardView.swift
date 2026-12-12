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
    @State private var isCheckingSavedSession = true
    @State private var isAuthorized = false
    @State private var keyExpiresAt: Double?
    @State private var keyUnlimited = false
    @State private var keyUser = "𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽"
    @State private var showingNativeTools = false
    @State private var showingPatchMonitor = false
    @State private var showingSettings = false
    @State private var showingLogs = false
    @State private var nativeSection: AppSection = .files
    @State private var authError: String?
    @State private var didCheckSavedSession = false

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
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingPatchMonitor) { PatchMonitorView() .presentationDetents([.large]).presentationDragIndicator(.visible) }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $showingLogs) { LogView() }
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

    private func handleNativeAction(_ action: String) {
        switch action {
        case "switchHaptic":
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case "openFiles", "openFreeFire":
            nativeSection = .files
            showingNativeTools = true
        case "openPatchMonitor":
            showingPatchMonitor = true
        case "openPatches", "openPatchCenter":
            nativeSection = .installed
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
    let keyExpiresAt: Double?
    let keyUnlimited: Bool
    let keyUser: String
    let sandboxStatus: String
    let onAction: (String) -> Void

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
            "iosVersion": UIDevice.current.systemVersion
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
        var onAction: (String) -> Void
        weak var webView: WKWebView?
        private var latestStateJSON = "{}"

        init(onAction: @escaping (String) -> Void) { self.onAction = onAction }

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
            let allowed = ["switchHaptic", "openFiles", "openFreeFire", "openPatches", "openPatchCenter", "openSettings", "openLogs", "retrySandbox", "refreshSandbox", "openZalo"]
            guard allowed.contains(action) else { return }
            DispatchQueue.main.async { self.onAction(action) }
        }
    }
}

private struct PatchMonitorView: View {
    private struct PatchFile: Decodable, Identifiable {
        let name: String
        let size: Int
        let download_url: String?
        let sha: String
        var id: String { name }
        var sizeLabel: String { ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) }
    }

    @State private var files: [PatchFile] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var statusMessage = "Chưa đồng bộ"
    @State private var lastUpdated: Date?
    @State private var downloadedCount = 0

    private let apiURL = URL(string: "https://api.github.com/repos/nguyenminhhieu30082013-eng/sasuke-app/contents/Patches?ref=main")!

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.035, green: 0.008, blue: 0.08), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("THEO DÕI KHO PATCH")
                                .font(.system(size: 18, weight: .black, design: .rounded)).tracking(1.1).foregroundStyle(.white)
                            Text("GITHUB → KHO TỆP 3105 TRÊN IPHONE")
                                .font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(.purple)
                        }
                        Spacer()
                        Button(action: syncPatches) {
                            Image(systemName: "arrow.clockwise").font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white).padding(11).background(Color.purple.opacity(0.28), in: Circle())
                        }.disabled(isLoading)
                    }
                    HStack(spacing: 8) {
                        Circle().fill(errorMessage == nil ? Color.green : Color.orange).frame(width: 8, height: 8)
                        Text(isLoading ? "Đang đồng bộ..." : (errorMessage == nil ? "Kho GitHub đã kết nối" : "Đồng bộ gặp lỗi"))
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Text("\(files.count) TỆP").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(.purple)
                    }
                    .padding(12).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
                    if isLoading {
                        ProgressView("Đang tải tệp vào kho 3105...")
                            .tint(.purple).foregroundStyle(.white).frame(maxWidth: .infinity).padding(18)
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(.orange).padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }
                    ForEach(files) { file in
                        HStack(spacing: 12) {
                            Image(systemName: "doc.zipper").font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.purple).frame(width: 42, height: 42)
                                .background(Color.purple.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(file.name).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                                Text(file.sizeLabel).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.58))
                            }
                            Spacer()
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                        .padding(12).background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text("TRẠNG THÁI ĐỒNG BỘ").font(.system(size: 9, weight: .heavy)).foregroundStyle(.purple)
                        Text(statusMessage).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                        Text("Lưu tại Documents/3105/Patches trong vùng dữ liệu ứng dụng. Nhấn nút làm mới sau khi bạn thêm file mới lên GitHub.")
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                        Text("Chức năng này chỉ tải và lưu tệp .3105; không tự áp dụng patch hoặc tác động gameplay.")
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                    }
                    .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.purple.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
                    if let lastUpdated {
                        Text("Cập nhật: \(lastUpdated.formatted(date: .abbreviated, time: .shortened))")
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                    }
                }.padding(16)
            }
        }
        .preferredColorScheme(.dark)
        .task { if files.isEmpty { syncPatches() } }
    }

    private func syncPatches() {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = "Đang lấy danh sách tệp từ GitHub..."
        var request = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let data,
                  let listing = try? JSONDecoder().decode([PatchFile].self, from: data) else {
                DispatchQueue.main.async {
                    isLoading = false
                    errorMessage = error?.localizedDescription ?? "GitHub trả về lỗi HTTP \(status)."
                    statusMessage = "Không lấy được danh sách."
                }
                return
            }
            let candidates = listing.filter { $0.name.lowercased().hasSuffix(".3105") && $0.download_url != nil }
            let group = DispatchGroup()
            let lock = NSLock()
            var saved = 0
            var failures: [String] = []
            let fm = FileManager.default
            let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let patchDirectory = documents.appendingPathComponent("3105/Patches", isDirectory: true)
            do {
                try fm.createDirectory(at: patchDirectory, withIntermediateDirectories: true)
            } catch {
                DispatchQueue.main.async {
                    isLoading = false
                    errorMessage = "Không tạo được thư mục kho patch: \(error.localizedDescription)"
                    statusMessage = "Không thể tạo thư mục."
                }
                return
            }
            for file in candidates {
                guard let rawURL = file.download_url, let url = URL(string: rawURL) else { continue }
                group.enter()
                URLSession.shared.downloadTask(with: url) { temporaryURL, _, downloadError in
                    defer { group.leave() }
                    guard let temporaryURL, downloadError == nil else {
                        lock.lock(); failures.append(file.name); lock.unlock()
                        return
                    }
                    let destination = patchDirectory.appendingPathComponent(file.name)
                    do {
                        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                        try fm.moveItem(at: temporaryURL, to: destination)
                        lock.lock(); saved += 1; lock.unlock()
                    } catch {
                        lock.lock(); failures.append(file.name); lock.unlock()
                    }
                }.resume()
            }
            group.notify(queue: .main) {
                isLoading = false
                files = candidates.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                downloadedCount = saved
                lastUpdated = Date()
                if failures.isEmpty {
                    statusMessage = "Đã lưu \(saved)/\(candidates.count) tệp vào Documents/3105/Patches."
                } else {
                    statusMessage = "Đã lưu \(saved)/\(candidates.count) tệp. Một số tệp tải chưa thành công."
                    errorMessage = "Chưa tải được: " + failures.joined(separator: ", ")
                }
            }
        }.resume()
    }
}
