import Foundation

/// Komplette Spielsimulation ohne jede Grafik. `step` wird mit festem Zeitschritt aufgerufen.
public final class Match {
    public static let dt = 1.0 / 120

    public let teams: [TeamInfo]
    public let halfSeconds: Double
    /// 0 = leicht, 1 = normal, 2 = schwer. Gilt nur für Teams ohne menschlichen Spieler.
    public let difficulty: Int

    public internal(set) var players: [Player] = []
    public internal(set) var ball = Ball()
    public internal(set) var phase = Phase.fulltime
    public internal(set) var score = [0, 0]
    public internal(set) var clock = 0.0            // Spielsekunden (0...5400+)
    public internal(set) var half = 1
    public internal(set) var time = 0.0             // Echtzeit
    public internal(set) var controlled: [Int?] = [nil, nil]
    public internal(set) var charge = [0.0, 0.0]
    public internal(set) var stats = [TeamStats(), TeamStats()]
    public internal(set) var scorers: [(team: Int, name: String, minute: Int)] = []
    public var events: [MatchEvent] = []
    /// nil = Computer
    public var inputs: [PadInput?]

    var prev = [PadInput(), PadInput()]
    var charging = [false, false]
    var rng: RNG
    var lastTouch = 0, lastKicker = 0
    var intended: Int?
    var passFrom: Int?
    var shotLive = false, shotDist = 0.0
    /// Vor der Ballannahme gedrückte Aktion, wird mit dem ersten Kontakt ausgeführt (Direktpass, Direktabnahme).
    enum Early { case pass(PassKind), shot(Double) }
    var early: [Early?] = [nil, nil]
    var ownerSince = 0.0, nextThink = 0.0, restartAt = 0.0
    var dribbleDir = V2(1, 0)
    var tick = 0
    var path: [V3] = []                             // Ballvorhersage im 0,1-s-Raster
    var arrive = [Double](repeating: 9, count: 22)
    var meet = [V2](repeating: V2(0, 0), count: 22)
    var threatSince: [Double?] = [nil, nil]

    static let slots: [V2] = [
        V2(-0.95, 0), V2(-0.55, -0.68), V2(-0.62, -0.24), V2(-0.62, 0.24), V2(-0.55, 0.68),
        V2(-0.12, -0.36), V2(-0.30, 0), V2(-0.12, 0.36), V2(0.28, -0.68), V2(0.38, 0), V2(0.28, 0.68)]
    static let numbers = [1, 3, 4, 5, 2, 8, 6, 10, 11, 9, 7]

    public init(home: TeamInfo, away: TeamInfo, human: [Bool], difficulty: Int, halfSeconds: Double = 180, seed: UInt64) {
        teams = [home, away]
        self.halfSeconds = halfSeconds
        self.difficulty = difficulty
        inputs = human.map { $0 ? PadInput() : nil }
        rng = RNG(s: seed)
        for t in 0..<2 {
            for s in 0..<11 {
                func a(_ bonus: Double) -> Double { clamp(teams[t].strength + bonus + rng.gauss() * 0.06, 0.3, 0.98) }
                let def = (1...4).contains(s), mid = (5...7).contains(s), att = s >= 8
                players.append(Player(team: t, slot: s, name: teams[t].players[s], number: Self.numbers[s],
                                      pace: a(att ? 0.1 : def ? 0 : 0.02), passing: a(mid ? 0.1 : 0), shooting: a(att ? 0.1 : def ? -0.2 : 0),
                                      dribbling: a(att ? 0.1 : def ? -0.1 : 0.03), defending: a(def ? 0.1 : att ? -0.2 : 0), keeping: a(0.05)))
            }
        }
        setUp(Restart(kind: .kickoff, team: 0, spot: V2(0, 0)))
    }

    // MARK: Hilfen

    /// Angriffsrichtung auf der x-Achse; nach der Halbzeit getauscht.
    public func dir(_ t: Int) -> Double { (t == 0) == (half == 1) ? 1 : -1 }
    func goal(attackedBy t: Int) -> V2 { V2(dir(t) * Field.hx, 0) }
    func idx(_ t: Int, _ s: Int) -> Int { t * 11 + s }
    func range(_ t: Int) -> Range<Int> { t * 11..<(t + 1) * 11 }
    func isHuman(_ i: Int) -> Bool { inputs[players[i].team] != nil && controlled[players[i].team] == i }
    func nearestOpponent(_ i: Int) -> Double { range(1 - players[i].team).map { len(players[$0].pos - players[i].pos) }.min()! }
    func inBox(_ p: V2, of t: Int) -> Bool { p.x * -dir(t) > Field.hx - Field.boxDepth && abs(p.x) <= Field.hx && abs(p.y) < Field.boxHalf }
    /// 1 = volle Stärke; Computer wird je nach Schwierigkeit gebremst.
    func skill(_ t: Int) -> Double { inputs[t] != nil ? 1 : ease(t, [0.80, 0.89, 0.98], [0.86, 0.95, 1.02]) }
    /// Erleichterungen gelten nur gegen Menschen; Computer gegen Computer bleibt ausgewogen.
    func ease(_ t: Int, _ againstHuman: [Double], _ normal: [Double]) -> Double { (inputs[t] == nil && inputs[1 - t] != nil ? againstHuman : normal)[difficulty] }
    /// Mensch hält ohne Ball die Steilpass-Taste: Torwart kommt heraus.
    func keeperCalled(_ t: Int) -> Bool { (inputs[t]?.through ?? false) && ball.owner.map { players[$0].team != t } ?? (intended == nil) }
    public var minute: Int { Int(clock / 60) + 1 }

