import Foundation

/// Computer-Entscheidungen: Laufwege aller Feldspieler, Ballbesitz-Aktionen, Zweikampfversuche.
extension Match {

    /// Ballflug vorausrechnen und für jeden den frühesten erreichbaren Treffpunkt bestimmen.
    func predict() {
        var b = ball
        path = [b.pos]
        if b.owner == nil {
            for _ in 0..<40 { for _ in 0..<4 { _ = Self.advance(&b, 0.025) }; path.append(b.pos) }
        }
        for i in players.indices {
            let p = players[i], speed = 6.3 + p.pace
            arrive[i] = 9; meet[i] = path.last!.flat
            for (k, q) in path.enumerated() where q.y < 1.9 {
                let t = Double(k) * 0.1
                if max(0, len(q.flat - p.pos) - 0.6) / speed <= t || k == path.count - 1 {
                    arrive[i] = t + (k == path.count - 1 ? len(q.flat - p.pos) / speed : 0)
                    meet[i] = q.flat
                    break
                }
            }
        }
    }

    /// Setzt `target`/`sprint` für alle, die nicht gerade am Ball sind.
    func positionPlayers() {
        if case .goal(_, let team, let scorer) = phase { celebrate(team, scorer); return }
        if case .booking = phase { return }
        if let q = penalty, q.stage != .flight { return }        // niemand läuft vor dem Schuss los
        if case .restart(let r) = phase, r.kind == .corner {
            // Gedränge vor der Ecke: kleine Schritte, aber alle bleiben im Strafraum.
            if tick % 60 == 0 { for i in players.indices where !players[i].isKeeper && i != r.taker && rng.next() < 0.5 { players[i].target = players[i].pos + V2(rng.range(-1, 1), rng.range(-1.2, 1.2)) } }
            return
        }
        let b = ball.pos.flat
        let holder = ball.owner.map { players[$0].team } ?? intended.map { players[$0].team } ?? lastTouch
        for t in 0..<2 {
            let d = dir(t), attacking = holder == t
            let bx = b.x * d                                       // Ball in Teamkoordinaten
            let opp = range(1 - t).dropFirst()
            // Letzte Verteidigerlinie des Gegners: Stürmer lauern dort statt am Tor zu stehen.
            let line = max(opp.map { players[$0].pos.x * d }.max() ?? 0, bx, 0)
            for i in range(t).dropFirst() {
                let s = Self.slots[players[i].slot]
                var x = s.x * (attacking ? 40 : 36) + bx * 0.62 + (attacking ? 7 : -7)
                var z = s.y * d * (attacking ? 29 : 21) + b.y * (attacking ? 0.18 : 0.38)
                if attacking {
                    if players[i].slot >= 5, time > players[i].runUntil, rng.next() < 0.012 { players[i].runUntil = time + rng.range(1.2, 2.4) }
                    if time < players[i].runUntil - 0.01 { x = max(x + 13, players[i].pos.x * d + 9); z *= 0.8 }
                    x = min(x, line - 0.5)
                    if bx > 28, players[i].slot >= 8 { x = clamp(bx - 2, 36, 45); z = players[i].slot == 9 ? -b.y * 0.12 : z * 0.55 }
                }
                x = clamp(x, -Field.hx + 5, Field.hx - 5)
                var target = V2(x * d, clamp(z, -Field.hz + 1.5, Field.hz - 1.5))
                if !attacking, (1...7).contains(players[i].slot) {
                    // Manndeckung light: Gegenspieler in der eigenen Zone torseitig zustellen.
                    if let m = opp.min(by: { len(players[$0].pos - target) < len(players[$1].pos - target) }), len(players[m].pos - target) < 9 {
                        let own = V2(-d * Field.hx, 0), mp = players[m].pos
                        target = target * 0.4 + (mp + norm(own - mp) * 1.8) * 0.6
                    }
                }
                players[i].target = target
                let far = len(target - players[i].pos)
                players[i].sprint = far > 9 || (attacking && time < players[i].runUntil)
            }
            keeperTarget(t)
            guard case .play = phase else { continue }

            if let o = ball.owner, players[o].team != t {
                // Einer presst, einer sichert ab.
                let own = V2(-d * Field.hx, 0), q = players[o].pos + players[o].vel * 0.3
                let goalward = norm(own - q)
                let mates = range(t).dropFirst().filter { !isHuman($0) && !players[$0].busy }
                    .sorted { pressCost($0, q, d) < pressCost($1, q, d) }
                var roles = mates.prefix(2).makeIterator()
                let humanNear = controlled[t].map { inputs[t] != nil && len(players[$0].pos - q) < [2.5, 4, 8][difficulty] } ?? false
                if !humanNear, let m = roles.next() {
                    let dist = len(players[m].pos - q)
                    players[m].target = q + goalward * (dist > 3 ? 1.2 : ease(t, [1.1, 0.75, 0.4], [0.35, 0.35, 0.35])); players[m].sprint = true
                }
                if let m = roles.next() { players[m].target = q + goalward * 6 + V2(0, players[m].pos.y > q.y ? 2 : -2); players[m].sprint = len(players[m].target - players[m].pos) > 4 }
            } else if ball.owner == nil {
                let c = range(t).dropFirst().filter { !players[$0].busy && players[$0].touchBlock < 0.2 }
                let first = intended.flatMap { players[$0].team == t ? $0 : nil } ?? c.min { arrive[$0] < arrive[$1] }
                if let m = first {
                    chase(m)
                    // Läuft der menschliche Spieler vom Ball weg, übernimmt der nächste Mitspieler.
                    if isHuman(m), dot(players[m].vel, meet[m] - players[m].pos) < 0.5, let o = c.filter({ $0 != m }).min(by: { arrive[$0] < arrive[$1] }) { chase(o) }
                }
                if let m = c.min(by: { arrive[$0] < arrive[$1] }), m != first, arrive[m] < (first.map { arrive[$0] } ?? 9) - 0.25 { chase(m) }
                if inputs[t] != nil, intended == nil, let m = first, let cur = controlled[t], cur != m, arrive[m] < arrive[cur] - 0.8 { controlled[t] = m }
            }
        }
    }

