//
//  SasukeAdminApp.swift
//  SASUKE ADMIN 𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽
//
//  Yêu cầu: Xcode 15+, iOS 16+ (SwiftUI).
//  Cách dùng:
//   1. Tạo project mới: iOS > App > SwiftUI.
//   2. Xóa ContentView.swift, thay file <TênApp>App.swift bằng file này.
//   3. Kéo 2 ảnh vào Assets.xcassets với đúng tên:
//        "background"  -> ảnh nền
//        "ffvn"        -> ảnh gắn vào icon chức năng
//   4. (Tuỳ chọn) Thêm font "Kaushan Script" (.ttf) vào project + khai báo trong Info.plist
//      (Fonts provided by application) để chữ SASUKE giống bản web. Không có font thì dùng font hệ thống.
//
//  Lưu ý: đây là phần GIAO DIỆN. Các công tắc chỉ đổi trạng thái (aimCo / aimHead / aimLock) trong AppState,
//  bạn tự gắn xử lý của mình vào các hàm `featureChanged(...)`.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Màu sắc
extension Color {
    static let neon       = Color(red: 0.659, green: 0.333, blue: 0.969) // #a855f7
    static let neonDeep   = Color(red: 0.486, green: 0.227, blue: 0.929) // #7c3aed
    static let neonSoft   = Color(red: 0.753, green: 0.518, blue: 0.988) // #c084fc
    static let subText    = Color(red: 0.788, green: 0.702, blue: 0.933) // #c9b3ee
    static let okGreen    = Color(red: 0.290, green: 0.871, blue: 0.502) // #4ade80
    static let sharRed    = Color(red: 0.880, green: 0.070, blue: 0.290) // #e0114a
    static let darkEye    = Color(red: 0.040, green: 0.000, blue: 0.063)
}

// MARK: - Trạng thái toàn app
enum AppPage: Int { case home, files, settings, account, help }

final class AppState: ObservableObject {
    @Published var page: AppPage = .home
    @Published var tab = 0                 // 0 = FFVN, 1 = FIXBAN

    // 3 chức năng
    @Published var aimCo = false
    @Published var aimHead = false
    @Published var aimLock = false

    // Cài đặt
    @Published var particles = true
    @Published var lightning = true
    @Published var hapticOn = true

    // Hiệu ứng
    @Published var toast: String? = nil
    @Published var flash = false
    @Published var glitch = false
    @Published var awakeStart: Date = .distantPast

    // KEY TIME lấy từ thời hạn do Worker xác thực, không tự tạo thời hạn demo.
    let expiry: Date
    private var toastWork: DispatchWorkItem?

    init() {
        let saved = UserDefaults.standard.double(forKey: "sk_exp")
        expiry = saved > 0 ? Date(timeIntervalSince1970: saved) : .distantPast
    }

    func remainingText(now: Date) -> String {
        if expiry.timeIntervalSince1970 >= 4_102_444_800 { return "VÔ THỜI HẠN" }
        let l = Int(expiry.timeIntervalSince(now))
        guard l > 0 else { return "ĐÃ HẾT HẠN" }
        return String(format: "%02d:%02d:%02d", l / 3600, (l / 60) % 60, l % 60)
    }

    // Rung
    func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard hapticOn else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
    func success() {
        guard hapticOn else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // Sét đánh + Sharingan thức tỉnh + glitch
    func strike() {
        guard lightning else { return }
        awakeStart = Date()
        flash = true
        glitch = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.easeOut(duration: 0.55)) { self.flash = false }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.glitch = false }
    }

    func showToast(_ text: String) {
        toastWork?.cancel()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { toast = text }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeIn(duration: 0.3)) { self?.toast = nil }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }

    /// >>> GẮN XỬ LÝ THẬT CỦA BẠN Ở ĐÂY <<<
    func featureChanged(_ name: String, isOn: Bool) {
        // ví dụ: if name == "Aimlock" { ... }
    }
}

// MARK: - App
@main
struct SasukeAdminApp: App {
    var body: some Scene {
        WindowGroup { KeyAuthGate { RootView() } }
    }
}

// MARK: - Tiện ích
@inline(__always) private func frac(_ x: Double) -> Double { x - floor(x) }
private func easeInOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
private func easeOut(_ x: Double) -> Double { 1 - pow(1 - min(max(x, 0), 1), 3) }
/// Trôi chậm rồi bất ngờ quay mạnh (đối xứng 120° nên lặp liền mạch)
private func spinAngle(_ p: Double) -> Double {
    if p < 0.68 { return 120 * easeInOut(p / 0.68) }
    return 120 + 360 * easeInOut((p - 0.68) / 0.32)
}

