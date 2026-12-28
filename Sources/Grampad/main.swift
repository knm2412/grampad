import AppKit
import ScaleCore

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow!, view: ScaleView!, link: CADisplayLink?, noteTimer: Timer?, calibrating: Double?, spoken = "", drawn = 0.0, log: [String] = []
    private let trackpad = Trackpad(), store = UserDefaults.standard
    private var scale: Scale { view.scale }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Grampad"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.appearance = NSAppearance(named: .darkAqua); window.contentMinSize = NSSize(width: 700, height: 580); window.isReleasedWhenClosed = false; window.delegate = self; window.center()
        view = ScaleView(frame: window.contentView!.bounds); window.contentView = view
        view.unit = Unit(rawValue: store.string(forKey: "unit") ?? "") ?? .g; view.saved = store.array(forKey: "saved") as? [Double] ?? []
        let f = store.double(forKey: "factor"); if f >= 0.5, f <= 2 { scale.factor = f }
        view.act = { [weak self] in self?.perform($0) }; view.typed = { [weak self] in self?.finishCalibration($0) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.run(false); self?.trackpad.forget() }
        window.makeKeyAndOrderFront(nil); window.makeFirstResponder(view); NSApp.activate(ignoringOtherApps: true)
        link = view.displayLink(target: self, selector: #selector(frame)); link?.add(to: .main, forMode: .common)
    }
    @objc private func frame() {
        let t = now, gone = min(0.05, t - drawn); drawn = t
        if view.on { scale.tick(t) }
        if window.occlusionState.contains(.visible) { view.animate(gone); view.needsDisplay = true }
        if view.headline != spoken { spoken = view.headline; NSAccessibility.post(element: view!, notification: .valueChanged) }
    }

    private func receive(_ f: Force) { guard view.on else { return }; scale.feed(now, force: f); note("force", String(format: "%.0f at %.2f %.2f", f.grams, f.x, f.y)) }
    private func note(_ kind: String, _ said: String) { if log.count < 60_000 { log.append(String(format: "%.3f,%@,%@,%.1f,%@,%.1f\n", now, kind, said, scale.grams, scale.steady ? "yes" : "no", scale.last ?? 0)) } }
    private func receive(_ on: [Contact], _ said: String) {
        guard view.on else { return }; scale.feed(now, contacts: on); note("touch", said)
    }
    /// The last ten weighings, to find out what went wrong with a reading. They stay on this Mac.
    private func writeLog() {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Grampad")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let name = DateFormatter(); name.locale = Locale(identifier: "en_US_POSIX"); name.dateFormat = "yyyy-MM-dd HH-mm-ss"
        try? log.joined().write(to: dir.appendingPathComponent("weighing \(name.string(from: Date())).csv"), atomically: true, encoding: .utf8)
        let mine = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("weighing ") && $0.hasSuffix(".csv") }.sorted()
        for old in mine.dropLast(10) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old)) }
    }
    private func say(_ s: String) { view.note = s; noteTimer?.invalidate(); noteTimer = .scheduledTimer(withTimeInterval: 3.5, repeats: false) { [weak self] _ in self?.view.note = nil } }

    private func perform(_ a: ScaleView.Action) {
        switch a {
        case .toggle: run(!view.on)
        case .stop: run(false)
        case .zero: scale.rezero(); log.append("\(now),space,,,,\n")
        case .units: view.unit = view.unit == .g ? .oz : .g; store.set(view.unit.rawValue, forKey: "unit")
        case .save:
            guard let g = scale.steady && scale.grams >= Scale.smallest ? scale.grams : scale.last else { say("Nothing to save yet. Wait for a steady reading"); return }
            view.saved.append(g); store.set(view.saved, forKey: "saved"); say("Saved \(view.unit.text(g)) \(view.unit.rawValue)")
        case .calibrate:
            guard view.on, let raw = scale.calibrationReading else { say("First weigh something known, 20 g or more"); return }
            calibrating = raw; view.entry = ""
        case .fresh: scale.newItem(); say("New item. The average starts over"); log.append("\(now),new item,,,,\n")
        case .foil: guard view.on else { return }; scale.foil.toggle(); log.append("\(now),foil \(scale.foil),,,,\n"); say(scale.foil ? "Foil mode. Lay the strip, then press Space" : "Foil mode off")
        case .uncalibrate: scale.factor = 1; store.removeObject(forKey: "factor"); scale.reset(); say("Calibration removed")
        case .clear: view.saved = []; store.removeObject(forKey: "saved")
        }
    }
    private func finishCalibration(_ text: String?) {
        defer { view.entry = nil; calibrating = nil }
        guard let text, let raw = calibrating else { return }
        guard let real = Double(text), scale.calibrate(raw: raw, real: real) else { say("Not changed. That is too far from the reading"); return }
        store.set(scale.factor, forKey: "factor"); say("Calibrated")
    }

    /// While weighing, the pointer is frozen on this window so a heavy item cannot click on anything else.
    private func run(_ on: Bool) {
        guard on != view.on, !on || NSApp.isActive else { return }
        if on {
            scale.foil = false; view.note = nil; log = ["time,kind,trackpad says,grams,steady,last\n"]
            if let problem = trackpad.start(touches: { [weak self] in self?.receive($0, $1) }, force: { [weak self] in self?.receive($0) }) { say(problem); return }
            view.on = true; window.makeFirstResponder(view)
            NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching]       // macOS undoes this on quit
            let f = window.frame, h = NSScreen.screens[0].frame.height
            CGWarpMouseCursorPosition(CGPoint(x: f.midX, y: h - f.midY)); CGAssociateMouseAndMouseCursorPosition(0); NSCursor.hide()
        } else {
            view.on = false; trackpad.stop(); writeLog(); view.entry = nil; calibrating = nil; scale.reset()
            NSApp.presentationOptions = []; CGAssociateMouseAndMouseCursorPosition(1); NSCursor.unhide()
        }
    }
    func applicationWillResignActive(_ n: Notification) { run(false) }
    func windowDidResignKey(_ n: Notification) { run(false) }
    func applicationWillTerminate(_ n: Notification) { run(false) }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }

    private func buildMenu() {
        let bar = NSMenu(), app = NSMenu(), sub = NSMenu(title: "Scale")
        app.addItem(withTitle: "Quit Grampad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for (t, s) in [("Start", #selector(menuStart)), ("Switch Between g and oz", #selector(menuUnits)), ("Remove Calibration", #selector(menuUncalibrate)), ("Clear Saved Readings", #selector(menuClear))] { sub.addItem(withTitle: t, action: s, keyEquivalent: "").target = self }
        for m in [app, sub] { let i = NSMenuItem(); i.submenu = m; bar.addItem(i) }
        NSApp.mainMenu = bar
    }
    @objc private func menuStart() { perform(.toggle) }
    @objc private func menuUnits() { perform(.units) }
    @objc private func menuUncalibrate() { perform(.uncalibrate) }
    @objc private func menuClear() { perform(.clear) }
    func validateMenuItem(_ i: NSMenuItem) -> Bool { i.action == #selector(menuUncalibrate) ? scale.factor != 1 : i.action == #selector(menuClear) ? !view.saved.isEmpty : true }
}

/// --listen <seconds>: prints what the trackpad reports, without a window.
func listen(_ seconds: Double) -> Int32 {
    let pad = Trackpad(), scale = Scale(); var touches = 0, forces = 0, said = "", next = 0.0, high = 0.0; func now() -> Double { ProcessInfo.processInfo.systemUptime }
    if let problem = pad.start(touches: { touches += 1; said = $1; scale.feed(now(), contacts: $0) }, force: { f in
        forces += 1; high = max(high, f.grams); let t = now(); scale.feed(t, force: f)
        if t > next { next = t + 0.25; print(String(format: "whole pad %.0f at %.2f, %.2f  weight %.1f g  touches [%@]", f.grams, f.x, f.y, scale.grams, said)) }
    }) { print(problem); return 1 }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)); pad.stop(); print("force reports \(forces), touch reports \(touches), most \(high)"); return 0
}
/// --shots <folder>: pictures of the main states with made-up contacts.
func shots(_ dir: String) {
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func shot(_ name: String, _ size: NSSize = NSSize(width: 860, height: 660), _ set: (ScaleView) -> Void) {
        let v = ScaleView(frame: NSRect(origin: .zero, size: size)); set(v); let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!, start = Date()
        for _ in 0..<10 { v.cacheDisplay(in: v.bounds, to: r) }; print(name, String(format: "%.1f ms a frame", Date().timeIntervalSince(start) * 100))
        try? r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    func weigh(_ v: ScaleView, _ item: Double, _ seconds: Double = 2.6, finger: Bool = false) {
        v.on = true; for i in 0..<Int((0.5 + seconds) * 125) {
            let t = Double(i) / 125, wave = sin(Double(i) * 0.9), hand = finger ? 25 + 3 * wave : 0, there = t > 0.5 ? item + wave : 0, all = max(1, hand + there)
            v.scale.feed(t, contacts: finger ? [Contact(id: 1, x: 0.2, y: 0.35, pressure: hand)] : []); v.scale.feed(t, force: Force(grams: hand + there, x: (0.2 * hand + 0.58 * there) / all, y: (0.35 * hand + 0.5 * there) / all)); v.animate(1.0 / 125)
        }
    }
    shot("start") { for _ in 0..<130 { $0.animate(1.0 / 60) } }
    shot("light") { weigh($0, 12) }
    shot("steady") { weigh($0, 182); $0.saved = [48, 183, 181] }
    shot("finger") { weigh($0, 96, 0.8, finger: true) }
    shot("landing-small", NSSize(width: 700, height: 580)) { weigh($0, 1204, 0.35); $0.unit = .oz; $0.saved = Array(repeating: 1204, count: 12) }
    shot("rough-small", NSSize(width: 700, height: 580)) { v in v.on = true; for (i, g) in [90, 200, 340, 400, 410, 405, 408, 410, 300, 200, 90].enumerated() { v.scale.feed(Double(i) * 0.012, force: Force(grams: Double(g), x: 0.4, y: 0.5)) }; for i in 0..<120 { v.scale.tick(0.2 + Double(i) / 60); v.animate(1.0 / 60) } }
    shot("heavy-wide", NSSize(width: 1400, height: 860)) { weigh($0, 2210) }
    shot("calibrate") { weigh($0, 52); $0.entry = "50" }
}
/// --icon <folder.iconset>: the app icon in every size macOS asks for.
func icons(_ dir: String) {
    guard let picture = SheetPicture() else { return }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
        let side = points * scale, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let g = NSGraphicsContext(bitmapImageRep: r)!.cgContext; drawIcon(g, CGFloat(side), picture); g.flush()
        try? r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}

let app = NSApplication.shared, args = CommandLine.arguments
if args.count > 2, args[1] == "--listen" { exit(listen(Double(args[2]) ?? 10)) }
if args.count > 2, args[1] == "--shots" { shots(args[2]); exit(0) }
if args.count > 2, args[1] == "--icon" { icons(args[2]); exit(0) }
let delegate = Delegate(); app.setActivationPolicy(.regular); app.delegate = delegate; app.run()
