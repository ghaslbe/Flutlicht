import SwiftUI
import MatchCore

struct Snapshot {
    var score = [0, 0], clock = 0.0, dots: [(V2, Int, Bool)] = [], ball = V2(0, 0)
    var names = ["", ""], stamina = [1.0, 1.0], charge = [0.0, 0.0], human = [false, false]
    var stats = [TeamStats(), TeamStats()], scorers: [(team: Int, name: String, minute: Int)] = []
}

enum Screen { case menu, playing, paused, finished }
enum Mode: String, CaseIterable, Identifiable { case solo = "1 Spieler", duo = "2 Spieler", watch = "Zuschauen"; var id: String { rawValue } }

final class HUDModel: ObservableObject {
    @Published var screen = Screen.menu
    @Published var snap = Snapshot()
    @Published var banner: String?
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

struct HUDView: View {
    @ObservedObject var m: HUDModel
    var body: some View {
        ZStack {
            if m.screen == .playing || m.screen == .paused { game }
            switch m.screen {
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
                HStack(alignment: .bottom) { plate(0); Spacer(); radar; Spacer(); plate(1) }
            }.padding(24)
            if let b = m.banner {
                Text(b).font(.system(size: 64, weight: .black)).italic().padding(.horizontal, 44).padding(.vertical, 8)
                    .background(lime).foregroundStyle(.black).offset(y: -130).transition(.move(edge: .leading).combined(with: .opacity))
            }
        }.animation(.easeOut(duration: 0.25), value: m.banner)
    }

    private func tag(_ t: Int) -> some View {
        Text(m.teams[t].short).frame(width: 64, height: 38).background(c(m.teams[t].shirt)).foregroundStyle(ink(m.teams[t].shirt))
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
