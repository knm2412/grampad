import AppKit
import ScaleCore

final class ScaleView: NSView {
    enum Action { case toggle, stop, zero, save, units, calibrate, uncalibrate, clear }
    let scale = Scale()
    var on = false, unit = Unit.g, saved: [Double] = [], entry: String?, note: String?
    var act: ((Action) -> Void)?, typed: ((String?) -> Void)?       // typed(nil) cancels

    override init(frame: NSRect) { super.init(frame: frame); setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("Scale") }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    // An item's weight can click the trackpad and look like a gesture. The pointer is parked here, so all of it stops here.
    override func mouseDown(with e: NSEvent) { if !on { act?(.toggle) } }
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
        if let text = entry {
            if e.keyCode == 53 { typed?(nil) } else if enter { typed?(text) } else if e.keyCode == 51 { entry = String(text.dropLast()) }
            else if key.count == 1, "0123456789.".contains(key), text.count < 7, key != "." || !text.contains(".") { entry = text + key }
            return
        }
        if e.keyCode == 53 { act?(.stop) } else if enter { act?(.save) }
        else { switch key { case " ": act?(on ? .zero : .toggle); case "u": act?(.units); case "k": act?(.calibrate); default: super.keyDown(with: e) } }
    }

    /// The number on show: live while touching, the last steady one after lifting.
    var shown: Double { scale.phase == .empty ? scale.last ?? 0 : scale.grams }
    var headline: String {
        if entry != nil { return "What does it really weigh?" }
        if let note { return note }
        guard on else { return "Press Space or click to start" }
        switch scale.phase {
        case .empty: return scale.last == nil ? "Put something on the trackpad" : "Last steady reading"
        case .unzeroed: return "Now press Space to zero your finger"
        case .zeroing: return "Hold still while the scale zeroes"
        case .weighing:
            if scale.grams > Scale.heavy { return "Too heavy. Take it off the trackpad" }
            if scale.steady, scale.grams <= -Scale.smallest { return "Below zero. Press Space to zero again" }
            return abs(scale.grams) < Scale.smallest ? "Zeroed. Put the item on" : scale.steady ? "Steady" : "Settling. Hold still"
        }
    }
    override func accessibilityValue() -> Any? { "\(headline). \(unit.text(shown)) \(unit == .g ? "grams" : "ounces")" }

    private func text(_ s: String, _ size: CGFloat, _ w: NSFont.Weight, _ c: NSColor) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: w), .foregroundColor: c])
    }
    private func centre(_ s: NSAttributedString, _ x: CGFloat, _ y: CGFloat) { s.draw(at: NSPoint(x: x - s.size().width / 2, y: y)) }

    override func draw(_ dirty: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, b = bounds, m: CGFloat = 40
        func tone(_ light: CGFloat, _ night: CGFloat) -> NSColor { NSColor(white: dark ? night : light, alpha: 1) }
        let ink = tone(0.1, 0.96), soft = tone(0.36, 0.68), line = tone(0.72, 0.32), green = dark ? NSColor(srgbRed: 0.35, green: 0.85, blue: 0.55, alpha: 1) : NSColor(srgbRed: 0.03, green: 0.48, blue: 0.27, alpha: 1)
        tone(0.89, 0.13).setFill(); b.fill()

        // Reading
        let padW = min(b.width - m * 3 - 190, (b.height - 370) * 122 / 74), padH = padW * 74 / 122, top = max(30, (b.height - padH - 330) / 2 + 10)
        centre(text(headline, 18, .medium, scale.steady && entry == nil && note == nil && scale.grams >= Scale.smallest ? green : soft), b.midX, top)
        let live = on || scale.last != nil, number = NSMutableAttributedString(attributedString: text(entry.map { $0.isEmpty ? "0" : $0 } ?? unit.text(shown), 132, .semibold, entry?.isEmpty == true || !live ? line : ink))
        let unitText = text(entry != nil ? "g" : unit.rawValue, 40, .medium, soft), w = number.size().width
        number.draw(at: NSPoint(x: b.midX - w / 2, y: top + 24)); unitText.draw(at: NSPoint(x: b.midX + w / 2 + 10, y: top + 118))

        // Settling bar, then how much the reading wobbles
        let bar = NSRect(x: b.midX - 90, y: top + 190, width: 180, height: 4), p = scale.progress
        if entry == nil, on, p > 0 {
            line.setFill(); NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
            (p >= 1 ? green : ink).setFill(); NSBezierPath(roundedRect: NSRect(x: bar.minX, y: bar.minY, width: max(4, bar.width * p), height: 4), xRadius: 2, yRadius: 2).fill()
        }
        let under = entry != nil ? "Type grams, then Return. Esc cancels" : scale.steady && abs(scale.grams) >= Scale.smallest ? "Wobble ± \(unit == .g ? String(format: "%.0f g", max(1, scale.wobble)) : String(format: "%.2f oz", max(1, scale.wobble) / 28.35))" : ""
        centre(text(under, 14, .regular, soft), b.midX, top + 204)

        // The trackpad, in its real proportions, with what is touching it
        let left = (b.width - padW - 30 - 190) / 2, pad = NSRect(x: left, y: top + 248, width: padW, height: padH), shape = NSBezierPath(roundedRect: pad, xRadius: 14, yRadius: 14), mm = padW / 122
        tone(0.95, 0.18).setFill(); shape.fill(); (on ? green : line).setStroke(); shape.lineWidth = 1.5; shape.stroke()
        NSGraphicsContext.saveGraphicsState(); shape.addClip()
        for c in scale.contacts {
            let r = max(c.major, 5) * 0.9 * mm, at = NSPoint(x: pad.minX + c.x * padW, y: pad.maxY - c.y * padH)
            ink.withAlphaComponent(0.85).setFill(); NSBezierPath(ovalIn: NSRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        // Saved readings, newest first
        let x = pad.maxX + 30; text("Saved", 14, .semibold, soft).draw(at: NSPoint(x: x, y: pad.minY))
        if saved.isEmpty { text("Return saves a reading", 14, .regular, soft).draw(at: NSPoint(x: x, y: pad.minY + 26)) }
        var y = pad.minY + 26
        for (i, g) in saved.enumerated().reversed() where y + 22 <= pad.maxY {
            text("\(i + 1)", 14, .regular, soft).draw(at: NSPoint(x: x, y: y + 2)); let v = text("\(unit.text(g)) \(unit.rawValue)", 17, .semibold, ink); v.draw(at: NSPoint(x: x + 190 - v.size().width, y: y)); y += 26
        }
        if entry == nil { centre(text(on ? "Space  zero      Return  save      U  g or oz      K  calibrate      Esc  stop" : "Space  start      U  g or oz", 14, .regular, soft), b.midX, pad.maxY + 24) }
    }
}
