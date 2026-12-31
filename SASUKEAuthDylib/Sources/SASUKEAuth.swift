import Foundation
import UIKit
import WebKit
import Security

// KEY strings are generated and validated by the existing Worker; no local hard-coded key format.
private let sasukeWorker = URL(string: "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/")!
private let sasukeKeychainService = "com.sasuke.key-auth"
private let sasukeKeychainAccount = "verified-key"
private let sasukeRememberedKeyAccount = "remembered-key"
private let sasukeExpiryDefaultsKey = "sasuke.key.expiry"

public typealias SASUKEAuthCompletion = @convention(c) (Int32) -> Void
private var sasukeCompletion: SASUKEAuthCompletion?

@_cdecl("SASUKEAuthSetCompletion")
public func SASUKEAuthSetCompletion(_ callback: SASUKEAuthCompletion?) {
    DispatchQueue.main.async { sasukeCompletion = callback }
}

@_cdecl("SASUKEAuthStart")
public func SASUKEAuthStart() {
    DispatchQueue.main.async { SASUKEAuthCoordinator.shared.start() }
}

@_cdecl("SASUKEAuthStop")
public func SASUKEAuthStop() {
    DispatchQueue.main.async { SASUKEAuthCoordinator.shared.stop() }
}

@MainActor
private final class SASUKEAuthCoordinator {
    static let shared = SASUKEAuthCoordinator()
    private var overlayWindow: UIWindow?
    private weak var previousKeyWindow: UIWindow?
    private var controller: SASUKEAuthViewController?
    private var sceneRetryCount = 0
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var hasHandledInitialActivation = false
    private var expiryWorkItem: DispatchWorkItem?
    private let targetBundleIdentifier = "com.apple.mobile.tinhbatlucdev"

    private init() {
        let center = NotificationCenter.default
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didFinishLaunchingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.start() }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.recordBackgroundTime() }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleForegroundActivation() }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIScene.didActivateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleForegroundActivation() }
        })
    }

    private func recordBackgroundTime() {}

    private func handleForegroundActivation() {
        hasHandledInitialActivation = true
        // Re-check the actual KEY expiry on every foreground activation.
        start()
    }

    private func scheduleExpiryGate(at expiry: TimeInterval) {
        expiryWorkItem?.cancel()
        let delay = max(0, expiry - Date().timeIntervalSince1970)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSLog("[TinhBatLucAuth] KEY expiry reached; locking target app")
            self.start()
        }
        expiryWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func start() {
        hasHandledInitialActivation = true
        guard Bundle.main.bundleIdentifier == targetBundleIdentifier else {
            NSLog("[TinhBatLucAuth] Ignoring non-target bundle: %@", Bundle.main.bundleIdentifier ?? "(nil)")
            return
        }
        guard overlayWindow == nil else { return }

        // A verified KEY is accepted only until its server-provided expiry.
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "sasuke.key.unlimited") {
            expiryWorkItem?.cancel()
            NSLog("[TinhBatLucAuth] Unlimited KEY already verified; skipping KEY gate")
            return
        }
        let expiry = defaults.double(forKey: sasukeExpiryDefaultsKey)
        if expiry > Date().timeIntervalSince1970 {
            scheduleExpiryGate(at: expiry)
            NSLog("[TinhBatLucAuth] Verified KEY remains valid; expiry gate scheduled")
            return
        }
        expiryWorkItem?.cancel()
        expiryWorkItem = nil
        defaults.removeObject(forKey: sasukeExpiryDefaultsKey)
        defaults.set(false, forKey: "sasuke.key.unlimited")

        let activeScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })

        let window: UIWindow
        if let scene = activeScene {
            previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
            window = UIWindow(windowScene: scene)
        } else if UIApplication.shared.connectedScenes.isEmpty,
                  let legacyKeyWindow = UIApplication.shared.windows.first(where: \.isKeyWindow) {
            // Compatibility for host apps that still use the pre-scene lifecycle.
            previousKeyWindow = legacyKeyWindow
            window = UIWindow(frame: legacyKeyWindow.bounds)
        } else {
            // Wait for the host app to expose a foreground window.
            sceneRetryCount += 1
            if sceneRetryCount == 1 {
                NSLog("[TinhBatLucAuth] Waiting for host app foreground window")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.start()
            }
            return
        }
        sceneRetryCount = 0

        let viewController = SASUKEAuthViewController()
        window.rootViewController = viewController
        window.windowLevel = .alert + 1
        controller = viewController
        overlayWindow = window
        window.makeKeyAndVisible()
        NSLog("[TinhBatLucAuth] KEY gate window presented")
        viewController.beginAuthentication()
    }

    func stop() {
        overlayWindow?.isHidden = true
        overlayWindow = nil
        controller = nil
        previousKeyWindow?.makeKey()
        previousKeyWindow = nil
    }

    func finish(success: Bool) {
        // Fail closed: a failed or indeterminate verification must never dismiss
        // the authentication window or reveal the host IPA.
        guard success else {
            NSLog("[TinhBatLucAuth] Verification did not succeed; keeping host app blocked")
            sasukeCompletion?(0)
            return
        }

        let defaults = UserDefaults.standard
        let expiry = defaults.double(forKey: sasukeExpiryDefaultsKey)
        if expiry > Date().timeIntervalSince1970 {
            scheduleExpiryGate(at: expiry)
        } else if !defaults.bool(forKey: "sasuke.key.unlimited") {
            NSLog("[TinhBatLucAuth] Successful response had no active expiry; refusing to leave gate unlocked")
            sasukeCompletion?(0)
            return
        }
        NotificationCenter.default.post(
            name: Notification.Name("SASUKEAuthDidFinish"),
            object: nil,
            userInfo: ["success": true]
        )
        sasukeCompletion?(1)
        stop()
    }
}

