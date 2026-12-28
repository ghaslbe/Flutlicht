import Foundation
import MatchCore

// Simuliert komplette Partien Computer gegen Computer und prüft Regeln sowie Balance.
// Aufruf: SimCheck [Partien] [Schwierigkeit] [fuzz [solo]]. solo: nur Team 0 ist menschlich, bot: es spielt vernünftig statt zufällig. Partien sind unabhängig und laufen auf bis zu 6 Kernen.
let args = CommandLine.arguments
struct Report { var sum = [String: Double](), failures = [String](), result = "" }

/// `fuzz`: Team 0 und bei jeder zweiten Partie auch Team 1 bekommen zufällige Tastendrücke wie von Menschen.
func play(_ k: Int, difficulty: Int, fuzz: Bool) -> Report {
    var r = Report()
    let m = Match(home: TeamInfo.all[0], away: TeamInfo.all[1], human: [fuzz, fuzz && k % 2 == 1 && !args.contains("solo")], difficulty: difficulty, seed: UInt64(k + 1))
    var steps = 0, idle = 0, playSteps = 0
    var last = m.ball.pos
    while true {
        if case .fulltime = m.phase { break }
        if args.contains("bot"), steps % 24 == 0, m.inputs[0] != nil, let c = m.controlled[0] {
            // Durchschnittlicher Spieler: reagiert nur alle 0,2 s, zielt grob, trifft einfache Entscheidungen.
            var i = PadInput()
            let p = m.players[c], goal = V2(m.dir(0) * Field.hx, 0), d = len(goal - p.pos)
            let near = m.players.filter { $0.team == 1 }.map { len($0.pos - p.pos) }.min()!
            let to = (m.ball.owner == c ? goal : m.ball.pos.flat) - p.pos
            i.move = norm(norm(to) + V2(.random(in: -0.4...0.4), .random(in: -0.4...0.4)))
            i.sprint = near > 3 || m.ball.owner != c
            let r = Double.random(in: 0...1)
            if m.ball.owner == c {
                if d < 22 { i.shoot = m.charge[0] < 0.35 } else if near < 3, r < 0.35 { i.pass = true } else if r < 0.03 { i.through = true }
            } else if len(to) < 1.6, r < 0.5 { i.shoot = true } else if len(to) > 16, r < 0.2 { i.change = true }
            m.inputs[0] = i
        } else if fuzz, !args.contains("bot"), steps % 12 == 0 {
            for t in 0..<2 where m.inputs[t] != nil && Double.random(in: 0...1) < 0.4 {
                var i = PadInput()
                let a = Double.random(in: 0...(2 * .pi))
                if Double.random(in: 0...1) < 0.85 { i.move = V2(cos(a), sin(a)) }
                i.sprint = .random(); i.pass = Int.random(in: 0..<6) == 0; i.shoot = Int.random(in: 0..<4) == 0
                i.lob = Int.random(in: 0..<10) == 0; i.through = Int.random(in: 0..<10) == 0; i.change = Int.random(in: 0..<6) == 0; i.shield = Int.random(in: 0..<6) == 0
                m.inputs[t] = i
            }
        }
        m.step(); steps += 1
        for e in m.events {
            switch e {
            case .cut: if case .restart(let q) = m.phase { r.sum["Standard \(q.kind)", default: 0] += 1 }
            case .badPass: r.sum["Fehlpass", default: 0] += 1
            case .sitter: r.sum["Großchance vergeben", default: 0] += 1
            case .wild: r.sum["Weit daneben", default: 0] += 1
            case .post: r.sum["Pfosten", default: 0] += 1
            case .card(_, let c): r.sum["Karte \(c)", default: 0] += 1
            case .message(let s): r.sum[s, default: 0] += 1
            default: break
            }
        }
        m.events.removeAll()
        if case .play = m.phase { playSteps += 1 }
        idle = len(m.ball.pos - last) < 1e-4 ? idle + 1 : 0
        last = m.ball.pos
        if idle == 120 * 20 { r.failures.append("Partie \(k): Ball steht 20 s still, Phase \(m.phase)") }
        if !m.ball.pos.x.isFinite || m.players.contains(where: { !$0.pos.x.isFinite }) { r.failures.append("Partie \(k): NaN"); break }
        if steps > 120 * 1200 { r.failures.append("Partie \(k): endet nicht"); break }
    }
    r.result = "\(m.score[0]):\(m.score[1])"
    if m.scorers.count != m.score[0] + m.score[1] { r.failures.append("Partie \(k): Torliste falsch") }
    func add(_ key: String, _ v: Double) { r.sum[key, default: 0] += v }
    add("Tore", Double(m.score[0] + m.score[1])); add("Heimtore", Double(m.score[0])); add("Passquote Heim %", 100 * Double(m.stats[0].completed) / Double(max(1, m.stats[0].passes))); add("Schüsse Gast", Double(m.stats[1].shots)); add("Ballbesitz Gast %", 100 * m.stats[1].possession / (m.stats[0].possession + m.stats[1].possession))
    add("Spielanteil", Double(playSteps) / Double(steps))
    for s in m.stats {
        add("Schüsse", Double(s.shots)); add("aufs Tor", Double(s.onTarget)); add("Paraden", Double(s.saves))
        add("Pässe", Double(s.passes)); add("angekommen", Double(s.completed)); add("Fouls", Double(s.fouls)); add("Ecken", Double(s.corners))
    }
    return r
}

