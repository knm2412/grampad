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
    /// Every finished weighing of the item, without calibration. They add up until the user moves on to the next item, also through zeroing and stopping. The weight itself never uses them.
    private var raws: [Double] = [], counted = false, placed = false, landing = false, again = false
    public var tries: [Double] { raws.map { $0 * factor } }
    public var average: Double? { raws.isEmpty ? nil : raws.reduce(0, +) / Double(raws.count) * factor }
    public func nextItem() { raws = []; landing = false; triedAt = -1 }
    /// Takes the last try out again. False if there is none.
    public func dropTry() -> Bool { landing = false; triedAt = -1; return raws.popLast() != nil }
    private func count(_ raw: Double) { if raw * factor >= Self.smallest { raws.append(raw); placed = true; triedAt = heard } else { placed = false } }       // an empty tap is not a try
    /// A strip of foil keeps the trackpad awake, so touches are not a hand.
    public var foil = false { didSet { reset() } }
    /// Multiplies the trackpad's numbers. 1 until the user calibrates.
    public var factor = 1.0
    private var samples: [(t: Double, raw: Double)] = [], calmFrom = 0.0, now = 0.0, zero = 0.0, total = false, heard = 0.0, held: Double?, lift: [Double]?, more = 0, burst: [Double] = [], fading = false

    // When the trackpad falls asleep it calls whatever lies on it zero. Take that off, and the pad is really below zero but reports 0, so a finger seems
    // to weigh nothing and the next item reads too light. How far below cannot be known. A short lift with nothing on the pad puts it right.
    private var downAt = 0.0, upAt = 0.0, triedAt = -1.0, most = 0.0, suspect = false, stuck = false, deaf = false, slept = false, zeroed = false
    /// The pad is below zero, so this touch cannot weigh anything.
    public var belowZero: Bool { stuck && finger }
    /// The last try was made below zero, and was thrown away.
    public private(set) var missed = false

    public init() {}

    private func hear(_ t: Double) { if t - heard > 0.2 { burst = []; fading = false; again = true; landing = false; deaf = false; slept = true }; heard = t }
    /// A resting finger pushes with 10 g or so. Hardly anything means the pad is below zero, above all right after an item was on it.
    private func checkFinger(_ t: Double, _ grams: Double) {
        guard finger else { return }; most = max(most, grams); let since = t - downAt
        if since >= 0.25 && most <= 1 || suspect && since >= 0.4 && most < 8 { stuck = true }
    }

    /// The whole pad's force. The best source, because it also covers things the trackpad cannot sense as a touch.
    public func feed(_ t: Double, force f: Force) {
        checkFinger(t, f.grams); if f.grams >= 5 { total = true }; guard total || contacts.isEmpty else { return }; hear(t)
        if lift != nil { lift!.append(f.grams); if lift!.count >= Self.wanted { lock() }; return }
        if total, contacts.isEmpty { land(f); return }
        if let held { more = f.grams > held + max(4, held * 0.05) ? more + 1 : 0; if more < 3 { return }; release() }       // something was added
        force = f; add(t)
    }
    /// Touches. They tell when a finger lifts, and give the weight on a Mac that never reports the whole pad's force.
    public func feed(_ t: Double, contacts on: [Contact]) {
        let had = finger; contacts = on; hear(t)
        if finger, !had, t - triedAt < 0.3, !raws.isEmpty { raws.removeLast(); last = raws.last.map { $0 * factor } }       // back this soon, it was only the finger tapping
        if finger, !had { triedAt = -1; if t - upAt >= 0.3 { stuck = false }; downAt = t; most = 0; missed = false } else if had, !finger { upAt = t }
        if total { if finger, !had || rough { release() } else if had, !finger { lift = [force.grams] }; return }
        let sum = on.reduce(0) { $0 + $1.pressure }, w = max(sum, 0.001)
        force = Force(grams: sum, x: on.isEmpty ? 0.5 : on.reduce(0) { $0 + $1.x * $1.pressure } / w, y: on.isEmpty ? 0.5 : on.reduce(0) { $0 + $1.y * $1.pressure } / w); add(t)
    }
    /// Once per drawn frame. The trackpad goes quiet when it sleeps, so the last force still counts.
    public func tick(_ t: Double) {
        if rough, t - heard > 0.06, let end = burst.last, let h = held, end > h { held = end; force.grams = end; keepLast() }       // went quiet at the top
        if rough, !counted, t - heard > 0.06, let held { counted = true; if landing { _ = raws.popLast() }; count(held - zero); landing = placed }       // one landing is one try, even if the trackpad pauses in it
        if lift != nil { if t - heard > 0.06 { now = t; lock() } } else if held == nil, t - now > 0.03 { add(t) }
    }

    /// The finger just left. The first readings are the item alone. After them the trackpad fades the weight to nothing within half a second, so the rest is ignored.
    private func lock() {
        let leaving = Self.leaving(Array((lift ?? []).dropFirst())), c = (lift ?? []).sorted(); lift = nil; guard !c.isEmpty else { return }
        let g = leaving ? 0 : (c[(c.count - 1) / 2] + c[c.count / 2]) / 2; suspect = g >= Self.smallest
        if stuck, suspect, !zeroing { release(); force.grams = 0; missed = true; deaf = true; return }       // too light by an unknown amount
        held = g; force.grams = g; more = 0; rough = false; fading = true
        if zeroing { zero = g; zeroing = false; last = nil } else { keepLast(); count(g - zero) }
    }
    /// After a quick tap the pad still feels the finger for a moment, and that drops steeply: 46, 24, 17. An item stays nearly level: 55, 52, 52.
    private static func leaving(_ after: [Double]) -> Bool { guard after.count > 1, let a = after.first, let b = after.last else { return false }; return a - b > max(4, a * (after.count > 2 ? 0.22 : 0.15)) }
    private func keepLast() { if grams >= Self.smallest { last = grams } }
    /// Weight with nothing touching: an item landing without a finger. Follows it up and stays at the top. The middle of a few readings, so one knock does not count.
    private func land(_ f: Force) {
        if deaf { return }       // what is left of a try that did not count
        if fading { guard let held, f.grams > held * 1.15 + 8 else { more = 0; return }; more += 1; if more < 3 { return }; fading = false; burst = [] }       // the fade after a lift, unless more was put on
        burst.append(f.grams); guard burst.count >= 3 else { return }
        let top = burst.suffix(7).sorted()[min(burst.count, 7) / 2]; guard top >= 15 else { return }
        if zeroed, again { held = nil; zero = 0; zeroed = false }       // the pad has zeroed itself by now
        // Taking an item off knocks the pad too. That must not replace a weight.
        // Putting the same item down again comes close to the last weight, so that is a new try, also when it is lower.
        if let held, top <= (rough ? again ? held * 0.6 : held : held * 1.15 + 8) { return }
        again = false
        held = top; force = Force(grams: top, x: f.x, y: f.y); rough = true; counted = false; suspect = true; missed = false; keepLast()
    }
    private func release() { if slept, !foil { zero = 0; zeroed = false }; slept = false; landing = false; held = nil; rough = false; fading = false; burst = []; lift = nil; more = 0; samples = [] }

    private func add(_ t: Double) {
        if samples.isEmpty { calmFrom = t }
        now = t; samples.append((t, force.grams)); samples.removeAll { $0.t < t - Self.keep }
        // A jump away from the running average starts the calm stretch again.
        let calm = mean(from: calmFrom); if abs(mean(from: t - Self.quick) - calm) > max(3, calm * 0.015) { calmFrom = t - Self.quick / 2 }
        if empty { placed = false }
        guard isCalm else { return }
        if finger { return }       // its push is not part of anything worth keeping
        if zeroing { zero = mean(from: calmFrom); zeroing = false; last = nil } else if grams >= Self.smallest { last = grams; if !placed { count(net) } }       // with foil, each time something is put on is one try
    }
    /// Take off everything on the trackpad now, such as a bowl.
    public func rezero() { if let held { zero = held; last = nil; zeroed = true; slept = false } else { zeroing = true; calmFrom = now } }
    public func reset() { stuck = false; suspect = false; missed = false; deaf = false; zeroed = false; samples = []; contacts = []; zero = 0; zeroing = false; last = nil; placed = false; total = false; release(); force = Force(grams: 0, x: 0.5, y: 0.5) }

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
        if lift != nil { return hands }       // the force is still the finger's, until the weight is known
        let rest = force.grams - hands.reduce(0) { $0 + $1.pressure }; guard rest >= Self.smallest, hands.isEmpty || rest > max(25, force.grams * 0.15) else { return hands }       // beside a finger the two sources differ by a few percent
        func place(_ all: Double, _ part: (Contact) -> Double) -> Double { min(0.95, max(0.05, (force.grams * all - hands.reduce(0) { $0 + $1.pressure * part($1) }) / rest)) }
        return hands + [Contact(id: -1, x: objects.first?.x ?? place(force.x, \.x), y: objects.first?.y ?? place(force.y, \.y), pressure: rest, finger: false)]
    }

    /// The uncorrected steady reading, if it is big enough to calibrate with.
    public var calibrationReading: Double? { steady && !rough && net >= 20 ? net : nil }
    /// False if the answer is too far off to be a real correction, such as a typing slip.
    public func calibrate(raw: Double, real: Double) -> Bool { let f = real / raw; guard f.isFinite, f >= 0.5, f <= 2 else { return false }; factor = f; return true }
}

/// Holds a ball back until it has been there for a moment. A finger landing presses before the trackpad knows it is a finger.
public struct Patience {
    private var age = 0.0
    public init() {}
    public mutating func pass(_ things: [Contact], _ seconds: Double) -> [Contact] {
        guard things.contains(where: { !$0.finger }) else { age = 0; return things }
        age += seconds; return age >= 0.25 ? things : things.filter(\.finger)
    }
}

public enum Unit: String {
    case g, oz
    /// Every weight on screen goes through here, so the same weight always looks the same. A gram is about 0.04 oz, so ounces need two decimals.
    public func text(_ grams: Double) -> String {
        let v = self == .g ? grams.rounded() : (grams / 28.349523125 * 100).rounded() / 100
        return String(format: self == .g ? "%.0f" : "%.2f", v == 0 ? 0 : v)       // no "-0"
    }
}
     