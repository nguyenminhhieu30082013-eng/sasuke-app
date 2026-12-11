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
import Security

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
enum AppPage: Int { case home, account, settings, help }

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

    // KEY TIME lấy từ thời hạn phiên xác thực thật của máy chủ.
    @Published var expiry: Date = .distantPast
    private var toastWork: DispatchWorkItem?

    func remainingText(now: Date) -> String {
        let l = Int(expiry.timeIntervalSince(now))
        guard l > 0 else { return "--:--:--" }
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

    /// Mở PatchCore khi người dùng yêu cầu bật chức năng.
    /// Công tắc không được xem là patch đã áp dụng thành công.
    func featureChanged(_ name: String, isOn: Bool) {
        guard isOn else { return }
        NotificationCenter.default.post(name: .sasukeOpenPatchCore, object: nil, userInfo: ["feature": name])
        showToast(name + ": mở PatchCore để nạp và áp dụng gói patch.")
    }
}

private extension Notification.Name {
    static let sasukeOpenPatchCore = Notification.Name("SASUKE.OpenPatchCore")
}

// RootView được mở bởi entry point SASUKEApp.swift của project.
struct ContentView: View {
    var body: some View { RootView() }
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

    @ViewBuilder
    func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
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
                .frame(width: 52, height: 52)
                .overlay(Circle().stroke(Color.neon.opacity(0.55), lineWidth: 3).padding(-3))
        }
        .frame(width: 62, height: 62)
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
        .if(interactive) { view in
            view.onTapGesture { isOn.toggle() }
        }
        .allowsHitTesting(interactive)
    }
}

