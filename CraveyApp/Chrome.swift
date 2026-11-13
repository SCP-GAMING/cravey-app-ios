import CraveyCore
import SwiftUI
import UIKit

enum Palette {
    static func page(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 20 / 255, green: 23 / 255, blue: 26 / 255) : Color(red: 243 / 255, green: 239 / 255, blue: 231 / 255)
    }
    static func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 30 / 255, green: 35 / 255, blue: 40 / 255) : Color(red: 255 / 255, green: 252 / 255, blue: 248 / 255)
    }
    static func dialog(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 39 / 255, green: 45 / 255, blue: 51 / 255) : card(.light)
    }
    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 236 / 255, green: 232 / 255, blue: 225 / 255) : Color(red: 28 / 255, green: 25 / 255, blue: 21 / 255)
    }
    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 168 / 255, green: 161 / 255, blue: 150 / 255) : Color(red: 94 / 255, green: 87 / 255, blue: 77 / 255)
    }
    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 52 / 255, green: 59 / 255, blue: 66 / 255) : Color(red: 226 / 255, green: 219 / 255, blue: 206 / 255)
    }
    static func primary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 127 / 255, green: 168 / 255, blue: 196 / 255) : FieldColor.navy
    }
    static func onPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 15 / 255, green: 30 / 255, blue: 41 / 255) : .white
    }
    static func rust(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 224 / 255, green: 147 / 255, blue: 124 / 255) : FieldColor.rust
    }
    static func rustTint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 58 / 255, green: 38 / 255, blue: 32 / 255) : Color(red: 245 / 255, green: 231 / 255, blue: 226 / 255)
    }
    static func navyTint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 34 / 255, green: 52 / 255, blue: 63 / 255) : Color(red: 230 / 255, green: 237 / 255, blue: 242 / 255)
    }
    static func success(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 111 / 255, green: 191 / 255, blue: 147 / 255) : Color(red: 47 / 255, green: 107 / 255, blue: 74 / 255)
    }
}

struct InterFont {
    static func body(_ size: CGFloat, weight: Font.Weight = .regular, relative: Font.TextStyle = .body) -> Font {
        let name: String
        switch weight {
        case .bold: name = "Inter-Bold"
        case .semibold: name = "Inter-SemiBold"
        case .medium: name = "Inter-Medium"
        default: name = "Inter-Regular"
        }
        return .custom(name, size: size, relativeTo: relative)
    }
}

struct CraveyBar: View {
    let eyebrow: String
    let title: String
    var showsBack = false
    var showsGear = false
    var compact = false
    var onBack: () -> Void = {}
    var onGear: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(eyebrow.uppercased())
                .font(InterFont.body(11, weight: .semibold, relative: .caption2))
                .foregroundStyle(Color.white.opacity(0.72))
            Text(title)
                .font(InterFont.body(compact ? 20 : 28, weight: .bold, relative: .title))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .background(FieldColor.navy)
        .clipShape(BarShape())
        .overlay(alignment: .topLeading) {
            if showsBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .padding(.top, 8)
                .accessibilityLabel("Back")
            }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                Image("LogoWhite")
                    .resizable()
                    .scaledToFit()
                    .frame(height: compact ? 40 : 72)
                    .frame(maxWidth: compact ? 90 : 150)
                if showsGear {
                    Button(action: onGear) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .padding(.trailing, showsGear ? 8 : 20)
            .padding(.top, 8)
        }
    }
}

struct BarShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 24))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 24, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + 24, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - 24), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct SwipeBack: UIViewControllerRepresentable {
    var enabled: Bool
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.enabled = enabled }
    final class Controller: UIViewController {
        var enabled = true
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            apply()
        }
        private func apply() {
            guard let gesture = navigationController?.interactivePopGestureRecognizer else { return }
            gesture.isEnabled = enabled
            gesture.delegate = enabled ? nil : self
        }
    }
}

extension SwipeBack.Controller: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { enabled }
}

struct HoldMenuButton: View {
    let action: () -> Void
    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .onLongPressGesture(minimumDuration: 3) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                action()
            }
    }
}

struct AppMenu: View {
    let title: String
    let rows: [(String, Bool)]
    let choose: (Int) -> Void
    let dismiss: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture(perform: dismiss)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(InterFont.body(18, weight: .semibold, relative: .headline)).padding(16)
                ForEach(rows.indices, id: \.self) { index in
                    Button {
                        choose(index)
                    } label: {
                        Text(rows[index].0)
                            .font(InterFont.body(17, relative: .body))
                            .foregroundStyle(rows[index].1 ? Palette.rust(scheme) : Palette.ink(scheme))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                    }
                }
            }
            .background(Palette.dialog(scheme), in: RoundedRectangle(cornerRadius: 16))
            .padding(32)
        }
    }
}

struct PdfReady: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    var body: String
    var jobName: String
}

struct CompanyFooter: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(companyFooter(revised: AppLinks.revisedText))
            .font(InterFont.body(11, relative: .caption2))
            .foregroundStyle(Palette.muted(scheme))
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)
            .background(Palette.page(scheme).opacity(0.92))
    }
}
