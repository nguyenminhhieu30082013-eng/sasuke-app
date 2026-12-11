import SwiftUI
import PatchCore

@main
struct SASUKEApp: App {
    var body: some Scene {
        WindowGroup {
            SASUKEShellView()
        }
    }
}

struct SASUKEShellView: View {
    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.012, blue: 0.075)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                if UIImage(named: "sasuke") != nil {
                    Image("sasuke")
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                }

                Text("SASUKE")
                    .font(.system(size: 32, weight: .black, design: .rounded))
                    .foregroundStyle(.white)

                Text("PatchCore đã được liên kết vào ứng dụng.")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.75))

                Text("Giao diện và luồng thao tác PatchCore sẽ được ghép sau khi đối chiếu API công khai của package.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal)
            }
            .padding()
        }
    }
}
