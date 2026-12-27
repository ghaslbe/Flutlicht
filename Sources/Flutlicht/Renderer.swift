import SceneKit
import MatchCore

/// Übersetzt den Spielzustand in die 3D-Szene und führt die TV-Kamera.
final class Renderer {
    let scene = SCNScene(), camera = SCNNode()
    private let stadium: Stadium, ball = SCNNode(), ballShape = SCNNode()
    private var rigs: [PlayerRig] = [], officials: [(PlayerRig, Player)] = [], markers: [SCNNode] = [], aim = SCNNode()
    private var focus = F3(0, 0, 0), eye = F3(0, 30, 60), look = F3(0, 0, 0), fov = 27.0
    private var excite: Float = 0.1, cutPending = true, star0: Int?
    private var scars: [SCNNode] = [], lastScar = 0.0
    /// Bildtest: Kamera bleibt dicht am Ballführenden.
    var closeup = false, target: Int?

    init(_ m: Match) {
        stadium = Stadium(home: m.teams[0], away: m.teams[1])
        scene.rootNode.addChildNode(stadium.node)
        scene.background.contents = NSColor(srgbRed: 0.015, green: 0.025, blue: 0.06, alpha: 1)
        for (i, p) in m.players.enumerated() {
            let r = PlayerRig(p, team: m.teams[p.team], seed: i + p.name.count)
            rigs.append(r); r.add(to: scene.rootNode)
        }
        for n in 0..<3 {
            var p = Player.official(n)
            p.pos = n == 0 ? V2(-6, 6) : V2(0, n == 1 ? 35.6 : -35.6)
            let r = PlayerRig(p, team: m.teams[0], seed: 40 + n)
            officials.append((r, p)); r.add(to: scene.rootNode)
        }
        for t in 0..<2 {
            let g = SCNCone(topRadius: 0.24, bottomRadius: 0, height: 0.3), mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = t == 0 ? NSColor(srgbRed: 0.8, green: 1, blue: 0.2, alpha: 1) : NSColor(srgbRed: 1, green: 0.35, blue: 0.75, alpha: 1)
            g.materials = [mat]
            let n = SCNNode(geometry: g); n.castsShadow = false; markers.append(n); scene.rootNode.addChildNode(n)
        }
        let s = SCNSphere(radius: 0.135); s.segmentCount = 28; s.materials = [material(Self.ballImage, rough: 0.35)]   // leicht vergrößert, sonst aus TV-Distanz unsichtbar
        ballShape.geometry = s; ball.addChildNode(ballShape); scene.rootNode.addChildNode(ball)

        let c = SCNCamera(); c.zNear = 1; c.zFar = 260; c.wantsHDR = true; c.wantsExposureAdaptation = false
        c.bloomIntensity = 0.35; c.bloomThreshold = 0.95; c.bloomBlurRadius = 8; c.contrast = 0.08; c.saturation = 1.08
        c.vignettingIntensity = 0.35; c.vignettingPower = 0.6
        camera.camera = c; scene.rootNode.addChildNode(camera)
    }

    private static let ballImage = ballTexture()
    private static func ballTexture() -> CGImage {
        let g = Float((1 + 5.0.squareRoot()) / 2)
        var v: [F3] = []
        for a in [Float(-1), 1] { for b in [-g, g] { v += [F3(0, a, b), F3(a, b, 0), F3(b, 0, a)] } }
        v = v.map { simd_normalize($0) }
        let w = 512, h = 256
        return paint(w, h) { c in
            for y in 0..<h { for x in 0..<w {
                let th = Float(y) / Float(h) * .pi, ph = Float(x) / Float(w) * 2 * .pi
                let p = F3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
                let d = v.map { simd_dot($0, p) }.sorted(by: >)
                let dark = d[0] > 0.935, seam = !dark && d[0] - d[1] < 0.022
                c.setFillColor(CGColor(gray: dark ? 0.06 : seam ? 0.55 : 0.97, alpha: 1)); c.fill(CGRect(x: x, y: y, width: 1, height: 1))
            } }
        }
    }

    func cut() { cutPending = true }

    /// Grätschspuren im Rasen; die ältesten verschwinden wieder.
    private func scar(_ p: Player, _ time: Double) {
        guard time - lastScar > 0.03 else { return }
        lastScar = time
        let n: SCNNode
        if scars.count < 160 {
            let g = SCNPlane(width: 0.3, height: 0.36), k = SCNMaterial(); k.lightingModel = .lambert; k.writesToDepthBuffer = false
            k.diffuse.contents = NSColor(srgbRed: 0.2, green: 0.17, blue: 0.07, alpha: 0.42); g.materials = [k]
            n = SCNNode(geometry: g); n.castsShadow = false; scene.rootNode.addChildNode(n)
        } else { n = scars.removeFirst() }
        n.simdPosition = F3(Float(p.pos.x), 0.006, Float(p.pos.y))
        n.simdOrientation = simd_quatf(angle: atan2(Float(p.facing.x), Float(p.facing.y)), axis: F3(0, 1, 0)) * simd_quatf(angle: -.pi / 2, axis: F3(1, 0, 0))
        scars.append(n)
    }