// MARK: - Kính mờ + viền sáng chạy vòng
struct GlowBorder: View {
    var radius: CGFloat
    var body: some View {
        TimelineView(.animation) { tl in
            let a = tl.date.timeIntervalSinceReferenceDate * 72
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    AngularGradient(
                        colors: [Color.neon.opacity(0.25), Color.neon.opacity(0.25), .neon, .white, .neon, Color.neon.opacity(0.25)],
                        center: .center, angle: .degrees(a)),
                    lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}

struct GlassModifier: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(Color(red: 0.09, green: 0.03, blue: 0.19).opacity(0.55)))
            )
            .overlay(GlowBorder(radius: radius))
            .shadow(color: Color.neonDeep.opacity(0.38), radius: 14)
    }
}
extension View {
    func glass(_ radius: CGFloat = 26) -> some View { modifier(GlassModifier(radius: radius)) }
}

// MARK: - Sharingan
struct TomoeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let u = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * u, y: rect.minY + y * u) }
        var p = Path()
        p.addEllipse(in: CGRect(x: rect.minX + 10.2 * u, y: rect.minY + 4.8 * u, width: 3.6 * u, height: 3.6 * u))
        p.move(to: pt(10.4, 7.4))
        p.addCurve(to: pt(9.4, 11.7), control1: pt(8.8, 8.5), control2: pt(8.5, 10.4))
        p.addCurve(to: pt(12, 8.5), control1: pt(9.5, 10.1), control2: pt(10.5, 9))
        p.closeSubpath()
        return p
    }
}

struct SharinganView: View {
    @EnvironmentObject var app: AppState
    var active: Bool = true
    var period: Double = 7

    var body: some View {
        TimelineView(.animation(paused: !active)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let phase = t.truncatingRemainder(dividingBy: period) / period
            let awakeT = tl.date.timeIntervalSince(app.awakeStart)
            let extra = awakeT < 0.9 ? 720 * easeOut(awakeT / 0.9) : 0
            let angle = spinAngle(phase) + extra
            let pupil = 1 - 0.28 * (0.5 - 0.5 * cos(t * 2 * .pi / 3.2))
            let awake = awakeT < 0.9

            GeometryReader { g in
                let s = min(g.size.width, g.size.height)
                ZStack {
                    Circle().fill(RadialGradient(
                        colors: [Color(red: 1, green: 0.36, blue: 0.49), .sharRed, Color(red: 0.37, green: 0.03, blue: 0.15)],
                        center: .center, startRadius: 0, endRadius: s / 2))
                    // vòng nét đứt xoay ngược
                    Circle()
                        .stroke(Color(red: 0.16, green: 0, blue: 0.06).opacity(0.6),
                                style: StrokeStyle(lineWidth: s * 0.025, dash: [s * 0.125, s * 0.067]))
                        .padding(s * 0.167)
                        .rotationEffect(.degrees(-phase * 360))
                    // 3 tomoe
                    ZStack {
                        ForEach([0.0, 120.0, 240.0], id: \.self) { r in
                            TomoeShape().fill(Color.darkEye).rotationEffect(.degrees(r))
                        }
                    }
                    .frame(width: s, height: s)
                    .rotationEffect(.degrees(angle))
                    // đồng tử co giãn
                    Circle().fill(Color.darkEye).frame(width: s * 0.19, height: s * 0.19).scaleEffect(pupil)
                    Circle().stroke(Color(red: 0.1, green: 0, blue: 0.03), lineWidth: s * 0.04)
                    // vệt bóng
                    Circle().trim(from: 0.62, to: 0.74)
                        .stroke(Color.white.opacity(0.38), style: StrokeStyle(lineWidth: s * 0.05, lineCap: .round))
                        .padding(s * 0.17)
                }
                .frame(width: s, height: s)
            }
            .aspectRatio(1, contentMode: .fit)
            .saturation(active ? 1 : 0)
            .brightness(active ? (awake ? 0.25 : 0) : -0.3)
            .shadow(color: active ? Color.sharRed.opacity(awake ? 1 : 0.6) : .clear, radius: awake ? 14 : 6)
        }
    }
}

struct HeaderEye: View {
    var body: some View {
        ZStack {
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<2, id: \.self) { i in
                        let p = (t + Double(i) * 1.2).truncatingRemainder(dividingBy: 2.4) / 2.4
                        Circle()
                            .stroke(i == 0 ? Color(red: 1, green: 0.18, blue: 0.33) : Color.neonSoft, lineWidth: 2)
                            .scaleEffect(0.95 + 0.85 * p)
                            .opacity(0.85 * (1 - p))
                    }
                }
            }
            SharinganView()
                .frame(width: 48, height: 48)
                .overlay(Circle().stroke(Color.neon.opacity(0.55), lineWidth: 3).padding(-3))
        }
        .frame(width: 48, height: 48)
    }
}

