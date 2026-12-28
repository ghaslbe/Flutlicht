import SwiftUI
import MatchCore

struct Snapshot {
    var score = [0, 0], clock = 0.0, dots: [(V2, Int, Bool)] = [], ball = V2(0, 0)
    var names = ["", ""], stamina = [1.0, 1.0], charge = [0.0, 0.0], human = [false, false]
    var spot: (team: Int, stage: Penalty.Stage)?, off = [0, 0], cinema = false
    var stats = [TeamStats(), TeamStats()], scorers: [(team: Int, name: String, minute: Int)] = []
}

/// Aufnahmemodus: Spiel und HUD laufen mit fester Zeit je Bild statt in Echtzeit, damit das Speichern nichts ausbremst.
enum Clip {
    static var time: Double?
    private static var jobs: [(Double, () -> Void)] = []
    static var now: Date { time.map { Date(timeIntervalSinceReferenceDate: $0) } ?? Date() }
    /// Nur im Main-Thread.
    static func later(_ t: Double, _ f: @escaping () -> Void) {
        if let now = time { jobs.append((now + t, f)) } else { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
    }
    static func advance(_ dt: Double) {
        time! += dt
        let due = jobs.filter { $0.0 <= time! }; jobs.removeAll { $0.0 <= time! }
        due.forEach { $0.1() }
    }
}

/// Laufende Überblendung.
struct Curtain: Equatable {
    let id: Int, kind: Wipe, a: V3, b: V3, text: String, start = Clip.now
    static func == (l: Curtain, r: Curtain) -> Bool { l.id == r.id }
}
/// Bauchbinde unten links.
struct Lower: Equatable { let title: String, sub: String, team: Int, card: Card? }

enum Screen { case title, menu, playing, paused, finished }
enum Mode: String, CaseIterable, Identifiable { case solo = "1 Spieler", duo = "2 Spieler", watch = "Zuschauen"; var id: String { rawValue } }

final class HUDModel: ObservableObject {
    @Published var screen = Screen.menu
    @Published var titleRunning = false
    @Published var snap = Snapshot()
    @Published var banner: String?
    @Published var curtain: Curtain?
    @Published var lower: Lower?
    @Published var home = 0
    @Published var away = 1
    @Published var mode = Mode.solo
    @Published var difficulty = 1
    @Published var minutes = 3
    @Published var pads = 0
    @Published var playStation = true
    @Published var cursor = 5          // Menüzeile für den Controller: 0 Heim … 4 Halbzeit, 5 Anpfiff
    @Published var teams = [TeamInfo.all[0], TeamInfo.all[1]]
    var start: () -> Void = {}, resume: () -> Void = {}, toMenu: () -> Void = {}
    func leaveTitle() { if screen == .title, titleRunning { withAnimation(.easeInOut(duration: 0.6)) { screen = .menu } } }
    var canStart: Bool { mode != .duo || pads > 0 }

    func change(_ d: Int) {
        func next<T: Equatable>(_ v: T, _ all: [T]) -> T { all[(all.firstIndex(of: v)! + d + all.count) % all.count] }
        func team(_ i: Int, not other: Int) -> Int { let n = TeamInfo.all.count; let k = (i + d + n) % n; return k == other ? (k + d + n) % n : k }
        switch cursor {
        case 0: home = team(home, not: away)
        case 1: away = team(away, not: home)
        case 2: mode = next(mode, Mode.allCases)
        case 3: difficulty = next(difficulty, [0, 1, 2])
        case 4: minutes = next(minutes, [2, 3, 5])
        default: break
        }
    }
}

private let lime = Color(red: 0.8, green: 1, blue: 0.2)
private func c(_ v: V3) -> Color { Color(red: v.x, green: v.y, blue: v.z) }
private func ink(_ v: V3) -> Color { v.x * 0.3 + v.y * 0.6 + v.z * 0.1 > 0.55 ? .black : .white }

private let cardYellow = Color(red: 1, green: 0.85, blue: 0), cardRed = Color(red: 0.93, green: 0.05, blue: 0.08)

/// Überblendung in 0,95 s: deckt nach 0,3 s alles ab (dann schneidet die Kamera) und gibt das neue Bild wieder frei.
struct CurtainView: View {
    let c: Curtain
    var body: some View {
        TimelineView(.animation) { x in
            Canvas { g, s in draw(&g, s, (Clip.time == nil ? x.date : Clip.now).timeIntervalSince(c.start)) }
        }.allowsHitTesting(false).ignoresSafeArea()
    }

