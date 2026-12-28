import AppKit
import SceneKit
import SwiftUI
import GameController
import MatchCore

/// Verbindet Simulation, Darstellung, Eingabe, HUD und Ton. Die Simulation läuft im Render-Thread mit 120 Hz.
final class Game: NSObject, SCNSceneRendererDelegate {
    let view = SCNView(), hud = HUDModel(), input = InputHub()
    private var sound: Sound?
    private var match: Match!, renderer: Renderer!
    private let lock = NSLock()
    private var last: TimeInterval?, bank = 0.0, frame = 0, running = true
    private var demo = true
    private var pads: [PadInput?] = [nil, nil]
    private var bannerID = 0, curtainID = 0
    private(set) var fps = 0.0

    init(silent: Bool) {
        super.init()
        if !silent { sound = Sound() }
        view.antialiasingMode = .multisampling4X; view.preferredFramesPerSecond = 120
        view.rendersContinuously = true; view.isPlaying = true; view.delegate = self
        hud.start = { [weak self] in self?.start() }
        hud.resume = { [weak self] in self?.pause(false) }
        hud.toMenu = { [weak self] in self?.menu() }
        menu()
    }

    private func load(_ m: Match, demo d: Bool) {
        let t0 = Date(), r = Renderer(m)
        if CommandLine.arguments.contains("--shot") { print(String(format: "Szene aufgebaut in %.2f s", Date().timeIntervalSince(t0))) }
        lock.lock(); match = m; renderer = r; demo = d; running = true; last = nil; bank = 0; lock.unlock()
        view.scene = r.scene; view.pointOfView = r.camera
        hud.teams = m.teams; hud.banner = nil; hud.curtain = nil; hud.lower = nil
    }

    func menu() {
        let i = Int.random(in: 0..<5), j = (i + Int.random(in: 1..<5)) % 5
        load(Match(home: .all[i], away: .all[j], human: [false, false], difficulty: 1, seed: .random(in: 0 ... .max)), demo: true)
        hud.screen = .menu; hud.cursor = 5
        sound?.hush()
    }

    func start(seed: UInt64 = .random(in: 0 ... .max)) {
        input.reset()
        let human = hud.mode == .solo ? [true, false] : hud.mode == .duo ? [true, true] : [false, false]
        load(Match(home: .all[hud.home], away: .all[hud.away], human: human, difficulty: hud.difficulty, halfSeconds: Double(hud.minutes) * 60, seed: seed), demo: false)
        hud.screen = .playing
        colorPads()
        sound?.intro(home: match.teams[0], away: match.teams[1])
    }

    /// Titelbild vor dem Menü, verschwindet nach 3,8 Sekunden von selbst.
    func title() {
        guard TitleView.picture != nil else { return }
        hud.screen = .title
        waitForPicture(0)
    }

