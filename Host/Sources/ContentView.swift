// SASUKE UI build refresh: 2026-12-09
import SwiftUI
import UIKit
import WebKit
import Security

private let keyWebsiteURL = URL(string: "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/")!
private let keyWebsiteHost = "tinhbatluc-key.hk5ypn8wvy-437.workers.dev"
private let keyVerifyURL = URL(string: "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/api/verify")!
private let keyNativeVerifyURL = URL(string: "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/api/native/verify")!

private enum SASUKEFeaturePatchManager {
    private struct Backup: Codable {
        let wasPresent: Bool
        let previousValue: Bool
    }

    private static let directoryName = "SASUKE"
    private static let fileName = "feature-config.json"

    private static var directoryURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(directoryName, isDirectory: true)
    }

    private static var configURL: URL {
        directoryURL.appendingPathComponent(fileName)
    }

    private static func backupURL(for feature: String) -> URL {
        directoryURL.appendingPathComponent("feature-\(feature).backup.json")
    }

    // Chỉ quản lý cấu hình trong sandbox riêng của SASUKE.
    static func apply(_ feature: String) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        var config = try load()
        let backup = backupURL(for: feature)
        if !FileManager.default.fileExists(atPath: backup.path) {
            let snapshot = Backup(
                wasPresent: config[feature] != nil,
                previousValue: config[feature] ?? false
            )
            try JSONEncoder().encode(snapshot).write(to: backup, options: .atomic)
        }
        config[feature] = true
        try save(config)
    }

    // Khôi phục đúng giá trị đã lưu trước lần áp dụng đầu tiên.
    static func restore(_ feature: String) throws {
        var config = try load()
        let backup = backupURL(for: feature)
        if let data = try? Data(contentsOf: backup),
           let snapshot = try? JSONDecoder().decode(Backup.self, from: data) {
            if snapshot.wasPresent {
                config[feature] = snapshot.previousValue
            } else {
                config.removeValue(forKey: feature)
            }
            try FileManager.default.removeItem(at: backup)
        } else {
            config.removeValue(forKey: feature)
        }
        try save(config)
    }

    static func isEnabled(_ feature: String) -> Bool {
        (try? load()[feature]) ?? false
    }

    private static func load() throws -> [String: Bool] {
        guard FileManager.default.fileExists(atPath: configURL.path) else { return [:] }
        return try JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: configURL))
    }

    private static func save(_ config: [String: Bool]) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try JSONEncoder().encode(config).write(to: configURL, options: .atomic)
    }
}

// API dùng chung cho giao diện Build #86; chỉ thay đổi cấu hình trong sandbox SASUKE.
enum SASUKEFeaturePatchAPI {
    static func set(_ feature: String, enabled: Bool) throws {
        if enabled {
            try SASUKEFeaturePatchManager.apply(feature)
        } else {
            try SASUKEFeaturePatchManager.restore(feature)
        }
    }

    static func isEnabled(_ feature: String) -> Bool {
        SASUKEFeaturePatchManager.isEnabled(feature)
    }
}

private enum SASUKEKeychain {
    private static let service = "com.sasuke.key-auth"
    private static let account = "verified-key"

