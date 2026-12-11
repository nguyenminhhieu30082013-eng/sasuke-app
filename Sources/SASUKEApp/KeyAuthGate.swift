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

    // Giữ endpoint native hiện có của Worker.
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

    private var welcomeView: some View {
        ZStack {
            SasukeAuthBackground()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 26) {
                    Spacer(minLength: 48)

                    VStack(spacing: 18) {
                        SharinganAuthEye(size: 112)
                        VStack(spacing: 8) {
                            Text("SASUKE")
                                .font(.custom("PermanentMarker-Regular", size: 52))
                                .tracking(2)
                                .foregroundStyle(
                                    LinearGradient(colors: [.white, Color(red: 0.86, green: 0.75, blue: 1), Color(red: 0.58, green: 0.32, blue: 1)],
                                                   startPoint: .top, endPoint: .bottom)
                                )
                                .shadow(color: Color.sasukePurple.opacity(0.95), radius: 15)
                            Text("T W E A K  &  U T I L I T Y")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .tracking(3.2)
                                .foregroundStyle(Color.sasukeLavender)
                            Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄 🪽")
                                .font(.system(size: 15, weight: .semibold, design: .serif))
                                .italic()
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                    .padding(.vertical, 30)
                    .frame(maxWidth: .infinity)
                    .sasukeAuthCard()

                    Button {
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
                            showVerification = true
                            message = ""
                            isError = false
                        }
                    } label: {
                        HStack(spacing: 13) {
                            SharinganAuthEye(size: 42)
                            Text("XÁC NHẬN & VÀO HỆ THỐNG")
                                .font(.system(size: 14, weight: .heavy, design: .rounded))
                                .tracking(0.6)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 16, weight: .black))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(maxWidth: .infinity, minHeight: 70)
                        .background(
                            LinearGradient(colors: [Color(red: 0.67, green: 0.39, blue: 1),
                                                    Color(red: 0.40, green: 0.16, blue: 0.82),
                                                    Color(red: 0.27, green: 0.08, blue: 0.58)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.sasukeLavender.opacity(0.8), lineWidth: 1.4))
                        .shadow(color: Color.sasukePurple.opacity(0.55), radius: 22, y: 9)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)

                    Spacer(minLength: 30)
                    Text("© 2026 SASUKE. Bảo lưu mọi quyền.")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.sasukeMuted)
                        .padding(.bottom, 22)
                }
                .padding(.horizontal, 22)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var verificationView: some View {
        ZStack {
            SasukeAuthBackground()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    Spacer(minLength: 30)

                    VStack(spacing: 10) {
                        SharinganAuthEye(size: 76)
                        Text("SASUKE")
                            .font(.custom("PermanentMarker-Regular", size: 38))
                            .foregroundStyle(.white)
                            .shadow(color: Color.sasukePurple, radius: 12)
                        Text("XÁC THỰC QUYỀN TRUY CẬP")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(2.5)
                            .foregroundStyle(Color.sasukeLavender)
                    }
                    .padding(.bottom, 6)

                    VStack(spacing: 18) {
                        VStack(spacing: 7) {
                            Text("Xác thực Key")
                                .font(.system(size: 23, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text("Nhập mã Key để kiểm tra trạng thái sử dụng.")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.sasukeMuted)
                                .multilineTextAlignment(.center)
                        }

                        TextField("NHẬP MÃ KEY", text: $key)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .textContentType(.password)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .tracking(1.1)
                            .foregroundStyle(.white)
                            .tint(Color.sasukeLavender)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .frame(height: 58)
                            .background(Color.black.opacity(0.42))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.sasukeLavender.opacity(0.42), lineWidth: 1))

                        Button {
                            Task { await verify(key, saveKey: true) }
                        } label: {
                            HStack(spacing: 10) {
                                if isChecking {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "key.fill")
                                }
                                Text(isChecking ? "ĐANG KIỂM TRA..." : "XÁC THỰC KEY")
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .tracking(1)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 58)
                            .background(
                                LinearGradient(colors: [Color(red: 0.68, green: 0.40, blue: 1),
                                                        Color(red: 0.43, green: 0.18, blue: 0.86)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.white.opacity(0.42), lineWidth: 1))
                            .shadow(color: Color.sasukePurple.opacity(0.5), radius: 16, y: 7)
                        }
                        .buttonStyle(.plain)
                        .disabled(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .opacity(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.58 : 1)

                        if !message.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                                Text(message).multilineTextAlignment(.leading)
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isError ? Color(red: 1, green: 0.48, blue: 0.58) : Color.sasukeLavender)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background((isError ? Color.red : Color.sasukePurple).opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(22)
                    .sasukeAuthCard()

                    Button {
                        guard let url = URL(string: "https://zalo.me/84362627341") else { return }
                        UIApplication.shared.open(url)
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "message.fill")
                            Text("Liên hệ Zalo Dev Mờ Tịnh")
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.white.opacity(0.055))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.sasukeLavender.opacity(0.28), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            showVerification = false
                            message = ""
                        }
                    } label: {
                        Label("Quay lại", systemImage: "chevron.left")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.sasukeMuted)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)

                    Text("© 2026 SASUKE. Bảo lưu mọi quyền.")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.sasukeMuted.opacity(0.8))
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 22)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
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

