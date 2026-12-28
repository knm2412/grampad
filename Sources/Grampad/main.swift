import AppKit
import ScaleCore

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    fileprivate var window: NSWindow!, view: ScaleView!
    private var link: CADisplayLink?, noteTimer: Timer?, calibrating: Double?, spoken = "", drawn = 0.0, log: [String] = [], resume = false
    fileprivate var paused: Bool?       // paused for the logbook, and whether foil mode was on
    fileprivate var hidden = false       // for checks: a window far off the screen that never comes to the front
    fileprivate var logbook = Logbook(folder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Grampad Logbook"))
    private let trackpad = Trackpad(), store = UserDefaults.standard
    private var scale: Scale { view.scale }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Grampad"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.appearance = NSAppearance(named: .darkAqua); window.contentMinSize = NSSize(width: 700, height: 580); window.isReleasedWhenClosed = false; window.delegate = self; window.center()
        view = ScaleView(frame: window.contentView!.bounds); window.contentView = view
        view.unit = Unit(rawValue: store.string(forKey: "unit") ?? "") ?? .g
        let f = store.double(forKey: "factor"); if f >= 0.5, f <= 2 { scale.factor = f }
        view.act = { [weak self] in self?.perform($0) }; view.typed = { [weak self] in self?.finishCalibration($0) }; view.guide.close = { [weak self] in self?.openGuide() }; view.book.close = { [weak self] in self?.uncover() }; view.book.files = { [weak self] in guard let f = self?.logbook.folder else { return }; try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); NSWorkspace.shared.open(f) }
        view.book.delete = { [weak self] in do { try self?.logbook.delete($0); return nil } catch { return error.localizedDescription } }; view.card.answer = { [weak self] in self?.answer($0) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.run(false); self?.trackpad.forget() }
        window.makeFirstResponder(view); if hidden { window.orderBack(nil); window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000)) } else { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); if !store.bool(forKey: "guided") { openGuide() } }
        link = view.displayLink(target: self, selector: #selector(frame)); link?.add(to: .main, forMode: .common)
    }
    @objc private func frame() {
        let t = now, gone = min(0.05, t - drawn); drawn = t
        if view.on { scale.tick(t) }
        if window.occlusionState.contains(.visible) { view.animate(gone); view.refresh() }
        if view.headline != spoken { spoken = view.headline; NSAccessibility.post(element: view!, notification: .valueChanged) }
    }

    private func receive(_ f: Force) { guard view.on else { return }; scale.feed(now, force: f); note("force", String(format: "%.0f at %.2f %.2f", f.grams, f.x, f.y)) }
    private func note(_ kind: String, _ said: String) { if log.count < 60_000 { log.append(String(format: "%.3f,%@,%@,%.1f,%@,%.1f\n", now, kind, said, scale.grams, scale.steady ? "yes" : "no", scale.last ?? 0)) } }
    private func receive(_ on: [Contact], _ said: String) {
        guard view.on else { return }; scale.feed(now, contacts: on); note("touch", said)
    }
    /// The last ten weighings, to find out what went wrong with a reading. They stay on this Mac.
    private func writeLog() {
        guard log.count > 1, !hidden else { return }
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Grampad")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let name = DateFormatter(); name.locale = Locale(identifier: "en_US_POSIX"); name.dateFormat = "yyyy-MM-dd HH-mm-ss"
        try? log.joined().write(to: dir.appendingPathComponent("weighing \(name.string(from: Date())).csv"), atomically: true, encoding: .utf8)
        let mine = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("weighing ") && $0.hasSuffix(".csv") }.sorted()
        for old in mine.dropLast(10) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old)) }
    }
    private func say(_ s: String) { view.note = s; noteTimer?.invalidate(); noteTimer = .scheduledTimer(withTimeInterval: 3.5, repeats: false) { [weak self] _ in self?.view.note = nil } }

    private func perform(_ a: ScaleView.Action) {
        switch a {
        case .toggle: if view.asking == nil, view.book.isHidden, view.guide.isHidden { run(!view.on) }
        case .stop: run(false)
        case .zero: scale.rezero(); log.append("\(now),space,,,,\n")
        case .units: view.unit = view.unit == .g ? .oz : .g; store.set(view.unit.rawValue, forKey: "unit")
        case .calibrate:
            guard view.on, let raw = scale.calibrationReading else { say("First weigh something known, 20 g or more"); return }
            calibrating = raw; view.entry = ""
        case .drop: if scale.dropTry() { say("Last try removed"); log.append("\(now),drop,,,,\n") }
        case .logbook: openLogbook()
        case .help: openGuide()
        case .next:
            guard let average = scale.average else { say("Weigh something first"); return }
            log.append("\(now),next,,,,\n"); resume = view.on; run(false)       // frees the pointer for the buttons
            view.note = nil; view.card.clear(); view.card.ask(); view.asking = average; window.makeFirstResponder(view)
        case .foil: guard view.on else { return }; scale.foil.toggle(); log.append("\(now),foil \(scale.foil),,,,\n"); say(scale.foil ? "Foil mode. Lay the strip, then press Space" : "Foil mode off")
        case .uncalibrate: scale.factor = 1; store.removeObject(forKey: "factor"); scale.reset(); say("Calibration removed")
        }
    }
    private func answer(_ a: LogCard.Answer) {
        switch a {
        case .log: view.card.askName()
        case .back: view.card.ask(); window.makeFirstResponder(view)
        case .skip: finishItem("Not logged. Ready for the next item")
        case .name(let typed):
            guard let average = view.asking else { return }
            guard let name = Logbook.clean(typed) else { say("Type a name first"); view.card.askName(); return }
            do { let file = try logbook.save(name, grams: average, tries: scale.tries); finishItem("Logged as \(file.deletingPathExtension().lastPathComponent)") } catch { say("Could not save: \(error.localizedDescription)") }
        }
    }
    private func finishItem(_ message: String) {
        scale.nextItem(); view.asking = nil; window.makeFirstResponder(view); if resume { let foil = scale.foil; run(true); if foil { scale.foil = true } }; say(message)
    }
    /// The logbook and the guide work on every screen. Weighing pauses while one is open, and goes on when it closes.
    private func openLogbook() {
        guard view.book.isHidden else { uncover(); return }
        cover(); view.book.show(logbook.entries(), view.unit); view.animate(0)
    }
    private func openGuide() {
        guard view.guide.isHidden else { if !hidden { store.set(true, forKey: "guided") }; uncover(); return }
        cover(); view.guide.isHidden = false; view.guide.needsLayout = true; view.animate(0)
    }
    private func cover() {
        if view.on { let foil = scale.foil; run(false); paused = foil }
        view.book.isHidden = true; view.guide.isHidden = true; window.makeFirstResponder(view)
    }
    private func uncover() {
        view.book.isHidden = true; view.guide.isHidden = true; if view.asking != nil, view.card.naming { view.card.askName() } else { window.makeFirstResponder(view) }
        if let foil = paused { paused = nil; run(true); if foil, view.on { scale.foil = true } }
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
            paused = nil; scale.foil = false; view.note = nil; log = ["time,kind,trackpad says,grams,steady,last\n"]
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
        for (t, s) in [("Start", #selector(menuStart)), ("Switch Between g and oz", #selector(menuUnits)), ("Remove Calibration", #selector(menuUncalibrate)), ("Open Logbook", #selector(openLogbookMenu)), ("How to Weigh", #selector(menuGuide))] { sub.addItem(withTitle: t, action: s, keyEquivalent: s == #selector(openLogbookMenu) ? "l" : "").target = self }
        for m in [app, sub] { let i = NSMenuItem(); i.submenu = m; bar.addItem(i) }
        NSApp.mainMenu = bar
    }
    @objc private func menuStart() { perform(.toggle) }
    @objc private func menuUnits() { perform(.units) }
    @objc private func menuUncalibrate() { perform(.uncalibrate) }
    @objc private func menuGuide() { openGuide() }
    @objc private func openLogbookMenu() { openLogbook() }
    func validateMenuItem(_ i: NSMenuItem) -> Bool { i.action == #selector(menuUncalibrate) ? scale.factor != 1 : true }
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
        let v = ScaleView(frame: NSRect(origin: .zero, size: size)); set(v); v.layoutSubtreeIfNeeded(); for _ in 0..<60 { v.animate(0) }; let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!, start = Date()
        for _ in 0..<10 { v.refresh(); v.cacheDisplay(in: v.bounds, to: r) }; print(name, String(format: "%.1f ms a frame", Date().timeIntervalSince(start) * 100))
        try? r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    func weigh(_ v: ScaleView, _ item: Double, _ seconds: Double = 2.6, finger: Bool = false) {
        v.on = true; for i in 0..<Int((0.5 + seconds) * 125) {
            let t = Double(i) / 125, wave = sin(Double(i) * 0.9), hand = finger ? 25 + 3 * wave : 0, there = t > 0.5 ? item + wave : 0, all = max(1, hand + there)
            v.scale.feed(t, contacts: finger ? [Contact(id: 1, x: 0.2, y: 0.35, pressure: hand)] : []); v.scale.feed(t, force: Force(grams: hand + there, x: (0.2 * hand + 0.58 * there) / all, y: (0.35 * hand + 0.5 * there) / all)); v.animate(1.0 / 125)
        }
    }
    shot("start") { for _ in 0..<130 { $0.animate(1.0 / 60) } }
    for k in 0..<6 { shot("move-\(k)") { v in v.on = true; v.scale.feed(0, force: Force(grams: 0, x: 0.5, y: 0.5)); for i in 0..<(40 + k * 9) { let t = Double(i) / 60; if i > 42 { v.scale.feed(t, contacts: [Contact(id: 1, x: 0.2, y: 0.35, pressure: 14)]); v.scale.feed(t, force: Force(grams: 194, x: 0.58, y: 0.5)) }; v.animate(1.0 / 60) } } }
    for k in 0..<3 { shot("idle-\(k)") { v in for _ in 0..<(60 + k * 45) { v.animate(1.0 / 60) } } }
    shot("light") { weigh($0, 12) }
    /// The whole routine: a finger rests, the item lands, the finger lifts.
    func lifted(_ v: ScaleView, _ items: [Double]) {
        v.on = true; var t = 1.0; for g in items {
            for i in 0..<120 { t += 0.008; let all = 14 + (i > 60 ? g : 0); v.scale.feed(t, contacts: [Contact(id: 1, x: 0.2, y: 0.35, pressure: 14)]); v.scale.feed(t, force: Force(grams: all, x: 0.56, y: 0.5)); v.animate(0.008) }
            t += 0.008; v.scale.feed(t, contacts: []); for _ in 0..<4 { t += 0.008; v.scale.feed(t, force: Force(grams: g, x: 0.58, y: 0.5)) }; for _ in 0..<120 { t += 1.0 / 60; v.scale.tick(t); v.animate(1.0 / 60) }
            if g != items.last { t += 0.5; for _ in 0..<10 { t += 0.008; v.scale.feed(t, contacts: [Contact(id: 1, x: 0.2, y: 0.35, pressure: 14)]) }; t += 0.008; v.scale.feed(t, contacts: []); for _ in 0..<4 { t += 0.008; v.scale.feed(t, force: Force(grams: 0, x: 0.5, y: 0.5)) }; t += 0.5; v.scale.tick(t) }
        }
    }
    shot("steady") { lifted($0, [181, 183, 182]) }
    shot("guide") { $0.guide.isHidden = false }
    shot("guide-small", NSSize(width: 700, height: 580)) { $0.guide.isHidden = false }
    shot("finger") { weigh($0, 96, 0.8, finger: true) }
    shot("landing-small", NSSize(width: 700, height: 580)) { weigh($0, 1204, 0.35); $0.unit = .oz }
    shot("rough-small", NSSize(width: 700, height: 580)) { v in v.on = true; for (i, g) in [90, 200, 340, 400, 410, 405, 408, 410, 300, 200, 90].enumerated() { v.scale.feed(Double(i) * 0.012, force: Force(grams: Double(g), x: 0.4, y: 0.5)) }; for i in 0..<120 { v.scale.tick(0.2 + Double(i) / 60); v.animate(1.0 / 60) } }
    shot("below-small", NSSize(width: 700, height: 580)) { v in v.on = true; for i in 0..<60 { v.scale.feed(Double(i) / 100, contacts: [Contact(id: 1, x: 0.3, y: 0.4, pressure: 0)]); v.scale.feed(Double(i) / 100, force: Force(grams: 0, x: 0.5, y: 0.5)) } }
    shot("heavy-wide", NSSize(width: 1400, height: 860)) { weigh($0, 2210) }
    func pile(_ v: ScaleView) { weigh(v, 182); v.scale.tick(5); v.scale.tick(6); v.scale.reset(); v.on = false }
    shot("ask") { pile($0); $0.asking = 182; $0.card.ask() }
    shot("name-small", NSSize(width: 700, height: 580)) { pile($0); $0.asking = 182; $0.card.askName() }
    func book(_ v: ScaleView, _ e: [(String, String, String, Int)]) { v.book.show(e.map { Logbook.Entry(file: URL(fileURLWithPath: "/" + $0.0), name: $0.0, g: $0.1, oz: $0.2, tries: $0.3, weighed: "28 December 2026 at 11:10 AM") }, .g) }
    shot("logbook-small", NSSize(width: 700, height: 580)) { book($0, [("Earbuds", "53 g", "1.87 oz", 4), ("A very long name that somebody typed for a thing in the house", "1204 g", "42.47 oz", 1), ("Phone", "171 g", "6.03 oz", 2)]) }
    shot("logbook") { book($0, [("Headphones", "248 g", "8.75 oz", 3), ("Phone", "171 g", "6.03 oz", 2), ("Apple", "182 g", "6.42 oz", 3), ("House key", "11 g", "0.39 oz", 4)]) }
    shot("logbook-empty") { book($0, []) }
    shot("calibrate") { weigh($0, 52); $0.entry = "50" }
}
/// --try-log <folder>: weighs a made-up item in the real window, then logs it with real key presses into that folder. The window stays off the screen.
extension Delegate {
    /// Swipes a row with made-up trackpad events and clicks the red button. Takes a picture before the click.
    private func trySwipe(_ dir: String, _ ok: (Bool, String) -> Void) -> Bool {
        let book = view.book, w = window!; run(false); view.asking = nil; paused = nil; uncover()
        for (n, g) in [("Phone", 171.0), ("Mug", 342)] { _ = try? logbook.save(n, grams: g, tries: [g]); usleep(20_000) }
        func pump(_ s: Double) { let end = Date(timeIntervalSinceNow: s); while let e = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(e) } }
        openLogbook(); pump(0.4); let names = book.entries.map(\.name); ok(names == ["Mug", "Phone", "Nut 2"], "Rows are newest first: \(names)")
        let row = book.table.rect(ofRow: 1), at = book.table.convert(NSPoint(x: row.maxX - 40, y: row.midY), to: nil)
        // An event made by hand belongs to no window. Field 51 and this private call tie it to one, field 137 says natural scrolling.
        typealias Place = @convention(c) (CGEvent, CGPoint) -> Void; guard let place = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") else { ok(false, "Making a swipe"); return false }
        func finger(_ dx: Int32, _ phase: Int64) {
            let c = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0)!; c.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); c.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1); c.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            for (f, v) in [(51, w.windowNumber), (137, 1)] { c.setIntegerValueField(CGEventField(rawValue: UInt32(f))!, value: Int64(v)) }
            unsafeBitCast(place, to: Place.self)(c, CGPoint(x: at.x, y: w.frame.height - at.y)); if let e = NSEvent(cgEvent: c) { NSApp.postEvent(e, atStart: false) }
        }
        for (i, (dx, phase)) in ([(-2, 1)] + Array(repeating: (-8, 2), count: 20) + [(0, 4)] as [(Int32, Int64)]).enumerated() { RunLoop.main.add(Timer(timeInterval: 0.02 * Double(i) + 0.01, repeats: false) { _ in finger(dx, phase) }, forMode: .common) }
        pump(1.5); ok(book.table.rowActionsVisible, "Swiping a row left shows its button")
        if let r = book.bitmapImageRepForCachingDisplay(in: book.bounds) { book.cacheDisplay(in: book.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/swiped.png")) }
        ok(book.entries.count == 3, "The swipe alone deletes nothing")
        // Given straight to whatever sits under the pointer, because a window that is not in front gets no clicks.
        let hit = book.hitTest(book.superview!.convert(at, from: nil)); func press(_ k: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: k, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: k == .leftMouseDown ? 1 : 0)! }
        print("     under the pointer:", sequence(first: hit, next: { $0?.superview }).prefix(5).map { $0.map { String(describing: type(of: $0)) } ?? "-" })
        NSApp.postEvent(press(.leftMouseUp), atStart: false); hit?.mouseDown(with: press(.leftMouseDown))
        pump(1); let left = logbook.entries().map(\.name); ok(left == ["Mug", "Nut 2"] && book.entries.map(\.name) == left, "Clicking Delete deletes that item only: \(left)"); return left.count == 2
    }
    func tryLog(_ dir: String) -> Int32 {
        logbook = Logbook(folder: URL(fileURLWithPath: dir)); var bad: Int32 = 0; let w = window!, v = view!; var t = 0.0
        func ok(_ good: Bool, _ what: String) { print(good ? "ok  " : "FAIL", what); if !good { bad = 1 } }
        func key(_ s: String, _ code: UInt16 = 0, _ mods: NSEvent.ModifierFlags = []) { for kind in [NSEvent.EventType.keyDown, .keyUp] { NSApp.sendEvent(NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!) }; RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
        func weigh(_ g: Double) { v.scale.reset(); for f in [0.3, 0.6, 1, 1, 1, 1, 1, 0.5] { t += 0.012; v.scale.feed(t, force: Force(grams: g * f, x: 0.5, y: 0.5)) }; t += 0.1; v.scale.tick(t) }
        func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted() }
        key("l"); ok(!v.book.isHidden && v.book.entries.isEmpty, "L opens the logbook from the start screen"); key("n"); key(" "); ok(!v.on && v.asking == nil, "Other keys do nothing in it"); key("\u{1b}", 53); ok(v.book.isHidden, "Esc closes it")
        ok(v.picture?.image(v.sheet, [], CGSize(width: 400, height: 200), .white, scale: 1) != nil, "The silk draws")
        func bytes() -> Data? { v.clothPicture?.dataProvider?.data as Data? }; func run(_ n: Int) { for _ in 0..<n { v.animate(0.016) }; v.refresh() }
        v.layoutSubtreeIfNeeded(); run(1); let one = bytes(); run(300); ok(one != nil && one == bytes() && v.sheet.sag.allSatisfy { $0 == 0 }, "The board is flat and still while nothing presses")
        v.on = true; for g in [14.0, 14, 14] { t += 0.012; v.scale.feed(t, contacts: [Contact(id: 1, x: 0.4, y: 0.5, pressure: g)]); v.scale.feed(t, force: Force(grams: g, x: 0.4, y: 0.5)) }; run(6); let two = bytes(); run(6)
        ok(two != one && bytes() != two && (v.sheet.sag.max() ?? 0) > 1, "A finger bends it, and it moves"); v.on = false; v.scale.reset(); run(1500); ok(v.sheet.sag.allSatisfy { abs($0) < 0.01 }, "It goes flat again after")
        key("h"); let shown = !v.guide.isHidden; key("n"); key("h"); ok(shown && v.guide.isHidden && !v.on, "H opens and closes the guide"); key("h"); key("l"); key(" "); ok(v.guide.isHidden && v.book.isHidden && !v.on, "Space closes it without starting")
        key("n"); ok(v.asking == nil, "N without a weighing asks nothing")
        weigh(100); weigh(110); key("n"); ok(v.asking == 105 && !v.card.isHidden && !v.card.naming, "N asks about the average: \(v.asking ?? 0) g")
        key("l"); let there = !v.book.isHidden; key("l"); ok(there && v.book.isHidden && v.asking == 105 && !v.card.naming, "L opens and closes it over the question, which stays")
        key("\r", 36); ok(v.card.naming && files().isEmpty, "Return on Log asks for a name"); key("\r", 36); ok(v.card.naming && files().isEmpty, "An empty name is not saved")
        for c in "Nut" { key(String(c)) }; key("l", 37, .command); ok(!v.book.isHidden && v.card.naming, "Command-L opens it while naming"); key("\u{1b}", 53)
        for c in " 2" { key(String(c)) }; key("\r", 36); ok(files() == ["Nut 2.txt"] && v.asking == nil && v.card.isHidden, "Typing a name and Return saves one file: \(files())"); ok(v.scale.tries.isEmpty, "The next item starts fresh")
        weigh(50); key("n"); key("\r", 36); key("\u{1b}", 53); ok(!v.card.naming && v.asking != nil, "Esc goes back to the question"); key("\u{1b}", 53); ok(v.asking == nil && files().count == 1 && v.scale.tries.isEmpty, "Don't log saves nothing")
        weigh(60); weigh(90); key("\u{7f}", 51); ok(v.scale.tries.count == 1, "Delete drops the last try"); key("n"); (v.card.subviews.compactMap { $0 as? NSButton }.first { $0.title == "Log" })?.performClick(nil); ok(v.card.naming, "Clicking Log works too"); key("\u{1b}", 53); key("\u{1b}", 53)
        weigh(70); v.on = true; key("l"); ok(!v.book.isHidden && !v.on && v.scale.tries.count == 1, "L while weighing pauses it, frees the pointer and keeps the tries")
        ok(paused == false, "It remembers to go on when the logbook closes")       // weighing itself needs the window in front
        return trySwipe(dir, ok) && bad == 0 ? 0 : 1
    }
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
let delegate = Delegate(); app.setActivationPolicy(.regular); app.delegate = delegate
if args.count > 2, args[1] == "--try-log" { app.setActivationPolicy(.accessory); delegate.hidden = true; Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { _ in exit(delegate.tryLog(args[2])) } }
app.run()
