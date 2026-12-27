import Foundation

/// One thing on the trackpad. The trackpad calls fingers "touching" and most objects "hovering", but it feels the weight of both. Position is 0 to 1 from the bottom-left corner, axes are millimetres, pressure is the trackpad's own number, close to grams.
public struct Contact {
    public var id: Int, x: Double, y: Double, major: Double, minor: Double, pressure: Double, finger: Bool
    public init(id: Int, x: Double, y: Double, major: Double, minor: Double, pressure: Double, finger: Bool = true) { self.id = id; self.x = x; self.y = y; self.major = major; self.minor = minor; self.pressure = pressure; self.finger = finger }
}

/// Turns raw pressure into a weight. An object the trackpad can feel is weighed by itself. For anything else a finger has to
/// rest beside it, and the finger's own push is taken off when the user zeroes. It never zeroes by itself: a finger that slips for a moment must not wipe the reading.
public final class Scale {
    public enum Phase: Equatable { case empty, unzeroed, zeroing, weighing }

    static let settle = 1.0         // seconds of calm before a reading counts as steady
    static let keep = 1.5           // seconds averaged into a steady reading
    static let quick = 0.2          // seconds averaged into a moving reading
    static let gap = 0.15           // contact can drop out this long without counting as a lift
    public static let smallest = 3.0, heavy = 3000.0

    public private(set) var contacts: [Contact] = []
    public var phase: Phase { !touching ? .empty : pending ? .zeroing : zero == nil && finger ? .unzeroed : .weighing }
    public var zeroed: Bool { zero != nil }
    /// The last steady weight worth keeping, still there after the finger lifts.
    public private(set) var last: Double?
    /// Multiplies the trackpad's numbers. 1 until the user calibrates.
    public var factor = 1.0
    private var samples: [(t: Double, raw: Double, finger: Double)] = [], calmFrom = 0.0, seen = -1.0, now = 0.0, zero: Double?, fingerZero = 0.0, touching = false, pending = false, finger = false

    public init() {}

    public func feed(_ t: Double, _ on: [Contact]) {
        now = t; contacts = on
        guard !on.isEmpty else { check(t); return }
        let hand = on.contains { $0.finger }
        if !touching || hand != finger { samples = []; calmFrom = t; touching = true; finger = hand }
        seen = t; samples.append((t, on.reduce(0) { $0 + $1.pressure }, on.reduce(0) { $0 + ($1.finger ? $1.pressure : 0) })); samples.removeAll { $0.t < t - Self.keep }
        // A jump away from the running average starts the calm stretch again.
        let quick = mean(from: t - Self.quick), calm = mean(from: calmFrom)
        if abs(quick - calm) > max(4, calm * 0.02) { calmFrom = t - Self.quick / 2 }
        if pending { if isCalm { zero = mean(from: calmFrom); fingerZero = samples.reduce(0) { $0 + $1.finger } / Double(samples.count); pending = false; last = nil } }
        else if phase == .weighing, isCalm, abs(grams) >= Self.smallest { last = grams }
    }
    /// Also called between reports, because a lifted finger may simply go quiet.
    public func check(_ t: Double) { if touching, t - seen > Self.gap { touching = false; pending = false; samples = []; contacts = [] } }

    /// Take off everything on the trackpad now: the finger, and a bowl if there is one. False if nothing is touching.
    public func rezero() -> Bool { guard touching else { return false }; pending = true; calmFrom = now; return true }
    public func reset() { touching = false; pending = false; samples = []; contacts = []; zero = nil; fingerZero = 0; last = nil }

    private func mean(from: Double) -> Double { let s = samples.filter { $0.t >= from }; return s.isEmpty ? samples.last?.raw ?? 0 : s.reduce(0) { $0 + $1.raw } / Double(s.count) }
    private var isCalm: Bool { now - calmFrom >= Self.settle }
    private var net: Double { mean(from: isCalm ? calmFrom : now - Self.quick) - ((zero ?? 0) - (finger ? 0 : fingerZero)) }       // a finger that is gone has nothing to take off

    /// 0 to 1 while a reading settles.
    public var progress: Double { phase == .empty || phase == .unzeroed ? 0 : min(1, max(0, (now - calmFrom) / Self.settle)) }
    public var steady: Bool { phase == .weighing && isCalm }
    /// Weight now. Includes the finger until the first zero.
    public var grams: Double { touching ? net * factor : 0 }
    /// How much the reading wobbles, as one standard deviation.
    public var wobble: Double {
        let s = samples.filter { $0.t >= calmFrom }; guard s.count > 1 else { return 0 }; let m = mean(from: calmFrom)
        return (s.reduce(0) { $0 + ($1.raw - m) * ($1.raw - m) } / Double(s.count - 1)).squareRoot() * factor
    }

    /// The uncorrected steady reading, if it is big enough to calibrate with.
    public var calibrationReading: Double? { steady && net >= 20 ? net : nil }
    /// False if the answer is too far off to be a real correction, such as a typing slip.
    public func calibrate(raw: Double, real: Double) -> Bool { let f = real / raw; guard f.isFinite, f >= 0.5, f <= 2 else { return false }; factor = f; return true }
}

public enum Unit: String {
    case g, oz
    public func text(_ grams: Double) -> String {
        let v = self == .g ? grams.rounded() : (grams / 28.349523125 * 10).rounded() / 10
        return String(format: self == .g ? "%.0f" : "%.1f", v == 0 ? 0 : v)       // no "-0"
    }
}
    