import SceneKit
import MatchCore

/// Baut Platz, Tore, Tribünen, Zuschauer, Banden und Licht. Alles prozedural, keine fremden Assets.
final class Stadium {
    let node = SCNNode()
    private let crowd = SCNMaterial()

    init(home: TeamInfo, away: TeamInfo) {
        pitch(); goals(); stands(home, away); dressing(home, away); litter(home); boards(); lights()
    }

    func excite(_ v: Float) { crowd.setValue(NSNumber(value: v), forKey: "excite") }

    /// Einmal gezeichnet und für alle Partien wiederverwendet.
    private static let pitchImage: CGImage = {
        let w = 120.0, h = 82.0, s = 4096.0 / w
        return paint(4096, Int(h * s)) { c in
            c.scaleBy(x: s, y: s); c.translateBy(x: w / 2, y: h / 2)
            for i in 0..<24 {
                let light = i % 2 == 0
                c.setFillColor(CGColor(srgbRed: light ? 0.20 : 0.145, green: light ? 0.43 : 0.345, blue: light ? 0.115 : 0.09, alpha: 1))
                c.fill(CGRect(x: -63 + Double(i) * 5.25, y: -h / 2, width: 5.3, height: h))
            }
            var g = SystemRandomNumberGenerator()
            for _ in 0..<170_000 {
                let dark = Bool.random(using: &g)
                c.setFillColor(CGColor(gray: dark ? 0 : 1, alpha: Double.random(in: 0.02...0.07)))
                c.fill(CGRect(x: .random(in: -w / 2...w / 2), y: .random(in: -h / 2...h / 2), width: 0.05, height: .random(in: 0.08...0.35)))
            }
            // Abgespielte Stellen vor den Toren und am Mittelkreis
            for (x, rx, ry, n) in [(-50.5, 2.6, 5.0, 900), (50.5, 2.6, 5.0, 900), (0.0, 5.0, 5.0, 350)] {
                for _ in 0..<n {
                    let a = Double.random(in: 0...(2 * .pi)), r = Double.random(in: 0...1)
                    c.setFillColor(CGColor(srgbRed: 0.42, green: 0.36, blue: 0.17, alpha: 0.10 * (1.2 - r)))
                    c.fillEllipse(in: CGRect(x: x + cos(a) * r * rx, y: sin(a) * r * ry, width: .random(in: 0.2...0.9), height: .random(in: 0.2...0.7)))
                }
            }
            c.setStrokeColor(CGColor(gray: 0.95, alpha: 0.92)); c.setFillColor(CGColor(gray: 0.95, alpha: 0.92)); c.setLineWidth(0.13)
            c.stroke(CGRect(x: -52.5, y: -34, width: 105, height: 68))
            c.move(to: .init(x: 0, y: -34)); c.addLine(to: .init(x: 0, y: 34)); c.strokePath()
            c.strokeEllipse(in: CGRect(x: -9.15, y: -9.15, width: 18.3, height: 18.3))
            c.fillEllipse(in: CGRect(x: -0.2, y: -0.2, width: 0.4, height: 0.4))
            for d in [-1.0, 1.0] {
                let x = d * 52.5
                c.stroke(CGRect(x: d > 0 ? x - 16.5 : x, y: -20.16, width: 16.5, height: 40.32))
                c.stroke(CGRect(x: d > 0 ? x - 5.5 : x, y: -9.16, width: 5.5, height: 18.32))
                c.fillEllipse(in: CGRect(x: x - d * 11 - 0.15, y: -0.15, width: 0.3, height: 0.3))
                let a = acos(5.5 / 9.15), m = d > 0 ? Double.pi : 0
                c.addArc(center: .init(x: x - d * 11, y: 0), radius: 9.15, startAngle: m - a, endAngle: m + a, clockwise: false); c.strokePath()
                for z in [-1.0, 1.0] {
                    let from = d > 0 ? (z > 0 ? Double.pi : .pi / 2) : (z > 0 ? -.pi / 2 : 0)
                    c.addArc(center: .init(x: x, y: z * 34), radius: 1, startAngle: from, endAngle: from + .pi / 2, clockwise: false); c.strokePath()
                }
            }
        }
    }()