    @discardableResult
    static func save(_ key: String) -> Bool {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let data = Data(key.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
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
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    static func saveDeviceID(_ value: String) -> Bool { saveValue(value, account: "device-id") }
    static func loadDeviceID() -> String? { loadValue(account: "device-id") }
    static func saveSessionToken(_ value: String) -> Bool { saveValue(value, account: "session-token") }
    static func loadSessionToken() -> String? { loadValue(account: "session-token") }

    private static func saveValue(_ value: String, account: String) -> Bool {
        guard !value.isEmpty else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private static func loadValue(account: String) -> String? {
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

    static func deleteDeviceID() { deleteValue(account: "device-id") }
    static func deleteSessionToken() { deleteValue(account: "session-token") }

    private static func deleteValue(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

struct ContentView: View {
    @State private var isAuthenticated = false
    @State private var isCheckingSavedKey = true
    @State private var authPageID = UUID()
    @State private var keyExpiry: Date?

    var body: some View {
        Group {
            if isCheckingSavedKey {
                ZStack {
                    Color.black.ignoresSafeArea()
                    ProgressView("Đang kiểm tra KEY...")
                        .tint(.purple)
                        .foregroundStyle(.white)
                }
            } else if isAuthenticated {
                SASUKEHomeView(
                    keyExpiry: keyExpiry,
                    onLogout: {
                        SASUKEKeychain.delete()
                        SASUKEKeychain.deleteDeviceID()
                        SASUKEKeychain.deleteSessionToken()
                        UserDefaults.standard.removeObject(forKey: "sasuke.key.expiry")
                        withAnimation(.easeInOut(duration: 0.35)) {
                            isAuthenticated = false
                            keyExpiry = nil
                            authPageID = UUID()
                        }
                    }
                )
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            } else {
                KeyWebsiteView { verifiedKey, expiry, deviceID in
                    Task { await activateKey(verifiedKey, deviceID: deviceID, fallbackExpiry: expiry) }
                }
                .id(authPageID)
                .ignoresSafeArea(edges: .bottom)
                .transition(.opacity)
            }
        }
        .task {
            await restoreSavedKey()
        }
        .preferredColorScheme(.dark)
    }

    @MainActor
    private func activateKey(_ key: String, deviceID: String, fallbackExpiry: Date?) async {
        isCheckingSavedKey = true
        do {
            let token = try await requestNativeSession(key: key, deviceID: deviceID)
            guard SASUKEKeychain.save(key),
                  SASUKEKeychain.saveDeviceID(deviceID),
                  SASUKEKeychain.saveSessionToken(token) else {
                throw NSError(domain: "SASUKEKeychain", code: 1)
            }
            keyExpiry = fallbackExpiry
            if let fallbackExpiry {
                UserDefaults.standard.set(fallbackExpiry.timeIntervalSince1970, forKey: "sasuke.key.expiry")
            }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) {
                isAuthenticated = true
            }
            isCheckingSavedKey = false
        } catch {
            isCheckingSavedKey = false
            authPageID = UUID()
        }
    }

    @MainActor
    private func restoreSavedKey() async {
        guard let savedKey = SASUKEKeychain.load(),
              let deviceID = SASUKEKeychain.loadDeviceID() else {
            isCheckingSavedKey = false
            return
        }

        do {
            let token = try await requestNativeSession(key: savedKey, deviceID: deviceID)
            guard SASUKEKeychain.saveSessionToken(token) else {
                throw NSError(domain: "SASUKEKeychain", code: 2)
            }
            keyExpiry = (UserDefaults.standard.object(forKey: "sasuke.key.expiry") as? Double)
                .map { Date(timeIntervalSince1970: $0) }
            isAuthenticated = true
        } catch {
            // Không mở khóa nếu chưa xác minh được; giữ thông tin trong Keychain
            // để không buộc người dùng nhập lại chỉ vì mạng tạm thời bị lỗi.
        }
        isCheckingSavedKey = false
    }

    private func requestNativeSession(key: String, deviceID: String) async throws -> String {
        var request = URLRequest(url: keyNativeVerifyURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "key": key,
            "deviceId": deviceID
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["ok"] as? Bool == true,
              let token = json["token"] as? String,
              !token.isEmpty else {
            throw NSError(domain: "SASUKEKeyVerification", code: 3)
        }
        return token
    }
}

private struct KeyWebsiteView: UIViewRepresentable {
    let onAuthenticationSuccess: (String, Date?, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onAuthenticationSuccess: onAuthenticationSuccess)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        let successScript = """
        (function() {
            if (window.__sasukeKeyBridge) return;
            window.__sasukeKeyBridge = true;
            var sent = false;
            var pendingKey = "";

            function remember(value) {
                if (!value) return;
                try {
                    var body = typeof value === "string" ? JSON.parse(value) : value;
                    if (body && typeof body.key === "string" && body.key.trim()) {
                        pendingKey = body.key.trim();
                    }
                } catch (_) {}
            }

            document.addEventListener("input", function(event) {
                var el = event.target;
                if (el && el.value && el.matches("input,textarea")) {
                    if (el.type === "password" || /key|code|license|serial/i.test((el.name || "") + " " + (el.id || "") + " " + (el.placeholder || ""))) {
                        pendingKey = el.value.trim();
                    }
                }
            }, true);

            function notifySuccess(json) {
                if (sent || !pendingKey) return;
                sent = true;
                var expiry = null;
                var expiryKeys = ["expiresAt","expires_at","expiry","expires","expiration","expirationDate","expiration_date","validUntil","valid_until","endDate","end_date","expireAt","expire_at","expiresOn","expires_on"];
                function findExpiry(value, depth) {
                    if (!value || typeof value !== "object" || depth > 5) return null;
                    for (var i = 0; i < expiryKeys.length; i++) {
                        if (value[expiryKeys[i]] != null) return value[expiryKeys[i]];
                    }
                    var nested = ["data","result","key","license","record","payload"];
                    for (var j = 0; j < nested.length; j++) {
                        var found = findExpiry(value[nested[j]], depth + 1);
                        if (found != null) return found;
                    }
                    return null;
                }
                expiry = findExpiry(json, 0);
                window.webkit.messageHandlers.sasukeKeySuccess.postMessage({ status: "success", key: pendingKey, expiry: expiry, deviceId: localStorage.getItem("TBL_DEVICE_ID") || "" });
            }

            var originalFetch = window.fetch;
            if (originalFetch) {
                window.fetch = function(input, init) {
                    var url = typeof input === "string" ? input : (input && input.url) || "";
                    var body = init && init.body;
                    if (url.indexOf("/api/verify") !== -1 && body) remember(body);
                    return originalFetch.apply(this, arguments).then(function(response) {
                        if (url.indexOf("/api/verify") !== -1) {
                            response.clone().json().then(function(json) {
                                if (json && (json.ok === true || json.success === true || json.valid === true)) notifySuccess(json);
                            }).catch(function() {});
                        }
                        return response;
                    });
                };
            }

            var originalOpen = XMLHttpRequest.prototype.open;
            var originalSend = XMLHttpRequest.prototype.send;
            XMLHttpRequest.prototype.open = function(method, url) {
                this.__sasukeVerifyRequest = String(url).indexOf("/api/verify") !== -1;
                return originalOpen.apply(this, arguments);
            };
            XMLHttpRequest.prototype.send = function(body) {
                if (this.__sasukeVerifyRequest && body) remember(body);
                if (this.__sasukeVerifyRequest) {
                    this.addEventListener("load", function() {
                        try {
                            var json = JSON.parse(this.responseText);
                            if (json && (json.ok === true || json.success === true || json.valid === true)) notifySuccess(json);
                        } catch (_) {}
                    });
                }
                return originalSend.apply(this, arguments);
            };

            var observer = new MutationObserver(function() {
                if (!pendingKey || sent || !document.body) return;
                var text = document.body.innerText || "";
                if (/xác thực thành công|key hợp lệ|đã kích hoạt|verification successful|successfully verified/i.test(text)) notifySuccess();
            });
            if (document.documentElement) observer.observe(document.documentElement, { childList: true, subtree: true, characterData: true });
        })();
        """
        contentController.addUserScript(
            WKUserScript(source: successScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )
        contentController.add(context.coordinator, name: "sasukeKeySuccess")

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: keyWebsiteURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler {
        private let onAuthenticationSuccess: (String, Date?, String) -> Void

        init(onAuthenticationSuccess: @escaping (String, Date?, String) -> Void) {
            self.onAuthenticationSuccess = onAuthenticationSuccess
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "sasukeKeySuccess",
                  message.frameInfo.isMainFrame,
                  message.frameInfo.securityOrigin.host == keyWebsiteHost,
                  let payload = message.body as? [String: Any],
                  payload["status"] as? String == "success",
                  let key = payload["key"] as? String,
                  !key.isEmpty,
                  let deviceID = payload["deviceId"] as? String,
                  deviceID.range(of: "^[a-fA-F0-9]{48,128}$", options: .regularExpression) != nil else { return }
            let expiry = KeyWebsiteView.parseExpiry(payload["expiry"])

            DispatchQueue.main.async {
                self.onAuthenticationSuccess(key, expiry, deviceID)
            }
        }
    }

    static func parseExpiry(_ value: Any?) -> Date? {
        guard let value, !(value is NSNull) else { return nil }
        if let dictionary = value as? [String: Any] {
            let keys = ["expiresAt","expires_at","expiry","expires","expiration","expirationDate","expiration_date","validUntil","valid_until","endDate","end_date","expireAt","expire_at","expiresOn","expires_on"]
            for key in keys {
                if let date = parseExpiry(dictionary[key]) { return date }
            }
            for key in ["data","result","key","license","record","payload"] {
                if let date = parseExpiry(dictionary[key]) { return date }
            }
            return nil
        }
        if let number = value as? NSNumber {
            let raw = number.doubleValue
            return Date(timeIntervalSince1970: raw > 10_000_000_000 ? raw / 1000 : raw)
        }
        guard let string = value as? String else { return nil }
        if let number = Double(string) {
            return Date(timeIntervalSince1970: number > 10_000_000_000 ? number / 1000 : number)
        }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: string) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSSZ", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }
}

private func parseKeyExpiry(_ json: [String: Any]) -> Date? {
    KeyWebsiteView.parseExpiry(json)
}

private enum SASUKETab: String, CaseIterable {
    case functions = "Chức năng"
    case settings = "Cài đặt"

    var icon: String {
        switch self {
        case .functions: return "square.grid.2x2.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

private struct PurpleWisps: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                for i in 0..<9 {
                    let phase = t * 0.42 + Double(i) * 0.82
                    let y = size.height * (0.18 + CGFloat(i) * 0.085)
                    let drift = CGFloat(sin(phase) * 48)
                    var path = Path()
                    path.move(to: CGPoint(x: -45, y: y + drift))
                    path.addCurve(to: CGPoint(x: size.width + 45, y: y - drift),
                                  control1: CGPoint(x: size.width * 0.28, y: y - 90 + drift),
                                  control2: CGPoint(x: size.width * 0.72, y: y + 90 - drift))
                    ctx.drawLayer { layer in
                        layer.addFilter(.blur(radius: 18))
                        layer.stroke(path, with: .color(Color.purple.opacity(0.30)),
                                     style: StrokeStyle(lineWidth: 22, lineCap: .round))
                    }
                    ctx.stroke(path, with: .color(Color.purple.opacity(0.18)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct MysticMist: View {
    @State private var drift = false
    @State private var breathe = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<7, id: \.self) { index in
                    Ellipse()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.015),
                                    Color(red: 0.72, green: 0.56, blue: 1).opacity(0.26),
                                    Color(red: 0.42, green: 0.20, blue: 0.78).opacity(0.18),
                                    .clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(
                            width: geo.size.width * (0.72 + CGFloat(index % 3) * 0.20),
                            height: 54 + CGFloat(index % 3) * 32
                        )
                        .blur(radius: 19 + CGFloat(index % 3) * 8)
                        .rotationEffect(.degrees(index.isMultiple(of: 2) ? -9 : 8))
                        .offset(
                            x: (drift ? 1 : -1) * (65 + CGFloat(index * 18)),
                            y: geo.size.height * (0.16 + CGFloat(index) * 0.105)
                        )
                        .opacity(breathe ? 1.0 : 0.72)
                }

                ForEach(0..<4, id: \.self) { index in
                    Ellipse()
                        .fill(Color(red: 0.78, green: 0.55, blue: 1).opacity(0.16))
                        .frame(width: geo.size.width * 0.82, height: 34)
                        .blur(radius: 29)
                        .offset(
                            x: drift ? geo.size.width * 0.32 : -geo.size.width * 0.32,
                            y: geo.size.height * (0.28 + CGFloat(index) * 0.19)
                        )
                        .opacity(breathe ? 1.0 : 0.62)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeInOut(duration: 13).repeatForever(autoreverses: true)) {
                    drift = true
                }
                withAnimation(.easeInOut(duration: 5.5).repeatForever(autoreverses: true)) {
                    breathe = true
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct SharinganTomoe: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.width * 0.52, y: rect.height * 0.02))
        path.addCurve(
            to: CGPoint(x: rect.width * 0.78, y: rect.height * 0.72),
            control1: CGPoint(x: rect.width * 1.02, y: rect.height * 0.20),
            control2: CGPoint(x: rect.width * 0.98, y: rect.height * 0.58)
        )
        path.addCurve(
            to: CGPoint(x: rect.width * 0.18, y: rect.height * 0.62),
            control1: CGPoint(x: rect.width * 0.55, y: rect.height * 0.96),
            control2: CGPoint(x: rect.width * 0.18, y: rect.height * 0.98)
        )
        path.addCurve(
            to: CGPoint(x: rect.width * 0.52, y: rect.height * 0.02),
            control1: CGPoint(x: rect.width * 0.52, y: rect.height * 0.38),
            control2: CGPoint(x: rect.width * 0.18, y: rect.height * 0.20)
        )
        path.closeSubpath()
        return path
    }
}

private struct SharinganEyeView: View {
    var size: CGFloat = 34
    var isVisible: Bool = true
    @State private var rotating = false
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.red.opacity(pulsing ? 0.34 : 0.18))
                .frame(width: size * 1.28, height: size * 1.28)
                .blur(radius: size * 0.22)

            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.36, blue: 0.28), Color(red: 0.78, green: 0.02, blue: 0.08), Color(red: 0.28, green: 0.0, blue: 0.04)],
                    center: .center,
                    startRadius: 1,
                    endRadius: size * 0.52
                ))
                .overlay(Circle().stroke(Color.black, lineWidth: max(1.2, size * 0.045)))
                .overlay(Circle().stroke(Color.red.opacity(0.9), lineWidth: max(0.8, size * 0.025)).padding(size * 0.10))
                .overlay {
                    GeometryReader { geo in
                        let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                        let orbit = size * 0.29
                        ZStack {
                            ForEach(0..<3, id: \.self) { index in
                                let angle = Double(index) * 2 * Double.pi / 3
                                SharinganTomoe()
                                    .fill(Color.black)
                                    .frame(width: size * 0.19, height: size * 0.27)
                                    .rotationEffect(.radians(angle + .pi))
                                    .position(
                                        x: center.x + CGFloat(sin(angle)) * orbit,
                                        y: center.y - CGFloat(cos(angle)) * orbit
                                    )
                            }
                            Circle()
                                .fill(Color.black)
                                .frame(width: size * 0.23, height: size * 0.23)
                                .position(x: center.x, y: center.y)
                            Circle()
                                .fill(Color.white.opacity(0.55))
                                .frame(width: size * 0.07, height: size * 0.07)
                                .position(x: center.x - size * 0.10, y: center.y - size * 0.11)
                        }
                        .rotationEffect(.degrees(rotating ? 360 : 0))
                    }
                }
                .frame(width: size, height: size)
                .shadow(color: .red.opacity(0.75), radius: pulsing ? size * 0.30 : size * 0.16)
        }
        .frame(width: size * 1.30, height: size * 1.30)
        .onAppear {
            withAnimation(.linear(duration: 18).repeatForever(autoreverses: false)) { rotating = true }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { pulsing = true }
        }
        .opacity(isVisible ? 1 : 0)
        .accessibilityLabel("Sharingan")
    }
}

private struct SasukeLogo: View {
    @State private var shine = false
    var body: some View {
        Text("SASUKE")
            .font(.custom("Georgia-BoldItalic", size: 30))
            .foregroundStyle(.white)
            .shadow(color: .purple, radius: 12)
            .overlay {
                GeometryReader { geo in
                    Rectangle()
                        .fill(LinearGradient(colors: [.clear, .white, .purple.opacity(0.9), .clear],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: 62)
                        .offset(x: shine ? geo.size.width + 62 : -62)
                        .mask { Text("SASUKE").font(.custom("Georgia-BoldItalic", size: 30)) }
                }
                .clipped()
            }
            .onAppear {
                withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false)) { shine = true }
            }
    }
}

private struct KeyExpiryLabel: View {
    let expiry: Date?
    var body: some View {
        KeyExpiryCountdown(expiry: expiry, showDate: true)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
    }
}

private struct KeyExpiryCountdown: View {
    let expiry: Date?
    var showDate: Bool = false