    // MARK: Zeitschritt

    public func step() {
        let dt = Self.dt
        time += dt; tick += 1
        if tick % 6 == 0 { predict(); positionPlayers() }
        for i in players.indices {
            players[i].kickTime += dt; players[i].headTime += dt
            players[i].touchBlock -= dt
            players[i].poseTime += dt
            let limit: Double
            switch players[i].pose {
            case .none: limit = .infinity
            case .tackle: limit = 0.3
            case .slide: limit = 1.05
            case .dive: limit = 1.2
            case .stunned: limit = 0.55
            }
            if players[i].poseTime > limit { players[i].pose = .none }
        }

        switch phase {
        case .play:
            clock += dt * 2700 / halfSeconds
            if let o = ball.owner { stats[players[o].team].possession += dt }
            handleInputs(); thinkOwner(); keepers(); aiTackles()
            movePlayers(); moveBall(); contacts()
            if case .play = phase { bounds() }
            if case .play = phase { checkHalfEnd() }
        case .dead(let t, let r):
            movePlayers(); moveBall()
            if t <= 0 { setUp(r) } else { phase = .dead(t - dt, r) }
        case .restart(let r):
            handleInputs(); movePlayers()
            players[r.taker].pos = takerPos(r); players[r.taker].vel = V2(0, 0)
            ball.vel = V3(0, 0, 0)
            ball.pos = V3(r.spot.x, r.kind == .throwIn ? 2.15 : Field.ballR, r.spot.y)
            let wait = inputs[r.team] == nil ? 1.5 : 8.0
            if case .restart = phase, time - restartAt > wait { aiRestart(r) }
        case .goal(let t, let team, let scorer):
            movePlayers(); moveBall()
            if t <= 0 { setUp(Restart(kind: .kickoff, team: 1 - team, spot: V2(0, 0))) }
            else { phase = .goal(t - dt, team: team, scorer: scorer) }
        case .halftime(let t):
            movePlayers(); moveBall()
            if t <= 0 {
                half = 2; clock = 2700
                for i in players.indices { players[i].stamina = min(1, players[i].stamina + 0.3) }
                setUp(Restart(kind: .kickoff, team: 1, spot: V2(0, 0)))
            } else { phase = .halftime(t - dt) }
        case .fulltime:
            movePlayers(); moveBall()
        }
        for t in 0..<2 { if let i = inputs[t] { prev[t] = i } }
    }

    func checkHalfEnd() {
        let end = Double(half) * 2700
        guard clock > end, abs(ball.pos.x) < 28 || clock > end + 180 else { return }
        ball.owner = nil; ball.vel *= 0.3
        charging = [false, false]; charge = [0, 0]
        if half == 1 { events += [.whistle(2), .message("HALBZEIT")]; phase = .halftime(4) }
        else { events += [.whistle(3), .message("ABPFIFF")]; phase = .fulltime }
    }

    // MARK: Standards

    func stop(_ r: Restart, after: Double, message: String? = nil) {
        ball.owner = nil; intended = nil; passFrom = nil; shotLive = false
        charging = [false, false]; charge = [0, 0]
        if let m = message { events.append(.message(m)) }
        phase = .dead(after, r)
    }

    func takerPos(_ r: Restart) -> V2 {
        let f = players[r.taker].facing
        return r.kind == .throwIn ? r.spot : r.spot - f * 0.6
    }

    func setUp(_ restart: Restart) {
        var r = restart
        let d = dir(r.team)
        ball = Ball(); ball.pos = V3(r.spot.x, Field.ballR, r.spot.y)
        intended = nil; passFrom = nil; shotLive = false; threatSince = [nil, nil]
        predict(); positionPlayers()
        for i in players.indices {
            players[i].pose = .none; players[i].vel = V2(0, 0); players[i].touchBlock = 0
            let t = players[i].team, s = players[i].slot
            var p = players[i].target
            switch r.kind {
            case .kickoff:
                let h = Self.slots[s]
                p = V2((s == 0 ? -0.93 : -0.04 - (0.45 - h.x) * 0.55) * Field.hx, h.y * 26) * dir(t)
            case .corner where s != 0:
                let gx = d * Field.hx
                if t == r.team, s >= 5 || s == 2 || s == 3 { p = V2(gx - d * rng.range(5, 15), rng.range(-9, 9)) }
                else if t != r.team, s != 9 { p = V2(gx - d * rng.range(2, 12), rng.range(-9, 9)) }
            case .penalty where s != 0:
                p = V2(d * (Field.hx - rng.range(18, 23)), Self.slots[s].y * 24)
            default: break
            }
            if s == 0 { p = V2(-dir(t) * (Field.hx - (r.kind == .penalty ? 0.3 : 2)), 0) }
            players[i].pos = p
        }
        if r.kind == .goalKick { r.taker = idx(r.team, 0) }
        else if r.kind == .kickoff || r.kind == .penalty { r.taker = idx(r.team, 9) }
        else { r.taker = range(r.team).dropFirst().min { len(players[$0].pos - r.spot) < len(players[$1].pos - r.spot) }! }
        let gap = r.kind == .throwIn ? 3.0 : 9.3
        for i in range(1 - r.team) where !players[i].isKeeper {
            let v = players[i].pos - r.spot
            if len(v) < gap { players[i].pos = r.spot + (len(v) < 0.1 ? V2(-d, 0) : norm(v)) * gap }
            if r.kind == .kickoff { players[i].pos.x = dir(1 - r.team) * min(players[i].pos.x * dir(1 - r.team), -0.5) }
        }
        if r.kind == .kickoff { players[idx(r.team, 5)].pos = V2(-d * 7, -6 * d) }
        let look: V2
        switch r.kind {
        case .throwIn: look = V2(0, r.spot.y > 0 ? -1 : 1)
        case .corner: look = norm(V2(d * (Field.hx - 9), 0) - r.spot)
        case .kickoff: look = V2(-d, 0)
        default: look = norm(goal(attackedBy: r.team) - r.spot)
        }
        for i in players.indices { players[i].facing = norm(r.spot - players[i].pos); players[i].target = players[i].pos }
        players[r.taker].facing = look
        players[r.taker].pos = takerPos(r)
        ball.owner = r.taker; lastTouch = r.team; ownerSince = time
        controlled[r.team] = r.taker
        controlled[1 - r.team] = bestDefender(1 - r.team)
        charging = [false, false]; charge = [0, 0]
        restartAt = time
        phase = .restart(r)
        events.append(.cut)
        if r.kind == .kickoff || r.kind == .penalty || r.kind == .freeKick { events.append(.whistle(1)) }
    }