// MARK: - Công tắc: núm là Sharingan
struct SharinganToggle: View {
    @Binding var isOn: Bool
    var interactive = true

    var body: some View {
        ZStack {
            Capsule().fill(isOn
                ? AnyShapeStyle(LinearGradient(colors: [Color.neonDeep.opacity(0.65), Color.sharRed.opacity(0.55)],
                                               startPoint: .leading, endPoint: .trailing))
                : AnyShapeStyle(Color.white.opacity(0.1)))
            SharinganView(active: isOn, period: 3.2)
                .frame(width: 24, height: 24)
                .rotationEffect(.degrees(isOn ? 360 : 0))
                .offset(x: isOn ? 13 : -13)
        }
        .frame(width: 56, height: 30)
        .shadow(color: isOn ? Color.sharRed.opacity(0.55) : .clear, radius: 8)
        .animation(.spring(response: 0.55, dampingFraction: 0.6), value: isOn)
        .contentShape(Capsule())
        // Khi toggle chỉ là phần hiển thị bên trong FeatCard, để tap truyền tới card cha.
        .allowsHitTesting(interactive)
        .onTapGesture { if interactive { isOn.toggle() } }
    }
}

// MARK: - Nền + hạt lửa
struct BackgroundView: View {
    @State private var zoom = false
    var body: some View {
        GeometryReader { g in
            ZStack {
                if let imageURL = Bundle.main.url(forResource: "sasuke", withExtension: "PNG"),
                   let backgroundImage = UIImage(contentsOfFile: imageURL.path) {
                    Image(uiImage: backgroundImage).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height, alignment: .top).clipped()
                } else if let fallbackImage = UIImage(named: "sasuke") ?? UIImage(named: "background") {
                    Image(uiImage: fallbackImage).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height, alignment: .top).clipped()
                } else {
                    RadialGradient(colors: [Color(red: 0.30, green: 0.11, blue: 0.58), Color(red: 0.02, green: 0, blue: 0.05)],
                                   center: .init(x: 0.5, y: 0.3), startRadius: 0, endRadius: g.size.height * 0.7)
                }
                LinearGradient(colors: [Color.black.opacity(0.05), Color.black.opacity(0.35), Color.black.opacity(0.8)],
                               startPoint: .top, endPoint: .bottom)
            }
            .scaleEffect(zoom ? 1.1 : 1.02)
            .animation(.easeInOut(duration: 20).repeatForever(autoreverses: true), value: zoom)
        }
        .ignoresSafeArea()
        .onAppear { zoom = true }
    }
}

struct ParticlesView: View {
    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSinceReferenceDate
                for i in 0..<70 {
                    let seed = Double(i)
                    let rx = frac(sin(seed * 12.9898) * 43758.5453)
                    let rs = frac(sin(seed * 78.233) * 12345.678)
                    let speed = 25 + rs * 55
                    let r = 0.7 + rs * 2.2
                    let y = size.height - (t * speed + rx * size.height).truncatingRemainder(dividingBy: size.height + 20)
                    let x = rx * size.width + sin(t * 0.8 + seed) * 10
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .color(Color.neonSoft.opacity(0.35 + 0.5 * rs)))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

// MARK: - Chữ SASUKE có ánh sáng chạy
struct ShimmerText: View {
    let text: String
    let size: CGFloat
    var body: some View {
        TimelineView(.animation) { tl in
            let p = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) / 4
            Text(text).font(.custom("Kaushan Script", size: size)).italic()
                .foregroundColor(.clear)
                .overlay(
                    LinearGradient(colors: [.neonSoft, .white, .neon, .white, .neonSoft],
                                   startPoint: UnitPoint(x: -1 + 2 * p, y: 0.5),
                                   endPoint: UnitPoint(x: 2 * p, y: 0.5))
                        .mask(Text(text).font(.custom("Kaushan Script", size: size)).italic())
                )
                .shadow(color: Color.neon.opacity(0.6), radius: 8)
        }
        .fixedSize()
    }
}

// MARK: - Khung tên app
struct KeyTimeView: View {
    @EnvironmentObject var app: AppState
    @State private var bob = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            VStack(spacing: 6) {
                Text("✦ KEY TIME").font(.system(size: 11, weight: .bold)).kerning(2.5).foregroundColor(.neonSoft)
                Text(app.remainingText(now: tl.date))
                    .font(.system(size: 19, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundColor(.white).shadow(color: Color.neon.opacity(0.7), radius: 6)
                Image(systemName: "crown.fill").font(.system(size: 18))
                    .foregroundColor(Color(red: 0.96, green: 0.45, blue: 0.71))
                    .shadow(color: Color(red: 0.93, green: 0.28, blue: 0.6), radius: 6)
                    .offset(y: bob ? -3 : 0)
                    .animation(.easeInOut(duration: 1).repeatForever(autoreverses: true), value: bob)
            }
        }
        .onAppear { bob = true }
    }
}

