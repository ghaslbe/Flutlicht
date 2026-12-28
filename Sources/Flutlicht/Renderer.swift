import SceneKit
import MatchCore

/// Übersetzt den Spielzustand in die 3D-Szene und führt die TV-Kamera.
final class Renderer {
    let scene = SCNScene(), camera = SCNNode()
    private var demoCam = false
    private let stadium: Stadium, ball = SCNNode(), ballShape = SCNNode()
    private var rigs: [PlayerRig] = [], officials: [(PlayerRig, Player)] = [], markers: [SCNNode] = [], aim = SCNNode()
    private var focus = F3(0, 0, 0), eye = F3(0, 30, 60), look = F3(0, 0, 0), fov = 27.0
    private var excite: Float = 0.1, cutPending = true, star0: Int?
    private var scars: [SCNNode] = [], lastScar = 0.0, puffed = [Double](repeating: -9, count: 22)
    private var take = Take.tv, starDir = F3(0, 0, 1), partyFor = -1
    /// Nahaufnahme oder Zwischenszene: HUD tritt zurück.
    var cinema: Bool { take != .tv && take != .close }
    private let ring = SCNNode(), spread = SCNNode()
    /// Kameraeinstellungen; beim Wechsel wird hart geschnitten.
    private enum Take: Equatable { case tv, close, scorerFront, scorerWide, booking, cardClose, corner, penaltyFace, penaltyKeeper, penalty }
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

        for (n, w, a) in [(ring, CGFloat(0.62), CGFloat(1)), (spread, 1, 0.45)] {
            let g = SCNPlane(width: w, height: w), k = SCNMaterial(); k.lightingModel = .constant; k.isDoubleSided = true; k.readsFromDepthBuffer = false; k.writesToDepthBuffer = false
            k.diffuse.contents = Self.ringImage; g.materials = [k]; n.geometry = g; n.opacity = a; n.castsShadow = false; n.renderingOrder = 50; n.isHidden = true
            n.simdOrientation = simd_quatf(angle: .pi / 2, axis: F3(0, 1, 0)); scene.rootNode.addChildNode(n)
        }