    private func pressCost(_ i: Int, _ q: V2, _ d: Double) -> Double {
        let v = q - players[i].pos
        return len(v) + (v.x * d < 0 ? 4 : 0)
    }

    private func chase(_ i: Int) {
        var m = meet[i]
        m.x = clamp(m.x, -Field.hx, Field.hx); m.y = clamp(m.y, -Field.hz, Field.hz)
        // Über den Treffpunkt hinaus anlaufen, sonst bremst die Zielannäherung zu früh.
        let v = m - players[i].pos
        players[i].target = len(v) > 1.5 ? m + norm(v) * 1.0 : m
        players[i].sprint = true
    }

    private func keeperTarget(_ t: Int) {
        let i = idx(t, 0), d = dir(t), b = ball.pos.flat, g = V2(-d * Field.hx, 0)
        let v = b - g, dist = len(v)
        var out = clamp(dist * 0.13, 0.8, 6.5)
        if dist > 45 { out = 9 }
        players[i].target = g + norm(v) * min(out, dist * 0.7)
        players[i].target.y = clamp(players[i].target.y, -4.5, 4.5)
        players[i].sprint = false
        guard case .play = phase, ball.owner != i else { return }
        if keeperCalled(t), dist < 32 { players[i].target = ball.owner == nil ? meet[i] : b; players[i].sprint = true; return }
        let rival = range(1 - t).map { arrive[$0] }.min()!
        if ball.owner == nil, !shotLive, inBox(meet[i], of: t), arrive[i] < rival - 0.05 { chase(i) }
        else if let o = ball.owner, players[o].team != t, dist < 15 {
            // Eins gegen eins: Winkel verkürzen, wenn kein Verteidiger dazwischen ist.
            let covered = range(t).dropFirst().contains { len(players[$0].pos - g) < dist && len(players[$0].pos - b) < 5 }
            if !covered { players[i].target = b + norm(g - b) * 1.5; players[i].sprint = true }
        }
    }

    private func celebrate(_ team: Int, _ scorer: Int) {
        let corner = V2(dir(team) * (Field.hx - 7), players[scorer].pos.y > 0 ? 27 : -27)
        for i in players.indices {
            players[i].sprint = false
            if players[i].isKeeper { players[i].target = players[i].pos; continue }
            if players[i].team == team {
                let a = Double(i) * 0.7
                players[i].target = i == scorer ? corner : players[scorer].pos + V2(cos(a), sin(a)) * 1.9
            } else { players[i].target = V2(-dir(1 - team) * -12 * Double(players[i].slot % 4) * 0.5, players[i].pos.y) }
        }
    }

    // MARK: Am Ball