    var body: some View {
        Group {
            if let expiry {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let remaining = max(0, Int(expiry.timeIntervalSince(timeline.date)))
                    if remaining == 0 {
                        Text("KEY ĐÃ HẾT HẠN")
                            .foregroundStyle(Color.red)
                    } else {
                        let days = remaining / 86_400
                        let hours = (remaining % 86_400) / 3_600
                        let minutes = (remaining % 3_600) / 60
                        let seconds = remaining % 60
                        VStack(spacing: 3) {
                            Text("Còn \(days) ngày")
                            Text(String(format: "%02d:%02d:%02d", hours, minutes, seconds))
                                .monospacedDigit()
                            if showDate {
                                Text(expiry, format: .dateTime.day().month().year())
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.68))
                            }
                        }
                    }
                }
            } else {
                Text("Chưa nhận được ngày hết hạn")
            }
        }
    }
}

private struct SASUKEHomeViewLegacy: View {
    let keyExpiry: Date?
    let onLogout: () -> Void
    @State private var selectedTab: SASUKETab = .functions
    @State private var selectedGameSection = "FF VN"
    @AppStorage("sasuke.mist.enabled") private var mistEnabled = true
    @AppStorage("sasuke.sharingan.enabled") private var sharinganEnabled = true
    @AppStorage("sasuke.ffvn.aimco.ui") private var aimCoUIEnabled = false
    @AppStorage("sasuke.ffvn.aimlock.ui") private var aimLockUIEnabled = false
    @AppStorage("sasuke.ffvn.aimhead.ui") private var aimHeadUIEnabled = false
    @State private var glow = false
    @State private var showingRepositoryFiles = false
    @State private var showing5013PatchCenter = false
    @State private var showingOfflineLibrary = false
    @State private var featureOperationStatus = "Các công tắc chỉ quản lý cấu hình giao diện trong SASUKE."
    private let purple = Color(red: 0.66, green: 0.33, blue: 0.97)

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                if let imagePath = Bundle.main.path(forResource: "sasuke", ofType: "PNG"),
                   let backgroundImage = UIImage(contentsOfFile: imagePath) {
                    Image(uiImage: backgroundImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    Color.black
                }
            }
            .ignoresSafeArea()