// Elfmeter-Statistik: SimCheck 400 1 elfer [solo]. solo: Team 0 schießt als Mensch halbhoch in die Ecke.
if args.contains("elfer") {
    let n = Int(args[1])!, solo = args.contains("solo")
    var hit = 0, held = 0
    for k in 0..<n {
        let m = Match(home: TeamInfo.all[0], away: TeamInfo.all[1], human: [solo, false], difficulty: Int(args[2])!, seed: UInt64(k + 1))
        m.step(); m.provoke(.penalty, team: 0)
        var flown = false, saved = false
        for _ in 0..<120 * 20 {
            if solo, let q = m.penalty {
                var i = PadInput(); i.move = V2(abs(q.aim.x) < 2.7 ? (k % 2 == 0 ? 1 : -1) : 0, 0)
                i.shoot = q.stage == .aim && q.t > 0.8 && q.power < 0.6; m.inputs[0] = i
            }
            m.step()
            if m.events.contains(where: { if case .save = $0 { return true }; return false }) { saved = true }
            m.events.removeAll()
            if m.penalty?.stage == .flight { flown = true } else if flown { break }
        }
        if m.score[0] == 1 { hit += 1 } else if saved { held += 1 }
    }
    print("Elfmeter: \(hit * 100 / n) % drin, \(held * 100 / n) % gehalten, \((n - hit - held) * 100 / n) % verschossen")
    exit(0)
}

let n = args.count > 1 ? Int(args[1])! : 60, difficulty = args.count > 2 ? Int(args[2])! : 1, fuzz = args.contains("fuzz")
let start = Date()
var reports = [Report?](repeating: nil, count: n)
let lock = NSLock()
let queue = OperationQueue()
queue.maxConcurrentOperationCount = min(6, max(1, ProcessInfo.processInfo.activeProcessorCount - 2))
for k in 0..<n {
    queue.addOperation {
        let r = play(k, difficulty: difficulty, fuzz: fuzz)
        lock.lock(); reports[k] = r; lock.unlock()
    }
}
queue.waitUntilAllOperationsAreFinished()
let done = reports.compactMap { $0 }
print(done.map(\.result).joined(separator: " "))
var sum = [String: Double]()
for r in done { sum.merge(r.sum, uniquingKeysWith: +) }
for (k, v) in sum.sorted(by: { $0.key < $1.key }) { print("\(k): \(String(format: "%.2f", v / Double(n))) pro Partie") }
print("Laufzeit \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
let failures = done.flatMap(\.failures)
print(failures.isEmpty && done.count == n ? "OK: keine Fehler" : failures.joined(separator: "\n"))
exit(failures.isEmpty && done.count == n ? 0 : 1)
