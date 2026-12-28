import SceneKit
import MatchCore

/// Gelenkfigur aus gelofteten Körperteilen, komplett per Code animiert. Modell blickt nach +z.
final class PlayerRig {
    let root = SCNNode()
    private let body = SCNNode(), torso = SCNNode(), head = SCNNode()
    private var hips: [SCNNode] = [], knees: [SCNNode] = [], shoulders: [SCNNode] = [], elbows: [SCNNode] = []
    private var ankles: [SCNNode] = []
    private let shadow = SCNNode()
    private var cycle = Float.random(in: 0...1), breath = Float.random(in: 0...6)
    private var now = Skeleton(), started = false
    private var lastVel = F3(0, 0, 0), lean = F3(0, 0, 0), gaze = SIMD2<Float>(0, 0), jump: Float = 0
    private let style: Int, party: Int
    private let cardNode = SCNNode(), cardFace = SCNMaterial()
    private var cloth: [SCNMaterial] = [], dirt: Float = 0, shownDirt: Float = 0
    private var gesture = 0, gestureTime: Float = 0, nextGesture = Float.random(in: 2...8), lastYaw: Float = 0, shuffle: Float = 0

    init(_ p: Player, team: TeamInfo, seed: Int) {
        style = (seed &+ p.slot) % 3; party = (seed &+ p.slot &* 3) % 5
        let official = p.slot >= 20, look = Look(seed: seed &* 31 &+ p.slot &* 7)
        let base = official ? V3(0.95, 0.85, 0.1) : p.isKeeper ? team.keeper : team.shirt
        let trim = official ? V3(0.05, 0.05, 0.05) : p.isKeeper ? team.keeper * 0.35 : team.accent
        let shortsC = official ? V3(0.05, 0.05, 0.05) : p.isKeeper ? team.keeper * 0.35 : team.shorts
        let shirt = material(color(base), rough: 0.72), trimM = material(color(trim), rough: 0.72)
        let shirtFront = material(Self.shirtTexture(p, team, base: base, trim: trim, official: official), rough: 0.72)
        let shorts = material(color(shortsC), rough: 0.72)
        let socks = material(color(official ? shortsC : base * 0.92), rough: 0.88)
        let skin = material(color(look.skin), rough: 0.5), hair = material(color(look.hair), rough: 0.85)
        let face = material(Self.faceTexture(look), rough: 0.5)
        let boots = material(color(look.boots), rough: 0.3), sole = material(NSColor(white: 0.12, alpha: 1), rough: 0.5)
        let glove = material(NSColor(srgbRed: 0.95, green: 0.95, blue: 0.92, alpha: 1), rough: 0.7)
        typealias Ring = (y: Float, rx: Float, rz: Float, oz: Float)
        @discardableResult func part(_ rings: [Ring], _ m: SCNMaterial, _ parent: SCNNode, at: F3 = F3(0, 0, 0), segments: Int = 20) -> SCNNode {
            let g = loft(rings, segments: segments); g.materials = [m]
            let n = SCNNode(geometry: g); n.simdPosition = at; parent.addChildNode(n); return n
        }
        cloth = [shorts, socks]
        root.addChildNode(body); body.simdPosition = F3(0, 0.95, 0)
        part([(-0.12, 0.15, 0.118, -0.004), (-0.05, 0.178, 0.135, -0.014), (0.02, 0.155, 0.108, -0.008), (0.06, 0.13, 0.086, 0), (0.1, 0.11, 0.07, 0)], shorts, body)
        body.addChildNode(torso)
        // Trikot hängt locker über den Hosenbund
        part([(-0.075, 0.196, 0.152, -0.008), (0.0, 0.187, 0.142, -0.005), (0.06, 0.176, 0.126, 0), (0.14, 0.163, 0.113, 0.002), (0.24, 0.178, 0.12, 0.008), (0.34, 0.2, 0.13, 0.012), (0.42, 0.214, 0.128, 0.004), (0.475, 0.2, 0.112, -0.006), (0.515, 0.15, 0.09, -0.01), (0.55, 0.078, 0.07, -0.008)], shirtFront, torso, segments: 28)
        part([(0.538, 0.076, 0.07, -0.006), (0.55, 0.074, 0.069, -0.005), (0.562, 0.066, 0.064, -0.004)], trimM, torso)
        torso.addChildNode(head); head.simdPosition = F3(0, 0.54, 0)
        part([(-0.01, 0.062, 0.06, -0.008), (0.04, 0.055, 0.056, -0.006), (0.1, 0.053, 0.055, 0)], skin, head)
        part([(0.068, 0.03, 0.036, 0.034), (0.078, 0.046, 0.054, 0.022), (0.1, 0.061, 0.074, 0.014), (0.135, 0.07, 0.087, 0.009), (0.17, 0.075, 0.094, 0.006), (0.21, 0.077, 0.096, 0.002), (0.25, 0.072, 0.09, -0.002), (0.28, 0.054, 0.068, -0.004), (0.295, 0.025, 0.032, -0.004)], face, head, segments: 28)
        // Nase, Ohren
        part([(0.128, 0.013, 0.011, 0.099), (0.138, 0.015, 0.016, 0.1), (0.16, 0.009, 0.011, 0.098), (0.182, 0.006, 0.006, 0.094)], skin, head, segments: 10)
        for s in [Float(1), -1] { part([(0.135, 0.006, 0.009, 0), (0.155, 0.01, 0.016, -0.002), (0.18, 0.01, 0.018, -0.006), (0.192, 0.005, 0.01, -0.006)], skin, head, at: F3(0.076 * s, 0, 0), segments: 10) }
        switch look.style {
        case 0: // kurz
            part([(0.17, 0.066, 0.055, -0.045), (0.2, 0.081, 0.086, -0.018), (0.24, 0.083, 0.1, -0.007), (0.28, 0.07, 0.085, -0.006), (0.31, 0.035, 0.045, -0.004)], hair, head)
        case 1: // Seiten rasiert, oben voll
            part([(0.235, 0.076, 0.094, -0.002), (0.26, 0.078, 0.096, 0.002), (0.295, 0.07, 0.088, 0.006), (0.325, 0.045, 0.06, 0.01)], hair, head)
        case 2: // Afro
            part([(0.16, 0.075, 0.06, -0.05), (0.2, 0.103, 0.1, -0.03), (0.25, 0.112, 0.118, -0.018), (0.3, 0.098, 0.106, -0.014), (0.345, 0.055, 0.06, -0.012)], hair, head)
        case 3: // lang mit Haarband und Zopf
            part([(0.1, 0.05, 0.035, -0.07), (0.15, 0.072, 0.06, -0.045), (0.2, 0.084, 0.088, -0.018), (0.25, 0.083, 0.099, -0.007), (0.29, 0.06, 0.075, -0.006), (0.31, 0.03, 0.04, -0.006)], hair, head)
            part([(0.226, 0.085, 0.102, -0.004), (0.242, 0.085, 0.102, -0.004)], trimM, head)
            part([(0.08, 0.012, 0.012, -0.125), (0.14, 0.024, 0.024, -0.125), (0.2, 0.03, 0.03, -0.115), (0.24, 0.016, 0.018, -0.1)], hair, head, segments: 10)
        case 4: // Irokese
            part([(0.23, 0.026, 0.1, -0.004), (0.29, 0.026, 0.094, -0.006), (0.335, 0.016, 0.074, -0.01), (0.35, 0.006, 0.05, -0.012)], hair, head)
        default: break // Glatze
        }

        for s in [Float(1), -1] {
            let hip = SCNNode(); hip.simdPosition = F3(0.092 * s, -0.04, 0); body.addChildNode(hip); hips.append(hip)
            part([(0.02, 0.085, 0.1, 0), (-0.12, 0.09, 0.1, 0.006), (-0.24, 0.08, 0.09, 0.01), (-0.34, 0.066, 0.074, 0.006), (-0.43, 0.053, 0.06, 0.002)], skin, hip)
            part([(0.03, 0.06, 0.07, 0), (-0.02, 0.088, 0.1, 0), (-0.1, 0.106, 0.121, 0), (-0.22, 0.114, 0.128, 0.002), (-0.29, 0.117, 0.13, 0.004)], shorts, hip)
            part([(-0.283, 0.119, 0.132, 0.004), (-0.305, 0.119, 0.132, 0.004)], trimM, hip)
            part([(0.0, 0.012, 0.03, 0), (-0.28, 0.012, 0.032, 0)], trimM, hip, at: F3(0.107 * s, 0, 0.002), segments: 8)
            let knee = SCNNode(); knee.simdPosition = F3(0, -0.43, 0); hip.addChildNode(knee); knees.append(knee)
            part([(0.03, 0.05, 0.056, 0), (0, 0.052, 0.06, 0.006), (-0.05, 0.05, 0.056, 0.002), (-0.09, 0.05, 0.058, -0.004)], skin, knee)
            part([(-0.075, 0.056, 0.063, -0.005), (-0.15, 0.059, 0.071, -0.016), (-0.22, 0.054, 0.063, -0.014), (-0.32, 0.041, 0.047, -0.005), (-0.42, 0.036, 0.042, 0)], socks, knee)
            for y in [Float(-0.078), -0.108] { part([(y, 0.0595, 0.067, -0.007), (y - 0.016, 0.0605, 0.069, -0.009)], trimM, knee) }
            let ankle = SCNNode(); ankle.simdPosition = F3(0, -0.43, 0); knee.addChildNode(ankle); ankles.append(ankle)
            let foot = part([(-0.09, 0.034, 0.03, 0), (-0.05, 0.041, 0.04, 0), (0, 0.044, 0.043, 0), (0.06, 0.049, 0.036, 0.002), (0.12, 0.046, 0.029, 0.006), (0.17, 0.028, 0.018, 0.01)], boots, ankle, at: F3(0, 0, 0.02))
            foot.eulerAngles.x = .pi / 2
            let so = part([(-0.09, 0.036, 0.007, 0), (0.06, 0.05, 0.007, 0), (0.13, 0.046, 0.007, 0), (0.172, 0.026, 0.006, 0)], sole, ankle, at: F3(0, -0.038, 0.02), segments: 12)
            so.eulerAngles.x = .pi / 2
            let sh = SCNNode(); sh.simdPosition = F3(0.205 * s, 0.46, 0); torso.addChildNode(sh); shoulders.append(sh)
            let sleeve = p.isKeeper || look.longSleeve ? shirt : skin
            part([(0.04, 0.04, 0.046, 0), (0.015, 0.064, 0.066, 0), (-0.06, 0.066, 0.068, 0), (-0.14, 0.066, 0.069, 0), (-0.2, 0.07, 0.072, 0)], shirt, sh)
            part([(-0.192, 0.0715, 0.0735, 0), (-0.212, 0.0715, 0.0735, 0)], trimM, sh)
            if p.slot == 6, s > 0 { part([(-0.1, 0.0695, 0.0715, 0), (-0.15, 0.071, 0.073, 0)], material(NSColor(srgbRed: 1, green: 0.85, blue: 0.1, alpha: 1)), sh) }   // Kapitänsbinde
            part([(-0.1, 0.044, 0.046, 0), (-0.2, 0.044, 0.047, 0.002), (-0.29, 0.035, 0.037, 0)], sleeve, sh)
            let el = SCNNode(); el.simdPosition = F3(0, -0.28, 0); sh.addChildNode(el); elbows.append(el)
            part([(0.02, 0.035, 0.037, 0), (-0.06, 0.039, 0.041, 0), (-0.15, 0.033, 0.034, 0), (-0.23, 0.024, 0.026, 0)], sleeve, el)
            if look.longSleeve || p.isKeeper { part([(-0.205, 0.029, 0.031, 0), (-0.235, 0.028, 0.03, 0)], trimM, el) }
            let k: Float = p.isKeeper ? 1.45 : 1, hand = p.isKeeper ? glove : skin
            part([(-0.22, 0.022 * k, 0.026 * k, 0), (-0.26, 0.017 * k, 0.04 * k, 0), (-0.3, 0.016 * k, 0.041 * k, 0.002), (-0.345, 0.01 * k, 0.03 * k, 0.004)], hand, el, segments: 12)
            part([(-0.24, 0.011 * k, 0.012 * k, 0.034 * k), (-0.295, 0.009 * k, 0.01 * k, 0.052 * k)], hand, el, segments: 8)   // Daumen
            if !p.isKeeper, !official {
                if look.size % 3 == 0, s > 0 { part([(-0.2, 0.03, 0.032, 0), (-0.225, 0.029, 0.031, 0)], material(NSColor(white: 0.95, alpha: 1)), el, segments: 12) }   // Tape am Handgelenk
                if look.size % 4 == 1 { part([(-0.335, 0.043, 0.049, -0.004), (-0.36, 0.041, 0.047, -0.003)], material(NSColor(white: 0.93, alpha: 1)), knee, segments: 14) }   // Tape am Stutzen
            }
            if official, s < 0 {
                let g = SCNBox(width: 0.085, height: 0.12, length: 0.006, chamferRadius: 0.004)
                cardFace.lightingModel = .constant; g.materials = [cardFace]
                cardNode.geometry = g; cardNode.simdPosition = F3(0, -0.4, 0.012); cardNode.isHidden = true; el.addChildNode(cardNode)
            }
        }
        // weiche Schatten mehrerer Flutlichtmasten, liegen flach unter der Figur
        let sg = SCNPlane(width: 1, height: 1), sm = SCNMaterial(); sm.lightingModel = .constant
        sm.diffuse.contents = Self.shadowImage; sm.writesToDepthBuffer = false; sg.materials = [sm]
        for (a, l, o) in [(Float(0.5), Float(2.3), CGFloat(0.5)), (2.3, 2.6, 0.42), (3.9, 2.4, 0.42), (0, 0.75, 0.9)] {
            let n = SCNNode(geometry: sg); n.castsShadow = false; n.opacity = o; n.renderingOrder = 1
            n.simdOrientation = simd_quatf(angle: a, axis: F3(0, 1, 0)) * simd_quatf(angle: -.pi / 2, axis: F3(1, 0, 0))
            n.simdScale = F3(l < 1 ? 0.75 : 0.62, l, 1); n.simdPosition = l < 1 ? F3(0, 0.012, 0) : F3(-sin(a) * l * 0.44, 0.01, -cos(a) * l * 0.44)
            shadow.addChildNode(n)
        }
        let bulk = Float((look.size * 5) % 8) / 7       // schmale und kräftige Typen
        root.simdScale = F3(0.97 + bulk * 0.09, 1, 0.97 + bulk * 0.09) * (1.05 + Float(look.size) * 0.012)
    }