struct HeaderCard: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 12) {
            HeaderEye()
            VStack(alignment: .leading, spacing: 2) {
                ShimmerText(text: "SASUKE", size: 25)
                Text("ADMIN").font(.system(size: 11, weight: .bold)).kerning(4).foregroundColor(.subText)
                Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽").font(.custom("Kaushan Script", size: 16))
                    .foregroundColor(Color(red: 0.94, green: 0.89, blue: 1)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .offset(x: app.glitch ? 3 : 0)
            .animation(.linear(duration: 0.06).repeatCount(app.glitch ? 5 : 0), value: app.glitch)
            Spacer(minLength: 0)
            Rectangle()
                .fill(LinearGradient(colors: [.clear, Color.neon.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
                .frame(width: 1)
            KeyTimeView()
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background {
            GeometryReader { geo in
                TimelineView(.animation) { timeline in
                    let phase = timeline.date.timeIntervalSinceReferenceDate
                    if let imageURL = Bundle.main.url(forResource: "sasuke", withExtension: "PNG"),
                       let image = UIImage(contentsOfFile: imageURL.path) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .scaleEffect(1.04 + 0.025 * sin(phase * 0.22))
                            .overlay(Color.black.opacity(0.48))
                            .overlay(LinearGradient(colors: [.neonDeep.opacity(0.24), .black.opacity(0.25), .black.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    } else {
                        RoundedRectangle(cornerRadius: 26).fill(Color.darkEye)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .glass()
    }
}

// MARK: - Tab nhỏ FFVN / FIXBAN
struct TabPill: View {
    @EnvironmentObject var app: AppState
    @Namespace private var ns
    private let names = ["FFVN", "FIXBAN"]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { i in
                ZStack {
                    if app.tab == i {
                        Capsule()
                            .fill(LinearGradient(colors: [.neon, .neonDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .shadow(color: Color.neon.opacity(0.6), radius: 8)
                            .matchedGeometryEffect(id: "ind", in: ns)
                    }
                    Text(names[i]).font(.system(size: 12, weight: .bold)).kerning(1)
                        .foregroundColor(app.tab == i ? .white : .subText)
                }
                .frame(maxWidth: .infinity).frame(height: 30)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.65)) { app.tab = i }
                    app.impact(); app.strike()
                }
            }
        }
        .padding(4).frame(width: 190)
        .background(Capsule().fill(Color.black.opacity(0.4)))
        .overlay(Capsule().stroke(Color.neon.opacity(0.45), lineWidth: 1))
        .shadow(color: Color.neon.opacity(0.35), radius: 8)
    }
}

// MARK: - Icon đầu tên chức năng (ảnh "ffvn" + tâm ngắm động)
struct FeatIcon: View {
    let symbolOff: String
    let symbolOn: String
    let isOn: Bool
    let pop: Bool

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let spin = t * (isOn ? 257 : 100)
            let br = 2.5 * (0.5 + 0.5 * sin(t * (isOn ? 5 : 2.6)))
            ZStack {
                RoundedRectangle(cornerRadius: 19, style: .continuous).fill(Color(red: 0.07, green: 0.02, blue: 0.16))
                Group {
                    if UIImage(named: "ffvn") != nil {
                        Image("ffvn").resizable().scaledToFill()
                    } else {
                        RadialGradient(colors: [Color.neonDeep, Color(red: 0.06, green: 0.01, blue: 0.14)],
                                       center: .center, startRadius: 0, endRadius: 30)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .saturation(isOn ? 1.3 : 0.8)
                .brightness(isOn ? 0.05 : -0.2)
                .scaleEffect(1 + 0.03 * sin(t * 2.1))

                // tâm ngắm
                Circle()
                    .stroke(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.4, dash: [5, 3]))
                    .frame(width: 34, height: 34).rotationEffect(.degrees(-spin))
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(Color.white.opacity(0.85)).frame(width: 2, height: 7)
                        .offset(y: -(19 - br)).rotationEffect(.degrees(Double(i) * 90))
                }
                // viền sáng chạy
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(AngularGradient(colors: [.clear, .neonSoft, .white, .clear],
                                                  center: .center, angle: .degrees(spin)), lineWidth: 2)
                // huy hiệu
                Image(systemName: isOn ? symbolOn : symbolOff)
                    .font(.system(size: 10, weight: .bold)).foregroundColor(isOn ? Color(red: 1, green: 0.36, blue: 0.49) : .white)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color(red: 0.04, green: 0, blue: 0.1).opacity(0.85)))
                    .shadow(color: Color.neon.opacity(0.8), radius: 4)
                    .offset(x: 19, y: 19)
            }
        }
        .frame(width: 58, height: 58)
        .scaleEffect(pop ? 1.22 : 1).rotationEffect(.degrees(pop ? -8 : 0))
        .animation(.spring(response: 0.35, dampingFraction: 0.45), value: pop)
        .shadow(color: isOn ? Color.sharRed.opacity(0.85) : Color.neon.opacity(0.5), radius: isOn ? 12 : 8)
    }
}

struct FeatCard: View {
    @EnvironmentObject var app: AppState
    let title: String
    let subtitle: String
    let symbolOff: String
    let symbolOn: String
    @Binding var isOn: Bool
    @State private var pop = false

    var body: some View {
        HStack(spacing: 14) {
            FeatIcon(symbolOff: symbolOff, symbolOn: symbolOn, isOn: isOn, pop: pop)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 19, weight: .bold))
                    .shadow(color: isOn ? Color.neon.opacity(0.9) : .clear, radius: 8)
                Text(subtitle).font(.system(size: 14)).foregroundColor(.subText)
            }
            Spacer(minLength: 0)
            SharinganToggle(isOn: $isOn, interactive: false)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .glass()
        .contentShape(Rectangle())
        .onTapGesture {
            isOn.toggle()
            pop = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { pop = false }
            app.showToast((isOn ? "✔ " : "✖ ") + title + (isOn ? ": BẬT" : ": TẮT"))
            isOn ? app.success() : app.impact()
            app.strike()
            app.featureChanged(title, isOn: isOn)
        }
    }
}

// MARK: - Các trang
struct SectionDivider: View {
    let title: String
    var body: some View {
        HStack(spacing: 10) {
            line(.leading); Text(title).font(.system(size: 13, weight: .bold)).kerning(4).foregroundColor(.neonSoft).fixedSize(); line(.trailing)
        }
        .padding(.top, 8)
    }
    private func line(_ from: UnitPoint) -> some View {
        Rectangle().fill(LinearGradient(colors: [.clear, .neon],
                                        startPoint: from, endPoint: from == .leading ? .trailing : .leading))
            .frame(height: 1)
    }
}

struct WelcomeBanner: View {
    var body: some View {
        ZStack(alignment: .leading) {
                        GeometryReader { geo in
                            if let url = Bundle.main.url(forResource: "sasuke", withExtension: "PNG"),
                               let image = UIImage(contentsOfFile: url.path) {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                            } else if let image = UIImage(named: "sasuke") ?? UIImage(named: "background") {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                            } else {
                                LinearGradient(colors: [.neonDeep, Color.black], startPoint: .topLeading, endPoint: .bottomTrailing)
                            }
                        }
                        LinearGradient(colors: [Color.black.opacity(0.18), Color.black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("CHÀO MỪNG TRỞ LẠI").font(.system(size: 12, weight: .heavy)).kerning(3).foregroundColor(.neonSoft)
                            Text("Sẵn sàng khám phá?").font(.custom("Kaushan Script", size: 29))
                                .foregroundColor(.white).shadow(color: Color.neon.opacity(0.9), radius: 9)
                            Text("Quản lý và tùy chỉnh trải nghiệm ứng dụng SASUKE.")
                                .font(.system(size: 13, weight: .medium)).foregroundColor(.white.opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                        }.padding(18)
                    }
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
                    .overlay(GlowBorder(radius: 25))
                    .shadow(color: Color.neonDeep.opacity(0.5), radius: 14)
    }
}

struct HomePage: View {
    @EnvironmentObject var app: AppState
    @State private var dotOn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 13) {
                ZStack {
                    Circle().fill(Color.neonDeep.opacity(0.35)).frame(width: 54, height: 54)
                    Image(systemName: "lock.fill").font(.system(size: 22, weight: .bold)).foregroundColor(.white)
                    Image(systemName: "seal.fill").font(.system(size: 54)).foregroundColor(.neon.opacity(0.28))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("XÁC THỰC THÀNH CÔNG").font(.system(size: 14, weight: .heavy)).foregroundColor(.white)
                    Text("Phiên truy cập đã được mở").font(.system(size: 12)).foregroundColor(.subText)
                }
                Spacer(minLength: 0)
                Circle().fill(Color.okGreen).frame(width: 10, height: 10).shadow(color: .okGreen, radius: 7)
                    .opacity(dotOn ? 1 : 0.35)
                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: dotOn)
            }
            .padding(.horizontal, 14).padding(.vertical, 11).glass(23)
            .onAppear { dotOn = true }

            SectionDivider(title: "◆ CHỨC NĂNG ◆").padding(.vertical, 3)
            FeatCard(title: "Aim Cổ", subtitle: "Ngắm vào vùng cổ", symbolOff: "scope", symbolOn: "scope", isOn: $app.aimCo)
            FeatCard(title: "AimLock", subtitle: "Khóa mục tiêu", symbolOff: "lock.open.fill", symbolOn: "lock.fill", isOn: $app.aimLock)
            FeatCard(title: "AimHead", subtitle: "Ngắm vào đầu", symbolOff: "person.fill.viewfinder", symbolOn: "person.fill.viewfinder", isOn: $app.aimHead)

            HStack(spacing: 12) {
                Rectangle().fill(Color.neon.opacity(0.7)).frame(height: 1)
                Image(systemName: "fanblades.fill").font(.system(size: 19)).foregroundColor(.sharRed)
                Rectangle().fill(Color.neon.opacity(0.7)).frame(height: 1)
            }.padding(.top, 5)
            Text("S A S U K E  ·  i O S").font(.system(size: 10, weight: .medium)).kerning(4)
                .foregroundColor(.subText).frame(maxWidth: .infinity).padding(.bottom, 8)
        }
    }
}

