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

    static func saveActivatedKey(_ key: String) {
        guard let data = key.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "activated-key"
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func loadActivatedKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "activated-key",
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
        var keyQuery = query
        keyQuery[kSecAttrAccount as String] = "activated-key"
        SecItemDelete(keyQuery as CFDictionary)
        UserDefaults.standard.removeObject(forKey: expiryKey)
        UserDefaults.standard.removeObject(forKey: unlimitedKey)
        UserDefaults.standard.removeObject(forKey: userKey)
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
    }

    static func metadata() -> [String: Any] {
        let defaults = UserDefaults.standard
        let expiry = defaults.object(forKey: expiryKey) as? Double
        return [
            "keyExpiresAt": expiry as Any? ?? NSNull(),
            "unlimited": defaults.bool(forKey: unlimitedKey),
            "user": defaults.string(forKey: userKey) ?? "𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽"
        ]
    }
}

/// The branded dashboard is the new front end. The original 3105 screens remain
/// available from the dashboard's native action bridge without replacing their logic.
struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @State private var isCheckingSavedSession = false
    @State private var isAuthorized = false
    @State private var keyExpiresAt: Double?
    @State private var keyUnlimited = false
    @State private var keyUser = "𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽"
    @State private var showingNativeTools = false
    @State private var showingSettings = false
    @State private var showingLogs = false
    @State private var nativeSection: AppSection = .files
    @State private var authError: String?
    @State private var savedActivatedKey = SASUKENativeSessionVault.loadActivatedKey()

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
                    savedKey: savedActivatedKey,
                    onAuthInfo: handleWorkerAuthInfo,
                    onVerified: { },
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
        .onAppear {
            // Luôn hiển thị trang xác thực khi mở app; chỉ điền lại key đã kích hoạt trên thiết bị.
            isCheckingSavedSession = false
            isAuthorized = false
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
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $showingLogs) { LogView() }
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

        URLSession.shared.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200,
                  let data,
                  let nativePayload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  nativePayload["ok"] as? Bool == true,
                  let token = nativePayload["token"] as? String,
                  !token.isEmpty else {
                DispatchQueue.main.async {
                    authError = error != nil
                        ? "Không thể kết nối máy chủ xác thực. Hãy thử lại."
                        : "Key chưa được kích hoạt trên thiết bị này hoặc đã hết hạn."
                }
                return
            }

            SASUKENativeSessionVault.save(token: token)
            SASUKENativeSessionVault.saveActivatedKey(key)
            SASUKENativeSessionVault.saveMetadata(nativePayload)
            DispatchQueue.main.async {
                savedActivatedKey = key
                applyKeyMetadata(nativePayload)
                authError = nil
                isAuthorized = true
            }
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
    }

    private func handleNativeAction(_ action: String) {
        switch action {
        case "openFiles", "openFreeFire":
            nativeSection = .files
            showingNativeTools = true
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
    let savedKey: String?
    let onAuthInfo: ([String: Any]) -> Void
    let onVerified: () -> Void
    let onFailure: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(savedKey: savedKey, onAuthInfo: onAuthInfo, onVerified: onVerified, onFailure: onFailure)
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
        private let savedKey: String?
        private let onAuthInfo: ([String: Any]) -> Void
        private let onVerified: () -> Void
        private let onFailure: (String) -> Void
        private var didVerify = false

        init(savedKey: String?, onAuthInfo: @escaping ([String: Any]) -> Void, onVerified: @escaping () -> Void, onFailure: @escaping (String) -> Void) {
            self.savedKey = savedKey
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

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let savedKey, !savedKey.isEmpty,
                  let data = try? JSONSerialization.data(withJSONObject: [savedKey]),
                  let encoded = String(data: data, encoding: .utf8) else { return }
            let script = """
            (function(){
              var values = (encoded);
              var key = values[0];
              function fill(){
                var inputs = Array.from(document.querySelectorAll('input'));
                var target = inputs.find(function(el){
                  var hint = [el.name, el.id, el.placeholder, el.getAttribute('aria-label')].join(' ').toLowerCase();
                  return /key|license|activation|mã|khóa/.test(hint);
                }) || inputs[0];
                if (!target || target.value === key) return !!target;
                var setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
                setter.call(target, key);
                target.dispatchEvent(new Event('input', {bubbles:true}));
                target.dispatchEvent(new Event('change', {bubbles:true}));
                return true;
              }
              if (fill()) return;
              var observer = new MutationObserver(function(){
                if (fill()) observer.disconnect();
              });
              observer.observe(document.documentElement, {childList:true, subtree:true});
              setTimeout(function(){ observer.disconnect(); }, 10000);
            })();
            """
            webView.evaluateJavaScript(script, completionHandler: nil)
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
        webView.isOpaque = false
        webView.backgroundColor = UIColor.black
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
            let allowed = ["openFiles", "openFreeFire", "openPatches", "openPatchCenter", "openSettings", "openLogs", "retrySandbox", "refreshSandbox", "openZalo"]
            guard allowed.contains(action) else { return }
            DispatchQueue.main.async { self.onAction(action) }
        }
    }
}