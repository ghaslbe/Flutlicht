import AppKit
import CoreHaptics
import GameController
import MatchCore

/// Tastatur und Gamepads. Tasten über Keycodes, daher unabhängig vom Tastaturlayout.
/// PS4-Controller (DualShock 4) werden von macOS direkt als GCExtendedGamepad geliefert: ✕=A ○=B □=X △=Y.
final class InputHub {
    enum Nav { case up, down, left, right, ok, back, menu }

    private var keys = Set<UInt16>()
    private var shift = false
    private var held = Set<String>()
    private var haptics: [ObjectIdentifier: CHHapticEngine] = [:]

    func key(_ e: NSEvent, down: Bool) { if down { keys.insert(e.keyCode) } else { keys.remove(e.keyCode) } }
    func flags(_ e: NSEvent) { shift = e.modifierFlags.contains(.shift) }
    func reset() { keys.removeAll(); shift = false }

    func keyboard() -> PadInput {
        func k(_ c: UInt16...) -> Bool { c.contains { keys.contains($0) } }
        var i = PadInput()
        i.move = norm(V2((k(2, 124) ? 1 : 0) - (k(0, 123) ? 1 : 0), (k(1, 125) ? 1 : 0) - (k(13, 126) ? 1 : 0)))
        i.sprint = shift; i.pass = k(38, 49); i.shoot = k(40); i.lob = k(37); i.through = k(34); i.change = k(12); i.shield = k(14)
        return i
    }

    static var controllers: [GCController] { GCController.controllers().filter { $0.extendedGamepad != nil } }
    /// PlayStation-Controller bekommen ✕ ○ □ △ in der Hilfe, alle anderen A B X Y.
    static var playStation: Bool { controllers.first.map { $0.productCategory.contains("DualShock") || $0.productCategory.contains("DualSense") } ?? true }

    func pad(_ n: Int) -> PadInput? {
        let p = Self.controllers
        guard n < p.count, let g = p[n].extendedGamepad else { return nil }
        var i = PadInput()
        i.move = V2(Double(g.leftThumbstick.xAxis.value + g.dpad.xAxis.value), -Double(g.leftThumbstick.yAxis.value + g.dpad.yAxis.value))
        // Ältere DualShock-Sticks driften leicht, daher eine Totzone.
        if len(i.move) < 0.18 { i.move = V2(0, 0) } else if len(i.move) > 1 { i.move = norm(i.move) }
        i.sprint = g.rightTrigger.value > 0.3 || g.rightShoulder.isPressed
        i.pass = g.buttonA.isPressed; i.shoot = g.buttonB.isPressed
        i.lob = g.buttonX.isPressed; i.through = g.buttonY.isPressed; i.change = g.leftShoulder.isPressed; i.shield = g.leftTrigger.value > 0.3
        return i
    }

    /// Neu gedrückte Menürichtungen und -tasten aller Controller.
    func navigation() -> [Nav] {
        var now = Set<String>(), out: [Nav] = []
        for (n, c) in Self.controllers.enumerated() {
            guard let g = c.extendedGamepad else { continue }
            let x = g.leftThumbstick.xAxis.value, y = g.leftThumbstick.yAxis.value
            let list: [(Nav, Bool)] = [(.up, y > 0.6 || g.dpad.up.isPressed), (.down, y < -0.6 || g.dpad.down.isPressed), (.left, x < -0.6 || g.dpad.left.isPressed),
                                       (.right, x > 0.6 || g.dpad.right.isPressed), (.ok, g.buttonA.isPressed), (.back, g.buttonB.isPressed), (.menu, g.buttonMenu.isPressed)]
            for (nav, on) in list where on {
                let id = "\(n)\(nav)"; now.insert(id)
                if !held.contains(id) { out.append(nav) }
            }
        }
        held = now
        return out
    }

    /// Lichtleiste in Trikotfarbe.
    func light(_ n: Int, _ c: V3) {
        guard n < Self.controllers.count else { return }
        Self.controllers[n].light?.color = GCColor(red: Float(c.x), green: Float(c.y), blue: Float(c.z))
    }

    func rumble(_ n: Int, _ strength: Float, _ duration: Double) {
        guard n < Self.controllers.count else { return }
        let c = Self.controllers[n], id = ObjectIdentifier(c)
        if haptics[id] == nil {
            guard let e = c.haptics?.createEngine(withLocality: .default) else { return }
            e.resetHandler = { [weak e] in try? e?.start() }
            haptics[id] = e
        }
        let ev = CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: strength), .init(parameterID: .hapticSharpness, value: 0.4)], relativeTime: 0, duration: duration)
        guard let e = haptics[id], (try? e.start()) != nil, let p = try? CHHapticPattern(events: [ev], parameters: []) else { return }
        try? e.makePlayer(with: p).start(atTime: 0)
    }
}

func merge(_ a: PadInput, _ b: PadInput?) -> PadInput {
    guard let b else { return a }
    var i = a
    if len(b.move) > len(a.move) { i.move = b.move }
    i.sprint = a.sprint || b.sprint; i.pass = a.pass || b.pass; i.shoot = a.shoot || b.shoot
    i.lob = a.lob || b.lob; i.through = a.through || b.through; i.change = a.change || b.change; i.shield = a.shield || b.shield
    return i
}
