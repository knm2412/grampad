import AppKit

/// Asks whether to log an item, then what to call it.
final class LogCard: NSView, NSTextFieldDelegate {
    enum Answer { case log, skip, back, name(String) }
    var answer: ((Answer) -> Void)?
    private(set) var naming = false
    private let field = NSTextField(), yes = NSButton(), no = NSButton()

    override init(frame: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 88)); wantsLayer = true; layer?.cornerRadius = 20
        field.font = .systemFont(ofSize: 20, weight: .medium); field.placeholderString = "Name, like Phone"; field.appearance = NSAppearance(named: .aqua); field.bezelStyle = .roundedBezel; field.controlSize = .large
        field.target = self; field.action = #selector(accept); field.delegate = self; field.setAccessibilityLabel("Name for the logbook"); field.cell?.sendsActionOnEndEditing = false
        for b in [yes, no] { b.isBordered = false; b.wantsLayer = true; b.layer?.cornerRadius = 12; b.target = self; addSubview(b) }
        yes.action = #selector(accept); no.action = #selector(decline); yes.keyEquivalent = "\r"; no.keyEquivalent = "\u{1b}"; addSubview(field); ask()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    var tint = NSColor.blue { didSet { layer?.backgroundColor = NSColor(white: 0, alpha: 0.5).cgColor; style() } }

    private func style() {
        func title(_ b: NSButton, _ s: String, _ c: NSColor) { b.attributedTitle = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .bold), .foregroundColor: c]) }
        title(yes, naming ? "Save to logbook" : "Log", tint); yes.layer?.backgroundColor = NSColor.white.cgColor
        title(no, naming ? "Back" : "Don't log", .white); no.layer?.backgroundColor = NSColor(white: 1, alpha: 0.22).cgColor
    }
    func ask() { naming = false; arrange() }
    func askName() { naming = true; arrange(); window?.makeFirstResponder(field); field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0) }
    func clear() { field.stringValue = "" }
    private func arrange() {
        field.isHidden = !naming; setFrameSize(NSSize(width: 400, height: naming ? 142 : 88)); field.frame = NSRect(x: 20, y: 23, width: 360, height: 32)
        let y: CGFloat = naming ? 74 : 20; no.frame = NSRect(x: 20, y: y, width: 140, height: 48); yes.frame = NSRect(x: 172, y: y, width: 208, height: 48); style(); superview?.needsLayout = true
    }
    @objc func accept() { answer?(naming ? .name(field.stringValue) : .log) }
    @objc func decline() { answer?(naming ? .back : .skip) }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool { if s == #selector(cancelOperation(_:)) { decline(); return true }; return false }
    override func mouseDown(with e: NSEvent) {}       // a click beside the buttons does nothing
}