    private func color(_ v: V3) -> Color { Color(red: v.x, green: v.y, blue: v.z) }
    private func ease(_ v: Double) -> Double { let k = min(1, max(0, v)); return 1 - pow(1 - k, 3) }

    private func draw(_ g: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        guard t < 1 else { return }
        let into = ease(t / 0.28), out = ease((t - 0.56) / 0.36), dark = Color(red: 0.03, green: 0.05, blue: 0.1)
        func label(_ k: String, _ size: CGFloat, _ col: Color, _ at: CGPoint) {
            var q = g; q.opacity = min(1, max(0, (t - 0.12) * 8)) * (1 - out)
            let z = 1.25 - 0.25 * ease((t - 0.12) / 0.4)
            q.translateBy(x: at.x, y: at.y); q.scaleBy(x: z, y: z)
            q.draw(Text(k).font(.system(size: size, weight: .black)).italic().foregroundColor(col), at: .zero)
        }
        let mid = CGPoint(x: s.width / 2, y: s.height / 2), diag = hypot(s.width, s.height)
        switch c.kind {
        case .corner:
            // Viertelkreise wachsen aus der Ecke, wie die Linie an der Eckfahne
            let cols = [color(c.a), color(c.b), dark, color(c.a)]
            for (i, k) in cols.enumerated() {
                let r = diag * 1.02 * ease((t - Double(i) * 0.035) / 0.24), hole = diag * 1.02 * ease((t - 0.54 - Double(3 - i) * 0.03) / 0.3)
                guard r > hole else { continue }
                var p = Path(ellipseIn: CGRect(x: -r, y: s.height - r, width: 2 * r, height: 2 * r))
                if hole > 0 { p.addEllipse(in: CGRect(x: -hole, y: s.height - hole, width: 2 * hole, height: 2 * hole)) }
                g.fill(p, with: .color(k), style: FillStyle(eoFill: true))
            }
            label(c.text, 150, ink(c.a), mid)
        case .penalty:
            // Blende schließt sich auf den Punkt und öffnet sich wieder
            let r = diag * 0.52 * (t < 0.42 ? 1 - into : out)
            var p = Path(CGRect(origin: .zero, size: s)); p.addEllipse(in: CGRect(x: mid.x - r, y: mid.y - r, width: 2 * r, height: 2 * r))
            g.fill(p, with: .color(dark), style: FillStyle(eoFill: true))
            for k in [0.0, 26] { let q = r + k; g.stroke(Path(ellipseIn: CGRect(x: mid.x - q, y: mid.y - q, width: 2 * q, height: 2 * q)), with: .color(k == 0 ? .white : color(c.a)), lineWidth: 10) }
            if t > 0.2, r < 60 { g.fill(Path(ellipseIn: CGRect(x: mid.x - 22, y: mid.y - 22, width: 44, height: 44)), with: .color(.white)) }
        case .card(let card):
            // Riesige Karte wirbelt heran, bis sie das Bild füllt
            let col = card == .yellow ? cardYellow : cardRed
            func throwCard(_ col: Color, _ into: Double) {
                var q = g; q.translateBy(x: mid.x, y: mid.y + s.height * (1 - into)); q.rotate(by: .degrees(200 * (1 - into) + 12)); let z = 0.12 + 1.5 * pow(into, 3) * diag / 700
                q.scaleBy(x: z, y: z); q.opacity = 1 - out
                q.fill(Path(roundedRect: CGRect(x: -350, y: -490, width: 700, height: 980), cornerRadius: 34), with: .color(col))
            }
            if card == .second { throwCard(cardYellow, ease(t / 0.2)); throwCard(cardRed, ease((t - 0.1) / 0.2)) } else { throwCard(col, into) }
            label(c.text, 104, card == .yellow ? .black : .white, mid)
        case .goal, .kickoff:
            // Schräge Bahnen in Vereinsfarben schließen abwechselnd von oben und unten
            let n = c.kind.isGoal ? 7 : 5, slant = s.height * 0.32, w = (s.width + slant) / Double(n)
            for i in 0..<n {
                let e = ease((t - Double(i) * 0.02) / 0.2), o = ease((t - 0.54 - Double(i) * 0.02) / 0.28), up = i % 2 == 0 ? -1.0 : 1.0
                let y = s.height * 1.02 * up * (1 - e) - s.height * 1.02 * up * o, x = Double(i) * w - slant
                var p = Path(); p.move(to: .init(x: x + slant - 1, y: y)); p.addLine(to: .init(x: x + slant + w + 1, y: y)); p.addLine(to: .init(x: x + w + 1, y: y + s.height)); p.addLine(to: .init(x: x - 1, y: y + s.height)); p.closeSubpath()
                g.fill(p, with: .color([color(c.a), dark, color(c.b)][i % 3]))
            }
            if c.kind.isGoal { label(c.text, 170, .white, mid) }
        }
    }
}

private extension Wipe { var isGoal: Bool { if case .goal = self { return true }; return false } }

struct HUDView: View {
    @ObservedObject var m: HUDModel
    var body: some View {
        ZStack {
            if m.screen == .playing || m.screen == .paused { game }
            switch m.screen {
            case .title: TitleView(m: m).transition(.opacity)
            case .menu: MenuView(m: m)
            case .paused: panel("Pause") { Controls(ps: m.playStation); Button("Weiterspielen") { m.resume() }.buttonStyle(Big()).keyboardShortcut(.defaultAction); Button("Zum Menü") { m.toMenu() }.buttonStyle(Big(quiet: true)) }
            case .finished: panel("Abpfiff") { result; Button("Revanche") { m.start() }.buttonStyle(Big()).keyboardShortcut(.defaultAction); Button("Zum Menü") { m.toMenu() }.buttonStyle(Big(quiet: true)) }
            case .playing: EmptyView()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.white)
    }

    private var game: some View {
        ZStack {
            VStack {
                HStack(spacing: 0) {
                    Text(String(format: "%02d:%02d", Int(m.snap.clock) / 60, Int(m.snap.clock) % 60)).monospacedDigit().frame(width: 74, height: 38).background(.black.opacity(0.8))
                    tag(0); Text("\(m.snap.score[0]) : \(m.snap.score[1])").monospacedDigit().frame(width: 74, height: 38).background(.white).foregroundStyle(.black); tag(1)
                    Spacer()
                }.font(.system(size: 19, weight: .heavy))
                Spacer()
                HStack(alignment: .bottom) { plate(0); Spacer(); radar.opacity(m.snap.cinema ? 0 : 1); Spacer(); plate(1) }.opacity(m.lower != nil || (m.snap.cinema && m.snap.spot?.stage != .aim) ? 0 : 1)
            }.padding(24)
            if let b = m.banner {
                Text(b).font(.system(size: 64, weight: .black)).italic().padding(.horizontal, 44).padding(.vertical, 8)
                    .background(lime).foregroundStyle(.black).offset(y: -130).transition(.move(edge: .leading).combined(with: .opacity))
            }
            if let l = m.lower { lower(l).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 60).padding(.bottom, 110).transition(.move(edge: .leading).combined(with: .opacity)) }
            if let q = m.snap.spot { spotHint(q) }
            if let c = m.curtain { CurtainView(c: c).id(c.id) }
        }.animation(.easeOut(duration: 0.25), value: m.banner).animation(.easeOut(duration: 0.3), value: m.lower)
    }