    func thinkOwner() {
        guard let i = ball.owner, inputs[players[i].team] == nil || (players[i].isKeeper && time - ownerSince > 5) else { return }
        guard time >= nextThink else { return }
        let p = players[i], t = p.team, d = dir(t), g = goal(attackedBy: t)
        nextThink = time + ease(t, [0.38, 0.25, 0.15], [0.3, 0.18, 0.12]) * rng.range(0.7, 1.3)

        if p.isKeeper {
            guard time - ownerSince > 1.4 else { return }
            if let (m, k, s) = bestPass(i), s > -0.2 { pass(i, to: m, kind: k) }
            else { pass(i, to: active(t, [8, 9, 10][Int(rng.next() * 2.99)]), kind: .lob) }
            return
        }
        let dist = len(g - p.pos), space = nearestOpponent(i)
        // Chancenqualität aus Distanz, Winkel und freier Schussbahn.
        if dist < 28 {
            let open = abs(atan2(Field.goalHalf - p.pos.y, abs(g.x - p.pos.x)) - atan2(-Field.goalHalf - p.pos.y, abs(g.x - p.pos.x)))
            let blocked = range(1 - t).dropFirst().contains { distToSegment(players[$0].pos, p.pos, g) < 0.9 }
            let q = open * 1.25 * (blocked ? 0.5 : 1)
            if q > rng.range(0.22, 0.95) || (dist < 9 && !blocked) {
                let k = players[idx(1 - t, 0)].pos.y
                let aim = (k > 0 ? -1.0 : 1.0) * rng.range(0.5, 1)
                shoot(i, power: clamp(dist / 38 + rng.range(0.05, 0.3), 0.2, 0.85), aim: aim); return
            }
        }
        // Flanke von außen
        if p.pos.x * d > 36, abs(p.pos.y) > 14, rng.next() < 0.3 {
            let c = range(t).dropFirst().filter { $0 != i && inBox(players[$0].pos, of: 1 - t) && abs(players[$0].pos.y) < 12 }
            if let m = c.max(by: { nearestOpponent($0) < nearestOpponent($1) }) { pass(i, to: m, kind: .lob); return }
        }
        let held = time - ownerSince
        if held > 0.35, let (m, k, s) = bestPass(i) {
            let need = 1.12 - (space < 2.5 ? 0.4 : 0) - min(held, 3) * 0.12
            if s > need { pass(i, to: m, kind: k); return }
        }
        chooseDribble(i, g)
    }

    private func chooseDribble(_ i: Int, _ g: V2) {
        let p = players[i], base = norm(g - p.pos)
        var best = -Double.infinity
        for k in -4...4 {
            let v = rotate(base, Double(k) * 0.42)
            var s = dot(v, base) * 1.1 + dot(v, dribbleDir) * 0.25
            for o in range(1 - p.team) {
                let q = players[o].pos + players[o].vel * 0.3
                s -= 1.5 * exp(-pow(distToSegment(q, p.pos, p.pos + v * 5), 2) / 2.2)
            }
            let e = p.pos + v * 4
            if abs(e.x) > Field.hx - 1 || abs(e.y) > Field.hz - 1 { s -= 2.5 }
            if s > best { best = s; dribbleDir = v }
        }
        players[i].sprint = nearestOpponent(i) > 3 && p.stamina > 0.35
    }

    func distToSegment(_ q: V2, _ a: V2, _ b: V2) -> Double {
        let ab = b - a, l = dot(ab, ab)
        return len(q - (a + ab * (l > 0 ? clamp(dot(q - a, ab) / l, 0, 1) : 0)))
    }

    func bestPass(_ i: Int) -> (Int, PassKind, Double)? {
        let p = players[i], t = p.team, d = dir(t)
        var best: (Int, PassKind, Double)?
        for m in range(t).dropFirst() where m != i {
            let q = players[m].pos + players[m].vel * 0.5, dist = len(q - p.pos)
            guard dist > 5, dist < 45 else { continue }
            let gain = clamp((q.x - p.pos.x) * d / 22, -1, 1)
            let free = clamp(nearestOpponent(m) / 7, 0, 1)
            var lane = 1.0
            for o in range(1 - t) {
                let r = players[o].pos + players[o].vel * 0.3
                let along = clamp(dot(r - p.pos, norm(q - p.pos)), 0, dist)
                if along > 1 { lane = min(lane, (distToSegment(r, p.pos, q) - 0.4) / (1 + along * 0.13)) }
            }
            let near = clamp(1.6 - q.x * d / -40, 0, 1.6) * 0.1
            for kind in [PassKind.ground, .through, .lob] {
                var s = gain * 0.55 + free * 0.5 + near + rng.gauss() * 0.08
                switch kind {
                case .ground: s += min(lane, 0.7) * 1.0 - max(0, dist - 24) * 0.04 - (lane < 0.1 ? 0.8 : 0)
                case .through: guard time < players[m].runUntil, gain > 0.1, lane > 0.3, q.x * d < 40 else { continue }; s += 0.4
                case .lob: s += -0.2 - max(0, 18 - dist) * 0.06
                }
                if s > (best?.2 ?? -9) { best = (m, kind, s) }
            }
        }
        return best
    }

    func aiTackles() {
        guard let o = ball.owner, !(players[o].isKeeper && inBox(players[o].pos, of: players[o].team)) else { return }
        let t = 1 - players[o].team, rate = inputs[t] == nil ? ease(t, [0.5, 0.9, 2.0], [1.1, 2.0, 2.8]) : [2.4, 1.9, 1.3][difficulty]
        for i in range(t) where !isHuman(i) && !players[i].busy {
            let d = len(ball.pos.flat - players[i].pos)
            if d < 1.15, rng.next() < rate * Self.dt { startTackle(i) }
            else if d > 1.4, d < 2.4, !inBox(players[i].pos, of: t), rng.next() < 0.3 * Self.dt { startSlide(i, norm(ball.pos.flat + players[o].vel * 0.25 - players[i].pos)) }
        }
    }
}
