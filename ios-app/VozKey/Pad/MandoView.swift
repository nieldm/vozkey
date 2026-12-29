import SwiftUI

/// The whole Mando on screen: sticks, cross, face buttons, bumpers and triggers, all held through
/// `MandoRunner` while touched. On an iPhone the app stays portrait, so the content is turned
/// sideways rather than the window; where it fits upright (iPad, an open iPhone Duo) it is not.
struct MandoView: View {
    let link: any BoardLink
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var sweep: Task<Void, Never>?

    var body: some View {
        if link.onNetworkMac { networkMac } else if link.hasBoard { mando } else { noBoard }
    }

    private var networkMac: some View {
        ContentUnavailableView {
            Label("Sin Mando por la red", systemImage: "gamecontroller")
        } description: {
            Text("El Mac por la red recibe texto, atajos y acciones, pero el Mando es un aparato que solo la placa VozKey puede mostrarle al Ordenador.")
                .accessibilityIdentifier("mandoNetworkMac")
        } actions: {
            Button("Cerrar", systemImage: "xmark") { dismiss() }
        }
        .background(theme.palette.background.ignoresSafeArea())
    }

    private var noBoard: some View {
        ContentUnavailableView {
            Label("Sin placa", systemImage: "cable.connector.slash")
        } description: {
            Text("El Mando llega al Ordenador a través de la placa VozKey. Enciéndela y la app se conecta sola.")
                .accessibilityIdentifier("mandoNoBoard")
        } actions: {
            Button("Cerrar", systemImage: "xmark") { dismiss() }
                .accessibilityIdentifier("mandoClose")
        }
        .background(theme.palette.background.ignoresSafeArea())
    }

    private var mando: some View {
        GeometryReader { geo in
            let turned = ScreenLayout.turnsMando(geo.size)
            pad
                .frame(width: turned ? geo.size.height : geo.size.width, height: turned ? geo.size.width : geo.size.height)
                .rotationEffect(.degrees(turned ? 90 : 0))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .background(theme.palette.background.ignoresSafeArea())
        .statusBarHidden()
        .onDisappear {
            sweep?.cancel()
            MandoRunner.shared.releaseAll(link: link)
        }
    }

    private var slot: UInt8? { link.mandoSlot }

    private var pad: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                MandoTrigger(button: .lt, link: link, slot: slot)
                MandoKey(button: .lb, label: "LB", link: link, slot: slot, width: 72)
                Spacer()
                Text(slotLabel)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                Spacer()
                MandoKey(button: .rb, label: "RB", link: link, slot: slot, width: 72)
                MandoTrigger(button: .rt, link: link, slot: slot)
            }
            .disabled(slot == nil)
            HStack(alignment: .center) {
                VStack(spacing: 16) {
                    cross
                    MandoStick(side: .left, link: link, slot: slot)
                }
                .disabled(slot == nil)
                Spacer()
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        MandoKey(button: .back, symbol: "rectangle.on.rectangle", link: link, slot: slot, width: 44)
                        MandoKey(button: .guide, symbol: "xbox.logo", link: link, slot: slot, width: 52)
                        MandoKey(button: .start, symbol: "line.3.horizontal", link: link, slot: slot, width: 44)
                    }
                    .disabled(slot == nil)
                    HStack(spacing: 10) {
                        MandoKey(button: .leftStick, label: "L3", link: link, slot: slot, width: 44)
                        MandoKey(button: .rightStick, label: "R3", link: link, slot: slot, width: 44)
                    }
                    .disabled(slot == nil)
                    Button(sweep == nil ? "Probar todo" : "Parar prueba",
                           systemImage: sweep == nil ? "play.circle" : "stop.circle") { toggleSweep() }
                        .font(.caption)
                        .disabled(slot == nil)
                        .accessibilityIdentifier("mandoSweep")
                    Button("Cerrar", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .accessibilityIdentifier("mandoClose")
                }
                Spacer()
                VStack(spacing: 16) {
                    faces
                    MandoStick(side: .right, link: link, slot: slot)
                }
                .disabled(slot == nil)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// Plays every input through `MandoSweep`, or stops the one playing.
    private func toggleSweep() {
        if let sweep {
            sweep.cancel()
            self.sweep = nil
            return
        }
        guard let slot else { return }
        sweep = Task {
            await MandoRunner.shared.sweep(slot: slot, link: link)
            sweep = nil
        }
    }

    private var slotLabel: String {
        guard let slot else {
            let active = link.targets.first { $0.id == link.status?.activeTarget }
            if let active, active.mandoOff { return String(localized: "Mando apagado en \(active.label)") }
            return String(localized: "Elige un ordenador")
        }
        return link.targets.first { $0.id == slot }?.label ?? VozKeyProtocol.Target.title(slot)
    }