    /// Aussehen einer Figur, aus einem Startwert abgeleitet und damit je Spieler immer gleich.
    private struct Look {
        let skin: V3, hair: V3, boots: V3, style: Int, beard: Double, size: Int, longSleeve: Bool
        init(seed: Int) {
            var s = UInt64(truncatingIfNeeded: seed) &* 0x9E3779B97F4A7C15
            func next(_ n: Int) -> Int { s = (s ^ (s >> 29)) &* 0xBF58476D1CE4E5B9; s ^= s >> 32; return Int(s % UInt64(n)) }
            let tone = next(6)
            skin = [V3(0.9, 0.7, 0.58), V3(0.86, 0.64, 0.51), V3(0.78, 0.55, 0.41), V3(0.6, 0.4, 0.28), V3(0.42, 0.27, 0.18), V3(0.29, 0.185, 0.13)][tone]
            hair = tone > 2 ? V3(0.035, 0.028, 0.025) : [V3(0.05, 0.035, 0.03), V3(0.18, 0.1, 0.055), V3(0.55, 0.39, 0.18), V3(0.32, 0.13, 0.05), V3(0.09, 0.06, 0.04)][next(5)]
            style = [0, 0, 1, 1, tone > 2 ? 2 : 0, 3, 4, 5][next(8)]
            beard = [0, 0, 0.25, 0.55, 0.85][next(5)]
            boots = [V3(0.95, 0.15, 0.3), V3(0.95, 0.95, 0.95), V3(0.06, 0.06, 0.07), V3(0.65, 0.95, 0.1), V3(0.1, 0.6, 0.95), V3(1, 0.5, 0.05)][next(6)]
            size = next(8); longSleeve = next(3) == 0
        }
    }