    /// Die Zeit läuft erst, wenn wirklich gezeichnet wird: Stadion und Ton laden vorher noch.
    private func waitForPicture(_ tries: Int) {
        lock.lock(); let drawn = frame; lock.unlock()
        guard drawn > 10 || tries > 100 else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.waitForPicture(tries + 1) }; return }
        let t0 = Date(), log = CommandLine.arguments.contains("--shot")
        if log { print("Titelbild sichtbar, gewartet: \(tries) x 0,05 s") }
        hud.titleRunning = true; sound?.opening()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.8) { [weak self] in
            if log { print(String(format: "Titelbild nach %.1f s ausgeblendet", Date().timeIntervalSince(t0))) }
            self?.hud.leaveTitle()
        }
    }

    private func colorPads() {
        let duo = hud.mode == .duo && InputHub.controllers.count >= 2
        for n in InputHub.controllers.indices { input.light(n, hud.teams[(duo && n == 1) || (hud.mode == .duo && !duo) ? 1 : 0].shirt) }
    }

    func pause(_ p: Bool) {
        guard hud.screen == .playing || hud.screen == .paused else { return }
        input.reset()
        lock.lock(); running = !p; last = nil; lock.unlock()
        hud.screen = p ? .paused : .playing
    }

    func togglePause() { pause(hud.screen == .playing) }
    func closeup(_ what: String) {
        lock.lock(); renderer.closeup = true
        switch what {
        case "dive": renderer.target = match.players.firstIndex { $0.pose == .dive }
        case "slide": renderer.target = match.players.firstIndex { $0.pose == .slide }
        case "header": renderer.target = match.players.firstIndex { $0.headTime < 0.1 }
        case "shot": renderer.target = match.players.firstIndex { $0.kickTime < 0.1 }
        default: break
        }
         renderer.cut(); lock.unlock() }
    func provoke(_ k: RestartKind, _ c: Card?) { lock.lock(); match.provoke(k, team: 0, card: c); lock.unlock() }
    func toggleMute() { sound?.toggleMute() }

    /// Eingaben werden im Main-Thread gelesen (60 Hz) und hier übergeben.
    func poll() {
        let n = InputHub.controllers.count
        if hud.pads != n {
            // Controller getrennt: Spiel anhalten statt weiterlaufen lassen.
            if n < hud.pads, hud.screen == .playing { pause(true) }
            hud.pads = n; hud.playStation = InputHub.playStation; colorPads()
        }
        for k in input.navigation() { navigate(k) }
        let a: PadInput, b: PadInput?
        if hud.mode == .duo { a = n >= 2 ? merge(input.keyboard(), input.pad(0)) : input.keyboard(); b = input.pad(n >= 2 ? 1 : 0) ?? PadInput() }
        else { a = merge(input.keyboard(), input.pad(0)); b = nil }
        lock.lock(); pads = [a, b]; lock.unlock()
    }

    private func navigate(_ k: InputHub.Nav) {
        switch (hud.screen, k) {
        case (.title, _): hud.leaveTitle()
        case (.menu, .up): hud.cursor = max(0, hud.cursor - 1)
        case (.menu, .down): hud.cursor = min(5, hud.cursor + 1)
        case (.menu, .left): hud.change(-1)
        case (.menu, .right): hud.change(1)
        case (.menu, .ok), (.menu, .menu): if hud.canStart { start() }
        case (.playing, .menu), (.paused, .menu): togglePause()
        case (.paused, .ok): pause(false)
        case (.finished, .ok): start()
        case (.paused, .back), (.finished, .back): menu()
        default: break
        }
    }

    /// Vibration für menschliche Spieler; nur im Main-Thread.
    private func rumble(_ e: MatchEvent) {
        let s: (Float, Double)
        switch e {
        case .goal: s = (1, 0.7)
        case .post: s = (0.8, 0.25)
        case .tackle: s = (0.5, 0.12)
        case .kick(let v) where v > 0.62: s = (0.45, 0.1)
        case .heartbeat: s = (0.35, 0.08)
        case .card: s = (0.6, 0.3)
        default: return
        }
        DispatchQueue.main.async { if self.hud.mode != .watch { for n in InputHub.controllers.indices.prefix(2) { self.input.rumble(n, s.0, s.1) } } }
    }

    var time: Double { match.time }
    /// Aufnahmemodus: genau ein Bild weiterrechnen.
    private var clipStep = 0.0
    func advanceClip(_ dt: Double) {
        Clip.advance(dt)
        lock.lock(); clipStep = dt; lock.unlock()
        view.sceneTime += dt
        renderer(view, updateAtTime: 0)
    }

    /// Für automatische Bildtests: Spiel ohne Darstellung vorspulen.
    @discardableResult func skip(to t: Double, until stop: (Match) -> Bool = { _ in false }) -> Bool {
        lock.lock(); defer { lock.unlock() }
        var found = false
        while match.time < t { match.step(); if stop(match) { found = true; break } }
        match.events.removeAll(); renderer.cut()
        return found
    }

    func renderer(_ r: SCNSceneRenderer, updateAtTime now: TimeInterval) {
        if Clip.time != nil, !Thread.isMainThread { return }     // Aufnahme rechnet nur im Main-Thread, sonst warten beide aufeinander
        lock.lock(); defer { lock.unlock() }
        guard let match, let renderer else { return }
        let dt = Clip.time == nil ? min(now - (last ?? now), 0.1) : clipStep; last = now
        clipStep = 0
        if dt > 0 { fps += (1 / dt - fps) * 0.05 }
        if running {
            for t in 0..<2 where match.inputs[t] != nil { match.inputs[t] = pads[t] ?? PadInput() }
            bank += dt * (match.slowMotion ? 0.32 : 1)
            while bank >= Match.dt { match.step(); bank -= Match.dt }
        }
        let events = match.events; match.events.removeAll()
        for e in events { handle(e) }
        SCNTransaction.begin(); SCNTransaction.animationDuration = 0
        renderer.update(match, lead: running ? bank : 0, dt: running ? dt * (match.slowMotion ? 0.32 : 1) : 0, orbit: demo)
        SCNTransaction.commit()
        frame += 1
        if frame % 2 == 0 { sound?.ambience(menu: demo, match) }
        if frame % 5 == 0 || Clip.time != nil { publish(match) }
        if case .fulltime = match.phase, running {
            running = false
            let d = demo, ended = match
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self, self.match === ended else { return }     // inzwischen neues Spiel gestartet
                if d { if self.hud.screen == .menu { self.menu() } } else if self.hud.screen == .playing { self.hud.screen = .finished }
            }
        }
    }

    private func handle(_ e: MatchEvent) {
        if case .cut = e { renderer.cut() }
        if demo { return }
        sound?.handle(e, match); rumble(e)
        switch e {
        case .goal(let t):
            banner("TOR  \(match.teams[t].short)", 1.3)
            if let g = match.scorers.last {
                let n = match.scorers.filter { $0.team == t && $0.name == g.name }.count
                lower(.init(title: g.name, sub: "\(g.minute). Minute" + (n > 1 ? "  ·  \(n). Tor heute" : "  ·  \(match.teams[t].name)"), team: t, card: nil), after: 2, for: 3.4)
            }
        case .message(let s): if s != "ECKE" { banner(s, 1.0) }
        case .card(let i, let c):
            let p = match.players[i]
            lower(.init(title: "\(p.number)  \(p.name)", sub: c == .yellow ? "Gelbe Karte" : c == .second ? "Gelb-Rote Karte" : "Rote Karte", team: p.team, card: c), after: 0.9, for: 3)
        case .wipe(let k, let t):
            var a = match.teams[t].shirt, b = match.teams[t].accent, text = ""
            switch k {
            case .corner: text = "ECKE"
            case .goal: text = match.scorers.last.map { $0.name.replacingOccurrences(of: " (ET)", with: "").uppercased() } ?? "TOR"
            case .card(let c): text = c == .yellow ? "GELB" : c == .second ? "GELB-ROT" : "ROT"
            case .kickoff: if len2(a - b) < 0.05 { b = V3(0.9, 0.9, 0.9) }
            case .penalty: if a.sum() < 0.6 { a = b }
            }
            DispatchQueue.main.async {
                self.curtainID += 1; let id = self.curtainID
                self.hud.lower = nil; self.hud.curtain = .init(id: id, kind: k, a: a, b: b, text: text)
                Clip.later(1.05) { if self.curtainID == id { self.hud.curtain = nil } }
            }
        default: break
        }
    }

    private func len2(_ v: V3) -> Double { v.x * v.x + v.y * v.y + v.z * v.z }

    private func lower(_ l: Lower, after: Double, for t: Double) {
        DispatchQueue.main.async {
            Clip.later(after) {
                guard self.hud.screen == .playing else { return }
                self.hud.lower = l
                Clip.later(t) { if self.hud.lower == l { self.hud.lower = nil } }
            }
        }
    }

    private func banner(_ s: String, _ t: Double) {
        DispatchQueue.main.async {
            self.bannerID += 1; let id = self.bannerID
            self.hud.banner = s
            Clip.later(t) { if self.bannerID == id { self.hud.banner = nil } }
        }
    }

    private func publish(_ m: Match) {
        var s = Snapshot()
        s.score = m.score; s.clock = m.clock; s.ball = m.ball.pos.flat; s.stats = m.stats; s.scorers = m.scorers; s.charge = m.charge
        s.human = m.inputs.map { $0 != nil }
        s.cinema = renderer.cinema
        s.spot = m.penalty.map { ($0.team, $0.stage) }
        for t in 0..<2 { s.off[t] = m.players.filter { $0.team == t && $0.sentOff }.count }
        for (i, p) in m.players.enumerated() where !p.sentOff { s.dots.append((p.pos, p.team, m.inputs[p.team] != nil && m.controlled[p.team] == i)) }
        for t in 0..<2 {
            // Computerteam: Spieler, der dem Ball am nächsten ist
            let i = s.human[t] ? m.controlled[t] ?? t * 11 : (t * 11..<t * 11 + 11).min { len(m.players[$0].pos - s.ball) < len(m.players[$1].pos - s.ball) }!
            s.names[t] = "\(m.players[i].number)  \(m.players[i].name)"; s.stamina[t] = m.players[i].stamina
        }
        DispatchQueue.main.async { self.hud.snap = s }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!, game: Game!, overlay: NSHostingView<HUDView>!, timer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = CommandLine.arguments
        func arg(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        let shot = arg("--shot")
        game = Game(silent: shot != nil && !args.contains("--log-voice"))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 810), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Flutlicht"; window.contentMinSize = NSSize(width: 1100, height: 700); window.collectionBehavior = [.fullScreenPrimary]
        overlay = NSHostingView(rootView: HUDView(m: game.hud))
        let root = NSView(frame: window.contentLayoutRect)
        for v in [game.view, overlay!] as [NSView] { v.frame = root.bounds; v.autoresizingMask = [.width, .height]; root.addSubview(v) }
        window.contentView = root; window.center(); if shot == nil { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) } else { window.orderBack(nil) }     // Bildtests stören kein laufendes Spiel

        if shot == nil || arg("--scene") == "title" { game.title() }
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [unowned self] e in
            if e.type == .flagsChanged { game.input.flags(e); return e }
            if e.modifierFlags.contains(.command) { return e }
            if game.hud.screen == .title { if e.type == .keyDown, !e.isARepeat { game.hud.leaveTitle() }; return nil }
            let playing = game.hud.screen == .playing
            if e.type == .keyDown, !e.isARepeat {
                if e.keyCode == 53 { game.togglePause(); return nil }
                if e.keyCode == 46 { game.toggleMute(); return nil }
            }
            guard playing else { return e }
            game.input.key(e, down: e.type == .keyDown)
            return nil
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [unowned self] _ in
            if shot == nil, game.hud.screen == .playing { game.pause(true) }
        }
        timer = Timer(timeInterval: 1 / 60, repeats: true) { [unowned self] _ in game.poll() }
        RunLoop.main.add(timer!, forMode: .common)

        // Diagnose: Stick- und Tastenwerte ausgeben, z. B. um Stick-Drift zu erkennen.
        if args.contains("--pads") {
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                for c in InputHub.controllers {
                    let g = c.extendedGamepad!
                    print(String(format: "%@ L %.2f %.2f  D %.0f %.0f  R %.2f %.2f  R2 %.2f", c.productCategory, g.leftThumbstick.xAxis.value, g.leftThumbstick.yAxis.value,
                                 g.dpad.xAxis.value, g.dpad.yAxis.value, g.rightThumbstick.xAxis.value, g.rightThumbstick.yAxis.value, g.rightTrigger.value),
                          g.buttonA.isPressed ? "✕" : "", g.buttonB.isPressed ? "○" : "", g.buttonX.isPressed ? "□" : "", g.buttonY.isPressed ? "△" : "")
                }
            }
        }
        if let shot {
            var clipSeed: UInt64 = 3
            if arg("--scene") != "menu", arg("--scene") != "title" {
                if arg("--scene") != "solo", !args.contains("--human") { game.hud.mode = .watch }
                var seed = UInt64(arg("--seed") ?? "3")!
                defer { clipSeed = seed }
                game.start(seed: seed)
                let what = arg("--scene")
                // Kommt die gesuchte Szene in dieser Partie nicht vor, die nächste versuchen.
                while !game.skip(to: Double(arg("--at") ?? "20")!, until: { m in
                    switch what {
                    case "goal": if case .goal(let t, _, _) = m.phase { return t < 5.8 }; return false
                    case "dive": return m.players.contains { $0.pose == .dive && $0.poseTime > 0.2 }
                    case "slide": return m.players.contains { $0.pose == .slide }
                    case "header": return m.players.contains { $0.headTime < 0.05 }
                    case "shot": return m.players.contains { $0.kickTime < 0.05 && $0.kickPower > 0.75 && !$0.isKeeper }
                    case "throw": if case .restart(let r) = m.phase { return r.kind == .throwIn && r.spot.y > 0 }; return false
                    case "end": if case .fulltime = m.phase { return true }; return false
                    default: return false
                    }
                }), ["goal", "dive", "slide", "header", "shot", "throw"].contains(what), seed < 40 { seed += 1; game.start(seed: seed) }
            }
            // --lead 3: dieselbe Partie noch einmal, aber 3 Sekunden vor der gefundenen Szene beginnen
            if let lead = arg("--lead").flatMap(Double.init) { let t = game.time; game.start(seed: clipSeed); game.skip(to: t - lead) }
            switch arg("--scene") {          // seltene Szenen direkt herbeiführen
            case "corner": game.provoke(.corner, nil)
            case "penalty": game.provoke(.penalty, nil)
            case "card": game.provoke(.freeKick, .yellow)
            case "second": game.provoke(.freeKick, .second)
            case "red": game.provoke(.penalty, .red)
            default: break
            }
            if args.contains("--closeup") { game.closeup(arg("--scene") ?? "") }
            let wait = Double(arg("--wait") ?? "0.8")!, frames = Int(arg("--frames") ?? "0")!, step = Double(arg("--step") ?? "0.08")!
            // Bildfolge für Bewegungen: --frames 8 speichert vorab 8 Bilder im Abstand von --step Sekunden (0,08)
            // --clip 15: Bildfolge mit fester Bildrate, unabhängig von der Rechenzeit (für docs/spiel.webp)
            if let rate = arg("--clip").flatMap(Double.init) { record(shot, frames, 1 / rate, 0); return }
            for i in 0..<frames {
                DispatchQueue.main.asyncAfter(deadline: .now() + wait + Double(i) * step) {
                    let img = self.compose()
                    try? NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .jpeg, properties: [:])!.write(to: URL(fileURLWithPath: shot.replacingOccurrences(of: ".png", with: String(format: "_%02d.jpg", i))))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + Double(frames) * step + 0.3) { self.capture(shot) }
        }
    }

    private func record(_ path: String, _ n: Int, _ dt: Double, _ i: Int) {
        if i == 0 { Clip.time = 0; game.view.isPlaying = false; game.view.rendersContinuously = false }
        if i == n { exit(0) }
        game.advanceClip(dt)
        // Kurz an die Ereignisschleife zurückgeben, damit das HUD den neuen Stand zeichnet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            autoreleasepool {
                try? NSBitmapImageRep(data: self.compose().tiffRepresentation!)!.representation(using: .jpeg, properties: [.compressionFactor: 0.95])!
                    .write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: String(format: "_%03d.jpg", i))))
            }
            self.record(path, n, dt, i + 1)
        }
    }

    private func compose() -> NSImage {
        let img = game.view.snapshot(), b = overlay.bounds
        // Eigenes Bitmap mit Alphakanal: das Standard-Bitmap wäre deckend und würde das 3D-Bild verdecken.
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width), pixelsHigh: Int(b.height), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = b.size
        overlay.cacheDisplay(in: b, to: rep)
        let out = NSImage(size: b.size)
        out.lockFocus(); img.draw(in: b); rep.draw(in: b, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); out.unlockFocus()
        return out
    }

    /// 3D-Bild und HUD zusammen als PNG speichern und beenden.
    private func capture(_ path: String) {
        let img = game.view.snapshot(), out = compose()
        func save(_ i: NSImage, _ p: String) {
            try? NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p))
        }
        save(out, path); save(img, path.replacingOccurrences(of: ".png", with: "_3d.png"))
        print(String(format: "Bild gespeichert, %.0f fps", game.fps))
        for c in InputHub.controllers {
            print("Controller: \(c.vendorName ?? "?") | \(c.productCategory) | Licht \(c.light != nil) | Vibration \(c.haptics != nil) | Akku \(c.battery?.batteryLevel ?? -1)",
                  "| Stick \(c.extendedGamepad!.leftThumbstick.xAxis.value) \(c.extendedGamepad!.leftThumbstick.yAxis.value)")
        }
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(CommandLine.arguments.contains("--shot") ? .accessory : .regular)
let bar = NSMenu(), appItem = NSMenuItem(), viewItem = NSMenuItem()
bar.addItem(appItem); bar.addItem(viewItem)
appItem.submenu = NSMenu(); appItem.submenu!.addItem(withTitle: "Flutlicht beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
viewItem.submenu = NSMenu(title: "Darstellung")
let full = viewItem.submenu!.addItem(withTitle: "Vollbild", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f"); full.keyEquivalentModifierMask = [.command, .control]
app.mainMenu = bar
app.run()
