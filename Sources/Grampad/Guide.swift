import AppKit
import ScaleCore

/// How to weigh, in four pictures. Opens by itself the first time, and with H later.
final class Guide: NSView {
    var close: (() -> Void)?
    static let steps = ["Rest one finger on the trackpad and keep it there.", "Put the item down next to your finger.", "Lift your finger. The weight appears.", "Take the item off. Tap once before the next one."]
    private let title = NSTextField(labelWithString: "How to weigh"), hint = NSTextField(labelWithString: "Best with small, dry things. Press Space to start, H to see this again."), done = NSButton(), words = Guide.steps.map { NSTextField(wrappingLabelWithString: $0) }

    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; isHidden = true
        title.font = .systemFont(ofSize: 34, weight: .heavy); hint.font = .systemFont(ofSize: 15, weight: .medium); for w in words { w.font = .systemFont(ofSize: 15, weight: .semibold); w.isSelectable = false }
        for t in [title, hint] + words { t.textColor = .white; addSubview(t) }
        done.isBordered = false; done.wantsLayer = true; done.layer?.cornerRadius = 10; done.layer?.backgroundColor = NSColor.white.cgColor; done.target = self; done.action = #selector(finish); addSubview(done)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func mouseDown(with e: NSEvent) {}       // or a click would start weighing
    @objc private func finish() { close?() }
    var tint = NSColor.blue { didSet { guard tint != oldValue || layer?.backgroundColor == nil else { return }; layer?.backgroundColor = tint.cgColor; done.attributedTitle = NSAttributedString(string: "Got it", attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .bold), .foregroundColor: tint]) } }

    private func panel(_ i: Int) -> NSRect {
        let m: CGFloat = 36, gap: CGFloat = 16, w = (bounds.width - m * 2 - gap) / 2, h = (bounds.height - 124 - 28 - gap) / 2
        return NSRect(x: m + CGFloat(i % 2) * (w + gap), y: 124 + CGFloat(i / 2) * (h + gap), width: w, height: h)
    }
    override func layout() {
        super.layout(); title.sizeToFit(); title.setFrameOrigin(NSPoint(x: 34, y: 42)); hint.frame = NSRect(x: 34, y: 88, width: bounds.width - 72, height: 20); done.frame = NSRect(x: bounds.width - 36 - 92, y: 46, width: 92, height: 36)
        for (i, w) in words.enumerated() { let p = panel(i); w.frame = NSRect(x: p.minX + 46, y: p.maxY - 54, width: p.width - 60, height: 42) }
        needsDisplay = true
    }
    override func draw(_ dirty: NSRect) {
        for i in 0..<4 {
            let p = panel(i); NSColor(white: 0, alpha: 0.22).setFill(); NSBezierPath(roundedRect: p, xRadius: 18, yRadius: 18).fill()
            NSAttributedString(string: "\(i + 1)", attributes: [.font: NSFont.systemFont(ofSize: 26, weight: .heavy), .foregroundColor: NSColor.white]).draw(at: NSPoint(x: p.minX + 18, y: p.maxY - 60))
            NSGraphicsContext.saveGraphicsState(); let art = NSRect(x: p.minX, y: p.minY, width: p.width, height: p.height - 62); NSBezierPath(rect: art).addClip(); picture(i, art); NSGraphicsContext.restoreGraphicsState()
        }
    }
    /// A trackpad from above, with a finger reaching in from below and the item as the ball from the scale.
    private func picture(_ i: Int, _ r: NSRect) {
        let h = min(r.height - 34, (r.width - 130) / 1.6), pad = NSRect(x: r.midX - h * 0.8, y: r.minY + 18, width: h * 1.6, height: h), spot = NSPoint(x: pad.minX + pad.width * 0.26, y: pad.minY + pad.height * 0.55), item = NSPoint(x: pad.minX + pad.width * 0.66, y: pad.midY)
        let shape = NSBezierPath(roundedRect: pad, xRadius: 10, yRadius: 10); NSColor(white: 1, alpha: 0.14).setFill(); shape.fill(); NSColor.white.setStroke(); shape.lineWidth = 2; shape.stroke()
        func finger(_ tip: NSPoint) { let f = NSBezierPath(roundedRect: NSRect(x: tip.x - 13, y: tip.y - 13, width: 26, height: r.maxY - tip.y + 60), xRadius: 13, yRadius: 13); NSColor.white.setFill(); f.fill() }
        func ring(_ c: NSPoint, _ size: CGFloat, _ dashed: Bool = false) { let o = NSBezierPath(ovalIn: NSRect(x: c.x - size, y: c.y - size, width: size * 2, height: size * 2)); o.lineWidth = 2; if dashed { o.setLineDash([4, 4], count: 2, phase: 0) }; NSColor.white.setStroke(); o.stroke() }
        func ball(_ c: NSPoint) { let q = NSRect(x: c.x - 17, y: c.y - 17, width: 34, height: 34); NSGradient(colors: [NSColor(srgbRed: 1, green: 0.95, blue: 0.75, alpha: 1), NSColor(srgbRed: 1, green: 0.77, blue: 0.22, alpha: 1), NSColor(srgbRed: 0.72, green: 0.38, blue: 0.25, alpha: 1)])?.draw(in: NSBezierPath(ovalIn: q), relativeCenterPosition: NSPoint(x: -0.35, y: -0.35)) }
        func arrow(_ a: NSPoint, _ b: NSPoint) {
            let l = NSBezierPath(), t = atan2(b.y - a.y, b.x - a.x); l.move(to: a); l.line(to: b); for s in [2.5, -2.5] { l.move(to: b); l.line(to: NSPoint(x: b.x + 10 * cos(t + s), y: b.y + 10 * sin(t + s))) }
            l.lineWidth = 3; l.lineCapStyle = .round; l.lineJoinStyle = .round; NSColor.white.setStroke(); l.stroke()
        }
        switch i {
        case 0: finger(spot)
        case 1: finger(spot); ball(item); arrow(NSPoint(x: item.x, y: r.minY + 4), NSPoint(x: item.x, y: item.y - 24))
        case 2:
            ring(spot, 13, true); ball(item); let low = NSPoint(x: spot.x, y: pad.maxY - 12); arrow(NSPoint(x: spot.x, y: spot.y + 20), low)
            NSAttributedString(string: "54 g", attributes: [.font: NSFont.systemFont(ofSize: 20, weight: .heavy), .foregroundColor: NSColor.white]).draw(at: NSPoint(x: pad.maxX + 12, y: item.y - 12))
        default: ring(spot, 20); ring(spot, 27); finger(spot); let off = NSPoint(x: pad.maxX + 34, y: item.y); ring(item, 17, true); arrow(NSPoint(x: item.x + 24, y: item.y), NSPoint(x: off.x - 24, y: off.y)); ball(off)
        }
    }
}