struct HomeNavigationCard: View {
    @EnvironmentObject var app: AppState
    let title: String
    let subtitle: String
    let symbol: String
    let destination: AppPage

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                app.page = destination
            }
            app.impact()
            app.strike()
        } label: {
            HStack(spacing: 15) {
                ZStack {
                    Circle().fill(Color.neonDeep.opacity(0.26)).frame(width: 62, height: 62)
                    Circle().stroke(Color.neon.opacity(0.65), lineWidth: 1.5).frame(width: 54, height: 54)
                    Image(systemName: symbol).font(.system(size: 27, weight: .medium))
                        .foregroundColor(.white)
                        .shadow(color: .neon, radius: 7)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                    Text(subtitle).font(.system(size: 13)).foregroundColor(.subText)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(.neonSoft)
            }
            .padding(.horizontal, 15).padding(.vertical, 11)
            .contentShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        }
        .buttonStyle(.plain)
        .glass(25)
    }
}

struct RowItem<Trailing: View>: View {
    let title: String
    let sub: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15))
                if !sub.isEmpty { Text(sub).font(.system(size: 12)).foregroundColor(.subText) }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }
}

struct PageTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.custom("Kaushan Script", size: 30)).foregroundColor(.white)
            .shadow(color: Color.neon.opacity(0.6), radius: 8)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
    }
}