    private func pitch() {
        let w = 120.0, h = 82.0
        let g = SCNPlane(width: w, height: h), m = material(Self.pitchImage, rough: 0.95)
        // Halmstruktur aus der Nähe; blendet mit der Entfernung aus, damit nichts flimmert.
        m.shaderModifiers = [.surface: """
        float2 q = _surface.diffuseTexcoord * float2(120.0, 82.0) * float2(38.0, 15.0);
        // Zwei weich interpolierte Rauschlagen statt harter Kacheln
        float h = 0.0;
        for (int i = 0; i < 2; i++) {
            float2 c = floor(q), f = smoothstep(0.0, 1.0, fract(q));
            float4 r = fract(sin(float4(dot(c, float2(12.9898, 78.233)), dot(c + float2(1, 0), float2(12.9898, 78.233)),
                                        dot(c + float2(0, 1), float2(12.9898, 78.233)), dot(c + float2(1, 1), float2(12.9898, 78.233)))) * 43758.5453);
            h += 0.5 * mix(mix(r.x, r.y, f.x), mix(r.z, r.w, f.x), f.y);
            q = q * 2.3 + 17.0;
        }
        float near = 1.0 - smoothstep(12.0, 42.0, length(_surface.position));
        _surface.diffuse.rgb *= 1.0 + (h - 0.5) * 0.45 * near;
        """]
        m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 16
        g.materials = [m]
        let n = SCNNode(geometry: g); n.eulerAngles.x = -.pi / 2; node.addChildNode(n)
        let around = SCNPlane(width: 260, height: 220); around.materials = [material(NSColor(white: 0.06, alpha: 1), rough: 0.9)]
        let a = SCNNode(geometry: around); a.eulerAngles.x = -.pi / 2; a.position.y = -0.03; node.addChildNode(a)
        // Eckfahnen
        for x in [-52.5, 52.5] { for z in [-34.0, 34.0] {
            let pole = SCNCylinder(radius: 0.025, height: 1.5); pole.materials = [material(NSColor.white)]
            let p = SCNNode(geometry: pole); p.position = SCNVector3(x, 0.75, z)
            let flag = SCNPlane(width: 0.45, height: 0.32); flag.materials = [material(NSColor(srgbRed: 0.95, green: 0.7, blue: 0.05, alpha: 1))]; flag.materials[0].isDoubleSided = true
            let f = SCNNode(geometry: flag); f.position = SCNVector3(0.23, 0.58, 0); p.addChildNode(f); node.addChildNode(p)
        } }
    }

    /// Konfetti und Papierschnipsel, wie nach einer Choreografie
    private func litter(_ home: TeamInfo) {
        var m = Mesh()
        for i in 0..<520 {
            let edge = i % 3 != 0, x = Float.random(in: -56...56), z = edge ? Float.random(in: 22...37) * (Bool.random() ? 1 : -1) : Float.random(in: -34...34)
            let a = Float.random(in: 0...3.1), u = F3(cos(a), 0.05, sin(a)) * Float.random(in: 0.03...0.07), v = F3(-sin(a), 0.1, cos(a)) * 0.03, p = F3(x, 0.02, z)
            m.quad(p - u + v, p + u + v, p + u - v, p - u - v, color: [F3(0.9, 0.9, 0.9), F3(home.shirt), F3(home.accent)][i % 3])
        }
        let k = material(NSColor.white); k.isDoubleSided = true
        let n = SCNNode(geometry: m.geometry(k)); n.castsShadow = false; node.addChildNode(n)
    }

