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
    private var bannerID = 0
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
        hud.teams = m.teams; hud.banner = nil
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
        default: return
        }
        DispatchQueue.main.async { if self.hud.mode != .watch { for n in InputHub.controllers.indices.prefix(2) { self.input.rumble(n, s.0, s.1) } } }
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
        lock.lock(); defer { lock.unlock() }
        guard let match, let renderer else { return }
        let dt = min(now - (last ?? now), 0.1); last = now
        if dt > 0 { fps += (1 / dt - fps) * 0.05 }
        if running {
            for t in 0..<2 where match.inputs[t] != nil { match.inputs[t] = pads[t] ?? PadInput() }
            bank += dt
            while bank >= Match.dt { match.step(); bank -= Match.dt }
        }
        let events = match.events; match.events.removeAll()
        for e in events { handle(e) }
        SCNTransaction.begin(); SCNTransaction.animationDuration = 0
        renderer.update(match, lead: running ? bank : 0, dt: running ? dt : 0, orbit: demo)
        SCNTransaction.commit()
        frame += 1
        if frame % 2 == 0 { sound?.ambience(menu: demo, heat: abs(match.ball.pos.x) > 34 ? 0.8 : 0.2) }
        if frame % 5 == 0 { publish(match) }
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
        case .goal(let t): banner("TOR  \(match.teams[t].short)", 3)
        case .message(let s): banner(s, 1.6)
        default: break
        }
    }

    private func banner(_ s: String, _ t: Double) {
        DispatchQueue.main.async {
            self.bannerID += 1; let id = self.bannerID
            self.hud.banner = s
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { if self.bannerID == id { self.hud.banner = nil } }
        }
    }

    private func publish(_ m: Match) {
        var s = Snapshot()
        s.score = m.score; s.clock = m.clock; s.ball = m.ball.pos.flat; s.stats = m.stats; s.scorers = m.scorers; s.charge = m.charge
        s.human = m.inputs.map { $0 != nil }
        for (i, p) in m.players.enumerated() { s.dots.append((p.pos, p.team, m.inputs[p.team] != nil && m.controlled[p.team] == i)) }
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

        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [unowned self] e in
            if e.type == .flagsChanged { game.input.flags(e); return e }
            if e.modifierFlags.contains(.command) { return e }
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
            if arg("--scene") != "menu" {
                if arg("--scene") != "solo" { game.hud.mode = .watch }
                var seed = UInt64(arg("--seed") ?? "3")!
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
                    case "corner": if case .restart(let r) = m.phase { return r.kind == .corner }; return false
                    case "throw": if case .restart(let r) = m.phase { return r.kind == .throwIn && r.spot.y > 0 }; return false
                    case "end": if case .fulltime = m.phase { return true }; return false
                    default: return false
                    }
                }), ["goal", "dive", "slide", "header", "shot", "corner", "throw"].contains(what), seed < 40 { seed += 1; game.start(seed: seed) }
            }
            if args.contains("--closeup") { game.closeup(arg("--scene") ?? "") }
            let wait = Double(arg("--wait") ?? "0.8")!, frames = Int(arg("--frames") ?? "0")!, step = Double(arg("--step") ?? "0.08")!
            // Bildfolge für Bewegungen: --frames 8 speichert vorab 8 Bilder im Abstand von --step Sekunden (0,08)
            for i in 0..<frames {
                DispatchQueue.main.asyncAfter(deadline: .now() + wait + Double(i) * step) {
                    let img = self.game.view.snapshot()
                    try? NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .jpeg, properties: [:])!.write(to: URL(fileURLWithPath: shot.replacingOccurrences(of: ".png", with: String(format: "_%02d.jpg", i))))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + Double(frames) * step + 0.3) { self.capture(shot) }
        }
    }

    /// 3D-Bild und HUD zusammen als PNG speichern und beenden.
    private func capture(_ path: String) {
        let img = game.view.snapshot(), b = overlay.bounds
        func save(_ i: NSImage, _ p: String) {
            try? NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p))
        }
        // Eigenes Bitmap mit Alphakanal: das Standard-Bitmap wäre deckend und würde das 3D-Bild verdecken.
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width), pixelsHigh: Int(b.height), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = b.size
        overlay.cacheDisplay(in: b, to: rep)
        let out = NSImage(size: b.size)
        out.lockFocus(); img.draw(in: b); rep.draw(in: b, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); out.unlockFocus()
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