struct AccountPage: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 12) {
            PageTitle(text: "Tài khoản")
            VStack(spacing: 0) {
                RowItem(title: "Tên hiển thị", sub: "SASUKE ADMIN") { Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽") }
                Divider().background(Color.neon.opacity(0.2))
                RowItem(title: "Trạng thái phiên", sub: "Đã xác thực") { Circle().fill(Color.okGreen).frame(width: 9, height: 9).shadow(color: .okGreen, radius: 5) }
                Divider().background(Color.neon.opacity(0.2))
                RowItem(title: "Key còn lại", sub: "Thời gian sử dụng") {
                    TimelineView(.periodic(from: .now, by: 1)) { tl in
                        Text(app.remainingText(now: tl.date)).font(.system(size: 16, weight: .heavy, design: .rounded)).monospacedDigit()
                    }
                }
            }
            .glass()
        }
    }
}

struct SASUKEStoredFile: Identifiable {
    let url: URL
    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var sizeText: String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}

struct FilesPage: View {
    @State private var files: [SASUKEStoredFile] = []
    @State private var showingImporter = false
    @State private var previewFile: SASUKEStoredFile?
    @State private var previewText = ""
    @State private var message = ""

    private var folder: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageTitle(text: "Tệp")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill").font(.system(size: 28)).foregroundColor(.neonSoft)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Kho tệp SASUKE").font(.system(size: 17, weight: .bold))
                        Text("Documents riêng của ứng dụng").font(.system(size: 11)).foregroundColor(.subText)
                    }
                    Spacer()
                    SharinganView().frame(width: 34, height: 34)
                }
                Divider().overlay(Color.neon.opacity(0.25))
                Button { showingImporter = true } label: {
                    Label("Nhập tệp từ iPhone", systemImage: "square.and.arrow.down")
                        .font(.system(size: 13, weight: .bold)).frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(LinearGradient(colors: [.neon, .neonDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
                if files.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.on.doc").font(.system(size: 28)).foregroundColor(.neonSoft)
                        Text("Kho tệp đang trống").font(.system(size: 14, weight: .semibold))
                        Text("Chọn Nhập tệp để đưa tài liệu vào SASUKE.").font(.system(size: 11)).foregroundColor(.subText)
                    }.frame(maxWidth: .infinity).padding(.vertical, 18)
                } else {
                    ForEach(files) { file in
                        HStack(spacing: 8) {
                            Image(systemName: "doc.fill").foregroundColor(.neonSoft)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Text(file.sizeText).font(.system(size: 10)).foregroundColor(.subText)
                            }
                            Spacer(minLength: 4)
                            Button { showPreview(file) } label: { Image(systemName: "eye").padding(6) }.buttonStyle(.plain)
                            ShareLink(item: file.url) { Image(systemName: "square.and.arrow.up").padding(6) }
                            Button(role: .destructive) { remove(file) } label: {
                                Image(systemName: "trash").foregroundColor(.red).padding(6)
                            }.buttonStyle(.plain)
                        }
                        Divider().overlay(Color.neon.opacity(0.15))
                    }
                }
                if !message.isEmpty {
                    Text(message).font(.system(size: 11)).foregroundColor(.neonSoft)
                }
                Text("Giới hạn iOS: app chỉ quản lý tệp được bạn chọn và lưu trong vùng SASUKE. App không thể tự mở thư mục riêng của Free Fire trên iPhone không jailbreak.")
                    .font(.system(size: 11)).foregroundColor(.subText)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(16).glass()
        }
        .onAppear(perform: reload)
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                var count = 0
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let target = uniqueURL(for: url.lastPathComponent)
                    do { try FileManager.default.copyItem(at: url, to: target); count += 1 }
                    catch { message = "Không nhập được \(url.lastPathComponent): \(error.localizedDescription)" }
                }
                reload()
                if count > 0 { message = "Đã nhập \(count) tệp vào SASUKE." }
            case .failure(let error):
                message = "Lỗi nhập tệp: \(error.localizedDescription)"
            }
        }
        .sheet(item: $previewFile) { file in
            NavigationView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(file.name).font(.headline)
                        Text(previewText.isEmpty ? "Không hỗ trợ xem trước định dạng này. Hãy dùng nút chia sẻ để mở bằng ứng dụng khác." : previewText)
                            .font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.padding()
                }
                .background(Color(red: 0.04, green: 0.01, blue: 0.08))
                .navigationTitle("Xem tệp").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Đóng") { previewFile = nil } } }
            }.preferredColorScheme(.dark)
        }
    }

    private func reload() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])
            files = urls.map { SASUKEStoredFile(url: $0) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        } catch { message = "Không đọc được kho tệp: \(error.localizedDescription)" }
    }

    private func uniqueURL(for name: String) -> URL {
        let original = folder.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: original.path) { return original }
        let base = original.deletingPathExtension().lastPathComponent
        let ext = original.pathExtension
        var n = 2
        while true {
            let candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    private func showPreview(_ file: SASUKEStoredFile) {
        previewFile = file
        let supported = ["txt", "json", "xml", "plist", "md", "log", "csv"]
        previewText = supported.contains(file.url.pathExtension.lowercased())
            ? ((try? String(contentsOf: file.url, encoding: .utf8)) ?? "")
            : ""
    }

    private func remove(_ file: SASUKEStoredFile) {
        do { try FileManager.default.removeItem(at: file.url); message = "Đã xóa \(file.name)."; reload() }
        catch { message = "Không xóa được tệp: \(error.localizedDescription)" }
    }
}
struct SettingsPage: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 12) {
            PageTitle(text: "Cài đặt")
            VStack(spacing: 0) {
                RowItem(title: "Admin App", sub: "Tên quản trị viên") {
                    Text("𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽").font(.system(size: 13, weight: .semibold))
                }
                Divider().background(Color.neon.opacity(0.2))
                Button {
                    guard let url = URL(string: "https://zalo.me/84362627341") else { return }
                    UIApplication.shared.open(url)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "message.fill").foregroundColor(.white)
                        Text("ZaLo Dev Mờ TịnhVN").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                        Spacer()
                        Image(systemName: "arrow.up.right").foregroundColor(.neonSoft)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 15)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().background(Color.neon.opacity(0.2))
                RowItem(title: "Hạt lửa tím", sub: "Hiệu ứng nền chuyển động") { SharinganToggle(isOn: $app.particles) }
                Divider().background(Color.neon.opacity(0.2))
                RowItem(title: "Tia sét", sub: "Chớp sáng định kỳ") { SharinganToggle(isOn: $app.lightning) }
                Divider().background(Color.neon.opacity(0.2))
                RowItem(title: "Rung", sub: "Phản hồi khi bấm") { SharinganToggle(isOn: $app.hapticOn) }
            }
            .glass()
        }
    }
}