    func aiRestart(_ r: Restart) {
        let i = r.taker, d = dir(r.team)
        let mates = range(r.team).filter { $0 != i && !players[$0].isKeeper }
        switch r.kind {
        case .penalty: shoot(i, power: rng.range(0.35, 0.7), aim: rng.next() < 0.5 ? -0.8 : 0.8)
        case .kickoff: pass(i, to: idx(r.team, 5), kind: .ground)
        case .corner:
            let c = mates.filter { inBox(players[$0].pos, of: 1 - r.team) }
            if let m = c.max(by: { nearestOpponent($0) < nearestOpponent($1) }) { pass(i, to: m, kind: .lob) } else { shoot(i, power: 0.4, aim: 0) }
        case .throwIn:
            let m = mates.filter { len(players[$0].pos - r.spot) < 24 }.max { nearestOpponent($0) < nearestOpponent($1) }
            pass(i, to: m ?? mates.min { len(players[$0].pos - r.spot) < len(players[$1].pos - r.spot) }!, kind: .lob)
        case .freeKick where len(goal(attackedBy: r.team) - r.spot) < 27 && abs(r.spot.y) < 16:
            shoot(i, power: rng.range(0.55, 0.8), aim: rng.next() < 0.5 ? -0.8 : 0.8)
        case .freeKick, .goalKick:
            if let (m, k, _) = bestPass(i) { pass(i, to: m, kind: k) }
            else { pass(i, to: mates.max { players[$0].pos.x * d < players[$1].pos.x * d }!, kind: .lob) }
        }
    }

    // MARK: Eingaben

    func handleInputs() {
        for t in 0..<2 {
            guard let n = inputs[t] else { continue }
            let p = prev[t]
            let pass = n.pass && !p.pass, lob = n.lob && !p.lob, thr = n.through && !p.through
            let change = n.change && !p.change
            guard let c = controlled[t] else { controlled[t] = bestDefender(t); continue }
            if ball.owner == c, let e = early[t] {
                early[t] = nil
                switch e {
                case .pass(let k): if let m = passTarget(c, aim: len(n.move) > 0.2 ? norm(n.move) : players[c].facing, kind: k) { self.pass(c, to: m, kind: k); continue }
                case .shot(let v): if n.shoot { charging[t] = true; charge[t] = v } else { shoot(c, power: v, aim: n.move.y, finesse: n.change); charge[t] = 0; continue }
                }
            }
            if ball.owner == c {
                let aim = len(n.move) > 0.2 ? norm(n.move) : players[c].facing
                if case .restart(let r) = phase {
                    if r.team != t || time - restartAt < 0.35 { continue }
                    if r.kind != .kickoff, len(n.move) > 0.2, !charging[t] { players[c].facing = aim }
                }
                if pass || thr || lob {
                    var kind: PassKind = lob ? .lob : thr ? .through : .ground
                    if case .restart(let r) = phase, r.kind == .throwIn { kind = .lob }
                    if let m = passTarget(c, aim: aim, kind: kind) {
                        self.pass(c, to: m, kind: kind)
                        if n.change { players[c].runUntil = time + 2.8 }      // Doppelpass: Passgeber startet durch
                    }
                    charging[t] = false; charge[t] = 0
                } else if n.shoot && !p.shoot { charging[t] = true; charge[t] = 0 }
                else if charging[t] {
                    if n.shoot { charge[t] = min(1, charge[t] + Self.dt / 0.85) }
                    else {
                        var canShoot = true
                        if case .restart(let r) = phase, r.kind == .throwIn { canShoot = false }
                        if canShoot { shoot(c, power: charge[t], aim: n.move.y, finesse: n.change) }
                        charging[t] = false; charge[t] = 0
                    }
                } else if change, case .play = phase { sendRunner(c, aim: aim) }
            } else if intended == c, ball.owner == nil {
                // Der Ball ist unterwegs zu ihm: Aktion vormerken statt Spieler zu wechseln.
                if pass { early[t] = .pass(.ground) } else if thr { early[t] = .pass(.through) } else if lob { early[t] = .pass(.lob) }
                else if n.shoot && !p.shoot { early[t] = .shot(0) }
                else if n.shoot, case .shot(let v)? = early[t] { early[t] = .shot(min(1, v + Self.dt / 0.85)) }
                if case .shot(let v)? = early[t] { charge[t] = v }
                if change { controlled[t] = bestDefender(t, excluding: c); early[t] = nil }
            } else {
                charging[t] = false; charge[t] = 0; early[t] = nil
                guard case .play = phase else { continue }
                if pass || change { controlled[t] = bestDefender(t, excluding: c) }
                else if n.shoot && !p.shoot { startTackle(c) }
                else if lob { startSlide(c, len(n.move) > 0.2 ? norm(n.move) : players[c].facing) }
            }
        }
    }