    private func lower(_ l: Lower) -> some View {
        HStack(spacing: 0) {
            if let k = l.card {
                ZStack {
                    if k == .second { RoundedRectangle(cornerRadius: 4).fill(cardYellow).frame(width: 34, height: 48).rotationEffect(.degrees(-14)).offset(x: -8) }
                    RoundedRectangle(cornerRadius: 4).fill(k == .yellow ? cardYellow : cardRed).frame(width: 34, height: 48).rotationEffect(.degrees(8)).offset(x: k == .second ? 8 : 0)
                }.frame(width: 84, height: 76).background(.black.opacity(0.85))
            } else { Text(m.teams[l.team].short).font(.system(size: 22, weight: .black)).frame(width: 84, height: 76).background(c(m.teams[l.team].shirt)).foregroundStyle(ink(m.teams[l.team].shirt)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(l.title).font(.system(size: 28, weight: .black)); Text(l.sub).font(.system(size: 16, weight: .semibold)).opacity(0.8)
            }.padding(.horizontal, 20).frame(minWidth: 280, minHeight: 76, maxHeight: 76, alignment: .leading).background(.black.opacity(0.72))
        }.fixedSize()
    }

    /// Bedienhinweis beim Elfmeter für Schütze oder Torwart.
    @ViewBuilder private func spotHint(_ q: (team: Int, stage: Penalty.Stage)) -> some View {
        let ps = m.playStation, pad = m.pads > 0, shoot = pad ? (ps ? "○" : "B") : "K", stick = pad ? "Stick" : "Pfeile"
        let t: String? = switch q.stage {
        case .intro: m.snap.human.contains(true) ? "\(pad ? (ps ? "✕" : "A") : "J")  überspringen" : nil
        case .aim: m.snap.human[q.team] ? "\(stick): zielen     \(shoot) halten und loslassen: schießen" : m.snap.human[1 - q.team] ? "\(stick) nach links oder rechts halten: Ecke wählen" : nil
        default: nil
        }
        if let t { Text(t).font(.system(size: 19, weight: .bold)).padding(.horizontal, 22).padding(.vertical, 11).background(.black.opacity(0.72)).frame(maxHeight: .infinity, alignment: .top).padding(.top, 90) }
    }

    private func tag(_ t: Int) -> some View {
        Text(m.teams[t].short).frame(width: 64, height: 38).background(c(m.teams[t].shirt)).foregroundStyle(ink(m.teams[t].shirt))
            .overlay(alignment: .bottom) { HStack(spacing: 3) { ForEach(0..<m.snap.off[t], id: \.self) { _ in RoundedRectangle(cornerRadius: 1.5).fill(cardRed).frame(width: 9, height: 13) } }.offset(y: 17) }
    }

    private func plate(_ t: Int) -> some View {
        VStack(alignment: t == 0 ? .leading : .trailing, spacing: 5) {
            Text(m.snap.names[t]).font(.system(size: 17, weight: .bold))
            bar(m.snap.stamina[t], .cyan, 4, t)
            if m.snap.human[t] { bar(m.snap.charge[t], m.snap.charge[t] > 0.85 ? .red : lime, 8, t).opacity(m.snap.charge[t] > 0 ? 1 : 0.25) }
        }.padding(10).frame(width: 210).background(.black.opacity(0.5))
    }

    private func bar(_ v: Double, _ k: Color, _ h: CGFloat, _ t: Int) -> some View {
        ZStack(alignment: t == 0 ? .leading : .trailing) { Rectangle().fill(.white.opacity(0.2)); Rectangle().fill(k).frame(width: 190 * v) }.frame(width: 190, height: h)
    }

    private var radar: some View {
        Canvas { g, s in
            func p(_ v: V2) -> CGPoint { .init(x: (v.x / 105 + 0.5) * s.width, y: (v.y / 68 + 0.5) * s.height) }
            var l = Path(CGRect(origin: .zero, size: s))
            l.move(to: p(V2(0, -34))); l.addLine(to: p(V2(0, 34)))
            l.addEllipse(in: CGRect(x: s.width / 2 - 14, y: s.height / 2 - 14, width: 28, height: 28))
            for x in [-52.5, 36.0] { let a = p(V2(x, -20)), b = p(V2(x + 16.5, 20)); l.addRect(CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)) }
            g.stroke(l, with: .color(.white.opacity(0.45)))
            for (v, t, active) in m.snap.dots {
                let q = p(v), r = active ? 4.5 : 3.2, e = Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
                g.fill(e, with: .color(c(m.teams[t].shirt))); g.stroke(e, with: .color(active ? lime : .white.opacity(0.8)), lineWidth: active ? 2 : 0.8)
            }
            let b = p(m.snap.ball)
            g.fill(Path(ellipseIn: CGRect(x: b.x - 2.5, y: b.y - 2.5, width: 5, height: 5)), with: .color(.yellow))
        }.frame(width: 190, height: 123).background(.black.opacity(0.45)).opacity(m.snap.ball.y > 18 ? 0.35 : 1)
    }