    private func goals() {
        let white = material(NSColor(white: 0.96, alpha: 1), rough: 0.35)
        let net = SCNMaterial()
        net.lightingModel = .constant; net.isDoubleSided = true; net.writesToDepthBuffer = false
        net.diffuse.contents = paint(64, 64) { c in c.setStrokeColor(CGColor(gray: 1, alpha: 0.75)); c.setLineWidth(5); c.stroke(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        net.diffuse.wrapS = .repeat; net.diffuse.wrapT = .repeat; net.diffuse.mipFilter = .linear; net.diffuse.maxAnisotropy = 8
        func bar(_ a: F3, _ b: F3, _ r: CGFloat) {
            let g = SCNCylinder(radius: r, height: CGFloat(simd_length(b - a))); g.materials = [white]
            let n = SCNNode(geometry: g); n.simdPosition = (a + b) / 2
            n.simdOrientation = simd_quatf(from: F3(0, 1, 0), to: simd_normalize(b - a)); node.addChildNode(n)
        }
        for d in [Float(-1), 1] {
            let x = d * 52.56, b = d * 54.6, t = d * 53.7, w = Float(3.72), h = Float(2.5)
            bar(F3(x, 0, -w), F3(x, h, -w), 0.06); bar(F3(x, 0, w), F3(x, h, w), 0.06); bar(F3(x, h, -w), F3(x, h, w), 0.06)
            for z in [-w, w] { bar(F3(x, h, z), F3(t, h, z), 0.025); bar(F3(t, h, z), F3(b, 0, z), 0.025) }
            bar(F3(b, 0.02, -w), F3(b, 0.02, w), 0.025)
            var m = Mesh()
            func uv(_ u: CGFloat, _ v: CGFloat) -> [CGPoint] { [.init(x: 0, y: v), .init(x: u, y: v), .init(x: u, y: 0), .init(x: 0, y: 0)] }
            m.quad(F3(b, 0, -w), F3(b, 0, w), F3(t, h, w), F3(t, h, -w), uv: uv(50, 18))
            m.quad(F3(x, h, -w), F3(x, h, w), F3(t, h, w), F3(t, h, -w), uv: uv(50, 8))
            for z in [-w, w] { m.quad(F3(x, 0, z), F3(b, 0, z), F3(t, h, z), F3(x, h, z), uv: uv(13, 17)) }
            let n = SCNNode(geometry: m.geometry(net)); n.castsShadow = false; n.renderingOrder = 5; node.addChildNode(n)
        }
    }

    private func stands(_ home: TeamInfo, _ away: TeamInfo) {
        var con = Mesh(), fans = Mesh()
        let gray = F3(0.11, 0.12, 0.14), rows = 26
        /// Tribüne entlang einer Geraden: `o` Mitte der Vorderkante, `u` Längsrichtung, `n` nach außen.
        func stand(_ o: F3, _ u: F3, _ n: F3, half: Float, rows: Int, share: Float) {
            for r in 0..<rows {
                let gap: Float = r >= 13 ? 3.2 : 0                      // Oberrang
                let y = 1.3 + Float(r) * 0.52 + gap, k = Float(r) * 0.85
                let a = o + n * k, b = o + n * (k + 0.85), up = F3(0, 1, 0)
                let l = u * half, base = r == 13 ? y - 3.7 : r == 0 ? 0 : y - 0.52
                con.quad(a - l + up * base, a + l + up * base, a + l + up * y, a - l + up * y, color: r == 13 ? F3(0.03, 0.05, 0.09) : gray)
                con.quad(a - l + up * y, a + l + up * y, b + l + up * y, b - l + up * y, color: gray * 0.8)
                var s = -half + 0.4
                while s < half - 0.3 {
                    defer { s += 0.62 }
                    let aisle = abs(s.truncatingRemainder(dividingBy: 14)) < 0.7
                    let p = o + u * s + n * (k + 0.5) + up * y
                    if aisle { continue }
                    let club = (s / half + 1) / 2 > share ? away : home
                    if Float.random(in: 0...1) > 0.93 {   // freier Sitz
                        let sc = F3(club.shirt) * 0.55 + 0.05, w = u * 0.21
                        con.quad(p - w + up * 0.4, p + w + up * 0.4, p + w + up * 0.8 + n * 0.08, p - w + up * 0.8 + n * 0.08, color: sc)
                        con.quad(p - w + up * 0.4 - n * 0.35, p + w + up * 0.4 - n * 0.35, p + w + up * 0.4, p - w + up * 0.4, color: sc * 0.8)
                        continue
                    }
                    fan(&fans, p + u * Float.random(in: -0.08...0.08), u, n, club)
                }
            }
            // Geländer vor Unter- und Oberrang
            for r in rows > 13 ? [0, 13] : [0] {
                let y = 1.3 + Float(r) * 0.52 + (r == 13 ? 3.2 : 0), a = o + n * (Float(r) * 0.85 - 0.05), l = u * half, up = F3(0, 1, 0)
                for h in [Float(0.5), 0.95] { con.quad(a - l + up * (y + h), a + l + up * (y + h), a + l + up * (y + h + 0.05), a - l + up * (y + h + 0.05), color: F3(0.55, 0.58, 0.62)) }
            }
            // Dach
            let k = Float(rows) * 0.85, y = 1.3 + Float(rows) * 0.52 + (rows > 13 ? 3.2 : 0)
            guard rows > 13 else { return }
            let l = u * half, up = F3(0, 1, 0), back = o + n * (k + 1)
            con.quad(back - l, back + l, back + l + up * (y + 8), back - l + up * (y + 8), color: F3(0.05, 0.06, 0.08))
            con.quad(back - l + up * (y + 8), back + l + up * (y + 8), o + l + n * 5 + up * (y + 10), o - l + n * 5 + up * (y + 10), color: F3(0.09, 0.1, 0.13))
        }
        stand(F3(0, 0, -41), F3(1, 0, 0), F3(0, 0, -1), half: 60, rows: rows, share: 0.8)
        stand(F3(-61, 0, 0), F3(0, 0, -1), F3(-1, 0, 0), half: 40, rows: rows, share: 1.1)
        stand(F3(61, 0, 0), F3(0, 0, 1), F3(1, 0, 0), half: 40, rows: rows, share: 0.35)
        stand(F3(0, 0, 42), F3(-1, 0, 0), F3(0, 0, 1), half: 60, rows: 9, share: 1.1)   // Kameraseite: flach

        let cm = material(NSColor.white, rough: 0.9); cm.isDoubleSided = true
        node.addChildNode(SCNNode(geometry: con.geometry(cm)))
        crowd.lightingModel = .lambert; crowd.isDoubleSided = true
        crowd.shaderModifiers = [.geometry: """
        #pragma arguments
        float excite;
        #pragma body
        float s = _geometry.texcoords[0].x;
        float wave = abs(sin(scn_frame.time * (5.0 + s * 3.0) + s * 60.0));
        float on = step(s, 0.12 + excite * 1.1);
        float hands = _geometry.texcoords[0].y;
        _geometry.position.y += wave * excite * on * 0.3 + sin(scn_frame.time * 1.5 + s * 90.0) * 0.015;
        // Jubel: Arme hoch. Sonst klatscht ein Teil gelegentlich.
        _geometry.position.y += hands * (on * smoothstep(0.08, 0.5, excite) * (0.75 + 0.12 * wave) + step(0.8, s) * 0.12 * wave);
        """]
        excite(0.1)
        let f = SCNNode(geometry: fans.geometry(crowd)); f.castsShadow = false; node.addChildNode(f)
    }

    /// Ein Zuschauer aus einfachen Körpern. Texturkoordinate x = Zufallswert, y = Armgewicht (Hände 1), beides für den Shader.
    private func fan(_ m: inout Mesh, _ p: F3, _ u: F3, _ n: F3, _ club: TeamInfo) {
        func r(_ a: Float, _ b: Float) -> Float { .random(in: a...b) }
        let up = F3(0, 1, 0), f = -n, seed = CGFloat(r(0, 1)), z = r(0.88, 1.08), q = r(0, 1), shade = r(0.75, 1.05)
        let club1 = F3(club.shirt), club2 = F3(club.accent)
        let top: F3 = (q < 0.52 ? club1 : q < 0.62 ? club2 : [F3(0.1, 0.11, 0.14), F3(0.3, 0.31, 0.33), F3(0.32, 0.22, 0.15), F3(0.12, 0.17, 0.28), F3(0.55, 0.53, 0.5), F3(0.35, 0.08, 0.1), F3(0.16, 0.24, 0.17)].randomElement()!) * shade
        let skin = [F3(0.86, 0.66, 0.54), F3(0.78, 0.56, 0.43), F3(0.6, 0.4, 0.28), F3(0.36, 0.23, 0.16)].randomElement()! * shade
        let hair = [F3(0.05, 0.04, 0.035), F3(0.17, 0.1, 0.06), F3(0.5, 0.36, 0.18), F3(0.4, 0.4, 0.4), F3(0.28, 0.12, 0.05)].randomElement()!
        let still = [CGPoint](repeating: .init(x: seed, y: 0), count: 4), arm = [CGPoint(x: seed, y: 1), .init(x: seed, y: 1), .init(x: seed, y: 0), .init(x: seed, y: 0)]
        /// Schale aus drei Flächen (links, vorn, rechts), unten Breite a, oben Breite b
        func shell(_ y0: Float, _ y1: Float, _ a: Float, _ b: Float, _ d: Float, _ k: F3) {
            let lo = p + up * y0 * z, hi = p + up * y1 * z
            m.quad(lo - u * a * 0.6 + f * d, lo + u * a * 0.6 + f * d, hi + u * b * 0.6 + f * d, hi - u * b * 0.6 + f * d, color: k, uv: still)
            m.quad(lo - u * a - n * -0.04, lo - u * a * 0.6 + f * d, hi - u * b * 0.6 + f * d, hi - u * b - n * -0.04, color: k * 0.85, uv: still)
            m.quad(lo + u * a * 0.6 + f * d, lo + u * a + n * 0.04, hi + u * b + n * 0.04, hi + u * b * 0.6 + f * d, color: k * 0.85, uv: still)
        }
        shell(0, 0.5, 0.15, 0.17, 0.1, F3(0.07, 0.09, 0.15) * r(0.6, 1.8))
        shell(0.46, 0.86, 0.17, 0.22, 0.13, top); shell(0.86, 0.93, 0.22, 0.09, 0.1, top * 0.95)
        shell(0.93, 1.13, 0.075, 0.085, 0.1, skin); 
        let cap = r(0, 1) < 0.22, hk = cap ? club1 : hair
        shell(1.1, 1.2, 0.09, 0.075, 0.105, hk)
        let t = p + up * 1.2 * z
        m.quad(t - u * 0.07 + f * (cap ? 0.18 : 0.1), t + u * 0.07 + f * (cap ? 0.18 : 0.1), t + u * 0.07 + n * 0.08, t - u * 0.07 + n * 0.08, color: hk * 1.1, uv: still)
        if r(0, 1) < 0.42 {   // Schal: zwei Farben, ein Ende hängt vorn
            shell(0.87, 0.96, 0.125, 0.12, 0.135, club1 * 1.1)
            let a = p + up * 0.58 * z + f * 0.145 + u * 0.04
            for i in 0..<3 { let y = up * Float(i) * 0.1; m.quad(a + y, a + u * 0.08 + y, a + u * 0.08 + y + up * 0.1, a + y + up * 0.1, color: i % 2 == 0 ? club2 : club1, uv: still) }
        }
        for s in [Float(-1), 1] {
            let sh = p + up * 0.84 * z + u * 0.2 * s, h = p + up * 0.5 * z + u * 0.25 * s + f * 0.14, w = u * 0.045
            m.quad(h - w, h + w, sh + w, sh - w, color: top * 0.92, uv: arm)
            let one = [CGPoint](repeating: .init(x: seed, y: 1), count: 4)
            m.quad(h - w - up * 0.08 + f * 0.01, h + w - up * 0.08 + f * 0.01, h + w + up * 0.03 + f * 0.01, h - w + up * 0.03 + f * 0.01, color: skin, uv: one)
        }
    }

    /// Trainerbänke, Vereinsbanner, Schwenkfahnen und Ordner.
    private func dressing(_ home: TeamInfo, _ away: TeamInfo) {
        var solid = Mesh(), people = Mesh()
        for (t, x) in [(home, Float(-15)), (away, Float(15))] {
            let k = F3(t.shirt)
            solid.box(F3(x - 6, 0, 40.6), F3(x + 6, 1.9, 40.75), color: k * 0.5)
            for s in [Float(-6), 5.9] { solid.box(F3(x + s, 0, 39.2), F3(x + s + 0.1, 1.9, 40.7), color: k * 0.6) }
            solid.box(F3(x - 6, 1.9, 40.0), F3(x + 6, 1.98, 40.8), color: k)
            solid.box(F3(x - 5.8, 0, 39.9), F3(x + 5.8, 0.42, 40.5), color: F3(0.12, 0.12, 0.14))
            for i in 0..<8 { fan(&people, F3(x - 4.9 + Float(i) * 1.4, 0, 39.75), F3(-1, 0, 0), F3(0, 0, 1), t) }
            fan(&people, F3(x + (x < 0 ? 8 : -8), 0, 37.4), F3(-1, 0, 0), F3(0, 0, 1), t)   // Trainer
        }
        for x in stride(from: Float(-48), through: 48, by: 16) {   // Ordner in Warnweste vor der Gegentribüne
            let p = F3(x, 0, -39.4)
            solid.box(p + F3(-0.13, 0, -0.1), p + F3(0.13, 0.85, 0.1), color: F3(0.05, 0.06, 0.09)); solid.box(p + F3(-0.22, 0.8, -0.13), p + F3(0.22, 1.42, 0.13), color: F3(0.85, 0.95, 0.1))
            solid.box(p + F3(-0.09, 1.47, -0.1), p + F3(0.09, 1.72, 0.1), color: F3(0.7, 0.5, 0.4)); solid.box(p + F3(-0.1, 1.68, -0.11), p + F3(0.1, 1.77, 0.11), color: F3(0.08, 0.06, 0.05))
        }
        let sm = material(NSColor.white, rough: 0.6); sm.isDoubleSided = true
        node.addChildNode(SCNNode(geometry: solid.geometry(sm))); node.addChildNode(SCNNode(geometry: people.geometry(crowd)))

        func banner(_ s: String, _ t: TeamInfo, _ pos: F3, yaw: Float, width: CGFloat) {
            let g = SCNPlane(width: width, height: 1.9), m = SCNMaterial(); m.lightingModel = .lambert; m.isDoubleSided = true
            m.diffuse.contents = paint(1024, Int(1024 * 1.9 / width)) { c in
                let r = CGRect(x: 0, y: 0, width: 1024, height: 1024 * 1.9 / width)
                c.setFillColor(color(t.shirt).cgColor); c.fill(r); c.setStrokeColor(color(t.accent).cgColor); c.setLineWidth(14); c.stroke(r.insetBy(dx: 10, dy: 10))
                drawText(c, s, in: r, size: r.height * 0.5, color: t.shirt.sum() > 1.5 ? .black : .white)
            }
            m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 8; g.materials = [m]
            let n = SCNNode(geometry: g); n.simdPosition = pos; n.eulerAngles.y = CGFloat(yaw); n.castsShadow = false; node.addChildNode(n)
        }
        // an der Brüstung des Oberrangs
        for (i, s) in [home.name.uppercased(), "IMMER WEITER", "NORDKURVE", "GEMEINSAM LAUT"].enumerated() { banner(s, home, F3(-45 + Float(i) * 23, 9.4, -51.95), yaw: 0, width: 15) }
        banner(away.name.uppercased(), away, F3(45, 9.4, -51.95), yaw: 0, width: 15)
        for (i, s) in ["SEIT JEHER TREU", home.name.uppercased(), "90 MINUTEN"].enumerated() { banner(s, home, F3(-71.95, 9.4, 24 - Float(i) * 24), yaw: .pi / 2, width: 16) }
        for (i, s) in ["AUSWÄRTS DABEI", away.name.uppercased()].enumerated() { banner(s, away, F3(71.95, 9.4, -12 + Float(i) * 26), yaw: -.pi / 2, width: 16) }

        // Schwenkfahnen
        for i in 0..<26 {
            let side = i % 4, t = side == 1 ? away : home, row = Float.random(in: 2...11), k = row * 0.85
            let y = 1.3 + row * 0.52 + 2.6, a = Float.random(in: -30...30)
            let pos = side == 0 ? F3(-61 - k, y, a) : side == 1 ? F3(61 + k, y, a) : F3(a * 1.5 - 8, y, -41 - k)
            let g = SCNPlane(width: 2.3, height: 1.5); g.widthSegmentCount = 12
            let m = SCNMaterial(); m.lightingModel = .lambert; m.isDoubleSided = true
            m.diffuse.contents = paint(96, 64) { c in
                c.setFillColor(color(t.shirt).cgColor); c.fill(CGRect(x: 0, y: 0, width: 96, height: 64)); c.setFillColor(color(t.accent).cgColor)
                if i % 3 == 0 { c.fill(CGRect(x: 0, y: 22, width: 96, height: 20)) } else if i % 3 == 1 { c.fill(CGRect(x: 48, y: 0, width: 48, height: 64)) } else { c.fillEllipse(in: CGRect(x: 30, y: 14, width: 36, height: 36)) }
            }
            m.shaderModifiers = [.geometry: "float a = _geometry.texcoords[0].x; _geometry.position.z += sin(a * 6.0 - scn_frame.time * 6.0 + \(Float(i))) * 0.28 * a; _geometry.position.y += sin(a * 4.0 - scn_frame.time * 4.0) * 0.12 * a;"]
            g.materials = [m]
            let pivot = SCNNode(); pivot.simdPosition = pos; pivot.eulerAngles.y = side == 0 ? .pi / 2 : side == 1 ? -.pi / 2 : 0
            let f = SCNNode(geometry: g); f.position = SCNVector3(1.15, 0.6, 0); f.castsShadow = false
            let pole = SCNCylinder(radius: 0.03, height: 3.4); pole.materials = [material(NSColor(white: 0.8, alpha: 1))]
            let pn = SCNNode(geometry: pole); pn.position.y = -0.4; pn.castsShadow = false
            let swing = SCNNode(); swing.addChildNode(f); swing.addChildNode(pn); pivot.addChildNode(swing); node.addChildNode(pivot)
            let d = Double.random(in: 0.8...1.3), w = SCNAction.sequence([.rotateTo(x: 0, y: 0, z: 0.45, duration: d), .rotateTo(x: 0, y: 0, z: -0.45, duration: d)])
            w.timingMode = .easeInEaseOut; swing.runAction(.repeatForever(w))
        }
    }

    private func boards() {
        let ads: [(String, NSColor, NSColor)] = [
            ("NORDWIND ENERGIE", .init(srgbRed: 0, green: 0.55, blue: 0.5, alpha: 1), .white), ("KRUMM & SOHN", .init(srgbRed: 0.75, green: 0.08, blue: 0.1, alpha: 1), .white),
            ("FLUTLICHT", .init(srgbRed: 0.03, green: 0.05, blue: 0.12, alpha: 1), .init(srgbRed: 0.75, green: 1, blue: 0.3, alpha: 1)), ("BÄCKEREI MOHN", .init(srgbRed: 0.95, green: 0.72, blue: 0.1, alpha: 1), .black),
            ("PIXELPOST", .init(srgbRed: 0.3, green: 0.15, blue: 0.7, alpha: 1), .white), ("ALPENQUELL", .init(srgbRed: 0.1, green: 0.4, blue: 0.85, alpha: 1), .white)]
        let img = paint(4096, 96) { c in
            for (i, a) in ads.enumerated() {
                let r = CGRect(x: Double(i) * 4096 / 6, y: 0, width: 4096 / 6 + 1, height: 96)
                c.setFillColor(a.1.cgColor); c.fill(r); drawText(c, a.0, in: r, size: 58, color: a.2)
            }
        }
        let m = SCNMaterial(); m.lightingModel = .constant; m.isDoubleSided = true
        m.diffuse.contents = img; m.diffuse.intensity = 0.8; m.diffuse.wrapS = .repeat; m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 8
        m.shaderModifiers = [.geometry: "_geometry.texcoords[0].x += scn_frame.time * 0.012;"]
        var b = Mesh()
        func board(_ a: F3, _ c: F3) {
            let u = CGFloat(simd_length(c - a) / 39), up = F3(0, 0.95, 0)
            b.quad(a, c, c + up, a + up, uv: [.init(x: 0, y: 1), .init(x: u, y: 1), .init(x: u, y: 0), .init(x: 0, y: 0)])
        }
        board(F3(-56, 0, -38), F3(56, 0, -38)); board(F3(-57.5, 0, 36), F3(-57.5, 0, -36)); board(F3(57.5, 0, -36), F3(57.5, 0, 36))
        node.addChildNode(SCNNode(geometry: b.geometry(m)))
    }

    private func lights() {
        func sun(_ dir: F3, _ i: CGFloat, shadow: Bool) {
            let l = SCNLight(); l.type = .directional; l.intensity = i; l.color = NSColor(srgbRed: 1, green: 0.98, blue: 0.94, alpha: 1)
            if shadow {
                l.castsShadow = true; l.shadowMapSize = CGSize(width: 4096, height: 4096); l.shadowSampleCount = 8; l.shadowRadius = 2
                l.shadowColor = NSColor(white: 0, alpha: 0.5); l.maximumShadowDistance = 160; l.shadowCascadeCount = 2; l.shadowBias = 2
            }
            let n = SCNNode(); n.light = l; n.simdPosition = -dir * 80; n.simdLook(at: F3(0, 0, 0)); node.addChildNode(n)
        }
        sun(simd_normalize(F3(0.35, -1, -0.5)), 1250, shadow: true)
        sun(simd_normalize(F3(-0.6, -1, 0.5)), 420, shadow: false)
        let a = SCNLight(); a.type = .ambient; a.intensity = 260; a.color = NSColor(srgbRed: 0.8, green: 0.88, blue: 1, alpha: 1)
        let n = SCNNode(); n.light = a; node.addChildNode(n)
        // Flutlichter am Dachrand
        let g = SCNPlane(width: 5, height: 1.1), m = SCNMaterial(); m.lightingModel = .constant; m.isDoubleSided = true
        m.diffuse.contents = NSColor.white; m.emission.contents = NSColor.white; m.emission.intensity = 2.5; g.materials = [m]
        for i in -4...4 {
            let p = SCNNode(geometry: g); p.position = SCNVector3(Double(i) * 12, 27.2, -46); p.eulerAngles.x = 0.4; p.castsShadow = false; node.addChildNode(p)
        }
    }
}
