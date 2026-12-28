import Foundation

/// One thing the trackpad senses as a touch. Only fingers and some objects show up here. Position is 0 to 1 from the bottom-left corner, pressure is close to grams.
public struct Contact {
    public var id: Int, x: Double, y: Double, pressure: Double, finger: Bool
    public init(id: Int, x: Double, y: Double, pressure: Double, finger: Bool = true) { self.id = id; self.x = x; self.y = y; self.pressure = pressure; self.finger = finger }
}
/// Everything pressing on the trackpad, touch or not: the total in grams and its balance point.
public struct Force { public var grams: Double, x: Double, y: Double
    public init(grams: Double, x: Double, y: Double) { self.grams = grams; self.x = x; self.y = y } }

/// Turns raw force into a weight. Works like a kitchen scale: it only zeroes when asked.
///
/// The trackpad sleeps when nothing happens, and without a touch it fades any weight to nothing within a second. So there are three ways to weigh:
/// a finger rests beside the item and lifts, and the first readings after that are the item alone. Or the item lands without a finger, and the
/// top of the readings is a rough weight, because the hand is still letting go. Or a strip of foil plays the finger and nothing ever fades.
public final class Scale {
    static let settle = 0.8         // seconds of calm before a reading counts as steady
    static let keep = 1.5           // seconds averaged into a steady reading
    static let quick = 0.15         // seconds averaged into a moving reading
    static let wanted = 4           // readings around the moment a finger lifts that make a weight
    public static let smallest = 3.0, heavy = 3000.0