    private static func faceTexture(_ l: Look) -> CGImage {
        paint(512, 256) { c in
            let W = 512.0, H = 256.0, lo = 0.068, hi = 0.295
            func p(_ x: Double, _ y: Double) -> CGPoint { .init(x: (0.75 + x) * W, y: (y - lo) / (hi - lo) * H) }   // x: Anteil des Umfangs
            func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: V3, _ a: Double = 1) {
                let q = p(x, y); c.setFillColor(color(k, a).cgColor); c.fillEllipse(in: CGRect(x: q.x - w * W / 2, y: q.y - h * H / 2, width: w * W, height: h * H))
            }
            c.setFillColor(color(l.skin).cgColor); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
            // Haaransatz an Seiten und Hinterkopf
            if l.style != 5 {
                c.setFillColor(color(l.hair, l.style == 1 || l.style == 4 ? 0.45 : 0.95).cgColor)
                let y = p(0, 0.165).y
                c.fill(CGRect(x: 0, y: y, width: 0.53 * W, height: H - y)); c.fill(CGRect(x: 0.97 * W, y: y, width: 0.03 * W, height: H - y))
                c.fill(CGRect(x: 0, y: p(0, 0.252).y, width: W, height: H))
            }
            if l.beard > 0 {
                c.setFillColor(color(l.hair, l.beard).cgColor)
                c.fill(CGRect(x: 0.6 * W, y: 0, width: 0.3 * W, height: p(0, 0.112).y))
                for x in [0.575, 0.895] { c.fill(CGRect(x: x * W, y: 0, width: 0.03 * W, height: p(0, 0.165).y)) }
                oval(0, 0.124, 0.085, 0.045, l.hair, l.beard)
            }
            for s in [-1.0, 1.0] {
                oval(s * 0.066, 0.184, 0.066, 0.11, l.skin * 0.72, 0.6)
                oval(s * 0.066, 0.183, 0.046, 0.062, V3(0.95, 0.95, 0.94))
                oval(s * 0.066, 0.183, 0.021, 0.06, l.skin.x < 0.7 ? V3(0.12, 0.07, 0.04) : V3(0.2, 0.32, 0.42)); oval(s * 0.066, 0.183, 0.01, 0.03, V3(0, 0, 0))
                c.setStrokeColor(color(l.hair * 0.8).cgColor); c.setLineWidth(7); c.setLineCap(.round)
                c.move(to: p(s * 0.038, 0.2)); c.addQuadCurve(to: p(s * 0.098, 0.199), control: p(s * 0.07, 0.209)); c.strokePath()
                oval(s * 0.1, 0.145, 0.07, 0.14, V3(0.8, 0.3, 0.25), 0.1)
            }
            oval(0, 0.111, 0.072, 0.036, l.skin * V3(0.78, 0.52, 0.5)); oval(0, 0.1115, 0.07, 0.009, l.skin * 0.3)
        }
    }

    private static func shirtTexture(_ p: Player, _ t: TeamInfo, base: V3, trim: V3, official: Bool) -> CGImage {
        let n = 1024.0
        return paint(1024, 1024) { c in
            c.setFillColor(color(base).cgColor); c.fill(CGRect(x: 0, y: 0, width: n, height: n))
            c.setFillColor(color(trim).cgColor)
            if !official && !p.isKeeper {
                switch t.pattern {
                case .plain: for u in [0.0, 0.485] { c.fill(CGRect(x: u * n, y: 0, width: 0.03 * n, height: n)) }
                case .stripes: for i in 0..<12 { c.fill(CGRect(x: (Double(i) / 12 + 0.012) * n, y: 0, width: 0.018 * n, height: n)) }
                case .hoops: for i in 0..<4 { c.fill(CGRect(x: 0, y: (0.1 + Double(i) * 0.22) * n, width: n, height: 0.05 * n)) }
                case .sash: for u in [0.25, 0.75] { c.saveGState(); c.translateBy(x: u * n, y: n / 2); c.rotate(by: 0.42); c.fill(CGRect(x: -45, y: -n, width: 90, height: 2 * n)); c.restoreGState() }
                case .halves: c.fill(CGRect(x: 0.75 * n, y: 0, width: 0.25 * n, height: n)); c.fill(CGRect(x: 0, y: 0, width: 0.25 * n, height: n))
                }
            }
            c.setFillColor(color(trim).cgColor); c.fill(CGRect(x: 0, y: 0, width: n, height: 0.022 * n))
            // Stofffalten
            var g = SystemRandomNumberGenerator()
            for i in 0..<46 {
                let x = Double.random(in: 0...n, using: &g), y = Double.random(in: 0...0.75, using: &g) * n, l = Double.random(in: 60...210, using: &g)
                c.setStrokeColor(CGColor(gray: i % 2 == 0 ? 0 : 1, alpha: i % 2 == 0 ? 0.075 : 0.05)); c.setLineWidth(.random(in: 8...26, using: &g)); c.setLineCap(.round)
                c.move(to: .init(x: x, y: y)); c.addQuadCurve(to: .init(x: x + .random(in: -90...90, using: &g), y: y + l), control: .init(x: x + 30, y: y + l / 2)); c.strokePath()
            }
            guard !official else { return }
            // Schrift mit Kontur, damit sie auf jedem Muster lesbar bleibt
            let bright = base.sum() > 1.5, ink: NSColor = bright ? .init(white: 0.04, alpha: 1) : .white, edge: NSColor = bright ? .white : .init(white: 0.04, alpha: 1)
            func text(_ s: String, _ u: Double, _ v: Double, _ size: CGFloat, maxWidth: Double) {
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
                func attr(_ z: CGFloat) -> NSAttributedString { .init(string: s, attributes: [.font: NSFont.systemFont(ofSize: z, weight: .black), .foregroundColor: ink]) }
                let w = attr(size).size().width, a = attr(size * min(1, maxWidth / w)), b = a.size()
                c.setShadow(offset: .zero, blur: 9, color: edge.cgColor)
                for _ in 0..<4 { a.draw(at: CGPoint(x: u * n - b.width / 2, y: v * n - b.height / 2)) }
                NSGraphicsContext.restoreGraphicsState()
            }
            text("\(p.number)", 0.25, 0.43, 400, maxWidth: 360); text(p.name.uppercased(), 0.25, 0.7, 92, maxWidth: 320)
            text(t.sponsor, 0.75, 0.52, 70, maxWidth: 270); text("\(p.number)", 0.69, 0.68, 80, maxWidth: 100)
            // Wappen
            let q = CGRect(x: 0.795 * n, y: 0.645 * n, width: 52, height: 62)
            c.setFillColor(edge.cgColor); c.fillEllipse(in: q.insetBy(dx: -5, dy: -5)); c.setFillColor(color(t.accent).cgColor); c.fillEllipse(in: q)
            c.setFillColor(color(t.shirt).cgColor); c.fillEllipse(in: q.insetBy(dx: 13, dy: 16))
        }
    }

    private static let shadowImage: CGImage = paint(64, 64) { c in
        let g = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 0.6), CGColor(gray: 0, alpha: 0.32), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 0.45, 1])!
        c.drawRadialGradient(g, startCenter: .init(x: 32, y: 32), startRadius: 0, endCenter: .init(x: 32, y: 32), endRadius: 32, options: [])
    }

    enum Mood { case normal, scorer(Double), joy, sad, protest, ejected, whistle, card(Double, Card), focused, onLine, clap }

    /// Zusatzinfos aus der Szene, die nicht im Spieler selbst stehen.
    struct Context {
        var carry = 0                 // 1 Ball in den Händen, 2 Einwurf über Kopf
        var ball = F3(0, 0, 0)
        var hasBall = false, windup: Float = 0
        var ballVel = F3(0, 0, 0), calm = false     // calm: Spiel ruht
        var mood = Mood.normal
    }

    /// Alle Gelenkwerte einer Pose. Index 0 = links (+x), 1 = rechts.
    private struct Skeleton {
        var pelvis = F3(0, 0.95, 0), tilt = F3(0, 0, 0)               // Position; Neigung vor/zurück, Drehung, seitlich
        var hip = [SIMD2<Float>](repeating: .zero, count: 2)            // Beugung, Spreizung
        var knee: [Float] = [0.1, 0.1], ankle: [Float] = [0, 0]
        var shoulder = [F3](repeating: F3(0, 0, 0), count: 2), elbow: [Float] = [-0.3, -0.3]
        var torso = F3(0.05, 0, 0)

        mutating func approach(_ t: Skeleton, _ m: Float, arms: Float) {
            pelvis += (t.pelvis - pelvis) * m; tilt += (t.tilt - tilt) * m; torso += (t.torso - torso) * arms
            for i in 0..<2 {
                hip[i] += (t.hip[i] - hip[i]) * m; knee[i] += (t.knee[i] - knee[i]) * m; ankle[i] += (t.ankle[i] - ankle[i]) * m
                shoulder[i] += (t.shoulder[i] - shoulder[i]) * arms; elbow[i] += (t.elbow[i] - elbow[i]) * arms
            }
        }

        /// Inverse Kinematik: Bein `i` so beugen, dass der Knöchel bei `foot` steht (Figurraum). `pitch` = Fußneigung, positiv = Spitze nach unten.
        mutating func plant(_ i: Int, _ foot: F3, pitch: Float) {
            let q = simd_quatf(angle: tilt.y, axis: F3(0, 1, 0)) * simd_quatf(angle: tilt.z, axis: F3(0, 0, 1)) * simd_quatf(angle: tilt.x, axis: F3(1, 0, 0))
            let d = q.inverse.act(foot - pelvis) - F3(i == 0 ? 0.092 : -0.092, -0.04, 0)
            let l: Float = 0.43, D = min(max(simd_length(d), 0.3), 0.852)
            let bend = Float.pi - acos(max(-1, min(1, (2 * l * l - D * D) / (2 * l * l))))
            let line = atan2(-d.z, (d.x * d.x + d.y * d.y).squareRoot() * (d.y > 0 ? -1 : 1))
            hip[i] = SIMD2(line - bend / 2, d.y < -0.05 ? atan2(d.x, -d.y) : 0)
            knee[i] = bend; ankle[i] = max(-0.7, min(1.0, pitch - (hip[i].x + bend + tilt.x)))
        }
    }

    func update(_ p: Player, lead: Double, dt: Float, _ x: Context) {
        let q = p.pos + p.vel * lead
        let pos = F3(Float(q.x), 0, Float(q.y)), vel = F3(Float(p.vel.x), 0, Float(p.vel.y))
        root.simdPosition = pos; shadow.simdPosition = pos
        let yaw = atan2(Float(p.facing.x), Float(p.facing.y)), turn = simd_quatf(angle: yaw, axis: F3(0, 1, 0))
        root.simdOrientation = turn
        guard dt > 0 || !started else { return }
        let toLocal = turn.inverse, v = toLocal.act(vel), speed = simd_length(v), dir = speed > 0.05 ? v / speed : F3(0, 0, 1)
        let run = min(1, speed / 8.5), h = max(dt, 0.001)

        // In Beschleunigung und Kurve legen
        let acc = toLocal.act((vel - lastVel) / h); lastVel = vel
        let wantLean = F3(max(-0.3, min(0.34, acc.z * 0.02)), 0, max(-0.3, min(0.3, -acc.x * 0.02)))
        lean += (wantLean - lean) * min(1, dt * 9)
        breath += dt
        // Blick zum Ball
        let b = toLocal.act(x.ball - pos - F3(0, 1.65, 0)), flat = (b.x * b.x + b.z * b.z).squareRoot()
        let wantGaze = flat > 0.4 ? SIMD2(max(-1.15, min(1.15, atan2(b.x, b.z))), max(-0.5, min(0.7, atan2(-b.y, flat)))) : SIMD2(0, 0.5)
        gaze += (wantGaze - gaze) * min(1, dt * 7)

        // Drehen auf der Stelle: kleine Schritte statt Gleiten
        var spin = yaw - lastYaw; lastYaw = yaw
        if spin > .pi { spin -= 2 * .pi } else if spin < -.pi { spin += 2 * .pi }
        shuffle += ((started && abs(spin) / h > 0.9 ? 1 : 0) - shuffle) * min(1, dt * 8)
        soil(p, x, dt)

        var t = Skeleton(), rate: Float = 60, arms: Float = 16
        t.tilt = F3(lean.x + 0.03 + 0.1 * run * max(0, dir.z), 0, lean.z)
        t.torso = F3(0.04 + 0.12 * run, 0, 0)
        let ground: Float = 0.055
        var flipped = false, shake: Float = 0
        if speed > 0.35 {
            // Schrittzyklus: Standfuß wandert exakt mit Laufgeschwindigkeit nach hinten und rutscht deshalb nicht.
            let period = 1.12 / (1 + 0.155 * speed) * (x.hasBall ? 0.88 : 1), stance = max(0.27, 0.62 - 0.046 * speed)
            cycle = (cycle + dt / period).truncatingRemainder(dividingBy: 1)
            let stride = min(1.15, speed * period * stance)
            t.pelvis.y = 0.935 - 0.035 * run + abs(sin(cycle * 2 * .pi)) * 0.05 * run
            t.pelvis += F3(lean.z * -0.35, 0, lean.x * 0.35)
            var reach: [Float] = [0, 0]
            for i in 0..<2 {
                let u = (cycle + (i == 0 ? 0 : 0.5)).truncatingRemainder(dividingBy: 1)
                var along: Float, up: Float, pitch: Float
                if u < stance {
                    let k = u / stance
                    along = stride * (0.46 - k); up = 0.11 * max(0, k - 0.6) / 0.4 * (0.4 + run); pitch = k < 0.15 ? -0.2 * (1 - k / 0.15) : max(0, k - 0.6) * 1.7
                } else {
                    // Schwungbein: Ferse zieht erst hoch zum Gesäß, dann schnellt das Knie nach vorn.
                    let k = (u - stance) / (1 - stance), e = k * k * (3 - 2 * k)
                    along = stride * (-0.54 + e); up = (0.07 + 0.56 * run * run) * pow(sin(.pi * pow(k, 0.72)), 1.3) + 0.11 * (0.4 + run) * max(0, 1 - k * 3)
                    pitch = 0.75 * (1 - k) * (0.5 + run) - 0.22 * k
                }
                reach[i] = along
                let side: Float = i == 0 ? 1 : -1, width: Float = 0.1 - 0.055 * run * abs(dir.z) + 0.05 * abs(dir.x)
                t.plant(i, F3(side * width, ground + up, 0) + dir * along, pitch: pitch * max(0.2, dir.z))
            }
            let swing = (reach[0] - reach[1]) / max(0.3, stride) * (0.3 + 0.62 * run) * (0.35 + 0.65 * abs(dir.z))
            t.shoulder = [F3(swing + 0.08, 0, 0.14 + 0.1 * abs(dir.x)), F3(-swing + 0.08, 0, -0.14 - 0.1 * abs(dir.x))]
            t.elbow = [-0.45 - 1.15 * run + min(0, swing) * 0.4, -0.45 - 1.15 * run - max(0, swing) * 0.4]
            t.torso.y = -swing * 0.22; t.tilt.y = swing * 0.1
            arms = 26
        } else {
            // Stand: nah am Ball breit und tief, sonst locker mit Gewichtsverlagerung
            var alert: Float = p.slot < 20 ? 1 : 0
            if case .normal = x.mood {} else { alert = 0 }
            let near = max(0, min(1, (24 - flat) / 12)) * (x.hasBall ? 0.4 : 1) * alert, sway = sin(breath * 0.9), low = p.isKeeper ? 1 : near * 0.75
            t.pelvis = F3(sway * 0.025 * (1 - low), 0.945 - 0.1 * low + sin(breath * (1.8 + 4 * low)) * 0.008, -0.04 * low)
            t.torso = F3(0.04 + 0.26 * low + sin(breath * 1.8) * 0.012, 0, 0)
            for i in 0..<2 {
                let side: Float = i == 0 ? 1 : -1
                t.plant(i, F3(side * (0.1 + 0.13 * low), ground, i == 0 ? 0.03 : -0.03 - 0.06 * low), pitch: 0)
                t.shoulder[i] = F3(-0.05 - 0.3 * low, 0, side * (0.1 + 0.34 * low)); t.elbow[i] = -0.22 - 0.65 * low
            }
            if x.hasBall { t.plant(1, F3(-0.1, ground + 0.03, 0.2), pitch: 0.1) }
            rate = 12; arms = 8
            if shuffle > 0.1 {
                for i in 0..<2 { t.plant(i, F3((i == 0 ? 1 : -1) * (0.11 + 0.13 * low), ground + max(0, sin(breath * 15 + (i == 0 ? 0 : .pi))) * 0.1 * shuffle, 0), pitch: 0.2) }
                rate = 24
            }
            if case .normal = x.mood, !x.hasBall, !p.isKeeper, p.slot < 20 { idle(&t, p, x, low, dt) }
        }

        // Ballannahme: Fuß geht dem Ball mit der Innenseite entgegen und gibt nach
        let incoming = toLocal.act(x.ballVel), closing = -(incoming.x * b.x + incoming.z * b.z) / max(0.3, flat)
        if p.pose == .none, !x.hasBall, !p.isKeeper, p.kickTime > 0.5, x.ball.y < 0.6, flat < 2.4, closing > 4, speed < 4.5 {
            let side = b.x > 0 ? 0 : 1, k = max(0, 1 - (flat - 0.6) / 1.8)
            t.plant(side, F3(max(-0.35, min(0.35, b.x * 0.5)), ground + 0.07, 0.12 + 0.26 * k), pitch: -0.25)
            t.torso.x += 0.12; t.shoulder = [F3(-0.25, 0, 0.55), F3(-0.25, 0, -0.55)]; rate = 26
        }

        // Ausholen beim Aufladen, danach Durchschwung
        if x.windup > 0, p.kickTime > 0.4 {
            let k = min(1, x.windup * 2.2 + 0.3)
            t.plant(1, F3(-0.14, 0.2 + 0.25 * k, -0.35 - 0.25 * k), pitch: 0.9)
            t.shoulder[0] = F3(-0.5, 0, 0.9 * k + 0.2); t.shoulder[1] = F3(0.6, 0, -0.3); t.torso.y = -0.35 * k; rate = 22
        }
        if p.kickTime < 0.42, p.pose == .none, x.carry == 0 {
            let k = Float(p.kickTime / 0.42), w = Float(p.kickPower), s = sin(min(1, k * 2.1) * .pi / 2), back = max(0, (k - 0.55) / 0.45)
            let top = F3(0.02 + 0.12 * w, 0.18 + 0.72 * w * w, 0.45 + 0.3 * w)
            let foot = F3(-0.12, 0.1, 0.1) + (top - F3(-0.12, 0.1, 0.1)) * s
            t.pelvis = F3(0.03, 0.92, 0); t.tilt.x = -0.1 - 0.16 * w
            t.plant(0, F3(0.1, ground, -0.08 - 0.2 * k), pitch: 0.35 * w * s)
            t.plant(1, foot + (F3(-0.1, ground, 0.1) - foot) * back, pitch: 0.75 * (1 - back))
            t.torso = F3(0.12 + 0.2 * w, 0.45 * w * s, 0)
            t.shoulder = [F3(-0.7 * w - 0.2, 0, 0.35 + 0.8 * w), F3(0.75 * w, 0, -0.35 - 0.4 * w)]; t.elbow = [-0.35, -0.5]; rate = 40; arms = 24
        }
        // Kopfball: Absprung, sobald der hohe Ball da ist
        let high = p.pose == .none && !p.isKeeper && x.carry == 0 && flat < 1.5 && x.ball.y > 1.55 && x.ball.y < 2.9
        jump += ((high || p.headTime < 0.12 ? 0.34 : 0) - jump) * min(1, dt * (high ? 11 : 7))
        if jump > 0.03 {
            let k = jump / 0.34
            t.pelvis.y += jump
            t.plant(0, F3(0.12, ground + jump * 0.75, -0.18 * k), pitch: 0.7 * k); t.plant(1, F3(-0.12, ground + jump * 1.1, -0.3 * k), pitch: 0.8 * k)
            t.shoulder = [F3(-0.9 * k, 0, 0.75), F3(-0.9 * k, 0, -0.75)]; t.elbow = [-1.1, -1.1]
            t.torso.x = p.headTime < 0.25 ? 0.45 : -0.22 * k; rate = 24
        }
        if x.carry == 1 { t.shoulder = [F3(-0.75, 0, -0.12), F3(-0.75, 0, 0.12)]; t.elbow = [-1.1, -1.1] }
        if x.carry == 2 { t.shoulder = [F3(-2.75, 0, 0.02), F3(-2.75, 0, -0.02)]; t.elbow = [-0.65, -0.65]; t.torso.x = -0.14 }

        switch p.pose {
        case .none: break
        case .tackle:
            t.pelvis = F3(0.02, 0.84, 0.08); t.tilt = F3(0.05, 0, 0.12)
            t.plant(0, F3(0.14, ground, -0.22), pitch: 0.3); t.plant(1, F3(-0.06, 0.09, 0.72), pitch: -0.1)
            t.shoulder = [F3(-0.4, 0, 0.95), F3(0.45, 0, -0.85)]; t.elbow = [-0.5, -0.5]; rate = 26
        case .slide:
            if p.poseTime < 0.7 {
                t.pelvis = F3(0, 0.2, 0); t.tilt = F3(-0.95, 0, 0.28)
                t.plant(1, F3(-0.06, 0.12, 0.84), pitch: -0.5); t.plant(0, F3(0.16, 0.09, 0.28), pitch: 0.6)
                t.torso = F3(0.3, 0.2, 0); t.shoulder = [F3(0.9, 0, 0.75), F3(-0.5, 0, -0.9)]; t.elbow = [-0.25, -0.5]
            } else {   // über das Knie aufstehen
                t.pelvis = F3(0, 0.62, 0); t.plant(0, F3(0.12, ground, 0.24), pitch: 0); t.plant(1, F3(-0.1, 0.1, -0.36), pitch: 1.1)
                t.torso.x = 0.45; t.shoulder = [F3(-0.6, 0, 0.3), F3(-0.3, 0, -0.4)]
            }
            rate = 15; arms = 13
        case .stunned:
            let k = Float(sin(min(1, p.poseTime / 0.55) * .pi))
            t.pelvis = F3(0, 0.92 - 0.2 * k, 0); t.tilt = F3(0.35 * k, 0, 0.18 * k)
            t.plant(0, F3(0.18, ground, 0.34 * k), pitch: 0); t.plant(1, F3(-0.14, 0.1 + 0.08 * k, -0.42 * k), pitch: 0.9)
            t.torso.x = 0.3 * k; t.shoulder = [F3(-0.9 * k, 0, 0.9), F3(-0.4, 0, -1.1)]; t.elbow = [-0.4, -0.4]; rate = 15
        case .dive:
            let side: Float = p.diveDir.y * p.facing.x * -1 > 0 ? 1 : -1   // lokale +x-Achse zeigt nach (fz, -fx)
            let k = Float(min(1, p.poseTime / 0.28)), late = Float(max(0, p.poseTime - 0.34)), top = Float(min(p.diveHeight, 1.75))
            t.pelvis = F3(side * 0.25 * k, max(0.19, 0.9 + (top - 0.9) * k - late * 4.6), 0.05); t.tilt = F3(0.05, 0, -1.4 * side * k)
            let up = side > 0 ? 1 : 0          // oberes Bein angezogen, unteres gestreckt
            t.hip = [SIMD2(-0.1, 0.05), SIMD2(-0.1, -0.05)]; t.knee = [0.25, 0.25]; t.ankle = [0.7, 0.7]
            t.hip[up].x = -0.85; t.knee[up] = 1.35
            t.shoulder = [F3(-2.95, 0, 0.12), F3(-2.95, 0, -0.12)]; t.elbow = [-0.08, -0.08]; t.torso = F3(-0.08, 0, -0.15 * side); rate = 20; arms = 22
        }

        switch x.mood {
        case .normal: break
        case .scorer(let time):
            if party == 1, time > 1.7, time < 4 {          // auf den Knien rutschen
                t.pelvis = F3(0, 0.55, 0); t.tilt = F3(-0.32, 0, 0)
                for i in 0..<2 { t.hip[i] = SIMD2(0.04, i == 0 ? 0.16 : -0.16); t.knee[i] = 1.9; t.ankle[i] = 1.0 }
                t.torso = F3(-0.06, 0, 0); rate = 13
                t.shoulder = [F3(-0.35, 0, 1.35), F3(-0.35, 0, -1.35)]; t.elbow = [-0.3, -0.3]
            } else if party == 3, time > 1.5, time < 2.35 {  // Salto
                let k = Float((time - 1.5) / 0.85), e = k * k * (3 - 2 * k)
                t.pelvis = F3(0, 0.95 + sin(.pi * k) * 0.75, 0); t.tilt = F3(2 * .pi * e, 0, 0)
                let tuck = sin(.pi * k)
                for i in 0..<2 { t.hip[i] = SIMD2(-0.1 - 1.7 * tuck, 0); t.knee[i] = 0.2 + 1.8 * tuck; t.ankle[i] = 0.4 }
                t.shoulder = [F3(-1.2 * tuck - 0.6, 0, 0.2), F3(-1.2 * tuck - 0.6, 0, -0.2)]; t.elbow = [-1.0, -1.0]; rate = 70; arms = 40; flipped = true
            } else if party == 4 {                         // Hand ans Ohr, die andere zeigt in die Kurve
                t.shoulder = [F3(-1.5, 0, 0.9 + sin(breath * 3) * 0.12), F3(-1.9, 0, -0.75)]; t.elbow = [-0.1, -2.05]; t.torso.y = 0.25
            } else if party == 2, speed < 2 {              // Luftsprung mit Faust
                let j = abs(sin(breath * 5.2)); t.pelvis.y += j * 0.3; rate = 24
                for i in 0..<2 { t.plant(i, F3(i == 0 ? 0.13 : -0.13, ground + j * 0.27, -0.1 * j), pitch: 0.6 * j) }
                t.shoulder = [F3(-0.4, 0, 0.5), F3(-2.7, 0, -0.15)]; t.elbow = [-1.5, -0.7 - 0.5 * j]
            } else {                                      // Flieger
                let w = sin(breath * 2.4) * 0.22
                t.tilt.z += w; t.shoulder = [F3(-0.1, 0, 1.5 + w), F3(-0.1, 0, -1.5 + w)]; t.elbow = [-0.12, -0.12]
            }
        case .protest:                                      // „Ich hab doch gar nichts gemacht!“
            let w = sin(breath * 5) * 0.16
            t.shoulder = [F3(-0.75 + w, 0, 0.75), F3(-0.75 + w, 0, -0.75)]; t.elbow = [-0.95 - w, -0.95 - w]; t.torso = F3(0.14, sin(breath * 2.3) * 0.18, 0)
            shake = sin(breath * 7) * 0.3; rate = 12; arms = 9
        case .ejected:
            gaze.y = 0.75; t.torso.x = 0.3; t.shoulder = [F3(-2.5, 0, 0.5), F3(-2.5, 0, -0.5)]; t.elbow = [-2.15, -2.15]
        case .whistle:
            t.shoulder[1] = F3(-1.25, 0, 0.3); t.elbow[1] = -2.2; t.shoulder[0] = F3(-1.5, 0, 0.35); t.elbow[0] = -0.08
        case .card(let time, _):
            if time < 0.85 { t.shoulder[1] = F3(-0.75, 0, 0.42); t.elbow[1] = -2.0 }     // Griff zur Brusttasche
            else { t.shoulder[1] = F3(-2.95, 0, -0.1); t.elbow[1] = -0.06; t.torso.x = -0.06 }
            t.shoulder[0] = F3(-0.1, 0, 0.14); t.elbow[0] = -0.3; arms = 13; gaze = SIMD2(0, 0.02)
        case .focused:                                      // Schütze: tief durchatmen, Blick wandert zwischen Ball und Tor
            t.torso.x = 0.1 + sin(breath * 2.2) * 0.05; t.pelvis.y += sin(breath * 2.2) * 0.012
            t.shoulder = [F3(0.2, 0, 0.55), F3(0.2, 0, -0.55)]; t.elbow = [-1.5, -1.5]; gaze.y = sin(breath * 1.1) > 0.2 ? 0.08 : 0.5
        case .onLine:                                       // Torwart hüpft und macht sich breit
            let j = max(0, sin(breath * 7)), w = sin(breath * 3.5)
            t.pelvis.y += j * 0.1 - 0.05; t.pelvis.x = w * 0.06
            for i in 0..<2 { t.plant(i, F3((i == 0 ? 1 : -1) * 0.26, ground + j * 0.08, 0), pitch: 0.15) }
            t.shoulder = [F3(-0.25, 0, 1.45 + w * 0.3), F3(-0.25, 0, -1.45 + w * 0.3)]; t.elbow = [-0.25, -0.25]; t.torso.x = 0.22; rate = 22
        case .clap: clap(&t)
        case .joy:
            if speed < 1.2 {                              // zur Umarmung
                t.shoulder = [F3(-1.35, 0, 0.35), F3(-1.25, 0, -0.35)]; t.elbow = [-0.75, -0.85]; t.torso.x = 0.2; t.pelvis.y += abs(sin(breath * 4 + Float(style))) * 0.05
            } else { t.shoulder = [F3(-2.6, 0, 0.35), F3(-2.5, 0, -0.4)]; t.elbow = [-0.35, -0.3] }
        case .sad:
            if speed < 1.5 {
                gaze.y = max(gaze.y, 0.55); t.torso.x = 0.16
                if style == 0 { t.shoulder = [F3(0.25, 0, 0.62), F3(0.25, 0, -0.62)]; t.elbow = [-1.65, -1.65] }          // Hände in die Hüften
                if style == 1 { t.shoulder = [F3(-2.55, 0, 0.55), F3(-2.55, 0, -0.55)]; t.elbow = [-2.1, -2.1] }          // Hände an den Kopf
            }
        }

        if !flipped, now.tilt.x > .pi { now.tilt.x -= 2 * .pi }        // nach dem Salto nicht zurückdrehen
        if started { now.approach(t, min(1, dt * rate), arms: min(1, dt * arms)) } else { now = t; started = true }
        let X = F3(1, 0, 0), Y = F3(0, 1, 0), Z = F3(0, 0, 1)
        func rot(_ e: F3) -> simd_quatf { simd_quatf(angle: e.y, axis: Y) * simd_quatf(angle: e.z, axis: Z) * simd_quatf(angle: e.x, axis: X) }
        body.simdPosition = now.pelvis; body.simdOrientation = rot(now.tilt)
        for i in 0..<2 {
            hips[i].simdOrientation = simd_quatf(angle: now.hip[i].y, axis: Z) * simd_quatf(angle: now.hip[i].x, axis: X)
            knees[i].simdOrientation = simd_quatf(angle: now.knee[i], axis: X); ankles[i].simdOrientation = simd_quatf(angle: now.ankle[i], axis: X)
            shoulders[i].simdOrientation = rot(now.shoulder[i]); elbows[i].simdOrientation = simd_quatf(angle: now.elbow[i], axis: X)
        }
        torso.simdOrientation = rot(now.torso)
        // Kopf gleicht die Körperneigung aus und schaut zum Ball
        let level = p.pose == .none || p.pose == .tackle ? now.torso.x + now.tilt.x : 0
        head.simdOrientation = simd_quatf(angle: gaze.x - now.torso.y + shake, axis: Y) * simd_quatf(angle: gaze.y * 0.8 - level, axis: X)
        if case .card(let time, let c) = x.mood, time > 0.75 {
            cardNode.isHidden = false
            // Gelb-Rot: erst Gelb, dann Rot
            cardFace.diffuse.contents = c == .yellow || (c == .second && time < 2.1) ? NSColor(srgbRed: 1, green: 0.85, blue: 0, alpha: 1) : NSColor(srgbRed: 0.95, green: 0.03, blue: 0.05, alpha: 1)
        } else { cardNode.isHidden = true }
    }

    private func clap(_ t: inout Skeleton) {
        let k = abs(sin(breath * 8)) * 0.2
        t.shoulder = [F3(-1.15, 0, -0.18 + k), F3(-1.15, 0, 0.18 - k)]; t.elbow = [-1.0, -1.0]
    }

    /// Kleine Gesten, wenn gerade nichts zu tun ist: Hände in die Hüften, zeigen, klatschen, verschnaufen, Stutzen richten.
    private func idle(_ t: inout Skeleton, _ p: Player, _ x: Context, _ low: Float, _ dt: Float) {
        nextGesture -= dt
        if nextGesture < 0, low < 0.45 || x.calm {
            gesture = p.stamina < 0.5 && Bool.random() ? 4 : Int.random(in: 1...5); gestureTime = .random(in: 1.4...3)
            nextGesture = gestureTime + .random(in: 2...9)
        }
        gestureTime -= dt
        guard gestureTime > 0, low < 0.45 || x.calm else { return }
        switch gesture {
        case 1: t.shoulder = [F3(0.25, 0, 0.62), F3(0.25, 0, -0.62)]; t.elbow = [-1.65, -1.65]
        case 2: t.shoulder[1] = F3(-1.5, 0, -0.35 + sin(breath * 4) * 0.12); t.elbow[1] = -0.12; t.torso.y = 0.12
        case 3: clap(&t)
        case 4:                                             // Hände auf die Knie
            t.pelvis.y = 0.86; t.pelvis.z = -0.12; t.tilt.x = 0.25; t.torso.x = 0.62 + sin(breath * 3.4) * 0.05
            for i in 0..<2 { t.plant(i, F3(i == 0 ? 0.17 : -0.17, 0.055, 0), pitch: 0); t.shoulder[i] = F3(-1.0, 0, i == 0 ? 0.12 : -0.12); t.elbow[i] = -0.18 }
        default:                                            // Stutzen hochziehen
            t.pelvis.y = 0.8; t.pelvis.z = -0.14; t.tilt.x = 0.35; t.torso.x = 0.85
            t.plant(0, F3(0.12, 0.055, 0.14), pitch: 0); t.plant(1, F3(-0.12, 0.055, -0.1), pitch: 0)
            t.shoulder = [F3(-1.25, 0, -0.05), F3(-1.25, 0, 0.25)]; t.elbow = [-0.15, -0.2]
        }
    }

    /// Wer grätscht oder hechtet, bekommt eine schmutzige Hose.
    private func soil(_ p: Player, _ x: Context, _ dt: Float) {
        if p.pose == .slide || p.pose == .dive { dirt = min(1, dirt + dt * 0.45) }
        guard dirt - shownDirt > 0.12 else { return }
        shownDirt = dirt
        let k = Double(dirt)
        for m in cloth { m.multiply.contents = NSColor(srgbRed: 1 - 0.38 * k, green: 1 - 0.42 * k, blue: 1 - 0.68 * k, alpha: 1) }
    }

    var isHidden: Bool { get { root.isHidden } set { root.isHidden = newValue; shadow.isHidden = newValue } }

    /// Schatten getrennt einhängen: Er dreht sich nicht mit der Figur.
    func add(to n: SCNNode) { n.addChildNode(root); n.addChildNode(shadow) }
}