    /// Schickt den Mitspieler in Blickrichtung in die Tiefe.
    func sendRunner(_ i: Int, aim: V2) {
        let t = players[i].team, d = dir(t)
        let m = range(t).dropFirst().filter { $0 != i && len(players[$0].pos - players[i].pos) < 38 && players[$0].slot >= 5 }
            .min { angleBetween(players[$0].pos - players[i].pos, aim) - players[$0].pos.x * d * 0.01 < angleBetween(players[$1].pos - players[i].pos, aim) - players[$1].pos.x * d * 0.01 }
        if let m { players[m].runUntil = time + 2.8 }
    }

    func bestDefender(_ t: Int, excluding: Int? = nil) -> Int {
        return range(t).filter { $0 != excluding && !players[$0].isKeeper }.min { cost($0) < cost($1) }!
        func cost(_ i: Int) -> Double {
            let v = ball.pos.flat - players[i].pos
            // Wer bereits überspielt ist, ist die schlechtere Wahl.
            return len(v) + (v.x * dir(t) < -1 ? 5 : 0)
        }
    }

    func passTarget(_ i: Int, aim: V2, kind: PassKind) -> Int? {
        return range(players[i].team).filter { $0 != i && !players[$0].isKeeper }.min { cost($0) < cost($1) }
        func cost(_ m: Int) -> Double {
            let v = players[m].pos - players[i].pos, dist = len(v)
            // Die Stickrichtung entscheidet; bei ähnlicher Richtung gewinnt der freie, erreichbare Mitspieler.
            let marked = max(0, 3 - nearestOpponent(m)) * 1.8
            let blocked = kind == .lob ? 0 : range(1 - players[i].team).map { max(0, 1.8 - distToSegment(players[$0].pos, players[i].pos + norm(v), players[m].pos)) }.max()! * 5
            return angleBetween(v, aim) * 26 + abs(dist - (kind == .ground ? 13 : 24)) * 0.35 + (dist < 4 ? 8 : 0) + marked + blocked
        }
    }

    // MARK: Schüsse und Pässe

    enum PassKind { case ground, through, lob }

    static let airDrag = 0.12, rollDrag = 0.5, rollStop = 0.7, g = 9.81

    func release(_ i: Int, _ v: V3, curve: Double = 0) {
        if case .restart = phase { phase = .play; ball.pos.y = max(ball.pos.y, Field.ballR) }
        ball.owner = nil; ball.vel = v; ball.curve = curve
        lastTouch = players[i].team; lastKicker = i
        players[i].touchBlock = 0.45; players[i].kickTime = 0; players[i].kickPower = clamp(len(v) / 30, 0.1, 1)
        if len(v.flat) > 0.1 { players[i].facing = norm(v.flat) }
        threatSince = [nil, nil]
        events.append(.kick(clamp(len(v) / 32, 0.15, 1)))
        predict()
    }

    func launch(_ d: Double, flight T: Double, rise: Double) -> (Double, Double) {
        let k = Self.airDrag
        return (d * k / (1 - exp(-k * T)), rise / T + Self.g * T / 2 + k * rise / 2)
    }

    func pass(_ i: Int, to m: Int, kind: PassKind) {
        let p = players[i], t = p.team, from = ball.pos.flat
        var isThrow = false
        if case .restart(let r) = phase, r.kind == .throwIn { isThrow = true }
        let d0 = len(players[m].pos - from)
        let lead = kind == .through ? V2(dir(t) * clamp(d0 * 0.4, 5, 11), 0) : V2(0, 0)
        let flight = isThrow ? clamp(d0 / 14, 0.5, 1.3) : 0.75 + d0 * 0.03
        let roll = d0 / 14
        var to = players[m].pos + players[m].vel * (kind == .lob ? flight : roll) * 0.85 + lead
        to.x = clamp(to.x, -Field.hx + 1.5, Field.hx - 1.5); to.y = clamp(to.y, -Field.hz + 1.5, Field.hz - 1.5)
        if isThrow { let v = to - from; if len(v) > 24 { to = from + norm(v) * 24 } }
        let press = clamp(1.8 - nearestOpponent(i), 0, 1)
        let err = (1.02 - p.passing * skill(t)) * (0.10 + 0.10 * press) * (kind == .lob ? 1.3 : 1) * (inputs[t] != nil ? 0.4 : 1)     // Passhilfe für Menschen
        let v = rotate(to - from, rng.gauss() * err), d = max(len(v), 2) * (1 + rng.gauss() * err * 0.6)
        if kind == .lob {
            let (h, up) = launch(d, flight: flight, rise: isThrow ? -1.2 : 0.7)
            release(i, V3(norm(v).x * h, up, norm(v).y * h))
        } else {
            let s = min((kind == .through ? 5.0 : 6.5) + Self.rollDrag * d + (inputs[t] != nil ? 2.8 : 1.0), 27)
            release(i, V3(norm(v).x * s, 0.4, norm(v).y * s))
        }
        intended = m; passFrom = i; shotLive = false
        // Passhilfe: Der direkt davorstehende Gegner kommt nicht mehr an den Ball.
        let late = ease(1 - t, [0.35, 0.25, 0], [0, 0, 0])
        if late > 0 { for o in range(1 - t) where len(players[o].pos - p.pos) < 3 { players[o].touchBlock = max(players[o].touchBlock, late) } }
        stats[t].passes += 1
        if inputs[t] != nil { controlled[t] = m }
    }