            LinearGradient(colors: [.black.opacity(0.40), Color(red: 0.07, green: 0.01, blue: 0.15).opacity(0.66), .black.opacity(0.88)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            if mistEnabled {
                PurpleWisps().ignoresSafeArea()
                MysticMist().ignoresSafeArea()
            }

            Circle()
                .fill(purple.opacity(glow ? 0.22 : 0.08))
                .frame(width: 280, height: 280)
                .blur(radius: 85)
                .offset(x: 135, y: -300)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        header
                        gameSectionTabs
                        switch selectedTab {
                        case .functions: homeContent
                        case .settings: settingsContent
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 22)
                }
                bottomBar
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { glow = true }
        }
        .sheet(isPresented: $showingRepositoryFiles) {
            RepositoryFilesView()
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showing5013PatchCenter) {
            PatchCoreManagerView()
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingOfflineLibrary) {
            SASUKEOfflineLibraryView()
                .preferredColorScheme(.dark)
        }
     }

    private var gameSectionTabs: some View {
        HStack(spacing: 9) {
            gameSectionTab(title: "FF VN")
            gameSectionTab(title: "FIX BAN")
        }
        .padding(7)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(purple.opacity(0.35), lineWidth: 1)
        }
    }

    private func gameSectionTab(title: String) -> some View {
        let isSelected = selectedGameSection == title
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedGameSection = title
            }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .heavy))
                .tracking(1.1)
                .foregroundStyle(isSelected ? .white : .white.opacity(0.62))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(LinearGradient(colors: [purple.opacity(0.95), Color.purple.opacity(0.58)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(isSelected ? .white.opacity(0.22) : .white.opacity(0.08), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    SharinganEyeView(size: 29, isVisible: sharinganEnabled)
                    SasukeLogo()
                }
                Text("A D M I N")
                    .font(.system(size: 11, weight: .heavy)).tracking(4)
                    .foregroundStyle(.white.opacity(0.78))
                Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄 🪽")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(red: 0.91, green: 0.84, blue: 1))
                    .shadow(color: .purple, radius: 5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle().fill(purple.opacity(0.45)).frame(width: 1, height: 82)

            VStack(spacing: 7) {
                Text("✦ THỜI HẠN KEY")
                    .font(.system(size: 11, weight: .heavy)).tracking(1.5)
                    .foregroundStyle(purple)
                KeyExpiryLabel(expiry: keyExpiry)
                Image(systemName: "crown.fill")
                    .foregroundStyle(Color.pink)
                    .shadow(color: .pink, radius: 7)
            }
            .frame(width: 112)
        }
        .padding(17)
        .background(.ultraThinMaterial)
        .background(Color.purple.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(purple.opacity(glow ? 0.85 : 0.32), lineWidth: 1.4)
                .shadow(color: purple.opacity(glow ? 0.55 : 0.18), radius: glow ? 16 : 5)
        }
    }

    private var homeContent: some View {
        VStack(alignment: .leading, spacing: 13) {
            // Đưa các công tắc FF VN lên đầu trang để người dùng nhìn thấy ngay,
            // không phải cuộn qua banner lớn mới tới chức năng.
            if selectedGameSection == "FF VN" {
                ffVNFunctionCards
            } else {
                fixBanPlaceholder
            }
            heroPanel
            functionSettings
            offlineLibraryCard
            repositoryFilesCard
            threeOneFivePatchCenterCard
        }
    }

    // Các mục này chỉ là thẻ giao diện, không thực thi aim/payload hoặc can thiệp trò chơi.
    private var ffVNFunctionCards: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionTitle("CHỨC NĂNG FF VN")
            functionSwitchRow(
                title: "AIM CỔ",
                subtitle: "Công tắc lưu cấu hình trong SASUKE.",
                icon: "scope",
                featureKey: "aim-co-ui",
                isOn: $aimCoUIEnabled,
                usesSharingan: true
            )
            functionSwitchRow(
                title: "AIMLOCK",
                subtitle: "Công tắc lưu cấu hình trong SASUKE.",
                icon: "viewfinder",
                featureKey: "aimlock-ui",
                isOn: $aimLockUIEnabled,
                usesSharingan: true
            )
            functionSwitchRow(
                title: "AIMHEAD",
                subtitle: "Công tắc lưu cấu hình trong SASUKE.",
                icon: "target",
                featureKey: "aimhead-ui",
                isOn: $aimHeadUIEnabled,
                usesSharingan: true
            )
            sectionTitle("PATCH CORE 5013")
            Button {
                showing5013PatchCenter = true
            } label: {
                Label("MỞ PATCH CORE", systemImage: "square.stack.3d.up.fill")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(purple.opacity(0.65), in: RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain)
            .padding(14)
            .panelStyle(purple: purple)
        }
    }

    private var fixBanPlaceholder: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("FIX BAN")
            Text("Khu vực FIX BAN — chưa có nội dung.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(purple.opacity(0.3), lineWidth: 1)
                }
        }
    }

    private var functionSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("TÙY CHỈNH GIAO DIỆN")
            functionSwitchRow(
                title: "Làn sương tím",
                subtitle: "Bật hoặc tắt hiệu ứng sương chuyển động nền.",
                icon: "cloud.fog.fill",
                featureKey: "purple-mist",
                isOn: $mistEnabled
            )
            functionSwitchRow(
                title: "Biểu tượng Sharingan",
                subtitle: "Hiển thị hoặc ẩn biểu tượng Sharingan trong giao diện.",
                icon: "eye.fill",
                featureKey: "sharingan",
                isOn: $sharinganEnabled
            )
            // Các ô khung trống để người dùng tự bổ sung nội dung sau này.
            ForEach(1...6, id: \.self) { number in
                emptyFunctionShell(number: number)
            }
            Text(featureOperationStatus)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.68))
                .padding(.horizontal, 3)
        }
    }

    private func emptyFunctionShell(number: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "square.dashed")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 42, height: 42)
                .background(purple.opacity(0.16), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "Ô CHỨC NĂNG %02d", number))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.82))
                Text("Khung trống — chưa gắn chức năng")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.48))
            }
            Spacer()
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(purple.opacity(0.8))
        }
        .padding(13)
        .panelStyle(purple: purple)
        .accessibilityElement(children: .combine)
    }

    private func functionSwitchRow(
        title: String,
        subtitle: String,
        icon: String,
        featureKey: String,
        isOn: Binding<Bool>,
        usesSharingan: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            Group {
                if usesSharingan {
                    SharinganEyeView(size: 32, isVisible: true)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(purple.opacity(0.28), in: RoundedRectangle(cornerRadius: 13))
                }
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                Text(subtitle).font(.system(size: 10)).foregroundStyle(.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(purple)
                .accessibilityLabel(title)
                .onChange(of: isOn.wrappedValue) { enabled in
                    do {
                        if enabled {
                            try SASUKEFeaturePatchManager.apply(featureKey)
                            featureOperationStatus = "Đã áp dụng cấu hình: " + title
                        } else {
                            try SASUKEFeaturePatchManager.restore(featureKey)
                            featureOperationStatus = "Đã khôi phục cấu hình mặc định: " + title
                        }
                    } catch {
                        // Nếu ghi cấu hình thất bại, hoàn tác trạng thái công tắc trên giao diện.
                        isOn.wrappedValue = !enabled
                        featureOperationStatus = "Không thể cập nhật cấu hình: " + error.localizedDescription
                    }
                }
        }
        .padding(13)
        .panelStyle(purple: purple)
    }

    private var offlineLibraryCard: some View {
        Button {
            showingOfflineLibrary = true
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(purple.opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text("THƯ VIỆN NGOẠI TUYẾN SASUKE")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Hướng dẫn sử dụng, cấu hình và xử lý sự cố có sẵn trong app.")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.62))
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.pink)
            }
            .padding(14)
            .panelStyle(purple: purple)
        }
        .buttonStyle(.plain)
    }

    private var repositoryFilesCard: some View {
        Button {
            showingRepositoryFiles = true
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(purple.opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Thư viện tệp 5013")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Xem tài liệu và thông tin từ gói source 5013.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.pink)
            }
            .padding(14)
            .panelStyle(purple: purple)
        }
        .buttonStyle(.plain)
    }

    private var threeOneFivePatchCenterCard: some View {
        Button {
            showing5013PatchCenter = true
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(purple.opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text("5013 Patch Center")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Xem thông tin gói PatchCore 5013 được liên kết với SASUKE.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.pink)
            }
            .padding(14)
            .panelStyle(purple: purple)
        }
        .buttonStyle(.plain)
    }

    private var heroPanel: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .fill(LinearGradient(
                    colors: [
                        Color(red: 0.25, green: 0.09, blue: 0.43).opacity(0.96),
                        Color(red: 0.10, green: 0.04, blue: 0.22).opacity(0.94),
                        Color.black.opacity(0.82)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            Circle()
                .fill(purple.opacity(0.30))
                .frame(width: 150, height: 150)
                .blur(radius: 42)
                .offset(x: 235, y: -48)
            Circle()
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
                .frame(width: 132, height: 132)
                .overlay(Circle().stroke(purple.opacity(0.20), lineWidth: 1).padding(12))
                .overlay {
                    SharinganEyeView(size: 58, isVisible: sharinganEnabled)
                }
                .offset(x: 230, y: 3)
                .opacity(0.8)
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 7) {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                        .shadow(color: .green, radius: 5)
                    Text("HỆ THỐNG ĐANG HOẠT ĐỘNG")
                        .font(.system(size: 9, weight: .heavy)).tracking(1.5)
                        .foregroundStyle(Color.white.opacity(0.78))
                }
                Text("Chào mừng trở lại")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                Text("SASUKE")
                    .font(.system(size: 31, weight: .black, design: .serif).italic())
                    .tracking(2)
                    .foregroundStyle(.white)
                    .shadow(color: purple.opacity(0.9), radius: 12)
                Text("Không gian trải nghiệm của bạn đã sẵn sàng.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .lineLimit(2)
                    .frame(maxWidth: 225, alignment: .leading)
            }
            .padding(.vertical, 22)
            .padding(.horizontal, 19)
        }
        .frame(height: 184)
        .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .stroke(LinearGradient(
                    colors: [purple.opacity(0.85), .white.opacity(0.18), purple.opacity(0.28)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ), lineWidth: 1.2)
        }
        .shadow(color: purple.opacity(0.22), radius: 16, y: 7)
    }

    private var accountContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("TÀI KHOẢN")
            HStack(spacing: 13) {
                Image(systemName: "person.fill").font(.largeTitle)
                    .foregroundStyle(.white).frame(width: 54, height: 54)
                    .background(purple.opacity(0.25), in: Circle())
                VStack(alignment: .leading, spacing: 5) {
                    Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄").font(.headline).foregroundStyle(.white)
                    Text("Trạng thái: Đã xác thực").font(.caption).foregroundStyle(.green)
                }
                Spacer()
            }
            .padding(16).panelStyle(purple: purple)
            infoRow("Ứng dụng", value: "SASUKE")
            infoRow("Trạng thái KEY", value: "Đã xác thực")
            infoRow("Phiên hiện tại", value: "Đang hoạt động")
            Button(action: onLogout) {
                Label("Đăng xuất", systemImage: "rectangle.portrait.and.arrow.right")
                    .font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(15)
                    .background(Color.red.opacity(0.22), in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
        }
    }

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 15) {
            sectionTitle("CÀI ĐẶT")
            HStack(spacing: 12) {
                Image(systemName: "crown.fill")
                    .font(.title2).foregroundStyle(Color.pink)
                    .frame(width: 44, height: 44)
                    .background(Color.purple.opacity(0.22), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("ADMIN").font(.system(size: 14, weight: .heavy)).tracking(2).foregroundStyle(.white)
                    Text("Quản trị viên SASUKE").font(.caption).foregroundStyle(.white.opacity(0.62))
                }
                Spacer()
            }
            .padding(16).panelStyle(purple: purple)

            Link(destination: URL(string: "https://zalo.me/84362627341")!) {
                HStack(spacing: 12) {
                    Image(systemName: "message.fill").foregroundStyle(.white)
                    Text("Zalo Mờ TịnhVN").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "arrow.up.right").foregroundStyle(.white.opacity(0.7))
                }
                .padding(17).panelStyle(purple: purple)
            }
        }
    }

    private var helpContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("TRỢ GIÚP")
            helpCard("Xác thực KEY", "Hoàn tất xác thực trên trang KEY để mở khóa ứng dụng.", icon: "key.fill")
            helpCard("Ghi nhớ KEY", "SASUKE sẽ tự kiểm tra KEY đã lưu khi bạn mở lại ứng dụng.", icon: "checkmark.shield.fill")
            helpCard("Hỗ trợ", "Nếu trang KEY không tải được, hãy kiểm tra kết nối mạng rồi thử lại.", icon: "lifepreserver.fill")
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            ForEach(SASUKETab.allCases, id: \.self) { tab in
                let active = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { selectedTab = tab }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: tab.icon).font(.system(size: 18, weight: .semibold))
                        Text(tab.rawValue).font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(active ? Color.pink : .white.opacity(0.62))
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .fill(purple.opacity(0.22))
                                .overlay(RoundedRectangle(cornerRadius: 17).stroke(purple.opacity(0.5)))
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(7)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 25).stroke(purple.opacity(0.48), lineWidth: 1))
        .padding(.horizontal, 10).padding(.bottom, 5)
    }

    private func sectionTitle(_ title: String) -> some View {
        HStack(spacing: 9) {
            Rectangle().fill(purple.opacity(0.85)).frame(height: 1)
            Text("◆ " + title + " ◆")
                .font(.system(size: 11, weight: .heavy)).tracking(2)
                .foregroundStyle(purple).fixedSize()
            Rectangle().fill(purple.opacity(0.85)).frame(height: 1)
        }
        .padding(.vertical, 4)
    }

    private func menuCard(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: icon).font(.system(size: 23))
                    .foregroundStyle(.white).frame(width: 48, height: 48)
                    .background(purple.opacity(0.25), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.pink)
            }
            .padding(.horizontal, 15).frame(height: 72)
            .panelStyle(purple: purple)
        }
        .buttonStyle(.plain)
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.white.opacity(0.62))
            Spacer()
            Text(value).fontWeight(.semibold).foregroundStyle(.white)
        }
        .font(.subheadline).padding(15).panelStyle(purple: purple)
    }

    private func helpCard(_ title: String, _ detail: String, icon: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(purple).frame(width: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16).panelStyle(purple: purple)
    }
}

