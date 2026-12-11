import SwiftUI
import UIKit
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
    @State private var showVerification = false
    @State private var message = ""
    @State private var isError = false

    // Native endpoint defined by the supplied Tinh Bat Luc Worker.
    private let endpoint = URL(string: "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/api/native/verify")!

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        Group {
            if isVerified {
                content()
            } else if showVerification {
                verificationView
            } else {
                welcomeView
            }
        }
        .task { await restoreSession() }
        .preferredColorScheme(.dark)
    }

    private var pageBackground: some View {
        ZStack {
            Color(red: 0.035, green: 0.039, blue: 0.055)
            RadialGradient(
                colors: [Color(red: 0.19, green: 0.18, blue: 0.27).opacity(0.72), .clear],
                center: .top, startRadius: 8, endRadius: 430
            )
        }
        .ignoresSafeArea()
    }

    private var welcomeView: some View {
        ZStack {
            pageBackground
            VStack(spacing: 22) {
                Spacer()
                VStack(spacing: 13) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.17, blue: 0.22), Color(red: 0.055, green: 0.06, blue: 0.085)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.24), lineWidth: 1))
                        Image(systemName: "eye.fill")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(Color(red: 0.88, green: 0.88, blue: 0.93))
                    }
                    .frame(width: 76, height: 76)
                    Text("SASUKE")
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                        .tracking(3)
                        .foregroundStyle(.white)
                    Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄 🪽")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(2)
                        .foregroundStyle(Color(red: 0.68, green: 0.68, blue: 0.76))
                }
                .padding(.bottom, 18)

                Button {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        showVerification = true
                        message = ""
                        isError = false
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 19))
                        Text("Xác nhận & vào hệ thống")
                            .font(.system(size: 15, weight: .bold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(Color(red: 0.08, green: 0.08, blue: 0.10))
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(LinearGradient(colors: [Color(red: 0.94, green: 0.94, blue: 0.96), Color(red: 0.70, green: 0.71, blue: 0.78)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
                Spacer()
                Text("© 2026 SASUKE. Bảo lưu mọi quyền.")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.42))
                    .padding(.bottom, 18)
            }
        }
    }

    private var verificationView: some View {
        ZStack {
            pageBackground
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Spacer(minLength: 70)
                    VStack(spacing: 10) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 35, weight: .medium))
                            .foregroundStyle(Color(red: 0.83, green: 0.83, blue: 0.89))
                        Text("SASUKE")
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .tracking(3)
                            .foregroundStyle(.white)
                        Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄 🪽")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(2.2)
                            .foregroundStyle(Color(red: 0.67, green: 0.67, blue: 0.76))
                    }
                    .padding(.bottom, 28)

                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            Image(systemName: "key.horizontal.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(Color(red: 0.86, green: 0.86, blue: 0.92))
                                .frame(width: 46, height: 46)
                                .background(Color.white.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 13))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Xác thực Key")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(.white)
                                Text("Nhập mã Key để kiểm tra trạng thái sử dụng.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.white.opacity(0.58))
                            }
                        }

                        TextField("Nhập mã Key", text: $key)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .textContentType(.password)
                            .font(.system(size: 15))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .frame(height: 54)
                            .background(Color.black.opacity(0.34))
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.17), lineWidth: 1))

                        Button {
                            Task { await verify(key, saveKey: true) }
                        } label: {
                            HStack(spacing: 9) {
                                if isChecking { ProgressView().tint(Color.black) }
                                Text(isChecking ? "ĐANG KIỂM TRA..." : "XÁC THỰC KEY")
                                    .font(.system(size: 14, weight: .heavy))
                                    .tracking(0.6)
                            }
                            .foregroundStyle(Color(red: 0.07, green: 0.07, blue: 0.09))
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(LinearGradient(colors: [Color(red: 0.94, green: 0.94, blue: 0.96), Color(red: 0.70, green: 0.71, blue: 0.78)], startPoint: .leading, endPoint: .trailing))
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                        }
                        .buttonStyle(.plain)
                        .disabled(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .opacity(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.62 : 1)

                        if !message.isEmpty {
                            Text(message)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isError ? Color(red: 1, green: 0.55, blue: 0.55) : Color(red: 0.67, green: 0.85, blue: 0.74))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(20)
                    .background(LinearGradient(colors: [Color(red: 0.11, green: 0.12, blue: 0.16), Color(red: 0.055, green: 0.06, blue: 0.085)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .clipShape(RoundedRectangle(cornerRadius: 21))
                    .overlay(RoundedRectangle(cornerRadius: 21).stroke(Color.white.opacity(0.16), lineWidth: 1))
                    .shadow(color: .black.opacity(0.3), radius: 25, y: 12)
                    .padding(.horizontal, 18)

                    Button {
                        guard let url = URL(string: "https://zalo.me/84362627341") else { return }
                        UIApplication.shared.open(url)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "message.fill")
                            Text("Liên hệ Zalo Dev Mờ Tịnh")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 18)

                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) { showVerification = false }
                    } label: {
                        Text("Quay lại")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.52))
                            .padding(.top, 12)
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 48)
                    Text("© 2026 SASUKE. Bảo lưu mọi quyền.")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(0.4))
                        .padding(.bottom, 20)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func restoreSession() async {
        guard !isVerified, let savedKey = SASUKEKeychain.read("verified-key"), !savedKey.isEmpty else { return }
        key = savedKey
        await verify(savedKey, saveKey: false)
    }

    private func stableDeviceID() -> String {
        if let existing = SASUKEKeychain.read("device-id"),
           existing.range(of: "^[a-f0-9]{48,128}$", options: .regularExpression) != nil {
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
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            let payload = try? JSONDecoder().decode(VerifyResponse.self, from: data)

            guard (200...299).contains(http.statusCode), payload?.ok == true else {
                message = payload?.message ?? "Máy chủ trả về lỗi HTTP \(http.statusCode)."
                isError = true
                if http.statusCode == 401 || http.statusCode == 403 {
                    SASUKEKeychain.remove("verified-key")
                    SASUKEKeychain.remove("session-token")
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
            message = payload?.message ?? "Kích hoạt KEY thành công."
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