    public private(set) var contacts: [Contact] = [], force = Force(grams: 0, x: 0.5, y: 0.5)
    /// The last steady weight worth keeping, still there after the item is gone.
    public private(set) var last: Double?
    public private(set) var zeroing = false
    /// Weighed as it landed, without a finger. Only roughly right.
    public private(set) var rough = false
    /// Finished weighings, sorted into items by how close they are. Only for showing an average: the weight itself never uses them.
    private var items: [(tries: [Double], rough: Bool)] = [], current: Int?, counted = false
    /// The average of every try of the item just weighed, and how many there were.
    public var average: (grams: Double, tries: Int)? { current.map { (Self.mean(items[$0].tries) * factor, items[$0].tries.count) } }
    public func newItem() { items = []; current = nil }
    private static func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(max(1, v.count)) }
    /// One weighing is done. It joins the closest item within reach, or starts a new one. A stray try in between does not break up an item.
    private func count(_ raw: Double) {
        guard raw * factor >= Self.smallest else { current = nil; return }       // an empty tap
        func off(_ i: Int) -> Double { abs(Self.mean(items[i].tries) - raw) }
        let near = items.indices.filter { items[$0].rough == rough && off($0) <= max(4, raw * (rough ? 0.12 : 0.08)) }.min { off($0) < off($1) }
        if let near { items[near].tries.append(raw); current = near } else { items.append(([raw], rough)); current = items.count - 1 }
    }
    /// A strip of foil keeps the trackpad awake, so touches are not a hand.
    public var foil = false { didSet { reset() } }
    /// Multiplies the trackpad's numbers. 1 until the user calibrates.
    public var factor = 1.0
    private var samples: [(t: Double, raw: Double)] = [], calmFrom = 0.0, now = 0.0, zero = 0.0, total = false, heard = 0.0, held: Double?, lift: [Double]?, more = 0, burst: [Double] = [], fading = false

    public init() {}

    /// The whole pad's force. The best source, because it also covers things the trackpad cannot sense as a touch.
    public func feed(_ t: Double, force f: Force) {
        if f.grams >= 5 { total = true }; guard total || contacts.isEmpty else { return }; if t - heard > 0.2 { burst = []; fading = false }; heard = t
        if lift != nil { lift!.append(f.grams); if lift!.count >= Self.wanted { lock() }; return }
        if total, contacts.isEmpty { land(f); return }
        if let held { more = f.grams > held + max(4, held * 0.05) ? more + 1 : 0; if more < 3 { return }; release() }       // something was added
        force = f; add(t)
    }
    /// Touches. They tell when a finger lifts, and give the weight on a Mac that never reports the whole pad's force.
    public func feed(_ t: Double, contacts on: [Contact]) {
        let had = finger; contacts = on; heard = t
        if total { if finger, !had || rough { release() } else if had, !finger { lift = [force.grams] }; return }
        let sum = on.reduce(0) { $0 + $1.pressure }, w = max(sum, 0.001)
        force = Force(grams: sum, x: on.isEmpty ? 0.5 : on.reduce(0) { $0 + $1.x * $1.pressure } / w, y: on.isEmpty ? 0.5 : on.reduce(0) { $0 + $1.y * $1.pressure } / w); add(t)
    }
    /// Once per drawn frame. The trackpad goes quiet when it sleeps, so the last force still counts.
    public func tick(_ t: Double) {
        if rough, t - heard > 0.06, let end = burst.last, let h = held, end > h { held = end; force.grams = end; keepLast() }       // went quiet at the top
        if rough, !counted, t - heard > 0.06, let held { counted = true; count(held - zero) }
        if lift != nil { if t - heard > 0.06 { now = t; lock() } } else if held == nil, t - now > 0.03 { add(t) }
    }

    /// The finger just left. The first readings are the item alone. After them the trackpad fades the weight to nothing within half a second, so the rest is ignored.
    private func lock() {
        let c = (lift ?? []).sorted(); lift = nil; guard !c.isEmpty else { return }
        let g = (c[(c.count - 1) / 2] + c[c.count / 2]) / 2; held = g; force.grams = g; more = 0; rough = false; fading = true
        if zeroing { zero = g; zeroing = false; last = nil; newItem() } else { keepLast(); count(g - zero) }
    }
    private func keepLast() { if grams >= Self.smallest { last = grams } }
    /// Weight with nothing touching: an item landing without a finger. Follows it up and stays at the top. The middle of a few readings, so one knock does not count.
    private func land(_ f: Force) {
        if fading { guard let held, f.grams > held * 1.15 + 8 else { more = 0; return }; more += 1; if more < 3 { return }; fading = false; burst = [] }       // the fade after a lift, unless more was put on
        burst.append(f.grams); guard burst.count >= 3 else { return }
        let top = burst.suffix(7).sorted()[min(burst.count, 7) / 2]; guard top >= 15 else { return }
        // Taking an item off knocks the pad too. That must not replace a weight.
        if let held, top <= (rough ? held : held * 1.15 + 8) { return }
        held = top; force = Force(grams: top, x: f.x, y: f.y); rough = true; counted = false; current = nil; keepLast()
    }
    private func release() { held = nil; current = nil; rough = false; fading = false; burst = []; lift = nil; more = 0; samples = [] }

    private func add(_ t: Double) {
        if samples.isEmpty { calmFrom = t }
        now = t; samples.append((t, force.grams)); samples.removeAll { $0.t < t - Self.keep }
        // A jump away from the running average starts the calm stretch again.
        let calm = mean(from: calmFrom); if abs(mean(from: t - Self.quick) - calm) > max(3, calm * 0.015) { calmFrom = t - Self.quick / 2 }
        guard isCalm else { return }
        if finger { return }       // its push is not part of anything worth keeping
        if zeroing { zero = mean(from: calmFrom); zeroing = false; last = nil } else if grams >= Self.smallest { last = grams }
    }
    /// Take off everything on the trackpad now, such as a bowl.
    public func rezero() { newItem(); if let held { zero = held; last = nil } else { zeroing = true; calmFrom = now } }
    public func reset() { samples = []; contacts = []; zero = 0; zeroing = false; last = nil; newItem(); total = false; release(); force = Force(grams: 0, x: 0.5, y: 0.5) }

    private func mean(from: Double) -> Double { let s = samples.filter { $0.t >= from }; return s.isEmpty ? samples.last?.raw ?? 0 : s.reduce(0) { $0 + $1.raw } / Double(s.count) }
    private var isCalm: Bool { now - calmFrom >= Self.settle }
    private var net: Double { if let held { return held - zero }; return samples.isEmpty ? 0 : mean(from: isCalm ? calmFrom : now - Self.quick) - zero }

    public var grams: Double { net * factor }
    public var empty: Bool { abs(grams) < Self.smallest }
    /// Weighed as a finger lifted, and kept until the next touch.
    public var locked: Bool { held != nil }
    public var steady: Bool { !zeroing && (locked || isCalm) }
    /// 0 to 1 while a reading settles.
    public var progress: Double { locked || empty && !zeroing ? 0 : min(1, max(0, (now - calmFrom) / Self.settle)) }
    public var finger: Bool { !foil && contacts.contains { $0.finger } }
    /// How much the reading wobbles, as one standard deviation.
    public var wobble: Double {
        let s = samples.filter { $0.t >= calmFrom }; guard s.count > 1 else { return 0 }; let m = mean(from: calmFrom)
        return (s.reduce(0) { $0 + ($1.raw - m) * ($1.raw - m) } / Double(s.count - 1)).squareRoot() * factor
    }

    /// What to draw: a ring for each finger, and one ball for everything else, placed so the balance point comes out right.
    public var things: [Contact] {
        let hands = foil ? [] : contacts.filter(\.finger), objects = contacts.filter { !$0.finger && $0.pressure >= Self.smallest }; if !total { return contacts }
        let rest = force.grams - hands.reduce(0) { $0 + $1.pressure }; guard rest >= Self.smallest, hands.isEmpty || !objects.isEmpty || rest > 12 else { return hands }
        func place(_ all: Double, _ part: (Contact) -> Double) -> Double { min(0.95, max(0.05, (force.grams * all - hands.reduce(0) { $0 + $1.pressure * part($1) }) / rest)) }
        return hands + [Contact(id: -1, x: objects.first?.x ?? place(force.x, \.x), y: objects.first?.y ?? place(force.y, \.y), pressure: rest, finger: false)]
    }

    /// The uncorrected steady reading, if it is big enough to calibrate with.
    public var calibrationReading: Double? { steady && !rough && net >= 20 ? net : nil }
    /// False if the answer is too far off to be a real correction, such as a typing slip.
    public func calibrate(raw: Double, real: Double) -> Bool { let f = real / raw; guard f.isFinite, f >= 0.5, f <= 2 else { return false }; factor = f; return true }
}

public enum Unit: String {
    case g, oz
    /// Every weight on screen goes through here, so the same weight always looks the same. A gram is about 0.04 oz, so ounces need two decimals.
    public func text(_ grams: Double) -> String {
        let v = self == .g ? grams.rounded() : (grams / 28.349523125 * 100).rounded() / 100
        return String(format: self == .g ? "%.0f" : "%.2f", v == 0 ? 0 : v)       // no "-0"
    }
}