struct HelpPage: View {
    var body: some View {
        VStack(spacing: 12) {
            PageTitle(text: "Trợ giúp")
            VStack(spacing: 0) {
                RowItem(title: "1. Chọn tab", sub: "FFVN hoặc FIXBAN ở phía trên") { EmptyView() }
                Divider().background(Color.neon.opacity(0.2))
                RowItem(title: "2. Bật chức năng", sub: "Gạt công tắc Sharingan ở từng chức năng") { EmptyView() }
            }
            .glass()
        }
    }
}

// MARK: - Thanh điều hướng dưới
struct BottomBar: View {
    @EnvironmentObject var app: AppState
    @Namespace private var ns
    private let items: [(AppPage, String, String)] = [
        (.home, "house.fill", "Trang chủ"),
        (.files, "folder.fill", "Tệp"),
        (.settings, "gearshape.fill", "Cài đặt")
    ]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.0) { item in
                let active = app.page == item.0
                VStack(spacing: 3) {
                    Image(systemName: item.1).font(.system(size: 22))
                        .foregroundColor(active ? .neon : Color(red: 0.8, green: 0.72, blue: 0.95))
                        .shadow(color: active ? Color.neon : .clear, radius: 6)
                        .scaleEffect(active ? 1.15 : 1).offset(y: active ? -2 : 0)
                    Text(item.2).font(.system(size: 12, weight: .semibold))
                        .foregroundColor(active ? Color(red: 0.91, green: 0.84, blue: 1) : Color(red: 0.8, green: 0.72, blue: 0.95))
                    ZStack {
                        if active {
                            Capsule().fill(LinearGradient(colors: [.clear, .neon, .clear], startPoint: .leading, endPoint: .trailing))
                                .frame(width: 46, height: 3).shadow(color: .neon, radius: 5)
                                .matchedGeometryEffect(id: "bar", in: ns)
                        }
                    }.frame(height: 3)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(active ? Color.neonDeep.opacity(0.22) : .clear))
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) { app.page = item.0 }
                    app.impact(); app.strike()
                }
            }
        }
        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 2)
        .background(
            Rectangle().fill(.ultraThinMaterial)
                .overlay(Color(red: 0.03, green: 0.01, blue: 0.08).opacity(0.7))
                .overlay(Rectangle().fill(Color.neon.opacity(0.5)).frame(height: 1), alignment: .top)
                .shadow(color: Color.neonDeep.opacity(0.35), radius: 14, y: -4)
                .ignoresSafeArea(edges: .bottom))
    }
}

