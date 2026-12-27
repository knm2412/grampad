import Foundation
import ScaleCore

var bad: Int32 = 0
func ok(_ c: Bool, _ s: String) { print((c ? "ok    " : "FAIL  ") + s); if !c { bad += 1 } }

// Repeatable noise, about as shaky as a real resting finger.
var seed: UInt64 = 7
func noise(_ size: Double) -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return (Double(seed >> 33) / Double(1 << 31) * 2 - 1) * size }
final class Bench {
    let s = Scale(); var t = 100.0
    func hold(_ seconds: Double, _ raw: Double, shake: Double = 5, parts: Int = 1) { for _ in 0..<Int(seconds * 125) { t += 0.008; let p = max(0, (raw + noise(shake)).rounded()); s.feed(t, (0..<parts).map { Contact(id: $0, x: 0.5, y: 0.5, major: 7, minor: 6, pressure: p / Double(parts)) }) } }
    func lift(_ seconds: Double = 0.5) { t += 0.008; s.feed(t, []); t += seconds; s.check(t) }
}

/// Finger down and zeroed.
func ready() -> Bench { let b = Bench(); b.hold(0.3, 25); _ = b.s.rezero(); b.hold(1.3, 25); return b }

do { let b = Bench(); ok(!b.s.rezero(), "Nothing touching: nothing to zero"); b.hold(3, 25); ok(b.s.phase == .unzeroed && abs(b.s.grams - 25) < 2, "It never zeroes by itself")
    ok(b.s.rezero() && b.s.phase == .zeroing, "Space starts zeroing"); b.hold(1.3, 25); ok(b.s.phase == .weighing && abs(b.s.grams) < 2, "A still finger zeroes the scale") }
do { let b = ready(); b.hold(0.3, 205); ok(!b.s.steady && abs(b.s.grams - 180) < 4, "An item shows at once, not yet steady"); b.hold(1.5, 205); ok(b.s.steady && abs(b.s.grams - 180) < 2, "180 g settles to \(b.s.grams.rounded()) g")
    ok(b.s.wobble > 1 && b.s.wobble < 5, "Wobble is reported"); b.lift(); ok(b.s.phase == .empty && abs((b.s.last ?? 0) - 180) < 2, "The reading stays after lifting") }
do { let b = ready(); b.hold(1.5, 65); b.lift(1); b.hold(0.3, 65); ok(b.s.phase == .weighing && abs(b.s.grams - 40) < 4, "Finger slips off a light item and comes back: still 40 g"); b.hold(5, 65); ok(abs(b.s.grams - 40) < 2, "And it stays 40 g") }
do { let b = ready(); b.lift(1); b.hold(1.5, 65); ok(abs(b.s.grams - 40) < 2, "Item put down before the finger: reads 40 g, not 0") }
do { let b = ready(); b.hold(1.5, 125); b.hold(60, 125); ok(abs(b.s.grams - 100) < 2, "A minute later it still reads 100 g") }
do { let b = ready(); b.hold(1.5, 125); b.hold(1.5, 25); ok(abs((b.s.last ?? 0) - 100) < 2 && abs(b.s.grams) < 2, "Taking the item off keeps its weight for saving") }
do { let b = ready(); b.hold(1.5, 325); _ = b.s.rezero(); b.hold(1.3, 325); ok(b.s.phase == .weighing && abs(b.s.grams) < 2, "Zeroing takes off a bowl"); b.hold(1.5, 375); ok(abs(b.s.grams - 50) < 3, "What goes in the bowl reads alone") }
do { let b = ready(); b.hold(1.5, 125); _ = b.s.rezero(); b.hold(0.3, 125); b.lift(); b.hold(1.5, 125); ok(abs(b.s.grams - 100) < 2, "Lifting while zeroing keeps the old zero") }
do { let b = ready(); b.t += 0.1; b.s.check(b.t); ok(b.s.phase == .weighing, "A short dropout is not a lift") }
do { let b = ready(); b.hold(1.5, 225, parts: 3); ok(abs(b.s.grams - 200) < 2, "Several contacts are added together") }
func item(_ b: Bench, _ seconds: Double, _ weight: Double, finger: Double? = nil) { for _ in 0..<Int(seconds * 125) { b.t += 0.008; var on = [Contact(id: 3, x: 0.6, y: 0.5, major: 20, minor: 15, pressure: (weight + noise(4)).rounded(), finger: false)]
    if let finger { on.append(Contact(id: 1, x: 0.2, y: 0.5, major: 7, minor: 6, pressure: (finger + noise(4)).rounded())) }; b.s.feed(b.t, on) } }
do { let b = Bench(); item(b, 1.5, 230); ok(b.s.steady && abs(b.s.grams - 230) < 2, "An object alone weighs 230 g with no finger and no zero"); b.lift(); ok(abs((b.s.last ?? 0) - 230) < 2, "And is kept after it is taken off") }
do { let b = ready(); item(b, 1.5, 230, finger: 25); ok(abs(b.s.grams - 230) < 2, "An object beside a zeroed finger reads 230 g"); item(b, 1.5, 230); ok(abs(b.s.grams - 230) < 2, "Finger lifted, object still on: still 230 g") }
do { let b = Bench(); item(b, 1.5, 300); _ = b.s.rezero(); item(b, 1.3, 300); item(b, 1.5, 350); ok(abs(b.s.grams - 50) < 2, "A bowl can be zeroed without a finger") }
do { let b = ready(); for i in 0..<20 { b.hold(0.2, i % 2 == 0 ? 60 : 160) }; ok(!b.s.steady, "Pressing up and down is never steady") }
do { let b = ready(); ok(b.s.calibrationReading == nil, "Nothing on the scale: cannot calibrate"); b.hold(1.5, 80); let r = b.s.calibrationReading ?? 0
    ok(b.s.calibrate(raw: r, real: 50) && abs(b.s.grams - 50) < 0.01, "Calibrating makes 55 read 50"); ok(!b.s.calibrate(raw: r, real: 500) && !b.s.calibrate(raw: r, real: 0) && abs(b.s.factor - 50 / r) < 1e-9, "A wild number is refused and changes nothing") }
ok(Unit.g.text(-0.3) == "0" && Unit.oz.text(100) == "3.5" && Unit.g.text(-4.2) == "-4", "Numbers are written properly")
exit(bad)
