import Foundation
import ScaleCore

var bad: Int32 = 0
func ok(_ c: Bool, _ s: String) { print((c ? "ok    " : "FAIL  ") + s); if !c { bad += 1 } }

// Repeatable noise.
var seed: UInt64 = 7
func noise(_ size: Double) -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return (Double(seed >> 33) / Double(1 << 31) * 2 - 1) * size }
final class Bench {
    let s = Scale(); var t = 100.0
    /// The whole pad's force for some seconds, as the trackpad reports it: whole numbers, a little noisy.
    func hold(_ seconds: Double, _ grams: Double, shake: Double = 1.5, touches: [Contact] = []) { for _ in 0..<Int(seconds * 100) { t += 0.01; s.feed(t, contacts: touches); s.feed(t, force: Force(grams: (grams + noise(shake)).rounded(), x: 0.5, y: 0.5)) } }
    func quiet(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { t += 1 / 60; s.tick(t) } }
}
func near(_ a: Double?, _ b: Double, _ by: Double = 1) -> Bool { abs((a ?? .infinity) - b) < by }

do { let b = Bench(); b.hold(1.5, 0); ok(b.s.empty && b.s.last == nil && near(b.s.grams, 0), "Empty reads 0"); b.hold(0.3, 180); ok(!b.s.steady && near(b.s.grams, 180, 3), "An item shows at once, not yet steady")
    b.hold(1.5, 180); ok(b.s.steady && near(b.s.grams, 180), "180 g settles to \(b.s.grams.rounded()) g, with no finger"); ok(b.s.wobble > 0.3 && b.s.wobble < 3, "Wobble is reported")
    b.hold(60, 180); ok(near(b.s.grams, 180), "A minute later it still reads 180 g"); b.hold(1.5, 0); ok(b.s.empty && near(b.s.last, 180), "Taking it off reads 0 and keeps 180 g for saving") }
do { let b = Bench(); b.hold(0.1, 0); b.hold(0.2, 40); b.quiet(2); ok(b.s.steady && near(b.s.grams, 40, 2), "The trackpad going quiet does not lose the item"); b.quiet(30); ok(near(b.s.grams, 40, 2), "Even for half a minute") }
do { let b = Bench(); b.hold(1.5, 5); ok(near(b.s.last, 5), "5 g is enough to read") }
do { let b = Bench(); b.hold(1.5, 300); b.s.rezero(); ok(b.s.zeroing, "Space starts zeroing"); b.hold(1.2, 300); ok(!b.s.zeroing && near(b.s.grams, 0), "Zeroing takes off a bowl"); b.hold(1.5, 350); ok(near(b.s.grams, 50), "What goes in the bowl reads alone")
    b.hold(1.5, 0); ok(near(b.s.grams, -300), "Bowl gone: below zero, and it does not zero by itself"); ok(near(b.s.last, 50), "The weight in the bowl is still kept") }
/// A shaky finger wakes the pad, an item lands, the finger lifts, and the pad reports three more times before it sleeps.
func wake(_ b: Bench, item: Double, after: Int = 3) {
    func f(_ g: Double, _ on: Bool) { b.t += 0.008; b.s.feed(b.t, force: Force(grams: max(0, g.rounded()), x: 0.5, y: 0.5)); b.s.feed(b.t, contacts: on ? [Contact(id: 1, x: 0.2, y: 0.3, pressure: g)] : []); b.s.tick(b.t) }
    for i in 0..<250 { f(25 + 12 * sin(Double(i) * 0.05) + noise(5) + (i > 100 ? item : 0), true) }
    ok(b.s.last == nil || item == 0, "While the finger is down nothing is kept"); f(item + 9, true); f(item + 2, false); for _ in 0..<after { f(item + noise(0.6), false) }; b.quiet(1.5)
}
do { let b = Bench(); wake(b, item: 142); ok(b.s.steady && near(b.s.last, 142, 1.5) && near(b.s.grams, 142, 1.5), "Finger lifts: the item alone reads \(b.s.grams) g, whatever the finger did"); b.quiet(20); ok(near(b.s.grams, 142, 1.5), "It stays while the trackpad sleeps")
    b.s.rezero(); b.quiet(1.2); ok(b.s.empty && !b.s.zeroing, "A sleeping bowl can be zeroed"); wake(b, item: 192); ok(near(b.s.grams, 50, 2), "And filled") }
do { let b = Bench(); wake(b, item: 60, after: 1); ok(near(b.s.last, 60, 2.5), "Even two readings after the lift are enough"); wake(b, item: 0); ok(b.s.empty, "Touching the empty trackpad brings it back to 0") }
do { let b = Bench(); for i in 0..<20 { b.hold(0.2, i % 2 == 0 ? 60 : 160) }; ok(!b.s.steady && b.s.last == nil, "Pressing up and down is never steady") }
do { let b = Bench(); b.hold(1.5, 230, touches: [Contact(id: 1, x: 0.2, y: 0.5, pressure: 30)]); ok(near(b.s.grams, 230) && b.s.finger, "Touches are not counted twice")
    let ball = b.s.things.first { !$0.finger }; ok(b.s.things.count == 2 && near(ball?.x, (230 * 0.5 - 30 * 0.2) / 200, 0.02), "The ball is drawn where the item is, not at the shared balance point") }
do { let b = Bench(); for _ in 0..<200 { b.t += 0.008; b.s.feed(b.t, force: Force(grams: 0, x: 0.5, y: 0.5)); b.s.feed(b.t, contacts: [Contact(id: 3, x: 0.5, y: 0.5, pressure: (90 + noise(2)).rounded(), finger: false)]) }; ok(near(b.s.last, 90, 2), "A Mac without the whole-pad force falls back to touches") }
do { let b = Bench(); b.hold(1.5, 0); ok(b.s.calibrationReading == nil, "Nothing on the scale: cannot calibrate"); b.hold(1.5, 55); let r = b.s.calibrationReading ?? 0
    ok(b.s.calibrate(raw: r, real: 50) && near(b.s.grams, 50, 0.01), "Calibrating makes 55 read 50"); ok(!b.s.calibrate(raw: r, real: 500) && !b.s.calibrate(raw: r, real: 0) && near(b.s.factor, 50 / r, 1e-9), "A wild number is refused and changes nothing") }
do { let s = Sheet(), l = Sheet.Load(x: 60, y: 36, radius: 6, depth: 10); for _ in 0..<300 { s.advance(1 / 60, [l]) }; let mid = s.sag(x: 60, y: 36), near = s.sag(x: 80, y: 36), edge = s.sag(x: 0, y: 36)
    ok(abs(mid - 10) < 1.5 && near > 0.5 && near < mid && edge == 0, "The sheet sags under a load and is fixed at its edges"); for _ in 0..<600 { s.advance(1 / 60, []) }; ok(s.sag.allSatisfy { abs($0) < 0.05 }, "It goes flat again")
    for (x, y) in [(0.0, 0.0), (122, 74), (-5, 90)] { s.drop(x, y, 300); s.advance(1 / 60, [Sheet.Load(x: x, y: y, radius: 10, depth: 19)]) }; ok(s.sag.allSatisfy { $0.isFinite && abs($0) < 40 }, "Things at the very edge are safe"); ok(Sheet.depth(200) > Sheet.depth(20) && Sheet.depth(1e6) <= 19, "Heavier is deeper, up to a limit") }
ok(Unit.g.text(-0.3) == "0" && Unit.oz.text(100) == "3.5" && Unit.g.text(-4.2) == "-4", "Numbers are written properly")
exit(bad)