private struct SASUKEOfflineLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var expandedItem: String? = "basics"
    private let purple = Color(red: 0.66, green: 0.33, blue: 0.97)

    private let entries: [(id: String, title: String, subtitle: String, icon: String, body: String)] = [
        ("basics", "Hướng dẫn giao diện", "Các khu vực chính của SASUKE", "square.grid.2x2.fill",
         "Trang Chức năng chứa các tùy chỉnh giao diện. Công tắc Làn sương tím điều khiển hiệu ứng nền; công tắc Sharingan điều khiển biểu tượng mắt. Trạng thái tùy chỉnh được lưu trên thiết bị."),
        ("settings", "Quản lý cấu hình", "Áp dụng và khôi phục tùy chỉnh", "slider.horizontal.3",
         "Khi bật một tùy chỉnh, SASUKE lưu trạng thái trong vùng dữ liệu riêng của ứng dụng. Khi tắt, ứng dụng khôi phục cấu hình trước đó. Các thiết lập này chỉ tác động đến giao diện và dữ liệu của SASUKE."),
        ("support", "Khắc phục sự cố", "Các bước kiểm tra cơ bản", "wrench.and.screwdriver.fill",
         "Nếu giao diện chưa cập nhật, hãy tắt rồi bật lại công tắc tương ứng và khởi động lại ứng dụng. Nếu xác thực KEY không tải được, kiểm tra kết nối mạng rồi thử lại. Không xóa dữ liệu ứng dụng nếu bạn chưa sao lưu thông tin cần thiết.")
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        Text("NỘI DUNG ĐƯỢC LƯU SẴN TRONG ỨNG DỤNG")
                            .font(.system(size: 10, weight: .heavy))
                            .tracking(1.2)
                            .foregroundStyle(purple)
                            .padding(.bottom, 4)
                        ForEach(entries, id: \.id) { entry in
                            VStack(alignment: .leading, spacing: 10) {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        expandedItem = expandedItem == entry.id ? nil : entry.id
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: entry.icon)
                                            .foregroundStyle(.white)
                                            .frame(width: 40, height: 40)
                                            .background(purple.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(entry.title)
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(.white)
                                            Text(entry.subtitle)
                                                .font(.system(size: 11))
                                                .foregroundStyle(.white.opacity(0.62))
                                        }
                                        Spacer()
                                        Image(systemName: expandedItem == entry.id ? "chevron.up" : "chevron.down")
                                            .foregroundStyle(purple)
                                    }
                                }
                                .buttonStyle(.plain)
                                if expandedItem == entry.id {
                                    Text(entry.body)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.78))
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.leading, 52)
                                }
                            }
                            .padding(14)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(purple.opacity(0.38), lineWidth: 1))
                        }
                        Text("Thư viện này hoạt động ngoại tuyến và chỉ chứa hướng dẫn cho các chức năng hợp lệ của SASUKE.")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.top, 4)
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Thư viện SASUKE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(purple)
                }
            }
        }
        .tint(purple)
    }
}

