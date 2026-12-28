import AppKit
import ScaleCore

/// The logbook inside the window: one row for each item, newest first. Swiping a row left shows a red Delete button.
final class LogList: NSView, NSTableViewDataSource, NSTableViewDelegate {
    /// Never takes the keyboard, so Esc and L keep working after a click on a row.
    private final class Rows: NSTableView { override var acceptsFirstResponder: Bool { false } }
    var close: (() -> Void)?, files: (() -> Void)?, delete: ((Logbook.Entry) -> String?)?       // delete returns what went wrong
    private(set) var entries: [Logbook.Entry] = []
    let table: NSTableView = Rows()
    private let scroll = NSScrollView(), title = NSTextField(labelWithString: "Logbook"), hint = NSTextField(labelWithString: ""), back = NSButton(), folder = NSButton()
    private var unit = ScaleCore.Unit.g

    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; isHidden = true
        title.font = .systemFont(ofSize: 34, weight: .heavy); hint.font = .systemFont(ofSize: 15, weight: .medium); for t in [title, hint] { t.textColor = .white; addSubview(t) }
        for (b, s) in [(back, #selector(goBack)), (folder, #selector(showFiles))] { b.isBordered = false; b.wantsLayer = true; b.layer?.cornerRadius = 10; b.target = self; b.action = s; addSubview(b) }
        let c = NSTableColumn(identifier: .init("item")); c.resizingMask = .autoresizingMask; table.addTableColumn(c); table.headerView = nil; table.style = .plain; table.backgroundColor = .clear; table.rowHeight = 66; table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none; table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle; table.dataSource = self; table.delegate = self; table.setAccessibilityLabel("Logbook")
        let menu = NSMenu(); menu.addItem(withTitle: "Delete", action: #selector(deleteClicked), keyEquivalent: "").target = self; table.menu = menu       // for a mouse, which cannot swipe
        scroll.documentView = table; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.automaticallyAdjustsContentInsets = false; addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func mouseDown(with e: NSEvent) {}       // or a click beside the rows would start weighing
    var tint = NSColor.blue { didSet { guard tint != oldValue else { return }; layer?.backgroundColor = tint.cgColor; style() } }

    func show(_ all: [Logbook.Entry], _ u: ScaleCore.Unit) { entries = all; unit = u; table.reloadData(); tell(nil); style(); isHidden = false; if !all.isEmpty { table.scrollRowToVisible(0) }; needsLayout = true }
    private func tell(_ s: String?) { hint.stringValue = s ?? (entries.isEmpty ? "Nothing here yet. Weigh something, press N, then Log." : "Swipe a row left to delete it"); needsLayout = true }
    private func style() {
        func title(_ b: NSButton, _ s: String, _ c: NSColor) { b.attributedTitle = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .bold), .foregroundColor: c]) }
        title(back, "Back", tint); back.layer?.backgroundColor = NSColor.white.cgColor; title(folder, "Show files", .white); folder.layer?.backgroundColor = NSColor(white: 0, alpha: 0.35).cgColor
    }
    override func layout() {
        super.layout(); let w = bounds.width, m: CGFloat = 36
        title.sizeToFit(); title.setFrameOrigin(NSPoint(x: m - 2, y: 42)); hint.frame = NSRect(x: m - 2, y: 88, width: w - m * 2, height: 20)
        back.frame = NSRect(x: w - m - 84, y: 46, width: 84, height: 36); folder.frame = NSRect(x: w - m - 84 - 12 - 112, y: 46, width: 112, height: 36)
        scroll.frame = NSRect(x: 0, y: 122, width: w, height: max(0, bounds.height - 122)); table.sizeLastColumnToFit()
    }

    // MARK: Rows

    func numberOfRows(in t: NSTableView) -> Int { entries.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? { LogRow(entries[row], unit) }
    func tableView(_ t: NSTableView, rowActionsForRow row: Int, edge: NSTableView.RowActionEdge) -> [NSTableViewRowAction] {
        guard edge == .trailing, entries.indices.contains(row) else { return [] }; let item = entries[row]
        let a = NSTableViewRowAction(style: .destructive, title: "Delete") { [weak self] _, _ in self?.remove(item) }; a.backgroundColor = .systemRed; return [a]
    }
    @objc private func deleteClicked() { if entries.indices.contains(table.clickedRow) { remove(entries[table.clickedRow]) } }
    private func remove(_ item: Logbook.Entry) {
        if let problem = delete?(item) { table.rowActionsVisible = false; tell("Could not delete: \(problem)"); return }
        guard let row = entries.firstIndex(where: { $0.file == item.file }) else { return }       // by file, because rows may have moved
        entries.remove(at: row); table.removeRows(at: [row], withAnimation: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? [] : .slideUp); tell("Deleted \(item.name). It is in the Trash")
    }
    @objc private func goBack() { close?() }
    @objc private func showFiles() { files?() }
}

private final class LogRow: NSView {
    private let name = NSTextField(labelWithString: ""), detail = NSTextField(labelWithString: ""), weight = NSTextField(labelWithString: "")
    init(_ e: Logbook.Entry, _ unit: ScaleCore.Unit) {
        super.init(frame: .zero); name.stringValue = e.name; name.font = .systemFont(ofSize: 19, weight: .bold); name.lineBreakMode = .byTruncatingTail
        detail.stringValue = [e.tries > 0 ? "\(e.tries) \(e.tries == 1 ? "try" : "tries")" : "", e.weighed].filter { !$0.isEmpty }.joined(separator: ", "); detail.font = .systemFont(ofSize: 14)
        weight.stringValue = unit == .g ? e.g : e.oz; weight.font = .systemFont(ofSize: 26, weight: .heavy); weight.alignment = .right; for t in [name, detail, weight] { t.textColor = .white; addSubview(t) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout(); let m: CGFloat = 36, w = weight.intrinsicContentSize.width + 6, room = bounds.width - m * 2 - w - 20
        name.frame = NSRect(x: m - 2, y: 10, width: room, height: 24); detail.frame = NSRect(x: m - 2, y: 36, width: room, height: 19); weight.frame = NSRect(x: bounds.width - m - w + 2, y: 16, width: w, height: 32)
    }
    override func draw(_ r: NSRect) { NSColor(white: 1, alpha: 0.25).setFill(); NSRect(x: 36, y: bounds.height - 1, width: bounds.width - 72, height: 1).fill() }
}
