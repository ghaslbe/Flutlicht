import Foundation

/// Spielfeld-Ebene: x = Längsachse, y = Querachse (in 3D die z-Achse, positiv = zur Kamera).
public typealias V2 = SIMD2<Double>
/// 3D: y zeigt nach oben.
public typealias V3 = SIMD3<Double>

public func len(_ v: V2) -> Double { (v * v).sum().squareRoot() }
public func len(_ v: V3) -> Double { (v * v).sum().squareRoot() }
public func norm(_ v: V2) -> V2 { let l = len(v); return l > 1e-6 ? v / l : V2(0, 0) }
public func dot(_ a: V2, _ b: V2) -> Double { (a * b).sum() }
public func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }
func rotate(_ v: V2, _ a: Double) -> V2 { V2(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a)) }
func angleBetween(_ a: V2, _ b: V2) -> Double { acos(clamp(dot(norm(a), norm(b)), -1, 1)) }
public extension V3 { var flat: V2 { V2(x, z) } }

public enum Field {
    public static let hx = 52.5, hz = 34.0
    public static let goalHalf = 3.66, goalHeight = 2.44, goalDepth = 2.0
    public static let boxDepth = 16.5, boxHalf = 20.16
    public static let ballR = 0.11
}

struct RNG {
    var s: UInt64
    mutating func next() -> Double {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
    mutating func gauss() -> Double { (-2 * log(max(next(), 1e-12))).squareRoot() * cos(2 * .pi * next()) }
}

public struct TeamInfo: Identifiable, Hashable {
    public var id: String { short }
    public let name: String, short: String
    public let shirt: V3, shorts: V3, keeper: V3
    public let strength: Double          // 0...1
    public let accent: V3, pattern: Pattern, sponsor: String
    public enum Pattern { case plain, stripes, hoops, sash, halves }
    public let players: [String]         // 11, Torwart zuerst

    /// Alle Vereine und Spieler sind frei erfunden.
    public static let all: [TeamInfo] = [
        .init(name: "FC Nordhafen", short: "NOR", shirt: V3(0.05, 0.16, 0.55), shorts: V3(0.93, 0.93, 0.95), keeper: V3(0.1, 0.75, 0.35), strength: 0.72, accent: V3(0.35, 0.7, 1.0), pattern: .stripes, sponsor: "NORDWIND",
              players: ["Brandl", "Okker", "Tiemann", "Vasko", "Lorenzen", "Juhl", "Marek", "Santoro", "Diallo", "Hagedorn", "Reyes"]),
        .init(name: "SV Eisenau", short: "EIS", shirt: V3(0.92, 0.36, 0.05), shorts: V3(0.08, 0.08, 0.09), keeper: V3(0.75, 0.2, 0.7), strength: 0.72, accent: V3(0.08, 0.08, 0.09), pattern: .hoops, sponsor: "KRUMM",
              players: ["Kessel", "Pohl", "Brankov", "Achterberg", "Niang", "Wiesner", "Sorin", "Falk", "Amadi", "Lindqvist", "Toledo"]),
        .init(name: "Rot-Weiß Falkental", short: "FAL", shirt: V3(0.78, 0.04, 0.08), shorts: V3(0.95, 0.95, 0.95), keeper: V3(0.95, 0.85, 0.1), strength: 0.82, accent: V3(0.96, 0.96, 0.96), pattern: .sash, sponsor: "MOHN",
              players: ["Stadler", "Corvi", "Heinke", "Mbaye", "Rusk", "Novotny", "Eberle", "Castro", "Ilic", "Quandt", "Osei"]),
        .init(name: "Union Seebrück", short: "SEE", shirt: V3(0.93, 0.94, 0.96), shorts: V3(0.05, 0.35, 0.42), keeper: V3(0.95, 0.45, 0.1), strength: 0.62, accent: V3(0.05, 0.42, 0.5), pattern: .halves, sponsor: "PIXELPOST",
              players: ["Dahlke", "Ferro", "Grabow", "Yilmazer", "Petz", "Conte", "Adebar", "Rasch", "Moreau", "Zeller", "Kovac"]),
        .init(name: "Grünberg 09", short: "GRB", shirt: V3(0.03, 0.42, 0.2), shorts: V3(0.03, 0.3, 0.15), keeper: V3(0.2, 0.6, 0.95), strength: 0.66, accent: V3(0.92, 0.85, 0.3), pattern: .plain, sponsor: "ALPENQUELL",
              players: ["Ott", "Barros", "Schaller", "Demirel", "Vogt", "Lund", "Traore", "Kunze", "Pires", "Wehner", "Balogun"]),
    ]
}

/// Aktueller Tastenzustand eines Spielers am Gerät. Flanken erkennt `Match` selbst.
public struct PadInput: Equatable {
    public var move = V2(0, 0)
    public var sprint = false
    public var pass = false      // ohne Ball: Spielerwechsel
    public var shoot = false     // halten = Schusskraft; ohne Ball: Zweikampf
    public var lob = false       // ohne Ball: Grätsche
    public var through = false
    public var change = false    // mit Ball: Mitspieler schicken; + Pass = Doppelpass, + Schuss = Schlenzer
    public var shield = false    // mit Ball abschirmen, ohne Ball kontrolliert stellen
    public init() {}
}

public enum Pose: Equatable { case none, tackle, slide, dive, stunned }

public struct Player {
    public let team: Int, slot: Int, name: String, number: Int
    public var pos = V2(0, 0), vel = V2(0, 0), facing = V2(1, 0)
    public var stamina = 1.0
    public var pose = Pose.none
    public var poseTime = 0.0            // Zeit seit Beginn der Pose
    public var kickTime = 10.0           // Zeit seit letztem Schuss/Pass
    public var kickPower = 0.0           // 0...1, für die Ausholbewegung
    public var headTime = 10.0           // Zeit seit letztem Kopfball
    public var diveDir = V2(0, 0), diveHeight = 0.0
    let pace, passing, shooting, dribbling, defending, keeping: Double
    var target = V2(0, 0), sprint = false
    var touchBlock = 0.0                 // so lange darf er den Ball nicht annehmen
    var runUntil = 0.0, nextTackle = 0.0
    var slideHit = false
    public internal(set) var yellow = false, sentOff = false
    public var isKeeper: Bool { slot == 0 }
    var busy: Bool { pose != .none }

