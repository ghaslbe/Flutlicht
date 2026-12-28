import AVFoundation
import MatchCore

/// Stadionton und Kommentator aus Resources/audio. Fehlen Dateien, springt synthetischer Ersatz ein.
final class Sound {
    private enum Line: Int { case name, info, chance, big }     // Vorrang: Wichtigeres unterbricht

    private let engine = AVAudioEngine(), mono = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private let voice = AVAudioPlayerNode()
    private var beds: [String: AVAudioPlayerNode] = [:], bedLevel: [String: Float] = [:], song = "chant", nextSong = Date().addingTimeInterval(35)
    private var pool: [AVAudioPlayerNode] = [], next = 0
    private var files: [String: AVAudioPCMBuffer] = [:]
    private var speakingUntil = Date.distantPast, speaking = Line.name, lastName = Date.distantPast, lastJoke = Date.distantPast, lastTalk = Date(), lastLine: [String: String] = [:], used: [String: Set<String>] = [:], toldFacts = Set<String>()
    private let queue = DispatchQueue(label: "sound")
    private var off = false, serious = false
    /// Diagnose: `--log-voice` schreibt mit, was der Sprecher sagt, und bleibt dabei stumm.
    private static let log = CommandLine.arguments.contains("--log-voice")
    private let born = Date()

    func toggleMute() { queue.async { self.off.toggle(); self.engine.mainMixerNode.outputVolume = self.off ? 0 : 0.9 } }

    init() { queue.async { self.setUp() } }