// MARK: - Màn hình gốc
struct RootView: View {
    @StateObject private var app = AppState()
    private let lightningTimer = Timer.publish(every: 7, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color(red: 0.02, green: 0, blue: 0.05).ignoresSafeArea()
            BackgroundView()
            if app.particles { ParticlesView() }

            VStack(spacing: 12) {
                HeaderCard().padding(.horizontal, 16)
                WelcomeBanner().padding(.horizontal, 16)
                TabPill().frame(maxWidth: .infinity)
                

                ScrollView(showsIndicators: false) {
                    Group {
                        switch app.page {
                        case .home:     HomePage()
                        case .files:    WQFilesSafeManager()
                        case .settings: SettingsPage()
                        case .account:  AccountPage()
                        case .help:     HelpPage()
                        }
                    }
                    .id(app.page)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.horizontal, 16).padding(.bottom, 20)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { BottomBar() }

            // Chớp sét
            Color.neonSoft.opacity(app.flash ? 0.5 : 0).blendMode(.screen)
                .ignoresSafeArea().allowsHitTesting(false)

            // Thông báo
            VStack {
                if let t = app.toast {
                    Text(t).font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 20).padding(.vertical, 11)
                        .background(Capsule().fill(Color(red: 0.12, green: 0.03, blue: 0.24).opacity(0.92)))
                        .overlay(Capsule().stroke(Color.neon, lineWidth: 1))
                        .shadow(color: Color.neon.opacity(0.6), radius: 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
            }
            .padding(.top, 8).allowsHitTesting(false)
        }
        .environmentObject(app)
        .preferredColorScheme(.dark)
        .onReceive(lightningTimer) { _ in if Bool.random() { app.strike() } }
    }
}

struct RootView_Previews: PreviewProvider {
    static var previews: some View { RootView() }
}