    private var result: some View {
        let s = m.snap, tot = max(0.01, s.stats[0].possession + s.stats[1].possession)
        func row(_ n: String, _ f: (TeamStats) -> String) -> some View {
            HStack { Text(f(s.stats[0])).frame(width: 70, alignment: .leading); Spacer(); Text(n).opacity(0.7); Spacer(); Text(f(s.stats[1])).frame(width: 70, alignment: .trailing) }.monospacedDigit()
        }
        return VStack(spacing: 7) {
            HStack { Text(m.teams[0].name).frame(maxWidth: .infinity, alignment: .leading); Text("\(s.score[0]) : \(s.score[1])").font(.system(size: 44, weight: .black)); Text(m.teams[1].name).frame(maxWidth: .infinity, alignment: .trailing) }.font(.headline)
            HStack(alignment: .top) { goals(0, .leading); Spacer(); goals(1, .trailing) }
            Divider().overlay(.white)
            row("Ballbesitz") { "\(Int(($0.possession / tot * 100).rounded())) %" }
            row("Schüsse") { "\($0.shots)" }; row("Aufs Tor") { "\($0.onTarget)" }; row("Paraden") { "\($0.saves)" }
            row("Passquote") { $0.passes == 0 ? "–" : "\($0.completed * 100 / $0.passes) %" }
            row("Ecken") { "\($0.corners)" }; row("Fouls") { "\($0.fouls)" }
            row("Gelb / Rot") { "\($0.yellows) / \($0.reds)" }
        }.padding(.bottom, 8)
    }

