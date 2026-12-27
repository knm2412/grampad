import AppKit
import ScaleCore

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow!, view: ScaleView!, link: CADisplayLink?, noteTimer: Timer?, calibrating: Double?, spoken = "", log: [String] = []
    private let trackpad = Trackpad(), store = UserDefaults.standard
    private var scale: Scale { view.scale }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Grampad"; window.contentMinSize = NSSize(width: 700, height: 580); window.isReleasedWhenClosed = false; window.delegate = self; window.center()
        view = ScaleView(frame: window.contentView!.bounds); window.contentView = view
        view.unit = Unit(rawValue: store.string(forKey: "unit") ?? "") ?? .g; view.saved = store.array(forKey: "saved") as? [Double] ?? []
        let f = store.double(forKey: "factor"); if f >= 0.5, f <= 2 { scale.factor = f }
        view.act = { [weak self] in self?.perform($0) }; view.typed = { [weak self] in self?.finishCalibration($0) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.run(false); self?.trackpad.forget() }
        window.makeKeyAndOrderFront(nil); window.makeFirstResponder(view); NSApp.activate(ignoringOtherApps: true)
        link = view.displayLink(target: self, selector: #selector(frame)); link?.add(to: .main, forMode: .common)
    }
    @objc private func frame() {
        if view.on { scale.check(now) }
        view.needsDisplay = true
        if view.headline != spoken { spoken = view.headline; NSAccessibility.post(element: view!, notification: .valueChanged) }
    }

    private func receive(_ on: [Contact], _ said: String) {
        guard view.on else { return }; scale.feed(now, on)
        if log.count < 60_000 { log.append(String(format: "%.3f,%@,%@,%.1f,%.1f\n", now, said, "\(scale.phase)", scale.grams, scale.last ?? 0)) }
    }
    /// The last weighing, to find out what went wrong with a reading. Stays on this Mac and is replaced each time.
    private func writeLog() {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Grampad")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? log.joined().write(to: dir.appendingPathComponent("last.csv"), atomically: true, encoding: .utf8)
    }
    private func say(_ s: String) { view.note = s; noteTimer?.invalidate(); noteTimer = .scheduledTimer(withTimeInterval: 3.5, repeats: false) { [weak self] _ in self?.view.note = nil } }

    private func perform(_ a: ScaleView.Action) {
        switch a {
        case .toggle: run(!view.on)
        case .stop: run(false)
        case .zero: if !scale.rezero() { say("Rest a finger on the trackpad first") }; log.append("\(now),space,,,\n")
        case .units: view.unit = view.unit == .g ? .oz : .g; store.set(view.unit.rawValue, forKey: "unit")
        case .save:
            guard let g = scale.last else { say("Nothing to save yet. Wait for a steady reading"); return }
            view.saved.append(g); store.set(view.saved, forKey: "saved"); say("Saved \(view.unit.text(g)) \(view.unit.rawValue)")
        case .calibrate:
            guard view.on, let raw = scale.calibrationReading else { say("Weigh something you know first, 20 g or more. Ten US nickels are 50 g"); return }
            calibrating = raw; view.entry = ""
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
            scale.reset(); view.note = nil; log = ["time,trackpad id:state:pressure,phase,grams,last\n"]
            if let problem = trackpad.start({ [weak self] in self?.receive($0, $1) }) { say(problem); return }
            view.on = true; window.makeFirstResponder(view)
            NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching]       // macOS undoes this on quit
            let f = window.frame, h = NSScreen.screens[0].frame.height
            CGWarpMouseCursorPosition(CGPoint(x: f.midX, y: h - f.midY)); CGAssociateMouseAndMouseCursorPosition(0); NSCursor.hide()
        } else {
            view.on = false; trackpad.stop(); writeLog(); view.entry = nil; calibrating = nil; scale.check(.infinity)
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
    let pad = Trackpad(), scale = Scale(); var frames = 0, touching = 0, low = Double.infinity, high = 0.0, next = 0.0
    if let problem = pad.start({ on, _ in
        let t = ProcessInfo.processInfo.systemUptime; frames += 1; scale.feed(t, on); guard !on.isEmpty else { return }
        let p = on.reduce(0) { $0 + $1.pressure }; touching += 1; low = min(low, p); high = max(high, p)
        if t > next { next = t + 0.25; print(String(format: "contacts %d  raw %.0f  weight %.1f g  %@", on.count, p, scale.grams, "\(scale.phase)")) }
    }) { print(problem); return 1 }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)); pad.stop()
    print("frames \(frames), touching \(touching)" + (touching > 0 ? ", raw \(low) to \(high)" : "")); return 0
}
/// --shots <folder>: pictures of the main states with made-up contacts.
func shots(_ dir: String) {
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func shot(_ name: String, _ look: NSAppearance.Name, _ size: NSSize = NSSize(width: 820, height: 640), _ set: (ScaleView) -> Void) {
        let v = ScaleView(frame: NSRect(origin: .zero, size: size)); v.appearance = NSAppearance(named: look); set(v)
        let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    func weigh(_ v: ScaleView, _ item: Double, _ seconds: Double = 1.4) {
        v.on = true; for i in 0..<Int((1.3 + seconds) * 125) { let t = Double(i) / 125, wave = 2 * sin(Double(i) * 0.9); if i == 10 { _ = v.scale.rezero() }; v.scale.feed(t, [Contact(id: 1, x: 0.3, y: 0.45, major: 7, minor: 6, pressure: 25 + wave + (t > 1.3 ? item : 0))]) }
    }
    shot("start", .aqua) { _ in }
    shot("unzeroed", .aqua) { $0.on = true; for i in 0..<60 { $0.scale.feed(Double(i) / 125, [Contact(id: 1, x: 0.3, y: 0.45, major: 7, minor: 6, pressure: 25)]) } }
    shot("steady", .aqua) { weigh($0, 182); $0.saved = [48, 183, 181] }
    shot("steady-dark", .darkAqua) { weigh($0, 182); $0.saved = [48, 183, 181] }
    shot("settling-small", .aqua, NSSize(width: 700, height: 580)) { weigh($0, 1204, 0.5); $0.unit = .oz; $0.saved = Array(repeating: 1204, count: 12) }
    shot("calibrate", .darkAqua) { weigh($0, 52); $0.entry = "50" }
}

let app = NSApplication.shared, args = CommandLine.arguments
if args.count > 2, args[1] == "--listen" { exit(listen(Double(args[2]) ?? 10)) }
if args.count > 2, args[1] == "--shots" { shots(args[2]); exit(0) }
let delegate = Delegate(); app.setActivationPolicy(.regular); app.delegate = delegate; app.run()
