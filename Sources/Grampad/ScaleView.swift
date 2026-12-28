import AppKit
import ScaleCore

final class ScaleView: NSView {
    enum Action { case toggle, stop, zero, save, units, calibrate, foil, next, drop, logbook, uncalibrate, clear }
    let scale = Scale()
    var on = false, unit = Unit.g, saved: [Double] = [], entry: String?, note: String?
    var act: ((Action) -> Void)?, typed: ((String?) -> Void)?       // typed(nil) cancels

    /// The average waiting for "log" or "don't log", shown big while asking.
    var asking: Double? { didSet { card.isHidden = asking == nil; needsLayout = true } }
    let card = LogCard(), book = LogList()
    private var shown: Double { asking ?? scale.grams }
    override func layout() { super.layout(); book.frame = bounds; card.setFrameOrigin(NSPoint(x: (bounds.width - card.frame.width) / 2, y: 240 + (bounds.height - 280 - card.frame.height) / 2)) }

    override init(frame: NSRect) { super.init(frame: frame); card.isHidden = true; addSubview(card); addSubview(book); setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("Scale") }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    // An item's weight can click the trackpad and look like a gesture. The pointer is parked here, so all of it stops here.
    override func mouseDown(with e: NSEvent) { if !on, asking == nil, book.isHidden { act?(.toggle) } }
    override func rightMouseDown(with e: NSEvent) {}
    override func scrollWheel(with e: NSEvent) {}
    override func magnify(with e: NSEvent) {}
    override func rotate(with e: NSEvent) {}
    override func swipe(with e: NSEvent) {}
    override func smartMagnify(with e: NSEvent) {}
    override func quickLook(with e: NSEvent) {}
    override func pressureChange(with e: NSEvent) {}

    override func keyDown(with e: NSEvent) {
        guard !e.isARepeat || entry != nil else { return }
        let key = e.charactersIgnoringModifiers?.lowercased() ?? "", enter = e.keyCode == 36 || e.keyCode == 76
        if !book.isHidden { if e.keyCode == 53 || key == "l" { act?(.logbook) }; return }
        if asking != nil { if enter { card.accept() } else if e.keyCode == 53 { card.decline() } else if key == "l" { act?(.logbook) }; return }
        if let text = entry {
            if e.keyCode == 53 { typed?(nil) } else if enter { typed?(text) } else if e.keyCode == 51 { entry = String(text.dropLast()) }
            else if key.count == 1, "0123456789.".contains(key), text.count < 7, key != "." || !text.contains(".") { entry = text + key }
            return
        }
        if e.keyCode == 53 { act?(.stop) } else if enter { act?(.save) } else if e.keyCode == 51 { act?(.drop) }
        else { switch key { case " ": act?(on ? .zero : .toggle); case "u": act?(.units); case "k": act?(.calibrate); case "f": act?(.foil); case "n": act?(.next); case "l": act?(.logbook); default: super.keyDown(with: e) } }
    }

    var headline: String {
        if entry != nil { return "What does it really weigh?" }
        if let note { return note }
        if asking != nil { return card.naming ? "What should it be named?" : "Log this?" }
        guard on else { return "Press Space or click to start" }
        if scale.zeroing { return scale.finger ? "Lift your finger to zero" : "Zeroing" }
        if scale.grams > Scale.heavy { return "Too heavy. Take it off the trackpad" }
        if scale.belowZero { return "Not at zero yet. Lift your finger, then put it back" }
        if scale.missed { return "That did not count. Take it off, tap once, try again" }
        if scale.finger { return "Put the item on, then lift your finger" }
        if scale.empty { return !scale.foil ? "Put the item down, or hold a finger first" : scale.contacts.isEmpty ? "Foil not sensed. Press it flat or move it" : "Foil sensed. Put something on" }
        if scale.steady { return scale.grams < 0 ? "Below zero. Press Space to zero again" : scale.rough ? "Rough weight. Start with a finger for a closer one" : scale.locked ? "Weighed. Take it off and tap once before the next" : "Steady" }
        return "Settling"
    }
    /// Shown from the first weighing of an item until the next item.
    private var averageLine: String {
        guard let a = scale.average, case let n = scale.tries.count else { return "" }
        return "Average \(unit.text(a)) \(unit.rawValue)  (\(n) \(n == 1 ? "try" : "tries"))"
    }
    override func accessibilityValue() -> Any? { "\(headline). \(unit.text(shown)) \(unit == .g ? "grams" : "ounces"). \(averageLine)" }

