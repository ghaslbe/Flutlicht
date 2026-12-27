import SceneKit
import MatchCore

/// Gelenkfigur aus gelofteten Körperteilen, komplett per Code animiert. Modell blickt nach +z.
final class PlayerRig {
    let root = SCNNode()
    private let body = SCNNode(), torso = SCNNode(), head = SCNNode()
    private var hips: [SCNNode] = [], knees: [SCNNode] = [], shoulders: [SCNNode] = [], elbows: [SCNNode] = []
    private var phase = Float.random(in: 0...6), smooth: Float = 0
    private var angles = [Float](repeating: 0, count: 11)

    init(_ p: Player, team: TeamInfo, seed: Int) {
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
        root.addChildNode(body); body.simdPosition = F3(0, 0.95, 0)
        part([(-0.12, 0.15, 0.118, -0.004), (-0.05, 0.178, 0.135, -0.014), (0.02, 0.17, 0.122, -0.006), (0.06, 0.162, 0.112, 0), (0.1, 0.155, 0.105, 0)], shorts, body)
        body.addChildNode(torso)
        // Trikot hängt locker über den Hosenbund
        part([(-0.03, 0.186, 0.134, 0), (0.03, 0.18, 0.126, 0), (0.14, 0.163, 0.113, 0.002), (0.24, 0.178, 0.12, 0.008), (0.34, 0.2, 0.13, 0.012), (0.42, 0.214, 0.128, 0.004), (0.475, 0.2, 0.112, -0.006), (0.515, 0.15, 0.09, -0.01), (0.55, 0.078, 0.07, -0.008)], shirtFront, torso, segments: 28)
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
            part([(0.04, 0.095, 0.115, 0), (-0.1, 0.108, 0.124, 0), (-0.22, 0.114, 0.128, 0.002), (-0.29, 0.117, 0.13, 0.004)], shorts, hip)
            part([(-0.283, 0.119, 0.132, 0.004), (-0.305, 0.119, 0.132, 0.004)], trimM, hip)
            part([(0.0, 0.012, 0.03, 0), (-0.28, 0.012, 0.032, 0)], trimM, hip, at: F3(0.107 * s, 0, 0.002), segments: 8)
            let knee = SCNNode(); knee.simdPosition = F3(0, -0.43, 0); hip.addChildNode(knee); knees.append(knee)
            part([(0.03, 0.05, 0.056, 0), (0, 0.052, 0.06, 0.006), (-0.05, 0.05, 0.056, 0.002), (-0.09, 0.05, 0.058, -0.004)], skin, knee)
            part([(-0.075, 0.056, 0.063, -0.005), (-0.15, 0.059, 0.071, -0.016), (-0.22, 0.054, 0.063, -0.014), (-0.32, 0.041, 0.047, -0.005), (-0.42, 0.036, 0.042, 0)], socks, knee)
            for y in [Float(-0.078), -0.108] { part([(y, 0.0595, 0.067, -0.007), (y - 0.016, 0.0605, 0.069, -0.009)], trimM, knee) }
            let foot = part([(-0.09, 0.034, 0.03, 0), (-0.05, 0.041, 0.04, 0), (0, 0.044, 0.043, 0), (0.06, 0.049, 0.036, 0.002), (0.12, 0.046, 0.029, 0.006), (0.17, 0.028, 0.018, 0.01)], boots, knee, at: F3(0, -0.43, 0.02))
            foot.eulerAngles.x = .pi / 2
            let so = part([(-0.09, 0.036, 0.007, 0), (0.06, 0.05, 0.007, 0), (0.13, 0.046, 0.007, 0), (0.172, 0.026, 0.006, 0)], sole, knee, at: F3(0, -0.468, 0.02), segments: 12)
            so.eulerAngles.x = .pi / 2
            let sh = SCNNode(); sh.simdPosition = F3(0.205 * s, 0.46, 0); torso.addChildNode(sh); shoulders.append(sh)
            let sleeve = p.isKeeper ? shirt : skin
            part([(0.04, 0.04, 0.046, 0), (0.015, 0.064, 0.066, 0), (-0.06, 0.066, 0.068, 0), (-0.14, 0.066, 0.069, 0), (-0.2, 0.07, 0.072, 0)], shirt, sh)
            part([(-0.192, 0.0715, 0.0735, 0), (-0.212, 0.0715, 0.0735, 0)], trimM, sh)
            if p.slot == 6, s > 0 { part([(-0.1, 0.0695, 0.0715, 0), (-0.15, 0.071, 0.073, 0)], material(NSColor(srgbRed: 1, green: 0.85, blue: 0.1, alpha: 1)), sh) }   // Kapitänsbinde
            part([(-0.1, 0.044, 0.046, 0), (-0.2, 0.044, 0.047, 0.002), (-0.29, 0.035, 0.037, 0)], sleeve, sh)
            let el = SCNNode(); el.simdPosition = F3(0, -0.28, 0); sh.addChildNode(el); elbows.append(el)
            part([(0.02, 0.035, 0.037, 0), (-0.06, 0.039, 0.041, 0), (-0.15, 0.033, 0.034, 0), (-0.23, 0.024, 0.026, 0)], sleeve, el)
            let k: Float = p.isKeeper ? 1.45 : 1, hand = p.isKeeper ? glove : skin
            part([(-0.22, 0.022 * k, 0.026 * k, 0), (-0.26, 0.017 * k, 0.04 * k, 0), (-0.3, 0.016 * k, 0.041 * k, 0.002), (-0.345, 0.01 * k, 0.03 * k, 0.004)], hand, el, segments: 12)
            part([(-0.24, 0.011 * k, 0.012 * k, 0.034 * k), (-0.295, 0.009 * k, 0.01 * k, 0.052 * k)], hand, el, segments: 8)   // Daumen
        }
        root.simdScale = F3(1, 1, 1) * (1.05 + Float(look.size) * 0.012)
    }

    /// Aussehen einer Figur, aus einem Startwert abgeleitet und damit je Spieler immer gleich.
    private struct Look {
        let skin: V3, hair: V3, boots: V3, style: Int, beard: Double, size: Int
        init(seed: Int) {
            var s = UInt64(truncatingIfNeeded: seed) &* 0x9E3779B97F4A7C15
            func next(_ n: Int) -> Int { s = (s ^ (s >> 29)) &* 0xBF58476D1CE4E5B9; s ^= s >> 32; return Int(s % UInt64(n)) }
            let tone = next(6)
            skin = [V3(0.9, 0.7, 0.58), V3(0.86, 0.64, 0.51), V3(0.78, 0.55, 0.41), V3(0.6, 0.4, 0.28), V3(0.42, 0.27, 0.18), V3(0.29, 0.185, 0.13)][tone]
            hair = tone > 2 ? V3(0.035, 0.028, 0.025) : [V3(0.05, 0.035, 0.03), V3(0.18, 0.1, 0.055), V3(0.55, 0.39, 0.18), V3(0.32, 0.13, 0.05), V3(0.09, 0.06, 0.04)][next(5)]
            style = [0, 0, 1, 1, tone > 2 ? 2 : 0, 3, 4, 5][next(8)]
            beard = [0, 0, 0.25, 0.55, 0.85][next(5)]
            boots = [V3(0.95, 0.15, 0.3), V3(0.95, 0.95, 0.95), V3(0.06, 0.06, 0.07), V3(0.65, 0.95, 0.1), V3(0.1, 0.6, 0.95), V3(1, 0.5, 0.05)][next(6)]
            size = next(8)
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
            text("\(p.number)", 0.25, 0.47, 330, maxWidth: 330); text(p.name.uppercased(), 0.25, 0.71, 92, maxWidth: 300)
            text(t.sponsor, 0.75, 0.52, 70, maxWidth: 270); text("\(p.number)", 0.69, 0.68, 80, maxWidth: 100)
            // Wappen
            let q = CGRect(x: 0.795 * n, y: 0.645 * n, width: 52, height: 62)
            c.setFillColor(edge.cgColor); c.fillEllipse(in: q.insetBy(dx: -5, dy: -5)); c.setFillColor(color(t.accent).cgColor); c.fillEllipse(in: q)
            c.setFillColor(color(t.shirt).cgColor); c.fillEllipse(in: q.insetBy(dx: 13, dy: 16))
        }
    }

    /// - carry: 0 frei, 1 Ball in den Händen vor der Brust, 2 Einwurf über Kopf
    func update(_ p: Player, lead: Double, dt: Float, carry: Int, cheer: Bool) {
        let q = p.pos + p.vel * lead
        let speed = Float(len(p.vel)), run = min(1, speed / 7.5)
        phase += dt * (speed < 0.4 ? 1.2 : 4.4 + speed * 1.28)
        let s = sin(phase), c = cos(phase), idle = speed < 0.4
        root.simdPosition = F3(Float(q.x), 0, Float(q.y))
        let yaw = atan2(Float(p.facing.x), Float(p.facing.y))
        root.simdOrientation = simd_quatf(angle: yaw, axis: F3(0, 1, 0))

        // Zielwinkel: Hüften, Knie, Schultern, Ellbogen, Torso, Körper x, Körper z
        var a = [Float](repeating: 0, count: 11)
        var y: Float = 0.95
        let A = idle ? 0 : 0.28 + 0.62 * run
        a[0] = -s * A - 0.1 * run; a[1] = s * A - 0.1 * run
        a[2] = 0.12 + (idle ? 0 : (0.25 + 1.35 * run) * max(0, c)); a[3] = 0.12 + (idle ? 0 : (0.25 + 1.35 * run) * max(0, -c))
        a[4] = s * A * 0.85; a[5] = -s * A * 0.85
        a[6] = -0.25 - 1.15 * run; a[7] = a[6]
        a[8] = 0.05 + 0.2 * run
        y += idle ? sin(phase) * 0.004 - 0.005 : abs(c) * 0.045 * run - 0.03 * run
        var spread: Float = 0.12, rate: Float = 26
        if p.isKeeper && idle { a[0] = -0.45; a[1] = -0.45; a[2] = 0.8; a[3] = 0.8; a[8] = 0.35; a[6] = -0.9; a[7] = -0.9; y = 0.88; spread = 0.45 }
        if p.kickTime < 0.32, p.pose == .none {
            let k = Float(p.kickTime / 0.32)
            a[1] = 0.7 - 1.9 * sin(min(1, k * 1.6) * .pi / 2); a[3] = max(0, 1.1 * (1 - k * 2.4)); a[4] = -0.7; a[5] = 0.6; a[8] = -0.05; spread = 0.5; rate = 45
        }
        if carry == 1 { a[4] = -0.75; a[5] = -0.75; a[6] = -1.1; a[7] = -1.1; spread = -0.1 }
        if carry == 2 { a[4] = -2.7; a[5] = -2.7; a[6] = -0.7; a[7] = -0.7; a[8] = -0.12; spread = 0 }
        switch p.pose {
        case .slide:
            let up = p.poseTime > 0.75
            a = up ? [-0.6, -0.9, 1.2, 1.2, 0.3, 0.3, -0.6, -0.6, 0.4, 0, 0] : [-0.35, -0.1, 0.05, 1.3, 0.7, 0.9, -0.2, -0.2, 0.35, -1.15, 0]
            y = up ? 0.7 : 0.24; spread = 0.5; rate = 16
        case .tackle: a[1] = -0.95; a[3] = 0.15; a[2] = 0.5; a[8] = 0.05; spread = 0.6; y -= 0.06
        case .stunned: a = [-0.5, 0.35, 0.9, 1.0, -0.7, -0.5, -0.5, -0.5, 0.55, 0.2, 0.1]; y = 0.8; spread = 0.7; rate = 14
        case .dive:
            let side: Float = p.diveDir.y * p.facing.x * -1 > 0 ? 1 : -1   // lokale +x-Achse zeigt nach (fz, -fx)
            let k = Float(min(1, p.poseTime / 0.3)), t = Float(p.poseTime)
            a = [-0.2, 0.1, 0.35, 0.5, -2.8, -2.8, -0.1, -0.1, 0, 0, -1.35 * side * k]
            let h = Float(p.diveHeight)
            y = max(0.2, 0.95 + (min(h, 1.7) - 0.95) * k - max(0, t - 0.32) * 4.5); spread = 0.05; rate = 22
        case .none: break
        }
        if cheer { a[4] = -2.7 + s * 0.2; a[5] = -2.7 - s * 0.2; a[6] = -0.25; a[7] = -0.25; spread = 0.45; y += idle ? abs(sin(phase * 3)) * 0.22 : 0 }

        let m = min(1, dt * rate)
        for i in 0..<11 { angles[i] += (a[i] - angles[i]) * m }
        smooth = smooth == 0 ? y : smooth + (y - smooth) * m
        body.simdPosition.y = smooth
        for i in 0..<2 {
            let side: Float = i == 0 ? 1 : -1
            hips[i].simdEulerAngles.x = angles[i]; knees[i].simdEulerAngles.x = angles[2 + i]
            shoulders[i].simdEulerAngles = F3(angles[4 + i], 0, side * spread); elbows[i].simdEulerAngles.x = angles[6 + i]
        }
        torso.simdEulerAngles = F3(angles[8], idle ? 0 : s * 0.13 * run, 0)
        head.simdEulerAngles.x = -angles[8] * 0.7
        body.simdEulerAngles = F3(angles[9], 0, angles[10])
    }
}