@MainActor
private final class SASUKEAuthViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler {
    private let statusLabel = UILabel()
    private var webView: WKWebView!
    private var pendingCredentials: (key: String, deviceID: String)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.04, blue: 0.055, alpha: 1)

        statusLabel.text = "TINH BAT LUC · XÁC THỰC KEY"
        statusLabel.textColor = .white
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.numberOfLines = 2
        statusLabel.textAlignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let contentController = WKUserContentController()
        let bridgeScript = """
        (() => {
          const originalFetch = window.fetch.bind(window);
          const post = (name, payload) => {
            try {
              const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[name];
              if (handler) handler.postMessage(payload);
            } catch (_) {}
          };

          window.fetch = function(input, init) {
            let isVerifyRequest = false;
            try {
              const requestURL = typeof input === 'string' ? input : input.url;
              const path = new URL(requestURL, location.href).pathname;
              isVerifyRequest = path === '/api/verify';

              if (isVerifyRequest && init && typeof init.body === 'string') {
                const payload = JSON.parse(init.body);
                if (payload.key && payload.deviceId) {
                  post('sasukeCredentials', {
                    key: String(payload.key),
                    deviceId: String(payload.deviceId)
                  });
                }
              }
            } catch (_) {}

            // The page keeps its normal request and UI. Native receives the
            // submitted credentials and performs its own authoritative HTTPS
            // verification; this avoids racing the page's immediate redirect.
            return originalFetch(input, init);
          };
        })();
        """
        contentController.addUserScript(WKUserScript(
            source: bridgeScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        if let rememberedKey = SASUKEKeychain.loadRememberedKey(),
           let encoded = try? JSONSerialization.data(withJSONObject: [rememberedKey]),
           let json = String(data: encoded, encoding: .utf8) {
            let prefillScript = """
            (() => {
              const savedKey = \(json)[0];
              const fill = () => {
                const fields = Array.from(document.querySelectorAll('input'))
                  .filter(el => !el.disabled && el.type !== 'hidden' && el.getClientRects().length);
                const target = fields.find(el =>
                  /key|license|serial|mã/i.test((el.name || '') + ' ' + (el.id || '') + ' ' + (el.placeholder || ''))
                ) || fields.find(el => el.type === 'password') || fields[0];
                if (!target || !savedKey) return;
                const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
                setter.call(target, savedKey);
                target.dispatchEvent(new Event('input', { bubbles: true }));
                target.dispatchEvent(new Event('change', { bubbles: true }));
              };
              document.addEventListener('DOMContentLoaded', fill, { once: true });
              new MutationObserver(fill).observe(document.documentElement, { childList: true, subtree: true });
              fill();
            })();
            """
            contentController.addUserScript(WKUserScript(
                source: prefillScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
        }

        contentController.add(self, name: "sasukeCredentials")
        contentController.add(self, name: "sasukeAuth")

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = contentController
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.isOpaque = false
        webView.backgroundColor = view.backgroundColor
        webView.scrollView.backgroundColor = view.backgroundColor

        // Show the original hosted KEY page edge-to-edge without a native header.
        view.addSubview(webView)
        statusLabel.textColor = .white
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.backgroundColor = UIColor(red: 0.07, green: 0.035, blue: 0.12, alpha: 0.94)
        statusLabel.layer.cornerRadius = 10
        statusLabel.layer.masksToBounds = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 14),
            statusLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            statusLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            statusLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 28)
        ])
    }

    func beginAuthentication() {
        loadKeyPage()
    }

    private func verifyKeyWithWorker(key: String, deviceID: String) {
        guard pendingCredentials?.key == key, pendingCredentials?.deviceID == deviceID else { return }
        statusLabel.text = "Đang xác thực KEY với máy chủ..."
        guard let url = URL(string: sasukeWorker.absoluteString + "api/native/verify") else {
            statusLabel.text = "Địa chỉ máy chủ KEY không hợp lệ."
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["key": key, "deviceId": deviceID])
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            DispatchQueue.main.async {
                guard self.pendingCredentials?.key == key,
                      self.pendingCredentials?.deviceID == deviceID else { return }
                guard error == nil,
                      let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let data,
                      let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      payload["ok"] as? Bool == true else {
                    self.statusLabel.text = "KEY không hợp lệ hoặc máy chủ không phản hồi. Vui lòng kiểm tra lại."
                    return
                }

                let defaults = UserDefaults.standard
                let expiryValue = (payload["keyExpiresAt"] as? NSNumber)
                    ?? (payload["expiresAt"] as? NSNumber)
                let unlimited = payload["unlimited"] as? Bool == true
                if let rawExpiry = expiryValue?.doubleValue, rawExpiry > 0 {
                    // Worker returns Unix milliseconds. Convert to seconds for Date.
                    let expirySeconds = rawExpiry > 10_000_000_000 ? rawExpiry / 1000.0 : rawExpiry
                    guard expirySeconds > Date().timeIntervalSince1970 else {
                        self.statusLabel.text = "KEY đã hết hạn."
                        return
                    }
                    defaults.set(expirySeconds, forKey: sasukeExpiryDefaultsKey)
                    defaults.set(false, forKey: "sasuke.key.unlimited")
                } else if unlimited {
                    defaults.removeObject(forKey: sasukeExpiryDefaultsKey)
                    defaults.set(true, forKey: "sasuke.key.unlimited")
                } else {
                    self.statusLabel.text = "Máy chủ không trả về thời hạn KEY hợp lệ."
                    return
                }

                SASUKEKeychain.saveRememberedKey(key)
                self.statusLabel.text = "Xác thực KEY Tịnh Bất Lực thành công."
                SASUKEAuthCoordinator.shared.finish(success: true)
            }
        }.resume()
    }

    private func loadKeyPage() {
        statusLabel.text = "Xác thực KEY · Tịnh Bất Lực"
        let request = URLRequest(url: sasukeWorker, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30)
        webView.load(request)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        statusLabel.text = "Không tải được trang KEY. Kiểm tra mạng rồi mở lại app."
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        statusLabel.text = "Không kết nối được máy chủ KEY. Kiểm tra mạng rồi thử lại."
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "sasukeCredentials" {
            guard let body = message.body as? [String: Any],
                  let key = body["key"] as? String, !key.isEmpty,
                  let deviceID = body["deviceId"] as? String,
                  deviceID.range(of: "^[a-fA-F0-9]{48,128}$", options: .regularExpression) != nil else { return }
            pendingCredentials = (key, deviceID)
            verifyKeyWithWorker(key: key, deviceID: deviceID)
            return
        }
    }


}

private enum SASUKEKeychain {
    static func loadToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: sasukeKeychainService,
            kSecAttrAccount as String: sasukeKeychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func saveRememberedKey(_ key: String) {
        let data = Data(key.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: sasukeKeychainService,
            kSecAttrAccount as String: sasukeRememberedKeyAccount
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    static func loadRememberedKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: sasukeKeychainService,
            kSecAttrAccount as String: sasukeRememberedKeyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func saveToken(_ token: String) {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: sasukeKeychainService,
            kSecAttrAccount as String: sasukeKeychainAccount
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    static func deleteToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: sasukeKeychainService,
            kSecAttrAccount as String: sasukeKeychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}