        let c = SCNCamera(); c.zNear = 0.3; c.zFar = 260; c.wantsHDR = true; c.wantsExposureAdaptation = false
        c.bloomIntensity = 0.35; c.bloomThreshold = 0.95; c.bloomBlurRadius = 8; c.contrast = 0.08; c.saturation = 1.08
        c.vignettingIntensity = 0.35; c.vignettingPower = 0.6
        camera.camera = c; scene.rootNode.addChildNode(camera)
    }

    private static let ringImage: CGImage = paint(256, 256) { c in
        c.setStrokeColor(CGColor(srgbRed: 0.8, green: 1, blue: 0.2, alpha: 1)); c.setLineWidth(16); c.strokeEllipse(in: CGRect(x: 14, y: 14, width: 228, height: 228))
        c.setFillColor(CGColor(srgbRed: 0.8, green: 1, blue: 0.2, alpha: 1)); c.fillEllipse(in: CGRect(x: 114, y: 114, width: 28, height: 28))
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

    /// Grashalme, die bei Grätschen und harten Schüssen hochfliegen.
    private func grass(_ at: F3, _ n: CGFloat) {
        let q = SCNParticleSystem(); q.loops = false; q.emissionDuration = 0.05; q.birthRate = n / 0.05
        q.particleLifeSpan = 0.7; q.particleLifeSpanVariation = 0.3; q.particleSize = 0.022; q.particleSizeVariation = 0.012
        q.particleColor = NSColor(srgbRed: 0.07, green: 0.17, blue: 0.03, alpha: 1); q.particleColorVariation = SCNVector4(0.05, 0.1, 0.25, 0)
        q.particleVelocity = 2.4; q.particleVelocityVariation = 1.4; q.emittingDirection = SCNVector3(0, 1, 0); q.spreadingAngle = 55; q.acceleration = SCNVector3(0, -7, 0); q.isLightingEnabled = false
        scene.addParticleSystem(q, transform: SCNMatrix4MakeTranslation(CGFloat(at.x), 0.05, CGFloat(at.z)))
    }

    /// Konfetti in Vereinsfarben, regnet beim Torjubel.
    private func confetti(_ at: F3, _ colors: [V3]) {
        for k in colors {
            let q = SCNParticleSystem(); q.loops = false; q.emissionDuration = 1.6; q.birthRate = 150
            q.emitterShape = SCNBox(width: 15, height: 1.5, length: 11, chamferRadius: 0); q.birthLocation = .volume
            q.particleLifeSpan = 4; q.particleSize = 0.05; q.particleSizeVariation = 0.02; q.particleColor = color(k)
            q.particleAngleVariation = 180; q.particleAngularVelocity = 200; q.particleAngularVelocityVariation = 300; q.orientationMode = .free
            q.particleVelocity = 0.6; q.particleVelocityVariation = 1; q.spreadingAngle = 180; q.acceleration = SCNVector3(0, -1.3, 0); q.dampingFactor = 0.5; q.isLightingEnabled = false
            scene.addParticleSystem(q, transform: SCNMatrix4MakeTranslation(CGFloat(at.x), 6, CGFloat(at.z)))
        }
    }

    /// Welche Einstellung passt zum Spielgeschehen?
    private func chooseTake(_ m: Match) -> Take {
        if closeup { return .close }
        switch m.phase {
        case .goal(let t, _, _): return t < 2.5 ? .scorerWide : t < 4.6 ? .scorerFront : m.penalty != nil ? .penalty : .tv
        case .booking(let t, _, _, _): return t < 3.1 && t > 1.7 ? .cardClose : .booking
        case .restart(let r) where r.kind == .corner: return m.restartAge < 2 && !demoCam ? .corner : .tv
        default: break
        }
        if let q = m.penalty { return q.stage != .intro ? .penalty : q.t < 2.2 ? .penaltyFace : .penaltyKeeper }
        return .tv
    }

    /// Der Schiedsrichter hält Abstand zum Ball, die Assistenten laufen an der Linie mit.
    private func moveOfficial(_ k: Int, _ m: Match, _ dt: Double) {
        guard dt > 0 else { return }
        var p = officials[k].1
        let b = m.ball.pos.flat
        var to = b + V2(b.x > 0 ? -9 : 9, b.y > 0 ? -7 : 7)
        if k == 1 { to = V2(clamp(b.x, 0, 52), 35.6) } else if k == 2 { to = V2(clamp(b.x, -52, 0), -35.6) }
        if cutPending { p.pos = to; p.vel = V2(0, 0) }
        var x = PlayerRig.Context(ball: F3(Float(b.x), 0.1, Float(b.y)))
        if k == 0, case .booking(let t, let i, let c, _) = m.phase {
            let q = m.players[i]
            p.pos = q.pos + q.facing * 1.55; p.facing = q.facing * -1; p.vel = V2(0, 0); officials[k].1 = p
            x.mood = .card(4.6 - t, c); x.ball = F3(Float(q.pos.x), 1.6, Float(q.pos.y))
            officials[k].0.update(p, lead: 0, dt: Float(dt), x); return
        }
        if k == 0, case .dead(let t, _) = m.phase, m.culprit != nil, t > 0.4 { x.mood = .whistle }
        let v = to - p.pos, d = len(v)
        let want = d < (k == 0 ? 3 : 0.6) ? V2(0, 0) : norm(v) * min(7, d * 0.9)
        p.vel += (want - p.vel) * min(1, dt * 4); p.pos += p.vel * dt
        let look = len(p.vel) > 1.5 ? norm(p.vel) : norm(b - p.pos)
        p.facing = norm(p.facing + look * min(1, 7 * dt))
        officials[k].1 = p
        officials[k].0.update(p, lead: 0, dt: Float(dt), x)
    }

    func update(_ m: Match, lead: Double, dt: Double, orbit: Bool) {
        let d = Float(dt)
        demoCam = orbit
        var cheerTeam: Int?, star: Int?
        if closeup {
            star = target ?? m.ball.owner ?? star0
            if case .goal(_, _, let s) = m.phase { star = s }
        }
        if closeup { star0 = star }
        if case .goal(let t, let team, let sc) = m.phase { cheerTeam = team
            if t < 4.6 { star = sc; if partyFor != m.scorers.count { partyFor = m.scorers.count; let p = m.players[sc].pos, v = m.players[sc].vel; confetti(F3(Float(p.x + v.x), 0, Float(p.y + v.y)), [m.teams[team].shirt, m.teams[team].accent, V3(1, 1, 1)]) } }
        }
        var throwing: Int?, frozen = false, playing = false
        if case .play = m.phase { playing = true }
        if case .restart(let r) = m.phase { frozen = true; if r.kind == .throwIn { throwing = r.taker } }
        let ballAt = F3(Float(m.ball.pos.x), Float(m.ball.pos.y), Float(m.ball.pos.z))
        for (i, r) in rigs.enumerated() {
            let p = m.players[i]
            if p.sentOff { r.isHidden = true; continue }
            var x = PlayerRig.Context(ball: ballAt, hasBall: m.ball.owner == i)
            x.ballVel = F3(Float(m.ball.vel.x), 0, Float(m.ball.vel.z)); x.calm = !playing
            if m.culprit == i {
                x.mood = .protest
                if case .booking(let t, _, let c, _) = m.phase, t < 2.4, c != .yellow { x.mood = .ejected }
            }
            if let q = m.penalty, q.stage != .flight {
                if i == q.taker { x.hasBall = false; if q.stage != .run { x.mood = .focused } }
                else if p.isKeeper, p.team != q.team { x.mood = .onLine }
            }
            if throwing == i { x.carry = 2 } else if p.isKeeper, m.ball.owner == i, m.ball.pos.y > 0.6 { x.carry = 1 }
            if m.ball.owner == i, m.inputs[p.team] != nil, m.penalty == nil { x.windup = Float(m.charge[p.team]) }
            if case .goal(let t, let team, let scorer) = m.phase, !p.isKeeper {
                x.mood = i == scorer ? .scorer(6 - t) : p.team == team ? .joy : .sad
            }
            r.update(p, lead: lead, dt: d, x)
            if p.pose == .slide, p.poseTime < 0.4, dt > 0 { scar(p, m.time) }
            if (p.pose == .slide && p.poseTime < 0.3) || (p.kickTime < 0.05 && p.kickPower > 0.6), m.time - puffed[i] > 0.12, dt > 0 {
                puffed[i] = m.time; grass(F3(Float(p.pos.x + p.facing.x * 0.6), 0, Float(p.pos.y + p.facing.y * 0.6)), p.pose == .slide ? 26 : 16)
            }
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
            if m.inputs[t] != nil, let c = m.controlled[t], take == .tv || take == .corner {
                let p = m.players[c]
                markers[t].isHidden = false
                markers[t].simdPosition = F3(Float(p.pos.x + p.vel.x * lead), throwing == c ? 2.75 : 2.35, Float(p.pos.y + p.vel.y * lead))
            } else { markers[t].isHidden = true }
        }

        let hot: Float = cheerTeam != nil ? 1 : abs(b.x) > 36 ? 0.3 : 0.1
        excite += (hot - excite) * min(1, d * 1.5); stadium.excite(excite)

        // Zielkreis beim Elfmeter; bei zwei Menschen bleibt er geheim
        let aiming = m.penalty.flatMap { q in q.stage == .aim && m.inputs[q.team] != nil && m.inputs[1 - q.team] == nil ? q : nil }
        ring.isHidden = aiming == nil; spread.isHidden = aiming == nil
        if let q = aiming {
            let at = F3(Float(m.dir(q.team) * (Field.hx - 0.1)), Float(q.aim.y), Float(q.aim.x))
            ring.simdPosition = at; spread.simdPosition = at
            spread.simdScale = F3(1, 1, 1) * Float(1 + 4.5 * pow(max(0, q.power - 0.6), 1.5) + 0.06 * sin(m.time * 6))
        }

        // Kamera
        var wantEye: F3, wantLook: F3, wantFov = 27.0, rate: Float = 3, blur: CGFloat = 0
        let ahead = m.ball.owner.map { m.players[$0].facing * 3 } ?? V2(0, 0)
        let f = F3(max(-41, min(41, b.x + Float(ahead.x))), 0, max(-26, min(31, b.z)))
        let next = chooseTake(m)
        if next != take { take = next; cutPending = true }
        func at(_ i: Int, _ y: Float) -> F3 { F3(Float(m.players[i].pos.x), y, Float(m.players[i].pos.y)) }
        func inside(_ e: F3) -> F3 { F3(max(-56, min(56, e.x)), e.y, max(-37.5, min(37.5, e.z))) }
        switch take {
        case .close:
            wantLook = at(star ?? 9, 0.9); wantEye = wantLook + F3(0.6, 0.5, 5.2); wantFov = 28; rate = 30
        case .scorerFront, .scorerWide:
            let s = star ?? 9, v = m.players[s].vel
            if len(v) > 2 || cutPending { let u = len(v) > 1 ? norm(v) : m.players[s].facing; starDir = simd_normalize(cutPending ? F3(Float(u.x), 0, Float(u.y)) : starDir + F3(Float(u.x), 0, Float(u.y)) * min(1, d * 2)) }
            let side = F3(-starDir.z, 0, starDir.x)
            // Erst von vorn mitlaufen, dann tief von der Seite
            if take == .scorerFront { wantLook = at(s, 1.15); wantEye = inside(wantLook + starDir * 5.2 + side * 1.9 + F3(0, 0.35, 0)); wantFov = 32; rate = 6 }
            else { wantLook = at(s, 1.0); wantEye = inside(wantLook + starDir * 3.4 - side * 4.6 + F3(0, -0.35, 0)); wantFov = 40; rate = 2.5 }
            blur = CGFloat(simd_length(wantLook - eye))
        case .booking, .cardClose:
            let i = m.culprit ?? 0, q = at(i, 1.4), g = F3(Float(m.players[i].facing.x), 0, 0) * 0.78
            // Totale der beiden, dann nah auf Karte und Gesicht
            if take == .booking { wantLook = q + g + F3(0, 0.1, 0); wantEye = wantLook + F3(g.x * 0.5, 0.15, 4.9); wantFov = 32; rate = 1.4 }
            else { wantLook = q + g * 1.7 + F3(0, 0.62, 0); wantEye = q + F3(-g.x * 1.5, 0.35, 1.9); wantFov = 40; rate = 1.4 }
            blur = CGFloat(simd_length(wantLook - wantEye))
        case .corner:
            // Tief hinter der Eckfahne, Blick in den Strafraum
            let e = F3(b.x > 0 ? 1 : -1, 0, b.z > 0 ? 1 : -1), rise = Float(m.restartAge) * 0.35
            wantEye = F3(b.x + e.x * 2.3, 1.25 + rise, b.z + e.z * 2.6); wantLook = F3(e.x * 45, 1.0, b.z - e.z * 15); wantFov = 40; rate = 20
        case .penaltyFace:
            let i = m.penalty!.taker, g = Float(m.dir(m.penalty!.team)), k = Float(m.penalty!.t)
            wantLook = at(i, 1.55); wantEye = wantLook + F3(g * (3.4 - k * 0.55), -0.1, g * 1.1); wantFov = 26; rate = 20; blur = CGFloat(simd_length(wantLook - wantEye))
        case .penaltyKeeper:
            let i = (1 - m.penalty!.team) * 11, g = Float(m.dir(m.penalty!.team)), k = Float(m.penalty!.t - 2.2)
            wantLook = at(i, 1.15); wantEye = wantLook + F3(-g * (6 - k * 0.8), -0.45, -g * 2.2); wantFov = 34; rate = 20; blur = CGFloat(simd_length(wantLook - wantEye))
        case .penalty:
            // Hinter dem Schützen; in der Zeitlupe zieht die Kamera ans Tor heran
            let g = Float(m.dir((m.penalty?.team) ?? 0)), fly = m.penalty?.stage == .flight, x = g * Float(Field.hx - 11)
            wantEye = F3(x - g * (fly ? 5.2 : 7.6), fly ? 1.7 : 2.0, g * 0.9); wantLook = F3(g * Float(Field.hx), 1.25, fly ? b.z * 0.35 : 0); wantFov = fly ? 33 : 36; rate = 2.2
        case .tv:
            // Geht stark mit zur Kameraseite, damit Seitenlinie und Einwerfer im Bild bleiben.
            wantLook = F3(f.x, 0, f.z * 0.8 + 3); wantEye = F3(f.x * 0.86, 27, 57 + f.z * 0.3)
            if orbit { wantFov = 28 }
            // Bei Ecken gehört der ganze Strafraum ins Bild.
            if case .restart(let r) = m.phase, r.kind == .corner { wantLook = F3(b.x > 0 ? 40 : -40, 0, b.z * 0.42 + 2); wantEye = F3(b.x * 0.62, 29, 60); wantFov = b.z > 0 ? 36 : 30 }
        }
        let lens = camera.camera!
        if lens.wantsDepthOfField != (blur > 0) { lens.wantsDepthOfField = blur > 0; lens.fStop = 0.25; lens.apertureBladeCount = 7; lens.focalBlurSampleCount = 16 }
        if blur > 0 { lens.focusDistance = blur }
        if cutPending { eye = wantEye; look = wantLook; fov = wantFov; cutPending = false }
        let k = 1 - exp(-rate * d)
        eye += (wantEye - eye) * k; look += (wantLook - look) * k; fov += (wantFov - fov) * Double(k)
        camera.simdPosition = eye; camera.simdLook(at: look, up: F3(0, 1, 0), localFront: F3(0, 0, -1));      // fester Horizont, sonst kippt das Bild mit der Zeit
        camera.camera!.fieldOfView = fov
    }
}
