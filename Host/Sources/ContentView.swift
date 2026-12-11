import SwiftUI
import PatchCore

struct ContentView: View {
    private let purple = Color(red: 0.66, green: 0.33, blue: 0.97)

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.black, Color(red: 0.12, green: 0.03, blue: 0.20), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 18) {
                Text("SASUKE")
                    .font(.system(size: 36, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: purple, radius: 14)

                Text("5013 PATCH CORE")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(purple)

                Text("Ứng dụng host iOS 16+ đã liên kết Swift Package 5013.")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                Text("Đây là khung tích hợp và kiểm thử core; giao diện và luồng chức năng hoàn chỉnh sẽ được ghép sau khi xác nhận API công khai của package.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .padding(24)
        }
        .preferredColorScheme(.dark)
    }
}