    private func goals(_ t: Int, _ a: HorizontalAlignment) -> some View {
        VStack(alignment: a) { ForEach(Array(m.snap.scorers.enumerated().filter { $0.element.team == t }), id: \.offset) { Text("\($0.element.minute)' \($0.element.name)").font(.callout) } }
    }

    private func panel<V: View>(_ title: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(spacing: 12) { Text(title).font(.system(size: 38, weight: .black)); v() }
            .padding(30).frame(width: 520).background(Color(red: 0.03, green: 0.06, blue: 0.1).opacity(0.93))
    }
}

struct Big: ButtonStyle {
    var quiet = false
    func makeBody(configuration k: Configuration) -> some View {
        k.label.font(.system(size: 18, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 12).contentShape(Rectangle())
            .background(quiet ? Color.white.opacity(0.12) : lime).foregroundStyle(quiet ? .white : .black).opacity(k.isPressed ? 0.7 : 1)
    }
}

struct Controls: View {
    var ps = true
    private var rows: [(String, String, String)] { [("Laufen", "WASD / Pfeile", "L-Stick"), ("Sprint", "Shift", ps ? "R1 / R2" : "RB / RT"), ("Pass · Spielerwechsel", "J / Leertaste", ps ? "✕" : "A"), ("Schuss (halten) · Zweikampf", "K", ps ? "○" : "B"),
                        ("Flanke · Grätsche", "L", ps ? "□" : "X"), ("Steilpass · Torwart raus", "I", ps ? "△" : "Y"), ("Mitspieler schicken · wechseln", "Q", ps ? "L1" : "LB"),
                        ("Doppelpass", "Q + J", ps ? "L1 + ✕" : "LB + A"), ("Schlenzer", "Q + K", ps ? "L1 + ○" : "LB + B"), ("Abschirmen · Stellen", "E", ps ? "L2" : "LT"), ("Pause · Ton", "Esc · M", ps ? "Options" : "Menü")] }
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 3) {
            GridRow { Text("Mit Ball · ohne Ball"); Text("Tastatur"); Text(ps ? "PS4-Controller" : "Gamepad") }.opacity(0.6)
            ForEach(rows, id: \.0) { r in GridRow { Text(r.0); Text(r.1).bold(); Text(r.2).bold() } }
        }.font(.system(size: 13)).padding(.vertical, 4)
    }
}

/// Rahmen um die mit dem Controller gewählte Menüzeile.
struct Mark: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { content.overlay { if on { Rectangle().stroke(lime, lineWidth: 3).padding(-6) } } }
}

/// Titelbild beim Programmstart: langsame Kamerafahrt, Schriftzug schiebt sich herein. Jede Taste oder ein Klick überspringt.
struct TitleView: View {
    static let picture = Bundle.main.url(forResource: "titel", withExtension: "jpg", subdirectory: "bilder").flatMap(NSImage.init(contentsOf:))
    @ObservedObject var m: HUDModel
    @State private var moving = false
    @State private var shown = false
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Color.black
                if let p = Self.picture {
                    Image(nsImage: p).resizable().interpolation(.high).scaledToFill().frame(width: g.size.width, height: g.size.height)
                        .scaleEffect(moving ? 1.1 : 1.0, anchor: .init(x: 0.6, y: 0.4)).clipped()
                }
                LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .leading, endPoint: .center)
                VStack(alignment: .leading, spacing: 0) {
                    Text("FLUTLICHT").font(.system(size: g.size.width * 0.07, weight: .black)).italic().foregroundStyle(lime).shadow(color: .black.opacity(0.6), radius: 14)
                        .fixedSize().offset(x: shown ? 0 : -g.size.width * 0.6)
                    Rectangle().fill(.white).frame(width: shown ? g.size.width * 0.4 : 0, height: 5)
                    Text("Fußball mit großer Klappe").font(.system(size: g.size.width * 0.019, weight: .bold)).padding(.top, 14).opacity(shown ? 1 : 0)
                }.padding(.leading, g.size.width * 0.05).padding(.top, g.size.height * 0.36)
            }
        }.ignoresSafeArea().contentShape(Rectangle()).onTapGesture { m.leaveTitle() }
            .accessibilityLabel("Flutlicht, Titelbild")
            .onChange(of: m.titleRunning) {
                withAnimation(.easeOut(duration: 6)) { moving = true }
                withAnimation(.spring(duration: 0.7, bounce: 0.2).delay(0.35)) { shown = true }
            }
    }
}