    /// Der Schiedsrichter hält Abstand zum Ball, die Assistenten laufen an der Linie mit.
    private func moveOfficial(_ k: Int, _ m: Match, _ dt: Double) {
        guard dt > 0 else { return }
        var p = officials[k].1
        let b = m.ball.pos.flat
        var to = b + V2(b.x > 0 ? -9 : 9, b.y > 0 ? -7 : 7)
        if k == 1 { to = V2(clamp(b.x, 0, 52), 35.6) } else if k == 2 { to = V2(clamp(b.x, -52, 0), -35.6) }
        if cutPending { p.pos = to; p.vel = V2(0, 0) }
        let v = to - p.pos, d = len(v)
        let want = d < (k == 0 ? 3 : 0.6) ? V2(0, 0) : norm(v) * min(7, d * 0.9)
        p.vel += (want - p.vel) * min(1, dt * 4); p.pos += p.vel * dt
        let look = len(p.vel) > 1.5 ? norm(p.vel) : norm(b - p.pos)
        p.facing = norm(p.facing + look * min(1, 7 * dt))
        officials[k].1 = p
        officials[k].0.update(p, lead: 0, dt: Float(dt), .init(ball: F3(Float(b.x), 0.1, Float(b.y))))
    }

    func update(_ m: Match, lead: Double, dt: Double, orbit: Bool) {
        let d = Float(dt)
        var cheerTeam: Int?, star: Int?
        if closeup {
            star = target ?? m.ball.owner ?? star0
            if case .goal(_, _, let s) = m.phase { star = s }
        }
        if closeup { star0 = star }
        if case .goal(let t, let team, let sc) = m.phase { cheerTeam = team; if t < 4.6 { star = sc } }
        var throwing: Int?, frozen = false
        if case .restart(let r) = m.phase { frozen = true; if r.kind == .throwIn { throwing = r.taker } }
        let ballAt = F3(Float(m.ball.pos.x), Float(m.ball.pos.y), Float(m.ball.pos.z))
        for (i, r) in rigs.enumerated() {
            let p = m.players[i]
            var x = PlayerRig.Context(ball: ballAt, hasBall: m.ball.owner == i)
            if throwing == i { x.carry = 2 } else if p.isKeeper, m.ball.owner == i, m.ball.pos.y > 0.6 { x.carry = 1 }
            if m.ball.owner == i, m.inputs[p.team] != nil { x.windup = Float(m.charge[p.team]) }
            if case .goal(let t, let team, let scorer) = m.phase, !p.isKeeper {
                x.mood = i == scorer ? .scorer(6 - t) : p.team == team ? .joy : .sad
            }
            r.update(p, lead: lead, dt: d, x)
            if p.pose == .slide, p.poseTime < 0.4, dt > 0 { scar(p, m.time) }
        }
        for k in officials.indices { moveOfficial(k, m, dt) }
        let v = m.ball.vel, lead = frozen ? 0 : lead
        let b = F3(Float(m.ball.pos.x + v.x * lead), Float(max(0.13, m.ball.pos.y + v.y * lead)), Float(m.ball.pos.z + v.z * lead))
        ball.simdPosition = b
        let flat = F3(Float(v.x), 0, Float(v.z)), sp = simd_length(flat)
        if sp > 0.2, throwing == nil {
            ballShape.simdOrientation = simd_quatf(angle: sp * d / 0.135, axis: simd_normalize(F3(flat.z, 0, -flat.x))) * ballShape.simdOrientation
        }
        for t in 0..<2 {
            if m.inputs[t] != nil, let c = m.controlled[t] {
                let p = m.players[c]
                markers[t].isHidden = false
                markers[t].simdPosition = F3(Float(p.pos.x + p.vel.x * lead), throwing == c ? 2.75 : 2.35, Float(p.pos.y + p.vel.y * lead))
            } else { markers[t].isHidden = true }
        }

        let hot: Float = cheerTeam != nil ? 1 : abs(b.x) > 36 ? 0.3 : 0.1
        excite += (hot - excite) * min(1, d * 1.5); stadium.excite(excite)

        // Kamera
        var wantEye: F3, wantLook: F3, wantFov = 27.0, rate: Float = 3
        let ahead = m.ball.owner.map { m.players[$0].facing * 3 } ?? V2(0, 0)
        let f = F3(max(-41, min(41, b.x + Float(ahead.x))), 0, max(-26, min(31, b.z)))
        if let s = star {
            let p = m.players[s]
            wantLook = F3(Float(p.pos.x), 1.2, Float(p.pos.y)); wantEye = wantLook + F3(p.pos.x > 0 ? -7 : 7, 1.6, 9); wantFov = 34; rate = 4
            if closeup { wantLook.y = 0.9; wantEye = wantLook + F3(0.6, 0.5, 5.2); wantFov = 28; rate = 30 }
        } else {
            // Geht stark mit zur Kameraseite, damit Seitenlinie und Einwerfer im Bild bleiben.
            wantLook = F3(f.x, 0, f.z * 0.8 + 3); wantEye = F3(f.x * 0.86, 27, 57 + f.z * 0.3)
            if orbit { wantFov = 28 }
        }
        if cutPending { eye = wantEye; look = wantLook; fov = wantFov; cutPending = false }
        let k = 1 - exp(-rate * d)
        eye += (wantEye - eye) * k; look += (wantLook - look) * k; fov += (wantFov - fov) * Double(k)
        camera.simdPosition = eye; camera.simdLook(at: look); camera.camera!.fieldOfView = fov
    }
}