private extension View {
    func panelStyle(purple: Color) -> some View {
        background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .background(purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(purple.opacity(0.42), lineWidth: 1))
            .shadow(color: purple.opacity(0.20), radius: 10)
    }
}

// Các màn hình giữ nguyên điểm truy cập trong giao diện; hiển thị rõ trạng thái tích hợp hiện tại.
private struct RepositoryFilesView: View {
    @Environment(\.dismiss) private var dismiss
    private let purple = Color(red: 0.66, green: 0.33, blue: 0.97)

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 14) {
                    Image(systemName: "doc.zipper")
                        .font(.system(size: 38))
                        .foregroundStyle(purple)
                    Text("SOURCE 5013")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("Bản build này sử dụng gói 5013-patch-core-ios16-27.3.zip. Trình duyệt tệp repository chưa được kết nối trong host hiện tại.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
            }
            .navigationTitle("Tài liệu source 5013")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .tint(purple)
    }
}


// Giao diện Build #86 được nhúng sau khi KEY đã được Worker xác thực.
// Các sheet vẫn được trình bày tại file này để giữ nguyên các màn hình hiện có.
struct SASUKEHomeView: View {
    let keyExpiry: Date?
    let onLogout: () -> Void
    @State private var showingPatchCenter = false
    @State private var showingRepositoryFiles = false
    @State private var showingOfflineLibrary = false

    var body: some View {
        SASUKEAdminDesignView(
            keyExpiry: keyExpiry,
            onLogout: onLogout,
            onOpenPatchCenter: { showingPatchCenter = true },
            onOpenRepositoryFiles: { showingRepositoryFiles = true },
            onOpenOfflineLibrary: { showingOfflineLibrary = true }
        )
        .sheet(isPresented: $showingPatchCenter) {
            PatchCoreManagerView().preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingRepositoryFiles) {
            RepositoryFilesView().preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingOfflineLibrary) {
            SASUKEOfflineLibraryView().preferredColorScheme(.dark)
        }
    }
}