struct MenuView: View {
    @ObservedObject var m: HUDModel
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("FLUTLICHT").font(.system(size: 54, weight: .black)).italic().foregroundStyle(lime)
                HStack(spacing: 10) { team($m.home, other: m.away).modifier(mark(0)); Text("–").font(.title); team($m.away, other: m.home).modifier(mark(1)) }
                pick("Modus", $m.mode, Mode.allCases.map { ($0.rawValue, $0) }).modifier(mark(2))
                pick("Stärke Computer", $m.difficulty, [("Leicht", 0), ("Normal", 1), ("Schwer", 2)]).modifier(mark(3))
                pick("Halbzeit", $m.minutes, [("2 Min.", 2), ("3 Min.", 3), ("5 Min.", 5)]).modifier(mark(4))
                if m.mode == .duo {
                    Text(m.pads == 0 ? "Für 2 Spieler bitte ein Gamepad verbinden." : m.pads == 1 ? "Spieler 1: Tastatur · Spieler 2: Gamepad" : "Beide Spieler: Gamepad").font(.callout).foregroundStyle(m.pads == 0 ? .orange : .white)
                }
                Button("Anpfiff") { m.start() }.buttonStyle(Big()).keyboardShortcut(.defaultAction).disabled(!m.canStart).modifier(mark(5))
                Controls(ps: m.playStation)
                if m.pads > 0 { Label(m.pads == 1 ? "Controller verbunden" : "\(m.pads) Controller verbunden", systemImage: "gamecontroller.fill").font(.callout.bold()).foregroundStyle(lime) }
            }.padding(34).frame(width: 500).frame(maxHeight: .infinity).background(Color(red: 0.03, green: 0.06, blue: 0.1).opacity(0.9))
            Spacer()
        }
    }

    private func mark(_ i: Int) -> Mark { Mark(on: m.pads > 0 && m.cursor == i) }

    private func team(_ i: Binding<Int>, other: Int) -> some View {
        let t = TeamInfo.all[i.wrappedValue], n = TeamInfo.all.count
        func move(_ d: Int) { var k = (i.wrappedValue + d + n) % n; if k == other { k = (k + d + n) % n }; i.wrappedValue = k }
        return VStack(spacing: 6) {
            HStack { arrow("chevron.left") { move(-1) }; Text(t.short).font(.system(size: 26, weight: .black)).frame(maxWidth: .infinity); arrow("chevron.right") { move(1) } }
                .frame(height: 58).background(c(t.shirt)).foregroundStyle(ink(t.shirt))
            Text(t.name).font(.callout.bold()).lineLimit(1).minimumScaleFactor(0.7)
            Text("Stärke \(Int(t.strength * 100))").font(.caption).opacity(0.7)
        }.frame(maxWidth: .infinity)
    }

    private func arrow(_ s: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: s).font(.headline).frame(width: 36, height: 58).contentShape(Rectangle()) }.buttonStyle(.plain)
            .accessibilityLabel(s == "chevron.left" ? "Vorheriges Team" : "Nächstes Team")
    }

    private func pick<T: Hashable>(_ n: String, _ b: Binding<T>, _ o: [(String, T)]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(n).font(.caption.bold()).opacity(0.7)
            HStack(spacing: 2) {
                ForEach(o, id: \.1) { x in
                    Button { b.wrappedValue = x.1 } label: { Text(x.0).font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle()) }
                        .buttonStyle(.plain).background(b.wrappedValue == x.1 ? Color.white : .white.opacity(0.1)).foregroundStyle(b.wrappedValue == x.1 ? .black : .white)
                }
            }
        }
    }
}