    // MARK: Picture

    let sheet = Sheet(), picture = SheetPicture(); private var warmth = 0.0, nextDrop = 0.6, clock = 0.0
    /// Moves the picture on. Called once per drawn frame.
    func animate(_ seconds: Double) {
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion; sheet.damping = calm ? 14 : 2.4; clock += seconds
        if !on, !calm, clock > nextDrop { nextDrop = clock + .random(in: 1.4...2.6); sheet.drop(.random(in: 20...102), .random(in: 15...59), .random(in: 160...300)) }
        sheet.advance(seconds, scale.things.map { Sheet.Load(x: $0.x * Sheet.width, y: $0.y * Sheet.height, radius: $0.finger ? 4 : 6, depth: Sheet.depth($0.pressure * scale.factor)) })
        warmth += (max(0, shown) - warmth) * (1 - exp(-seconds * 5)); if asking != nil || !book.isHidden { let c = Tone.heat(warmth), color = NSColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: 1); card.tint = color; book.tint = color }
    }

    private func text(_ s: String, _ size: CGFloat, _ w: NSFont.Weight, _ alpha: CGFloat = 1, wide: Bool = false) -> NSAttributedString {
        let plain = NSFont.systemFont(ofSize: size, weight: w, width: wide ? .expanded : .standard)
        let even = plain.fontDescriptor.addingAttributes([.featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType, .selectorIdentifier: kMonospacedNumbersSelector]]])
        return NSAttributedString(string: s, attributes: [.font: NSFont(descriptor: even, size: size) ?? plain, .foregroundColor: NSColor(white: 1, alpha: alpha)])
    }

    override func draw(_ dirty: NSRect) {
        guard book.isHidden, let g = NSGraphicsContext.current?.cgContext else { return }
        let b = bounds, m: CGFloat = 36, side: CGFloat = 150, base = Tone.heat(warmth)
        g.setFillColor(base.cg); g.fill(b)
        let box = CGRect(x: 0, y: 240, width: b.width, height: b.height - 240 - 40)
        if let image = picture?.image(sheet, scale.things, box.size, base, scale: window?.backingScaleFactor ?? 2) { g.saveGState(); g.translateBy(x: 0, y: box.maxY); g.scaleBy(x: 1, y: -1); g.draw(image, in: CGRect(origin: .zero, size: box.size)); g.restoreGState() }

        // Reading, as large as fits beside the saved list
        text(headline, 20, .semibold).draw(at: NSPoint(x: m, y: 46))
        let digits = entry.map { $0.isEmpty ? "0" : $0 } ?? unit.text(shown), mark = text(entry != nil ? "g" : unit.rawValue, 40, .bold), room = b.width - m * 2 - side - 30 - mark.size().width - 10
        let faint = entry?.isEmpty == true || entry == nil && scale.finger       // a finger's push is still in it
        var number = text(digits, 150, .heavy, faint ? 0.5 : 1, wide: true); if number.size().width > room { number = text(digits, 150 * room / number.size().width, .heavy, faint ? 0.5 : 1, wide: true) }
        let size = number.size(), foot: CGFloat = 212, font = number.attribute(.font, at: 0, effectiveRange: nil) as! NSFont, small = mark.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
        number.draw(at: NSPoint(x: m - 6, y: foot - font.ascender)); mark.draw(at: NSPoint(x: m + size.width + 4, y: foot - small.ascender))

        // Settling bar, then how much the reading wobbles
        let good = scale.steady && !scale.finger && scale.grams >= Scale.smallest, p = scale.progress
        if entry != nil { text("Type grams, then Return. Esc cancels", 15, .medium).draw(at: NSPoint(x: m, y: 228)) }
        else if scale.average != nil { text(averageLine + (asking == nil && on ? "    Delete drops the last" : ""), 17, .semibold).draw(at: NSPoint(x: m, y: 228)) }
        else if on, scale.empty, !scale.zeroing, let last = scale.last { text("Last: \(unit.text(last)) \(unit.rawValue). Return saves it", 15, .medium).draw(at: NSPoint(x: m, y: 228)) }
        else if on, p > 0, !scale.finger {
            g.setFillColor(CGColor(gray: 1, alpha: 0.3)); g.addPath(CGPath(roundedRect: CGRect(x: m, y: 235, width: 200, height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)); g.fillPath()
            g.setFillColor(Tone.white.cg); g.addPath(CGPath(roundedRect: CGRect(x: m, y: 235, width: max(6, 200 * p), height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)); g.fillPath()
            if good { text("± " + (unit == .g ? String(format: "%.0f g", max(1, scale.wobble)) : String(format: "%.2f oz", max(1, scale.wobble) / 28.35)), 15, .medium).draw(at: NSPoint(x: m + 214, y: 228)) }
        }

        // Saved readings, newest first
        let x = b.width - m - side; if asking == nil || !saved.isEmpty { text("Saved", 15, .semibold).draw(at: NSPoint(x: x, y: 50)) }
        if saved.isEmpty, asking == nil { text("Press Return to save", 14, .regular, 0.9).draw(at: NSPoint(x: x, y: 76)) }
        for (row, i) in saved.indices.reversed().prefix(6).enumerated() {
            let y = 78 + CGFloat(row) * 27; text("\(i + 1)", 14, .regular, 0.9).draw(at: NSPoint(x: x, y: y + 2)); let v = text("\(unit.text(saved[i])) \(unit.rawValue)", 18, .bold); v.draw(at: NSPoint(x: x + side - v.size().width, y: y))
        }
        if entry == nil {
            let keys = asking != nil ? [(card.naming ? "⌘L" : "L", "logbook")] : on ? [("Space", "zero"), ("Return", "save"), ("U", "g or oz"), ("N", "next"), ("K", "calibrate"), ("F", scale.foil ? "foil off" : "foil on"), ("L", "logbook"), ("Esc", "stop")] : [("Space", "start"), ("U", "g or oz"), ("N", "next"), ("L", "logbook")]
            let words = keys.map { (text($0.0, 14, .bold), text($0.1, 14, .regular, 0.92)) }, full = words.reduce(0) { $0 + $1.0.size().width + $1.1.size().width + 6 }
            let gap = min(24, (b.width - m * 2 - full) / CGFloat(max(1, words.count - 1))); var at = m       // closer together in a small window
            for (k, d) in words {
                k.draw(at: NSPoint(x: at, y: b.height - 38)); d.draw(at: NSPoint(x: at + k.size().width + 6, y: b.height - 38)); at += k.size().width + d.size().width + 6 + gap
            }
        }
    }
}

/// The app icon: a ball sinking into the sheet. Icons leave a margin around the rounded square.
func drawIcon(_ g: CGContext, _ side: CGFloat, _ picture: SheetPicture) {
    let box = CGRect(x: side * 0.1, y: side * 0.1, width: side * 0.8, height: side * 0.8), base = Tone.heat(150), sheet = Sheet(); sheet.damping = 12
    for _ in 0..<240 { sheet.advance(1 / 60, [Sheet.Load(x: Sheet.width / 2, y: Sheet.height / 2, radius: 8, depth: 17)]) }
    g.addPath(CGPath(roundedRect: box, cornerWidth: side * 0.18, cornerHeight: side * 0.18, transform: nil)); g.clip(); g.setFillColor(base.cg); g.fill(box)
    let area = box.insetBy(dx: -side * 0.6, dy: -side * 0.16)
    if let image = picture.image(sheet, [Contact(id: 1, x: 0.5, y: 0.5, pressure: 4000, finger: false)], area.size, base, scale: 1, line: max(0.6, Float(side) / 220)) { g.draw(image, in: area) }
}