// MARK: - Nền + hạt lửa
struct BackgroundView: View {
    @State private var zoom = false
    var body: some View {
        GeometryReader { g in
            ZStack {
                if let bg = UIImage(named: "sasuke") ?? UIImage(contentsOfFile: Bundle.main.path(forResource: "sasuke", ofType: "PNG") ?? "") {
                    Image(uiImage: bg).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height, alignment: .center).clipped()
                } else {
                    RadialGradient(colors: [Color(red: 0.30, green: 0.11, blue: 0.58), Color(red: 0.02, green: 0, blue: 0.05)],
                                   center: .init(x: 0.5, y: 0.3), startRadius: 0, endRadius: g.size.height * 0.7)
                }
                LinearGradient(colors: [Color.black.opacity(0.02), Color.black.opacity(0.14), Color.black.opacity(0.42)],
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
        .fixedSize(horizontal: false, vertical: true)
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
        .padding(.horizontal, 16)
        .frame(height: 112)
        .glass()
        .fixedSize(horizontal: false, vertical: true)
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
                .frame(maxWidth: .infinity).frame(height: 34)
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
        Button {
            isOn.toggle()
            pop = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { pop = false }
            app.showToast((isOn ? "✔ " : "✖ ") + title + (isOn ? ": BẬT" : ": TẮT"))
            isOn ? app.success() : app.impact()
            app.strike()
            app.featureChanged(title, isOn: isOn)
        } label: {
            HStack(spacing: 14) {
                FeatIcon(symbolOff: symbolOff, symbolOn: symbolOn, isOn: isOn, pop: pop)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 19, weight: .bold))
                        .shadow(color: isOn ? Color.neon.opacity(0.9) : .clear, radius: 8)
                    Text(subtitle).font(.system(size: 14)).foregroundColor(.subText)
                }
                Spacer(minLength: 0)
                SharinganToggle(isOn: $isOn, interactive: false)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .glass()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

struct HomePage: View {
    @EnvironmentObject var app: AppState
    @State private var dotOn = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Chào mừng (khung kính như khung tên app)
            VStack(alignment: .leading, spacing: 4) {
                Text("CHÀO MỪNG TRỞ LẠI").font(.system(size: 12, weight: .bold)).kerning(5).foregroundColor(.neonSoft)
                Rectangle().fill(LinearGradient(colors: [.neon, .clear], startPoint: .leading, endPoint: .trailing)).frame(height: 2)
                Text("Sẵn sàng khám phá?").font(.custom("Kaushan Script", size: 28)).foregroundColor(.white)
                    .shadow(color: Color.neon.opacity(0.7), radius: 8).padding(.top, 4)
                Text("Quản lý và tùy chỉnh trải nghiệm ứng dụng SASUKE.")
                    .font(.system(size: 14)).foregroundColor(.subText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .glass()

            Spacer().frame(height: 42)

            // Xác thực
            HStack(spacing: 14) {
                Image(systemName: "lock.shield.fill").font(.system(size: 24)).foregroundColor(.white)
                    .frame(width: 52, height: 52)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.neonDeep.opacity(0.45)))
                    .shadow(color: Color.neon.opacity(0.6), radius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text("XÁC THỰC THÀNH CÔNG").font(.system(size: 16, weight: .bold))
                    Text("Phiên truy cập đã được mở").font(.system(size: 14)).foregroundColor(.subText)
                }
                Spacer(minLength: 0)
                Circle().fill(Color.okGreen).frame(width: 12, height: 12)
                    .shadow(color: .okGreen, radius: 6).opacity(dotOn ? 1 : 0.35)
                    .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: dotOn)
            }
            .padding(.horizontal, 16).padding(.vertical, 14).glass()
            .onAppear { dotOn = true }

            SectionDivider(title: "◆ CHỨC NĂNG ◆")

            FeatCard(title: "Aim Cổ", subtitle: "Ngắm vào vùng cổ", symbolOff: "scope", symbolOn: "scope", isOn: $app.aimCo)
            FeatCard(title: "Aim Head", subtitle: "Ngắm vào đầu", symbolOff: "person.fill.viewfinder", symbolOn: "person.fill.viewfinder", isOn: $app.aimHead)
            FeatCard(title: "Aimlock", subtitle: "Khóa mục tiêu", symbolOff: "lock.open.fill", symbolOn: "lock.fill", isOn: $app.aimLock)

            Text("SASUKE · iOS").font(.system(size: 11)).kerning(5).foregroundColor(.subText)
                .frame(maxWidth: .infinity).padding(.top, 8)
        }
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

struct SettingsPage: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 12) {
            PageTitle(text: "Cài đặt")
            VStack(spacing: 0) {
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
        (.account, "person.fill", "Tài khoản"),
        (.settings, "gearshape.fill", "Cài đặt"),
        (.help, "questionmark.circle.fill", "Trợ giúp")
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


// MARK: - Xác thực API Key Tịnh Bất Lực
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
        let key = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ] as [String: Any]
        let data = Data(value.utf8)
        let update = [kSecValueData as String: data]
        if SecItemUpdate(key as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var insert = key
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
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
final class SASUKEKeyAuth: ObservableObject {
    @Published var isChecking = true
    @Published var isAuthenticated = false
    @Published var keyInput = ""
    @Published var message: String?
    @Published var isWorking = false
    @Published var expiresAt: Date?

    private let verifyURL = URL(string: "https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/api/native/verify")!
    private var didStart = false

    private struct VerifyResponse: Decodable {
        let ok: Bool
        let message: String?
        let token: String?
        let expiresAt: Double?
    }

    func startIfNeeded() {
        guard !didStart else { return }
        didStart = true
        Task { await restoreOrRequireKey() }
    }

    private func deviceIdentifier() -> String {
        if let saved = SASUKEKeychain.read("device-id"), saved.range(of: "^[a-f0-9]{48}$", options: .regularExpression) != nil {
            return saved
        }
        var bytes = [UInt8](repeating: 0, count: 24)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let generated: String
        if status == errSecSuccess {
            generated = bytes.map { String(format: "%02x", $0) }.joined()
        } else {
            generated = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        }
        SASUKEKeychain.write(generated, account: "device-id")
        return generated
    }

    private func requestVerification(for key: String) async throws -> VerifyResponse {
        var request = URLRequest(url: verifyURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "key": key,
            "deviceId": deviceIdentifier()
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SASUKEKeyAuth", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Phản hồi máy chủ không hợp lệ."])
        }
        let decoded = try JSONDecoder().decode(VerifyResponse.self, from: data)
        guard (200..<300).contains(http.statusCode), decoded.ok,
              let token = decoded.token, !token.isEmpty,
              let milliseconds = decoded.expiresAt else {
            throw NSError(domain: "SASUKEKeyAuth", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: decoded.message ?? "Không thể xác thực KEY."])
        }
        SASUKEKeychain.write(token, account: "session-token")
        SASUKEKeychain.write(key, account: "verified-key")
        let expiry = Date(timeIntervalSince1970: milliseconds / 1000)
        UserDefaults.standard.set(expiry.timeIntervalSince1970, forKey: "sasuke.key.session-expiry")
        return decoded
    }