private struct SasukeAuthBackground: View {
    private var backgroundImage: UIImage? {
        guard let url = Bundle.main.url(forResource: "sasuke", withExtension: "PNG") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(red: 0.025, green: 0.012, blue: 0.055)
                if let image = backgroundImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .overlay(Color.black.opacity(0.43))
                }
                LinearGradient(colors: [Color.black.opacity(0.22), Color(red: 0.055, green: 0.012, blue: 0.12).opacity(0.48), Color.black.opacity(0.72)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color.sasukePurple.opacity(0.25), .clear],
                               center: .center, startRadius: 20, endRadius: 330)
                Circle()
                    .fill(Color.sasukePurple.opacity(0.15))
                    .frame(width: 260, height: 260)
                    .blur(radius: 80)
                    .offset(x: proxy.size.width * 0.34, y: -proxy.size.height * 0.28)
                Circle()
                    .fill(Color(red: 0.43, green: 0.12, blue: 0.92).opacity(0.13))
                    .frame(width: 300, height: 300)
                    .blur(radius: 90)
                    .offset(x: -proxy.size.width * 0.38, y: proxy.size.height * 0.28)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
    }
}

private struct SharinganAuthEye: View {
    let size: CGFloat
    @State private var rotation = 0.0
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.13, green: 0.015, blue: 0.045))
                .overlay(
                    Circle().fill(
                        RadialGradient(colors: [Color(red: 1, green: 0.28, blue: 0.34),
                                                Color(red: 0.72, green: 0.025, blue: 0.12),
                                                Color(red: 0.25, green: 0.005, blue: 0.035)],
                                       center: .center, startRadius: 2, endRadius: size * 0.52)
                    )
                )
                .overlay(Circle().stroke(Color.black.opacity(0.9), lineWidth: 3))
                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1).padding(5))
                .shadow(color: Color(red: 0.95, green: 0.04, blue: 0.19).opacity(pulsing ? 0.9 : 0.45),
                        radius: pulsing ? 22 : 10)

            Circle()
                .stroke(Color.black.opacity(0.85), lineWidth: 2)
                .padding(size * 0.19)

            ForEach(0..<3, id: \.self) { index in
                ZStack(alignment: .top) {
                    Circle().fill(Color.black).frame(width: size * 0.105, height: size * 0.105)
                    Capsule().fill(Color.black)
                        .frame(width: size * 0.075, height: size * 0.16)
                        .offset(y: size * 0.085)
                }
                .offset(y: -size * 0.31)
                .rotationEffect(.degrees(Double(index) * 120))
            }
            .rotationEffect(.degrees(rotation))

            Circle()
                .fill(Color.black)
                .frame(width: size * 0.18, height: size * 0.18)
                .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color(red: 0.98, green: 0.72, blue: 0.78).opacity(0.6), lineWidth: 1.2))
        .onAppear {
            withAnimation(.linear(duration: 22).repeatForever(autoreverses: false)) {
                rotation = 360
            }
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        }
        .accessibilityLabel("Sharingan")
    }
}

private extension View {
    func sasukeAuthCard() -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.105, green: 0.045, blue: 0.20).opacity(0.94),
                                                  Color(red: 0.025, green: 0.012, blue: 0.07).opacity(0.96)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(
                        AngularGradient(colors: [Color.sasukeLavender.opacity(0.9),
                                                  Color.sasukePurple.opacity(0.25),
                                                  Color.white.opacity(0.5),
                                                  Color.sasukePurple.opacity(0.25),
                                                  Color.sasukeLavender.opacity(0.9)],
                                        center: .center),
                        lineWidth: 1.3
                    )
            )
            .shadow(color: Color.sasukePurple.opacity(0.32), radius: 28, y: 12)
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
                    .padding(5)
                    .allowsHitTesting(false)
            )
    }
}

private extension Color {
    static let sasukePurple = Color(red: 0.54, green: 0.30, blue: 1.0)
    static let sasukeLavender = Color(red: 0.85, green: 0.75, blue: 1.0)
    static let sasukeMuted = Color(red: 0.68, green: 0.61, blue: 0.80)
}

private struct VerifyResponse: Decodable {
    let ok: Bool
    let message: String?
    let token: String?
    let expiresAt: Double?
}