    /// `aim` -1...1 wählt die Torecke auf der Querachse, `power` bestimmt Tempo und Höhe.
    /// `finesse` = Schlenzer: langsamer, genauer und mit viel Effet.
    func shoot(_ i: Int, power: Double, aim: Double, finesse: Bool = false) {
        let p = players[i], t = p.team, from = ball.pos.flat
        let g = goal(attackedBy: t)
        let dist = len(g - from)
        let press = clamp(1.6 - nearestOpponent(i), 0, 1)
        let err = (1.08 - p.shooting * skill(t)) * (0.12 + 0.10 * press + 0.14 * power * power) * ease(t, [1.8, 1.4, 1.05], [1, 1, 1]) * (finesse ? 0.62 : 1)
        let corner = abs(aim) > 0.2 ? clamp(aim, -1, 1) * 3.05 : rng.range(-1.6, 1.6)
        let off = angleBetween(p.facing, g - from)
        let v = rotate(V2(g.x, corner) - from, rng.gauss() * err * (1 + off * 0.5))
        let speed = finesse ? 15.5 + 9 * power : 17 + 15 * power
        let T = dist / speed
        let height = 0.25 + 2.1 * power * power + abs(rng.gauss()) * err * dist * 0.35
        let (h, up) = launch(len(v), flight: T, rise: height)
        let curve = finesse ? (corner > from.y ? 0.3 : -0.3) * dir(t) : rng.range(-0.12, 0.12) * clamp(dist / 20, 0, 1)
        // Effet vorhalten, damit der Ball trotzdem am Ziel ankommt.
        let side = V2(-norm(v).y, norm(v).x) * (-0.5 * curve * h * T)
        release(i, V3(norm(v).x * h + side.x, up, norm(v).y * h + side.y), curve: curve)
        intended = nil; passFrom = nil; shotLive = true; shotDist = dist
        stats[t].shots += 1
        let endZ = from.y + v.y, endY = height
        if abs(endZ) < Field.goalHalf && endY < Field.goalHeight { stats[t].onTarget += 1 }
    }

    // MARK: Zweikämpfe

    func startTackle(_ i: Int) {
        guard !players[i].busy, time > players[i].nextTackle else { return }
        players[i].pose = .tackle; players[i].poseTime = 0; players[i].nextTackle = time + 0.7
        let v = ball.pos.flat - players[i].pos
        if len(v) < 2.5 { players[i].facing = norm(v); players[i].vel += norm(v) * 2 }
    }

    func startSlide(_ i: Int, _ d: V2) {
        guard !players[i].busy else { return }
        players[i].pose = .slide; players[i].poseTime = 0; players[i].slideHit = false
        players[i].facing = d; players[i].vel = d * max(7.5, len(players[i].vel) + 1)
    }

    func stun(_ i: Int) { players[i].pose = .stunned; players[i].poseTime = 0; players[i].touchBlock = 0.6; players[i].vel *= 0.3 }

    func foul(by i: Int, at p: V2) {
        let t = players[i].team
        stats[t].fouls += 1
        let pen = inBox(p, of: t)
        let spot = pen ? V2(-dir(t) * (Field.hx - 11), 0) : V2(clamp(p.x, -51, 51), clamp(p.y, -33, 33))
        events.append(.whistle(1))
        stop(Restart(kind: pen ? .penalty : .freeKick, team: 1 - t, spot: spot), after: 1.5, message: pen ? "ELFMETER" : "FREISTOSS")
    }

    func duels() {
        guard let o = ball.owner, !(players[o].isKeeper && inBox(players[o].pos, of: players[o].team)) else { return }
        let b = ball.pos.flat
        for i in range(1 - players[o].team) {
            let p = players[i]
            let calm = isHuman(i) && inputs[p.team]!.shield, guarded = isHuman(o) && inputs[players[o].team]!.shield
            if p.pose == .tackle, len(b - p.pos) < (calm ? 1.35 : 1.0) {
                let behind = dot(norm(p.pos - players[o].pos), players[o].facing) < -0.3
                let win = 0.52 + (p.defending * skill(p.team) - players[o].dribbling * skill(players[o].team)) * 0.7 - (behind ? 0.25 : 0)
                    - ease(p.team, [0.28, 0.18, 0.05], [0, 0, 0]) + ease(players[o].team, [0.2, 0.12, 0], [0, 0, 0])
                    + (calm ? 0.12 : 0) - (guarded ? 0.25 : 0)
                players[i].pose = .none
                events.append(.tackle)
                if rng.next() < win {
                    stun(o)
                    lastTouch = p.team
                    if rng.next() < 0.6 { gain(i) } else { loose(p.facing * rng.range(3, 7) + V2(rng.gauss(), rng.gauss()) * 1.5) }
                } else if behind && rng.next() < 0.18 { foul(by: i, at: b) }
                else { stun(i) }
                return
            }
            if p.pose == .slide, p.poseTime < 0.6, !p.slideHit {
                if len(b - (p.pos + p.facing * 0.5)) < 0.85 {
                    players[i].slideHit = true; events.append(.tackle)
                    lastTouch = p.team; stun(o)
                    loose(p.facing * rng.range(6, 11)); return
                } else if len(players[o].pos - p.pos) < 0.65 {
                    players[i].slideHit = true; stun(o); foul(by: i, at: players[o].pos); return
                }
            }
        }
    }

