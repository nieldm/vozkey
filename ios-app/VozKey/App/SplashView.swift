import SwiftUI

/// The launch animation over the app's first frame. The launch screen (`UILaunchScreen` in `project.yml`)
/// shows `LaunchLogo` on `LaunchBackground`; this picks it up in the same place, gives a beat
/// and opens: the logo grows into a window onto the app, as Threads does.
struct Splash: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = Phase.still

    enum Phase { case still, beat, open, gone }

    /// The launch screen draws `LaunchLogo` at its size in points.
    static let logoSize: CGFloat = 120

    func body(content: Content) -> some View {
        content
            .scaleEffect(phase == .open || phase == .gone ? 1 : 1.04)
            .overlay {
                if phase != .gone {
                    GeometryReader { geo in cover(in: geo.size) }
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .task { await play() }
    }

    private func cover(in size: CGSize) -> some View {
        let scale = logoScale(in: size)
        return ZStack {
            Color("LaunchBackground")
                .overlay {
                    // The hole through which the app shows, under the logo until it opens.
                    RoundedRectangle(cornerRadius: Self.logoSize * 0.2, style: .continuous)
                        .frame(width: Self.logoSize - 6, height: Self.logoSize - 6)
                        .scaleEffect(scale)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .opacity(reduceMotion && phase == .open ? 0 : 1)
            Image("LaunchLogo")
                .resizable()
                .frame(width: Self.logoSize, height: Self.logoSize)
                // Gone early in the opening, so the app shows through the growing hole.
                .opacity(phase == .open ? 0 : 1)
                .animation(.easeOut(duration: 0.2), value: phase)
                .scaleEffect(scale)
        }
    }

    private func logoScale(in size: CGSize) -> CGFloat {
        switch phase {
        case .still: 1
        case .beat: 0.86
        // Far enough that the hole's corners clear the screen's.
        case .open, .gone: reduceMotion ? 1 : 2.4 * hypot(size.width, size.height) / Self.logoSize
        }
    }

    private func play() async {
        guard phase == .still else { return }
        if reduceMotion {
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.easeOut(duration: 0.3)) { phase = .open }
            try? await Task.sleep(for: .milliseconds(300))
        } else {
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.spring(duration: 0.3, bounce: 0.4)) { phase = .beat }
            try? await Task.sleep(for: .milliseconds(280))
            withAnimation(.easeIn(duration: 0.45)) { phase = .open }
            try? await Task.sleep(for: .milliseconds(450))
        }
        phase = .gone
    }
}