    /// Schiedsrichter und Assistenten: nur für die Darstellung, ohne Einfluss aufs Spiel.
    public static func official(_ n: Int) -> Player {
        Player(team: 0, slot: 20 + n, name: "", number: 0, pace: 0.5, passing: 0, shooting: 0, dribbling: 0, defending: 0, keeping: 0)
    }
}

public struct Ball {
    public var pos = V3(0, Field.ballR, 0), vel = V3(0, 0, 0)
    public var curve = 0.0               // Querbeschleunigung je m/s
    public var owner: Int?
}

public enum RestartKind { case kickoff, throwIn, corner, goalKick, freeKick, penalty }
public struct Restart { public let kind: RestartKind, team: Int, spot: V2; public var taker = 0 }

public enum Card { case yellow, second, red }

/// Ablauf eines Elfmeters: Vorspann, Zielen, Anlauf, Flug.
public struct Penalty {
    public enum Stage { case intro, aim, run, flight }
    public let taker: Int, team: Int
    public var stage = Stage.intro, t = 0.0
    public var aim = V2(0, 0.9)          // Ziel in der Torebene: Querachse, Höhe
    public var power = 0.0
    var wait = 0.0, armed = false
}

public enum Wipe { case corner, penalty, goal, card(Card), kickoff }

public enum Phase {
    /// Karte wird gezeigt; danach folgt der Standard.
    case booking(Double, player: Int, card: Card, Restart)
    case play
    case dead(Double, Restart)
    case restart(Restart)
    case goal(Double, team: Int, scorer: Int)
    case halftime(Double)
    case fulltime
}

public enum MatchEvent {
    case kick(Double), bounce(Double), post, save, tackle, whistle(Int), goal(Int), nearMiss, cut
    case sitter, wild            // Großchance vergeben, Schuss weit daneben
    case badPass(Int)            // Fehlpass dieses Spielers
    case control(Int)        // Spieler hat den Ball angenommen
    case message(String)
    case card(Int, Card), heartbeat
    case shot(Int), danger(Int)  // Team schießt; Team kommt gefährlich vors Tor
    case wipe(Wipe, team: Int)   // Überblendung, deckt 0,38 s später den Schnitt ab
}

public struct TeamStats {
    public var shots = 0, onTarget = 0, passes = 0, completed = 0, fouls = 0, yellows = 0, reds = 0, corners = 0, saves = 0
    public var possession = 0.0
    public init() {}
}