    func loose(_ v: V2) { ball.owner = nil; ball.vel = V3(v.x, 0.8, v.y); ball.curve = 0; intended = nil; passFrom = nil }

    func gain(_ i: Int) {
        let t = players[i].team
        if let f = passFrom, players[f].team == t, f != i { stats[t].completed += 1 }
        if let f = passFrom, players[f].team != t { events.append(.badPass(f)) }
        ball.owner = i; ball.curve = 0
        events.append(.control(i))
        lastTouch = t; intended = nil; passFrom = nil; shotLive = false
        ownerSince = time; nextThink = time + rng.range(0.15, 0.4)
        dribbleDir = players[i].facing
        if inputs[t] != nil { controlled[t] = i }
        if inputs[1 - t] != nil, let c = controlled[1 - t], len(players[c].pos - players[i].pos) > 14 { controlled[1 - t] = bestDefender(1 - t) }
    }

    // MARK: Bewegung

    func movePlayers() {
        let dt = Self.dt
        for i in players.indices {
            var p = players[i]
            let t = p.team
            var want = V2(0, 0), sprint = p.sprint
            var manual = false
            if isHuman(i), case .play = phase, let n = inputs[t] {
                // Ohne Eingabe läuft er einem freien Ball selbst entgegen (z. B. als Passempfänger).
                if len(n.move) > 0.15 || ball.owner != nil { want = n.move; sprint = n.sprint; manual = true }
            }
            // Menschlicher Sprint (R1/R2/Shift) zieht spürbar davon, kostet aber mehr Ausdauer.
            let turbo = manual && sprint && p.stamina > 0.05
            let top = (turbo ? 8.6 + p.pace * 1.9 : sprint && p.stamina > 0.05 ? 7.0 + p.pace * 1.9 : 5.6) * (0.88 + 0.12 * p.stamina)
                * (ball.owner == i ? (turbo ? 0.95 : 0.92) : 1) * (inputs[t] == nil ? skill(t) : 1)
            if manual { want = (len(want) > 1 ? norm(want) : want) * top }
            else if ball.owner == i, case .play = phase { want = p.isKeeper ? V2(0, 0) : dribbleDir * top }
            else {
                let v = p.target - p.pos, d = len(v)
                want = d < 0.25 ? V2(0, 0) : norm(v) * min(top, d * 3)
            }
            var stance = false
            if manual, let n = inputs[t], n.shield { want *= turbo ? 0.8 : 0.62; stance = ball.owner != i }
            var accel = turbo ? 20.0 : sprint ? 15.0 : 19.0
            switch p.pose {
            case .none: break
            case .tackle: accel = 8
            case .slide: want = V2(0, 0); accel = p.poseTime < 0.45 ? 5 : 16
            case .dive: want = V2(0, 0); accel = p.poseTime < 0.45 ? 0 : 14
            case .stunned: want = V2(0, 0); accel = 9
            }
            let dv = want - p.vel, l = len(dv)
            p.vel += l > accel * dt ? dv / l * accel * dt : dv
            p.pos += p.vel * dt
            p.pos.x = clamp(p.pos.x, -Field.hx - 3, Field.hx + 3); p.pos.y = clamp(p.pos.y, -Field.hz - 2.5, Field.hz + 2.5)
            let s = len(p.vel)
            if p.pose == .none || p.pose == .tackle {
                let look = s > 1.2 && !stance && !(p.isKeeper && s < 4) ? norm(p.vel) : norm(ball.pos.flat - p.pos)
                if ball.owner != i || s > 0.6 { p.facing = norm(p.facing + look * min(1, 11 * dt)) }
                if len(p.facing) < 0.5 { p.facing = look }
            }
            p.stamina = clamp(p.stamina + dt * (turbo && s > 6 ? -0.055 : sprint && s > 6 ? -0.035 : s < 3 ? 0.03 : 0.012), 0, 1)
            players[i] = p
        }
        for i in players.indices {
            for j in (i + 1)..<22 where i < 21 {
                let v = players[j].pos - players[i].pos, d = len(v)
                if d < 0.7, d > 0.001 { let c = v / d * (0.7 - d) / 2; players[i].pos -= c; players[j].pos += c }
            }
        }
    }

    static func advance(_ b: inout Ball, _ dt: Double) -> Double {
        var bounce = 0.0
        if b.pos.y > Field.ballR + 0.02 || b.vel.y > 0.5 {
            b.vel.y -= g * dt
            let side = V2(-b.vel.z, b.vel.x) * b.curve
            b.vel += (V3(side.x, 0, side.y) - b.vel * airDrag) * dt
        } else {
            let s = len(b.vel.flat)
            let f = s > 0.01 ? max(0, s - (s * rollDrag + rollStop) * dt) / s : 0
            b.vel = V3(b.vel.x * f, 0, b.vel.z * f); b.pos.y = Field.ballR
        }
        b.pos += b.vel * dt
        if b.pos.y < Field.ballR {
            b.pos.y = Field.ballR
            if b.vel.y < -1 { bounce = -b.vel.y; b.vel = V3(b.vel.x * 0.8, -b.vel.y * 0.55, b.vel.z * 0.8); b.curve *= 0.3 } else { b.vel.y = 0 }
        }
        return bounce
    }