    private var cross: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            GridRow { Color.clear.frame(width: 44, height: 44); key(.up, "chevron.up"); Color.clear.frame(width: 44, height: 44) }
            GridRow { key(.left, "chevron.left"); Color.clear.frame(width: 44, height: 44); key(.right, "chevron.right") }
            GridRow { Color.clear.frame(width: 44, height: 44); key(.down, "chevron.down"); Color.clear.frame(width: 44, height: 44) }
        }
    }

    private func key(_ button: MandoButton, _ symbol: String) -> some View {
        MandoKey(button: button, symbol: symbol, link: link, slot: slot, width: 44)
    }

    private var faces: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 2) {
            GridRow { Color.clear.frame(width: 48, height: 48); face(.y); Color.clear.frame(width: 48, height: 48) }
            GridRow { face(.x); Color.clear.frame(width: 48, height: 48); face(.b) }
            GridRow { Color.clear.frame(width: 48, height: 48); face(.a); Color.clear.frame(width: 48, height: 48) }
        }
    }

    private func face(_ button: MandoButton) -> some View {
        MandoKey(button: button, label: button.name, link: link, slot: slot, width: 48, round: true)
    }
}

/// One Mando button, held while a finger is on it. Several can be held at once.
private struct MandoKey: View {
    let button: MandoButton
    var label: String?
    var symbol: String?
    let link: any BoardLink
    let slot: UInt8?
    var width: CGFloat
    var round = false
    @State private var down = false
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if let symbol { Image(systemName: symbol) } else { Text(label ?? button.name) }
        }
        .font(.system(.headline, design: .rounded))
        .foregroundStyle(theme.palette.text)
        .frame(width: width, height: round ? width : 44)
        .background(shape.fill(down ? theme.palette.border : theme.palette.surface))
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !down, let slot else { return }
                down = true
                MandoRunner.shared.press(button, slot: slot, link: link)
            }
            .onEnded { _ in
                down = false
                MandoRunner.shared.release(button, link: link)
            })
        .accessibilityLabel(button.name)
        .accessibilityIdentifier("mando.\(button.rawValue)")
    }

    private var shape: AnyShape {
        round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: theme.radius == 0 ? 0 : 10))
    }
}

/// LT or RT: how far down the finger sits sets the pull, from the top (released) to the bottom.
private struct MandoTrigger: View {
    let button: MandoButton
    let link: any BoardLink
    let slot: UInt8?
    @State private var pull: Double = 0
    @Environment(\.theme) private var theme

    private static let height: CGFloat = 60

    var body: some View {
        RoundedRectangle(cornerRadius: theme.radius == 0 ? 0 : 10)
            .fill(theme.palette.surface)
            .overlay(alignment: .top) {
                Rectangle().fill(theme.palette.border).frame(height: Self.height * pull)
            }
            .overlay { Text(button.name).font(.system(.headline, design: .rounded)).foregroundStyle(theme.palette.text) }
            .clipShape(RoundedRectangle(cornerRadius: theme.radius == 0 ? 0 : 10))
            .frame(width: 72, height: Self.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in set(max(0.2, min(1, value.location.y / Self.height))) }
                .onEnded { _ in set(0) })
            .accessibilityLabel(button.name)
            .accessibilityIdentifier("mando.\(button.rawValue)")
    }

    private func set(_ value: Double) {
        pull = value
        guard let slot else { return }
        MandoRunner.shared.update(slot: slot, link: link) { state in
            if button == .lt { state.leftTrigger = value } else { state.rightTrigger = value }
            if value > 0.5 { state.held.insert(button) } else { state.held.remove(button) }
        }
    }
}

/// A thumb stick: the knob follows the finger inside the ring and springs back on release.
private struct MandoStick: View {
    enum Side { case left, right }

    let side: Side
    let link: any BoardLink
    let slot: UInt8?
    @State private var offset: CGSize = .zero
    @Environment(\.theme) private var theme

    private static let size: CGFloat = 130
    private static let reach: CGFloat = 45

    var body: some View {
        ZStack {
            Circle().fill(theme.palette.surface)
            Circle().stroke(theme.palette.border, lineWidth: 1)
            Circle()
                .fill(theme.palette.secondaryText.opacity(0.5))
                .frame(width: 60, height: 60)
                .offset(offset)
        }
        .frame(width: Self.size, height: Self.size)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let center = Self.size / 2
                var dx = value.location.x - center, dy = value.location.y - center
                let length = hypot(dx, dy)
                if length > Self.reach { dx *= Self.reach / length; dy *= Self.reach / length }
                offset = CGSize(width: dx, height: dy)
                send(x: dx / Self.reach, y: dy / Self.reach)
            }
            .onEnded { _ in
                withAnimation(.snappy(duration: 0.12)) { offset = .zero }
                send(x: 0, y: 0)
            })
        .accessibilityLabel(side == .left ? String(localized: "Stick izquierdo") : String(localized: "Stick derecho"))
        .accessibilityIdentifier(side == .left ? "mando.leftStickPad" : "mando.rightStickPad")
    }

    private func send(x: Double, y: Double) {
        guard let slot else { return }
        MandoRunner.shared.update(slot: slot, link: link) { state in
            if side == .left { state.left = .init(x: x, y: y) } else { state.right = .init(x: x, y: y) }
        }
    }
}
