import SwiftUI
import Security

private enum SASUKEKeychain {
    private static let service = "com.sasuke.key-auth"

    static func read(_ account: String) -> String? {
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

    static func write(_ value: String, account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            var insert = query
            attributes.forEach { insert[$0.key] = $0.value }
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    static func remove(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
struct KeyAuthGate<Content: View>: View {
    @ViewBuilder private let content: () -> Content
    @State private var key = ""
    @State private var isChecking = false
    @State private var isVerified = false
    @State private var message = "Nhập Key để xác thực tài khoản."
    @State private var isError = false

    private let endpoint = URL(string: "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/api/native/verify")!

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        Group {
            if isVerified {
                content()
            } else {
                loginView
            }
        }
        .task { await restoreSession() }
        .preferredColorScheme(.dark)
    }

    private var loginView: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.035, green: 0.005, blue: 0.08), Color(red: 0.12, green: 0.025, blue: 0.23), .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(Color(red: 0.78, green: 0.48, blue: 1))
                    .shadow(color: .purple, radius: 18)
                Text("SASUKE")
                    .font(.system(size: 34, weight: .black, design: .rounded))
                    .tracking(5)
                    .foregroundStyle(.white)
                Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽 · KEY VERIFICATION")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(.purple.opacity(0.9))
                VStack(spacing: 12) {
                    TextField("Nhập API Key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .padding(15)
                        .background(Color.white.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.purple.opacity(0.55), lineWidth: 1))
                    Button {
                        Task { await verify(key, saveKey: true) }
                    } label: {
                        HStack {
                            if isChecking { ProgressView().tint(.black) }
                            Text(isChecking ? "ĐANG XÁC THỰC..." : "XÁC THỰC KEY")
                                .font(.system(size: 14, weight: .heavy))
                                .tracking(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .foregroundStyle(.black)
                        .background(LinearGradient(colors: [Color(red: 0.88, green: 0.75, blue: 1), Color(red: 0.66, green: 0.35, blue: 0.95)],
                                                   startPoint: .leading, endPoint: .trailing))
                        .clipShape(RoundedRectangle(cornerRadius: 13))
                    }
                    .disabled(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isError ? Color.red.opacity(0.9) : Color.purple.opacity(0.95))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                .padding(18)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.purple.opacity(0.35), lineWidth: 1))
                Text("Key được lưu an toàn trong iOS Keychain trên thiết bị này.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
    }

    private func restoreSession() async {
        guard !isVerified, let savedKey = SASUKEKeychain.read("verified-key"), !savedKey.isEmpty else { return }
        key = savedKey
        await verify(savedKey, saveKey: false)
    }

    private func stableDeviceID() -> String {
        if let existing = SASUKEKeychain.read("device-id"), existing.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil {
            return existing
        }
        let value = (UUID().uuidString + UUID().uuidString)
            .replacingOccurrences(of: "-", with: "")
            .lowercased()
        SASUKEKeychain.write(value, account: "device-id")
        return value
    }

    private func verify(_ rawKey: String, saveKey: Bool) async {
        guard !isChecking else { return }
        let cleanKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else {
            message = "Vui lòng nhập Key."
            isError = true
            return
        }

        isChecking = true
        isError = false
        message = "Đang kết nối máy chủ xác thực..."
        defer { isChecking = false }

        do {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.timeoutInterval = 20
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "key": cleanKey,
                "deviceId": stableDeviceID()
            ])

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            let payload = try? JSONDecoder().decode(VerifyResponse.self, from: data)
            guard (200...299).contains(http.statusCode), payload?.ok == true else {
                let serverMessage = payload?.message ?? "Máy chủ trả về lỗi HTTP \(http.statusCode)."
                message = serverMessage
                isError = true
                if http.statusCode == 401 || http.statusCode == 403 {
                    SASUKEKeychain.remove("verified-key")
                    UserDefaults.standard.removeObject(forKey: "sk_exp")
                }
                return
            }

            guard let expiresAtMilliseconds = payload?.expiresAt, expiresAtMilliseconds.isFinite else {
                message = "Máy chủ không trả về thời hạn Key hợp lệ."
                isError = true
                return
            }

            if saveKey { SASUKEKeychain.write(cleanKey, account: "verified-key") }
            if let token = payload?.token { SASUKEKeychain.write(token, account: "session-token") }
            let expirySeconds = expiresAtMilliseconds >= 8_000_000_000_000_000
                ? 4_102_444_800
                : expiresAtMilliseconds / 1000
            UserDefaults.standard.set(expirySeconds, forKey: "sk_exp")
            message = payload?.message ?? "Xác thực thành công."
            isVerified = true
        } catch {
            message = "Không kết nối được máy chủ: \(error.localizedDescription)"
            isError = true
        }
    }
}

private struct VerifyResponse: Decodable {
    let ok: Bool
    let message: String?
    let token: String?
    let expiresAt: Double?
}