    func moveBall() {
        let dt = Self.dt
        if let o = ball.owner {
            let p = players[o], held = p.isKeeper && inBox(p.pos, of: p.team)
            let s = len(p.vel)
            let touch = held ? 0.38 : 0.5 + 0.05 * s + 0.22 * (s / 8) * abs(sin(time * 7))
            let to = p.pos + p.facing * touch
            var v = (to - ball.pos.flat) * 16
            if len(v) > 16 { v = norm(v) * 16 }
            ball.vel = V3(v.x, 0, v.y)
            ball.pos += ball.vel * dt
            let y = held ? 1.15 : Field.ballR
            ball.pos.y += (y - ball.pos.y) * min(1, 12 * dt)
            return
        }
        let before = ball.pos
        let b = Self.advance(&ball, dt)
        if b > 1.5 { events.append(.bounce(min(1, b / 10))) }
        goalFrame(before)
    }

    func goalFrame(_ before: V3) {
        let ax = abs(ball.pos.x), sx = ball.pos.x < 0 ? -1.0 : 1.0
        guard ax > Field.hx - 0.4 else { return }
        let r = 0.17
        if ball.pos.y < Field.goalHeight + r {
            for z in [-Field.goalHalf, Field.goalHalf] {
                let v = ball.pos.flat - V2(sx * Field.hx, z), d = len(v)
                if d < r, d > 0.001, dot(ball.vel.flat, v) < 0 {
                    let n = v / d, vn = dot(ball.vel.flat, n)
                    ball.vel -= V3(n.x, 0, n.y) * vn * 1.65
                    let q = V2(sx * Field.hx, z) + n * r
                    ball.pos.x = q.x; ball.pos.z = q.y
                    ball.curve = 0; events.append(.post)
                }
            }
        }
        if abs(ball.pos.z) < Field.goalHalf {
            let v = V2(ball.pos.x - sx * Field.hx, ball.pos.y - Field.goalHeight), d = len(v)
            let vel = V2(ball.vel.x, ball.vel.y)
            if d < r, d > 0.001, dot(vel, v) < 0 {
                let n = v / d, vn = dot(vel, n)
                ball.vel -= V3(n.x, n.y, 0) * vn * 1.65
                ball.pos.x = sx * Field.hx + n.x * r; ball.pos.y = Field.goalHeight + n.y * r
                ball.curve = 0; events.append(.post)
            }
        }
        // Netz: hält den Ball innen, bremst ihn außen.
        let inside = abs(before.z) < Field.goalHalf && before.y < Field.goalHeight
        if ax > Field.hx + 0.2, ax < Field.hx + Field.goalDepth + 0.5, inside {
            if ax > Field.hx + Field.goalDepth - 0.1 { ball.pos.x = sx * (Field.hx + Field.goalDepth - 0.1); ball.vel.x *= -0.1; ball.vel.z *= 0.4 }
            if abs(ball.pos.z) > Field.goalHalf - 0.12 { ball.pos.z = (ball.pos.z < 0 ? -1 : 1) * (Field.goalHalf - 0.12); ball.vel.z *= -0.1 }
            if ball.pos.y > Field.goalHeight - 0.12 { ball.pos.y = Field.goalHeight - 0.12; ball.vel.y = 0 }
        }
    }

    func bounds() {
        let p = ball.pos
        if abs(p.x) > Field.hx + Field.ballR {
            let side = p.x > 0 ? 1.0 : -1.0
            let attacker = dir(0) == side ? 0 : 1
            if abs(p.z) < Field.goalHalf, p.y < Field.goalHeight {
                score[attacker] += 1
                let own = players[lastKicker].team != attacker
                scorers.append((attacker, players[lastKicker].name + (own ? " (ET)" : ""), minute))
                ball.owner = nil; intended = nil; passFrom = nil; shotLive = false
                charging = [false, false]; charge = [0, 0]
                events += [.goal(attacker), .whistle(1)]
                phase = .goal(6, team: attacker, scorer: own ? idx(attacker, 9) : lastKicker)
                return
            }
            if shotLive {
                let wide = abs(p.z) > 9 || p.y > 6
                if shotDist < 19 && lastTouch == attacker { events += [.sitter, .nearMiss] } else if wide { events.append(.wild) } else { events.append(.nearMiss) }
            } else if let f = passFrom { events.append(.badPass(f)) }
            if lastTouch == attacker {
                stop(Restart(kind: .goalKick, team: 1 - attacker, spot: V2(side * (Field.hx - 5.5), p.z > 0 ? 5 : -5)), after: 1.2)
            } else {
                stats[attacker].corners += 1
                stop(Restart(kind: .corner, team: attacker, spot: V2(side * (Field.hx - 0.3), (p.z > 0 ? 1 : -1) * (Field.hz - 0.3))), after: 1.2, message: "ECKE")
            }
        } else if abs(p.z) > Field.hz + Field.ballR {
            if let f = passFrom { events.append(.badPass(f)) }
            stop(Restart(kind: .throwIn, team: 1 - lastTouch, spot: V2(clamp(p.x, -51, 51), p.z > 0 ? Field.hz : -Field.hz)), after: 0.9)
        }
    }

    // MARK: Ballkontakte