    private func restoreOrRequireKey() async {
        let savedKey = SASUKEKeychain.read("verified-key")
        if let savedKey, !savedKey.isEmpty {
            do {
                let response = try await requestVerification(for: savedKey)
                expiresAt = response.expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) }
                isAuthenticated = true
                message = nil
            } catch {
                let code = (error as NSError).code
                if code == 401 || code == 403 {
                    SASUKEKeychain.remove("verified-key")
                    SASUKEKeychain.remove("session-token")
                    expiresAt = nil
                }
                message = error.localizedDescription
            }
        }
        isChecking = false
    }

    func activate() async {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            message = "Vui lòng nhập API KEY."
            return
        }
        isWorking = true
        message = "Đang kết nối máy chủ xác thực..."
        defer { isWorking = false }
        do {
            let response = try await requestVerification(for: key)
            expiresAt = response.expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) }
            isAuthenticated = true
            message = nil
            keyInput = ""
        } catch {
            message = error.localizedDescription
        }
    }
}

private struct SASUKEKeyGateView: View {
    @ObservedObject var auth: SASUKEKeyAuth

    var body: some View {
        ZStack {
            Color(red: 0.025, green: 0.005, blue: 0.06).ignoresSafeArea()
            RadialGradient(colors: [Color.neonDeep.opacity(0.55), .clear],
                           center: .center, startRadius: 10, endRadius: 360)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                SharinganView()
                    .frame(width: 104, height: 104)
                Text("SASUKE")
                    .font(.system(size: 30, weight: .black, design: .serif).italic())
                    .foregroundStyle(.white)
                Text("XÁC THỰC API KEY")
                    .font(.system(size: 11, weight: .heavy))
                    .tracking(3)
                    .foregroundStyle(Color.neonSoft)
                if auth.isChecking {
                    ProgressView().tint(.neonSoft)
                    Text("Đang kiểm tra KEY đã lưu...")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                } else {
                    SecureField("Nhập API KEY của bạn", text: $auth.keyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(15)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.neon.opacity(0.6)))
                        .foregroundStyle(.white)
                        .disabled(auth.isWorking)
                    Button {
                        Task { await auth.activate() }
                    } label: {
                        HStack {
                            if auth.isWorking { ProgressView().tint(.white) }
                            Text(auth.isWorking ? "ĐANG XÁC THỰC..." : "XÁC THỰC KEY")
                                .font(.system(size: 13, weight: .heavy))
                        }
                        .frame(maxWidth: .infinity).padding(15)
                        .background(LinearGradient(colors: [.neon, .neonDeep],
                                                   startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                    }
                    .disabled(auth.isWorking)
                    if let message = auth.message {
                        Text(message).font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.62))
                            .multilineTextAlignment(.center)
                    }
                    Text("KEY được xác minh trực tiếp với máy chủ Tịnh Bất Lực và lưu an toàn trong Keychain.")
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .frame(maxWidth: 420)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Màn hình gốc
struct RootView: View {
    @StateObject private var app = AppState()
    @StateObject private var keyAuth = SASUKEKeyAuth()
    @State private var showPatchCore = false
    private let lightningTimer = Timer.publish(every: 7, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color(red: 0.02, green: 0, blue: 0.05).ignoresSafeArea()
            BackgroundView()
            if app.particles { ParticlesView() }

            VStack(spacing: 12) {
                HeaderCard().padding(.horizontal, 16)
                if app.page == .home { TabPill().transition(.move(edge: .top).combined(with: .opacity)) }

                ScrollView(showsIndicators: false) {
                    Group {
                        switch app.page {
                        case .home:     HomePage()
                        case .account:  AccountPage()
                        case .settings: SettingsPage()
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
        .overlay {
            if !keyAuth.isAuthenticated {
                SASUKEKeyGateView(auth: keyAuth)
                    .environmentObject(app)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .onAppear { keyAuth.startIfNeeded() }
        .onChange(of: keyAuth.expiresAt) { newValue in
            app.expiry = newValue ?? .distantPast
        }
        .sheet(isPresented: $showPatchCore) {
            PatchCoreManagerView()
        }
        .onChange(of: app.tab) { newValue in
            if newValue == 1 { showPatchCore = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .sasukeOpenPatchCore)) { _ in
            showPatchCore = true
        }
        .onReceive(lightningTimer) { _ in if Bool.random() { app.strike() } }
    }
}

struct RootView_Previews: PreviewProvider {
    static var previews: some View { RootView() }
}