    private func setUp() {
        if let dir = Bundle.main.resourceURL?.appendingPathComponent("audio"),
           let list = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for u in list {
                guard let f = try? AVAudioFile(forReading: u), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil else { continue }
                files[u.deletingPathExtension().lastPathComponent] = b
            }
        }
        synthesize()
        for key in ["crowd", "chant", "chant_1", "chant_2", "clap", "hush", "menu"] {
            guard let b = files[key] else { continue }
            let n = AVAudioPlayerNode(); beds[key] = n
            engine.attach(n); engine.connect(n, to: engine.mainMixerNode, format: b.format); n.volume = 0
        }
        engine.attach(voice); engine.connect(voice, to: engine.mainMixerNode, format: mono); voice.volume = 1
        for _ in 0..<10 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: mono); pool.append(p) }
        engine.mainMixerNode.outputVolume = Self.log ? 0 : 0.9
        guard (try? engine.start()) != nil else { return }
        for (key, n) in beds { n.scheduleBuffer(files[key]!, at: nil, options: .loops); n.play() }
    }

    private func synthesize() {
        func make(_ key: String, _ s: Double, _ f: (Double) -> Double) {
            guard files[key] == nil else { return }
            let n = Int(s * 44100), b = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(n))!
            b.frameLength = AVAudioFrameCount(n)
            for i in 0..<n { b.floatChannelData![0][i] = Float(max(-1, min(1, f(Double(i) / 44100)))) }
            files[key] = b
        }
        func noise(_ lo: Double, _ hi: Double) -> () -> Double {
            var a = 0.0, b = 0.0, c = 0.0
            return { let w = Double.random(in: -1...1); a += (w - a) * hi; b += (a - b) * hi; c += (b - c) * lo; return (b - c) * 3 }
        }
        func thump(_ t: Double) -> Double { sin(2 * .pi * (70 + 130 * exp(-t * 45)) * t) * exp(-t * 32) + .random(in: -0.35...0.35) * exp(-t * 160) }
        func pfiff(_ t: Double, _ d: Double) -> Double { sin(2 * .pi * 2850 * t + 5 * sin(2 * .pi * 38 * t)) * 0.4 * min(1, t * 60) * min(1, (d - t) * 30) }
        make("kick", 0.16, thump); make("pass", 0.16, thump)
        make("bounce", 0.12) { sin(2 * .pi * 85 * $0) * exp(-$0 * 45) * 0.7 }
        make("post", 0.7) { (sin(2 * .pi * 740 * $0) + 0.6 * sin(2 * .pi * 1130 * $0)) * exp(-$0 * 8) * 0.45 }
        make("whistle", 0.4) { pfiff($0, 0.4) }; make("whistle_long", 1.1) { pfiff($0, 1.1) }
        let r = noise(0.03, 0.14); make("roar", 5) { r() * min(1, $0 * 5) * exp(-max(0, $0 - 1.5) * 0.8) * 1.6 }
        let g = noise(0.02, 0.07); make("groan", 1.8) { g() * min(1, $0 * 6) * exp(-$0 * 1.6) * 1.8 }
        make("heart", 0.6) { t in func b(_ x: Double) -> Double { x < 0 ? 0 : sin(2 * .pi * 52 * x) * exp(-x * 22) }; return (b(t) + 0.7 * b(t - 0.24)) * 0.95 }
        let q = noise(0.03, 0.12); make("scream_0", 1.2) { q() * min(1, $0 * 14) * exp(-$0 * 2.4) * 2 }
        make("rise_0", 4) { q() * pow(min(1, $0 / 2.5), 2) * exp(-max(0, $0 - 2.6) * 1.8) * 1.4 }
        make("boo_0", 3) { t in (q() * 0.8 + sin(2 * .pi * 2300 * t + 9 * sin(2 * .pi * 7 * t)) * 0.12) * min(1, t * 3) * min(1, (3 - t) * 1.2) }
        let bed = noise(0.02, 0.09); make("crowd", 12) { bed() * (0.75 + 0.15 * sin(2 * .pi * $0 / 4)) }
    }

    private func play(_ key: String, _ v: Float) {
        guard engine.isRunning, let b = files[key], b.format == mono else { return }
        if Self.log, key.hasPrefix("scream") || key.hasPrefix("rise") || key.hasPrefix("boo") || key.hasPrefix("roar") || key.hasPrefix("groan") || key.hasPrefix("applause") || key == "away_roar" { print(String(format: "%6.1f s  Publikum: ", Date().timeIntervalSince(born)) + key); fflush(stdout) }
        let p = pool[next]; next = (next + 1) % pool.count
        p.stop(); p.volume = v; p.scheduleBuffer(b); p.play()
    }

    // MARK: Kommentator

    private static func slug(_ s: String) -> String {
        var t = s.lowercased()
        for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")] { t = t.replacingOccurrences(of: a, with: b) }
        return t.replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
    }

    private func pick(_ prefix: String) -> String? {
        // Erst wiederholen, wenn alle Sätze dieser Art dran waren; auch über Partien hinweg.
        let all = files.keys.filter { $0.hasPrefix(prefix + "_") }
        var fresh = all.filter { !(used[prefix]?.contains($0) ?? false) }
        if fresh.isEmpty { fresh = all.count > 1 ? all.filter { $0 != lastLine[prefix] } : all; used[prefix] = [] }
        let k = fresh.randomElement()
        if let k { used[prefix, default: []].insert(k) }
        lastLine[prefix] = k
        return k
    }

    /// Sprüche kommen nur ab und zu, sonst nutzen sie sich schnell ab.
    private func joke(_ prefix: String, _ chance: Double, _ p: Line) {
        guard Date().timeIntervalSince(lastJoke) > (p == .chance ? 3 : 9), .random(in: 0...1) < chance else { return }
        lastJoke = Date(); say([pick(prefix)], p)
    }

    /// Spielername plus Frotzelei.
    private func roast(_ name: String) {
        guard Date().timeIntervalSince(lastJoke) > 9 else { return }
        lastJoke = Date(); say(["name_" + Self.slug(name), pick("roast")], .info, pause: 0.25)
    }

    /// „Wussten Sie, dass …“ zum Spieler am Ball; jede Anekdote nur einmal, bis fast alle erzählt sind.
    private func fact(_ name: String) -> Bool {
        let mine = files.keys.filter { $0.hasPrefix("fact_" + Self.slug(name) + "_") && !toldFacts.contains($0) }
        guard let k = mine.randomElement(), Date().timeIntervalSince(lastJoke) > 9 else { return false }
        toldFacts.insert(k); if toldFacts.count > 40 { toldFacts = [k] }
        lastJoke = Date(); say([k], .info)
        return true
    }

    /// Sachliche Kommentare, die zum aktuellen Spielverlauf passen.
    private static func situation(_ m: Match, _ p: Player) -> [String] {
        let diff = abs(m.score[0] - m.score[1]), a = m.stats[0].possession, b = m.stats[1].possession
        var out: [String] = []
        if m.minute < 15 { out.append("early") }
        if m.minute > 20, max(a, b) / max(1, a + b) > 0.58 { out.append("possession") }
        if m.minute > 30, m.score == [0, 0], m.stats[0].shots + m.stats[1].shots >= 7 { out.append("noluck") }
        if p.stamina < 0.35 { out.append("tired") }
        if m.minute > 75 { out.append(diff <= 1 ? "lateclose" : "latelead") }
        return out
    }

    /// Kommentar zum Ergebnis nach dem Abpfiff.
    private static func verdict(_ a: Int, _ b: Int) -> String {
        switch abs(a - b) {
        case 0: return a == 0 ? "after_goalless" : "after_draw"
        case 1: return "after_close"
        case 2: return "after_clear"
        default: return "after_blowout"
        }
    }

    private func say(_ keys: [String?], _ p: Line, pause: Double = 0) {
        let clips = keys.compactMap { $0 }.compactMap { files[$0] }.filter { $0.format == mono }
        guard engine.isRunning, !clips.isEmpty else { return }
        if Date() < speakingUntil, p.rawValue <= speaking.rawValue { return }
        if Self.log { print(String(format: "%6.1f s  ", Date().timeIntervalSince(born)) + keys.compactMap { $0 }.joined(separator: " + ")); fflush(stdout) }
        voice.stop()
        let gap = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 44100)!      // Stille zwischen zwei Sätzen
        gap.frameLength = AVAudioFrameCount(pause * 44100)
        for (i, c) in clips.enumerated() { if i > 0, pause > 0 { voice.scheduleBuffer(gap) }; voice.scheduleBuffer(c) }
        voice.play(); speaking = p; if p != .name { lastTalk = Date() }
        speakingUntil = Date().addingTimeInterval(clips.reduce(0) { $0 + Double($1.frameLength) / 44100 } + pause * Double(clips.count - 1) + 0.2)
    }

    // MARK: Ereignisse

    /// Publikum in Dauerschleifen: Grundrauschen, wechselnde Gesänge, Klatschen, gespannte Stille. Etwa 60-mal pro Sekunde aufrufen.
    func ambience(menu: Bool, _ m: Match) {
        let b = m.ball.pos.flat, near = max(0, min(1, (abs(b.x) - 14) / 30))
        let homeAttack = b.x * m.dir(0) > 0, late = m.minute > 80 && abs(m.score[0] - m.score[1]) <= 1
        var tense = false, party = false, clapping = false, idle = false
        if let q = m.penalty, q.stage != .flight { tense = true }
        switch m.phase {
        case .goal(_, let t, _): party = t == 0
        case .restart(let r): clapping = r.kind == .corner && r.team == 0; idle = r.kind != .corner
        case .fulltime: party = m.score[0] > m.score[1]
        default: break
        }
        // Das Heimpublikum geht bei eigenen Angriffen stärker mit als bei denen der Gäste.
        let heat = Float(near) * (homeAttack ? 1 : 0.6) + (late ? 0.25 : 0)
        queue.async { [self] in
            let talk: Float = Date() < speakingUntil ? 0.72 : 1
            func glide(_ k: String, _ to: Float, _ speed: Float) {
                guard let n = beds[k] else { return }
                bedLevel[k, default: 0] += (to * talk - bedLevel[k, default: 0]) * speed; n.volume = bedLevel[k]!
            }
            if Date() > nextSong {      // neues Lied, manchmal ist auch einfach Pause
                let all = ["chant", "chant_1", "chant_2"].filter { beds[$0] != nil && $0 != song }
                song = Double.random(in: 0...1) < 0.2 ? "" : all.randomElement() ?? ""
                nextSong = Date().addingTimeInterval(.random(in: 22...45))
            }
            glide("crowd", menu ? 0.08 : tense ? 0.1 : party ? 0.75 : 0.28 + 0.42 * heat, 0.03)
            for k in ["chant", "chant_1", "chant_2"] { glide(k, !menu && !tense && k == song ? (party ? 0.4 : heat > 0.75 ? 0.05 : 0.2) : 0, 0.012) }
            glide("clap", menu || tense ? 0 : clapping ? 0.42 : idle && late ? 0.25 : 0, 0.03)
            glide("hush", tense ? 0.5 : 0, 0.03)
            glide("menu", menu ? 0.4 : 0, 0.04)
        }
    }

    /// Zufällige Variante eines Publikumsgeräuschs; nie zweimal dieselbe hintereinander.
    private func fans(_ prefix: String, _ v: Float) {
        let all = files.keys.filter { $0 == prefix || $0.hasPrefix(prefix + "_") }.filter { $0 != prefix + "_away" }
        guard let k = (all.count > 1 ? all.filter { $0 != lastLine["fans" + prefix] } : all).randomElement() else { return }
        lastLine["fans" + prefix] = k; play(k, v)
    }

    /// Aufbrandendes Stadion zum Titelbild.
    func opening() { queue.async { [self] in fans("rise", 0.5) } }

    func intro(home: TeamInfo, away: TeamInfo) {
        queue.async { [self] in
            speakingUntil = .distantPast        // Nachbericht der letzten Partie abbrechen
            say(["home_" + Self.slug(home.name), "away_" + Self.slug(away.name), pick("pregame")], .chance, pause: 0.12)
        }
    }
    func hush() { queue.async { [self] in voice.stop(); speakingUntil = .distantPast } }

    func handle(_ e: MatchEvent, _ m: Match) {
        var scorer = "", own = false
        if case .goal = e, let s = m.scorers.last { own = s.name.hasSuffix(" (ET)"); scorer = s.name.replacingOccurrences(of: " (ET)", with: "") }
        var onBall: String?, who = ""
        switch e { case .control(let i), .badPass(let i): who = m.players[i].name; default: break }
        var context: [String] = []
        if case .control(let i) = e { context = Self.situation(m, m.players[i]) }
        var goalNote: String?
        if case .goal(let t) = e {
            let d = m.score[t] - m.score[1 - t]
            goalNote = d == 0 ? "equalizer" : d == 1 ? "leadgoal" : nil
        }
        let verdict = Self.verdict(m.score[0], m.score[1]), secondHalf: Bool
        if case .cut = e, case .restart(let r) = m.phase, r.kind == .kickoff, m.half == 2, m.clock <= 2700 { secondHalf = true } else { secondHalf = false }
        if case .control(let i) = e, m.players[i].pos.x * m.dir(m.players[i].team) > -5 { onBall = m.players[i].name }
        let lead = abs(m.score[0] - m.score[1])
        let spot = m.penalty != nil, foulHome = m.culprit.map { $0 < 11 } ?? false
        var sinner = "", toSpot = false
        var scored = false
        if case .goal = m.phase { scored = true }
        if case .card(let i, _) = e { sinner = m.players[i].name }
        if case .cut = e, case .restart(let r) = m.phase, r.kind == .penalty { toSpot = true }
        queue.async { [self] in
            switch e {
            case .kick(let v): play(v > 0.62 ? "kick" : "pass", Float(0.3 + 0.7 * v))
            case .bounce(let v): play("bounce", Float(v) * 0.5)
            case .post where scored: play("post", 0.5)       // Ball prallt nach dem Tor ans Gestänge: kein Raunen
            case .post: play("post", 0.8); fans("groan", 0.9); say([pick("post")], .chance)
            case .save: fans("applause", 0.6); if spot { say([pick("spotsaved")], .big) } else { say([pick("save")], .chance) }
            case .nearMiss: fans("groan", 0.9); if spot { say([pick("spotmiss")], .big) } else { say([pick("miss")], .chance) }
            case .tackle: play("pass", 0.5); if .random(in: 0...1) < 0.25 { say([pick("tackle")], .info) }
            case .goal(let t):
                if t == 0 { fans("roar", 1) } else { play("away_roar", 0.8); fans("groan", 0.7) }      // bei Gästetoren jubelt nur die Kurve
                say(own ? [pick("owngoal")] : [pick(spot ? "spotgoal" : "goal"), "scorer_" + Self.slug(scorer), goalNote.flatMap { pick($0) }], .big, pause: 0.15)
            case .whistle(let n):
                play(n > 1 ? "whistle_long" : "whistle", 0.5)
                for i in 1..<max(n, 1) where n > 1 { queue.asyncAfter(deadline: .now() + Double(i) * 0.9) { self.play("whistle_long", 0.5) } }
            case .message(let s):
                switch s {
                case "ECKE": say([pick("corner")], .info)
                case "FREISTOSS": if foulHome { fans("boo", 0.45) }; say([pick("freekick")], .chance)
                case "ELFMETER": fans(foulHome ? "boo" : "roar", foulHome ? 0.9 : 0.6); say([pick("penalty")], .big)
                case "HALBZEIT": say([pick("halftime")], .big)
                case "ABPFIFF": fans("applause", 0.8); say([pick("fulltime"), pick(verdict), pick("outro")], .big, pause: 0.5)
                default: break
                }
            case .control:
                if Date().timeIntervalSince(lastTalk) > 12 {
                    // Ruhige Phase: abwechselnd Sinnvolles und Witziges
                    let q = Double.random(in: 0...1)
                    serious.toggle()
                    if serious { joke(context.randomElement().flatMap { Double.random(in: 0...1) < 0.65 ? $0 : nil } ?? (.random() ? "insight" : "trivia"), 1, .info); return }
                    if q < 0.7, fact(who) { return }
                    if lead >= 3, q < 0.3 { joke("blowout", 1, .info) } else if q < 0.55 { joke("wisdom", 1, .info) } else if q < 0.88 { roast(who) } else { joke("bored", 1, .info) }
                }
                else if let n = onBall, Date().timeIntervalSince(lastName) > 2.8, Date() > speakingUntil, .random(in: 0...1) < 0.6 { lastName = Date(); say(["name_" + Self.slug(n)], .name) }
            case .sitter: joke("sitter", 1, .chance)
            case .wild: fans("groan", 0.6); if spot { say([pick("spotmiss")], .big) } else { joke("wild", 0.9, .chance) }
            case .badPass: if .random(in: 0...1) < 0.3 { .random(in: 0...1) < 0.35 ? roast(who) : joke("badpass", 1, .info) }
            case .shot(let t): fans("scream", t == 0 ? 0.95 : 0.6)
            case .danger(let t): fans("rise", t == 0 ? 0.6 : 0.35)
            case .heartbeat: play("heart", 1)
            case .card(let i, let c):
                let k = c == .yellow ? "yellow" : c == .second ? "secondyellow" : "red"
                if i < 11 { fans("boo", 0.8) } else { fans("applause", 0.6) }
                queue.asyncAfter(deadline: .now() + 0.9) { self.say([self.pick(k), "name_" + Self.slug(sinner)], .big, pause: 0.12) }
            case .wipe: break
            case .cut where toSpot: say([pick("spotwait")], .big)
            case .cut: if secondHalf { say([pick("secondhalf")], .chance) }
            }
        }
    }
}