    func contacts() {
        if ball.owner != nil { duels(); return }
        let b = ball.pos, bv = ball.vel
        let order = players.indices.filter { players[$0].touchBlock <= 0 && len(players[$0].pos - b.flat) < 1.7 }
            .sorted { len(players[$0].pos - b.flat) < len(players[$1].pos - b.flat) }
        for i in order {
            let p = players[i], d = len(p.pos - b.flat)
            if p.isKeeper, inBox(p.pos, of: p.team) { if keeperTouch(i) { return }; continue }
            if p.pose == .slide {
                if d < 1.0, b.y < 0.7 { lastTouch = p.team; players[i].touchBlock = 0.5; loose(p.facing * rng.range(5, 9)); events.append(.tackle); return }
                continue
            }
            if p.pose == .stunned { continue }
            let rel = len(bv.flat - p.vel)
            if b.y < 1.25, d < 0.8 {
                let mate = intended.map { players[$0].team == p.team } ?? false
                if shotLive && players[lastKicker].team == p.team && rel > 12 { players[i].touchBlock = 0.4; continue }
                // Gegen Menschen fangen Computerspieler weniger Pässe ab.
                let reach = passFrom != nil && !mate ? ease(p.team, [0.45, 0.6, 0.85], [1, 1, 1]) : 1
                let chance = mate || rel < 9 ? 0.97 : clamp(1.25 - rel / 26, 0.2, 0.9) * (0.7 + 0.3 * p.defending) * reach
                if rng.next() < (mate ? chance : min(chance, reach)), rel < 21 { gain(i); return }
                players[i].touchBlock = 0.5
                if rng.next() < 0.6 * reach {     // abgefälscht
                    lastTouch = p.team; shotLive = false; intended = nil; passFrom = nil
                    let v = rotate(bv.flat, rng.gauss() * 0.9) * rng.range(0.25, 0.6)
                    ball.vel = V3(v.x, rng.range(0.5, 4), v.y); ball.curve = 0
                    return
                }
            } else if b.y < 2.5, b.y >= 1.25, d < 0.85 {
                header(i); return
            }
        }
    }

    func header(_ i: Int) {
        let p = players[i], t = p.team, g = goal(attackedBy: t), from = ball.pos.flat
        let h = ball.pos.y
        players[i].touchBlock = 0.5; players[i].headTime = 0
        if len(g - from) < 15 {
            let aim = V2(g.x, rng.range(-3.2, 3.2) + rng.gauss() * 1.3) - from
            let s = rng.range(12, 18), T = len(aim) / s
            release(i, V3(norm(aim).x * s, (rng.range(0.3, 2.3) + abs(rng.gauss()) * 0.4 - h) / T + Self.g * T / 2, norm(aim).y * s))
            players[i].kickTime = 10; shotLive = true; shotDist = 20; intended = nil; passFrom = nil
            stats[t].shots += 1
        } else if len(g - from) > 75 {
            release(i, V3(dir(t) * rng.range(8, 13), rng.range(4, 7), rng.range(-7, 7)))
            players[i].kickTime = 10; intended = nil; passFrom = nil; shotLive = false
        } else {
            // Brust-/Kopfannahme: Ball fällt vor die Füße.
            lastTouch = t; lastKicker = i; players[i].touchBlock = 0.12
            let v = p.vel * 0.8 + p.facing * 0.8
            ball.vel = V3(v.x, -1, v.y); ball.curve = 0
        }
    }

    // MARK: Torhüter

    func keepers() {
        for t in 0..<2 {
            let i = idx(t, 0)
            guard ball.owner == nil, !players[i].busy else { continue }
            let p = players[i], gx = -dir(t) * Field.hx, v = ball.vel
            guard v.x * -dir(t) > 5 else { threatSince[t] = nil; continue }
            let time0 = (p.pos.x - ball.pos.x) / v.x, tg = (gx - ball.pos.x) / v.x
            guard tg > 0, tg < 1.5 else { continue }
            let zGoal = ball.pos.z + v.z * tg
            guard abs(zGoal) < Field.goalHalf + 0.7 else { continue }
            if threatSince[t] == nil { threatSince[t] = time }
            guard time - threatSince[t]! > 0.27 - 0.1 * p.keeping * skill(t), time0 > 0 else { continue }
            let z = ball.pos.z + v.z * time0
            let y = max(0.1, ball.pos.y + v.y * time0 - Self.g / 2 * time0 * time0)
            let dz = z - p.pos.y
            players[i].target = V2(p.pos.x, z); players[i].sprint = true
            if abs(dz) > 0.75, time0 < 0.55, y < 3 {
                players[i].pose = .dive; players[i].poseTime = 0
                players[i].diveDir = V2(0, dz < 0 ? -1 : 1); players[i].diveHeight = clamp(y, 0.2, 2.3)
                let s = min(abs(dz) / max(time0, 0.12), 2.7 + 1.6 * p.keeping * skill(t))
                players[i].vel = V2(0, dz < 0 ? -s : s)
            }
        }
    }

    func keeperTouch(_ i: Int) -> Bool {
        let p = players[i], b = ball.pos, diving = p.pose == .dive
        let along = diving ? dot(b.flat - p.pos, p.diveDir) : abs(b.z - p.pos.y)
        guard abs(b.x - p.pos.x) < 0.65, along > -0.6, along < (diving ? 1.45 : 0.8), b.y < 2.55 else { return false }
        let s = len(ball.vel)
        let shot = shotLive && players[lastKicker].team != p.team
        let stretch = clamp(along / 1.45, 0, 1)
        if s > 12, rng.next() > 0.91 + ease(1 - p.team, [0.07, 0.04, 0], [0, 0, 0]) - 0.4 * stretch * (1.3 - p.keeping) - (s > 27 ? 0.12 : 0) { players[i].touchBlock = 0.4; return false }
        if shot { stats[p.team].saves += 1; events.append(.save) }
        lastTouch = p.team
        if s < 15 || rng.next() < 0.55 - 0.45 * stretch { gain(i) }
        else {
            players[i].touchBlock = 0.6
            let out = b.z - p.pos.y < 0 ? -1.0 : 1.0
            loose(V2(dir(p.team) * rng.range(-11, 5), out * rng.range(5, 10)))
            ball.vel.y = rng.range(0.5, 4)
        }
        return true
    }
}
