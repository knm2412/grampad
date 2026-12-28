import Foundation
import ScaleCore

/// SelfTest --replay <weighing log>: runs a recorded weighing through the scale again and prints what it would show now.
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--replay" {
    let s = Scale(); var start: Double?, clock = 0.0, was = ""
    func look() { let now = s.belowZero ? "BELOW ZERO" : s.missed ? "DID NOT COUNT" : s.finger ? "finger" : s.locked ? "weighed \(s.grams) g, tries \(s.tries.map { Int($0.rounded()) })" : "-"; if now != was { was = now; print(String(format: "%7.2f  ", clock - (start ?? clock)) + now) } }
    for line in try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8).split(separator: "\n").dropFirst() {
        let p = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init); guard let t = Double(p[0]) else { continue }; if start == nil { start = t; clock = t }
        while clock + 1.0 / 60 < t { clock += 1.0 / 60; s.tick(clock); look() }; clock = t
        if p[1] == "force" { let v = p[2].split(separator: " ").compactMap { Double($0) }; s.feed(t, force: Force(grams: v[0], x: v[1], y: v[2])) }
        else if p[1] == "touch" { s.feed(t, contacts: p[2].split(separator: " ").compactMap { let c = $0.split(separator: ":").compactMap { Double($0) }; let finger = (3...5).contains(Int(c[1])); return c[2] > 0 || finger && c[2] == 0 ? Contact(id: Int(c[0]), x: 0.5, y: 0.5, pressure: c[2], finger: finger) : nil }) }
        else if p[1] == "space" { s.rezero() } else if p[1] == "drop" { _ = s.dropTry() }
        look()
    }
    for _ in 0..<120 { clock += 1.0 / 60; s.tick(clock); look() }; exit(0)
}

var bad: Int32 = 0
func ok(_ c: Bool, _ s: String) { print((c ? "ok    " : "FAIL  ") + s); if !c { bad += 1 } }

// Repeatable noise.
var seed: UInt64 = 7
func noise(_ size: Double) -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return (Double(seed >> 33) / Double(1 << 31) * 2 - 1) * size }
let strip = [Contact(id: 5, x: 0.02, y: 0.5, pressure: 0)]
final class Bench {
    let s = Scale(); var t = 100.0
    init(foil: Bool = false) { if foil { s.foil = true } }
    /// The whole pad's force for some seconds, as the trackpad reports it: whole numbers, a little noisy.
    func hold(_ seconds: Double, _ grams: Double, shake: Double = 1.5, touches: [Contact]? = nil) { for _ in 0..<Int(seconds * 100) { t += 0.01; s.feed(t, contacts: touches ?? (s.foil ? strip : [])); s.feed(t, force: Force(grams: (grams + noise(shake)).rounded(), x: 0.5, y: 0.5)) } }
    func quiet(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { t += 1 / 60; s.tick(t) } }
}
func near(_ a: Double?, _ b: Double, _ by: Double = 1) -> Bool { abs((a ?? .infinity) - b) < by }

do { let b = Bench(foil: true); b.hold(1.5, 0); ok(b.s.empty && b.s.last == nil && near(b.s.grams, 0), "Empty reads 0"); b.hold(0.3, 180); ok(!b.s.steady && near(b.s.grams, 180, 3), "An item shows at once, not yet steady")
    b.hold(1.5, 180); ok(b.s.steady && near(b.s.grams, 180), "180 g settles to \(b.s.grams.rounded()) g, with no finger"); ok(b.s.wobble > 0.3 && b.s.wobble < 3, "Wobble is reported")
    b.hold(60, 180); ok(near(b.s.grams, 180), "A minute later it still reads 180 g"); b.hold(1.5, 0); ok(b.s.empty && near(b.s.last, 180), "Taking it off reads 0 and keeps 180 g for saving") }
do { let b = Bench(foil: true); b.hold(0.1, 0); b.hold(0.2, 40); b.quiet(2); ok(b.s.steady && near(b.s.grams, 40, 2), "The trackpad going quiet does not lose the item"); b.quiet(30); ok(near(b.s.grams, 40, 2), "Even for half a minute") }
do { let b = Bench(foil: true); b.hold(1.5, 5); ok(near(b.s.last, 5), "5 g is enough to read") }
do { let b = Bench(foil: true); b.hold(1.5, 300); b.s.rezero(); ok(b.s.zeroing, "Space starts zeroing"); b.hold(1.2, 300); ok(!b.s.zeroing && near(b.s.grams, 0), "Zeroing takes off a bowl"); b.hold(1.5, 350); ok(near(b.s.grams, 50), "What goes in the bowl reads alone")
    b.hold(1.5, 0); ok(near(b.s.grams, -300), "Bowl gone: below zero, and it does not zero by itself"); ok(near(b.s.last, 50), "The weight in the bowl is still kept") }
/// A shaky finger wakes the pad, an item lands, the finger lifts, and the pad reports a few more times. Force comes before touches, as on the real thing.
func wake(_ b: Bench, item: Double, after: [Double]? = nil, sensed: Bool = false) {
    let thing = sensed ? [Contact(id: 9, x: 0.6, y: 0.5, pressure: item, finger: false)] : []
    func f(_ g: Double, _ hand: Bool) { b.t += 0.008; b.s.feed(b.t, force: Force(grams: max(0, g.rounded()), x: 0.5, y: 0.5)); b.s.feed(b.t, contacts: hand ? [Contact(id: 1, x: 0.2, y: 0.3, pressure: g)] + thing : thing); b.s.tick(b.t) }
    let before = b.s.last; for i in 0..<250 { f(25 + 12 * sin(Double(i) * 0.05) + noise(5) + (i > 100 ? item : 0), true) }
    ok(b.s.last == before, "While the finger is down nothing is kept"); f(item + 5, true); f(item + noise(1), false); for g in after ?? (0..<60).map({ item * (1 - Double($0) / 45) }) { f(g, false) }; b.quiet(1.5)
}
do { // Two real weighings of one item, from the log of 28 December 2026. The first faded long after the lift, the second stopped at once.
    let one = Bench(), two = Bench(); wake(one, item: 54, after: [55, 52, 52, 47, 46, 45, 40, 41, 42, 39, 38, 38, 35, 36, 36, 32, 32, 32, 29, 29, 29, 25, 25, 25, 22, 22, 22, 19, 19, 16, 13, 12, 10, 8, 5, 2, 0, 1, 4, 5]); wake(two, item: 53, after: [54, 51])
    ok(near(one.s.grams, 53, 1.1) && near(two.s.grams, 53, 1.1) && near(one.s.grams, two.s.grams, 1.1), "Real weighings agree: \(one.s.grams) and \(two.s.grams) g") }
do { let b = Bench(); wake(b, item: 142); ok(b.s.locked && near(b.s.last, 142, 5) && near(b.s.grams, 142, 5), "The fade after the lift is ignored: \(b.s.grams) g"); let g = b.s.grams; b.quiet(20); ok(b.s.grams == g, "The number is locked, not drifting")
    b.s.rezero(); ok(b.s.empty && !b.s.zeroing, "A weighed bowl can be zeroed"); wake(b, item: 50, after: [50, 50]); ok(near(b.s.grams, 50, 1), "And filled: the sleeping pad took the bowl off itself, so it is not taken off twice: \(b.s.grams) g") }
/// A finger rests, then an item lands beside it and the finger lifts. `below` is how far under zero the pad is, and it never reports less than 0.
func rest(_ b: Bench, finger: Double, item: Double, below: Double = 0, before: Double = 0.8) {
    func f(_ g: Double, _ hand: Bool) { b.t += 0.008; let g = max(0, g - below).rounded(); b.s.feed(b.t, force: Force(grams: g, x: 0.5, y: 0.5)); b.s.feed(b.t, contacts: hand ? [Contact(id: 1, x: 0.2, y: 0.3, pressure: g)] : []); b.s.tick(b.t) }
    for _ in 0..<Int(before / 0.008) { f(finger, true) }; if item > 0 { for _ in 0..<80 { f(finger + item, true) } }; for i in 0..<30 { f(item * (1 - Double(i) / 40), false) }; b.quiet(1.5)
}
do { let b = Bench(); rest(b, finger: 14, item: 54); ok(near(b.s.grams, 54, 3) && b.s.tries.count == 1 && !b.s.missed, "A pad at zero weighs"); let good = b.s.grams
    rest(b, finger: 14, item: 54, below: 22); ok(b.s.missed && b.s.tries.count == 1 && b.s.empty && b.s.last == good, "A pad below zero does not count a try that is too light"); b.quiet(3); ok(b.s.missed && b.s.tries.count == 1, "Nor later")
    rest(b, finger: 14, item: 0, below: 22, before: 0.15); ok(!b.s.missed && b.s.empty, "A tap clears it"); rest(b, finger: 14, item: 54); ok(b.s.tries.count == 2 && b.s.grams == good, "And the next try reads the same as the first: \(b.s.grams) g")
    rest(b, finger: 14, item: 54, below: 10); ok(b.s.missed && b.s.tries.count == 2, "A little below zero is noticed right after an item"); let c = Bench(); rest(c, finger: 4, item: 54); ok(c.s.tries.count == 1, "A light finger on an empty pad is fine") }
do { // Quick taps on the empty pad, from the log of 28 December 2026: the push before the lift, then what the pad still felt.
    let taps: [(Double, [Double])] = [(72, [46, 24, 17]), (36, [29, 0, 0]), (70, [31, 21, 16]), (59, [39, 29, 25]), (55, [46, 35, 31]), (61, [38, 30, 26]), (73, [51, 39, 32]), (60, [47, 37, 31]), (43, [24, 16, 9]), (40, [14, 6, 0]), (60, [47, 37])]
    func lift(_ b: Bench, _ push: Double, _ after: [Double]) -> Bool { func f(_ g: Double, _ hand: Bool) { b.t += 0.008; b.s.feed(b.t, force: Force(grams: g, x: 0.5, y: 0.5)); b.s.feed(b.t, contacts: hand ? [Contact(id: 1, x: 0.2, y: 0.3, pressure: g)] : []); b.s.tick(b.t) }
        var ball = false; for _ in 0..<40 { f(push, true); ball = ball || b.s.things.contains { !$0.finger } }; b.s.feed(b.t, contacts: []); for g in after { b.t += 0.008; b.s.feed(b.t, force: Force(grams: g, x: 0.5, y: 0.5)); ball = ball || b.s.things.contains { !$0.finger } }; b.quiet(0.5); return ball || b.s.things.contains { !$0.finger } }
    let b = Bench(); ok(taps.allSatisfy { !lift(b, $0.0, $0.1) } && b.s.tries.isEmpty && b.s.last == nil && b.s.empty, "Quick taps show no ball and are not a try: \(b.s.tries)")
    let real: [(Double, [Double])] = [(58, [54, 55, 52]), (57, [53, 54, 51]), (62, [55, 55, 50]), (36, [30, 31, 32]), (59, [54, 54, 50]), (57, [51, 52, 48]), (56, [51, 51, 47]), (46, [46, 42, 41]), (55, [52, 51, 47])]
    ok(real.allSatisfy { let c = Bench(); return lift(c, $0.0, $0.1) && c.s.tries.count == 1 }, "Real items from the same day still count, all \(real.count)")
    let c = Bench(); _ = lift(c, 57, [51, 52, 48]); let one = c.s.last; c.s.feed(c.t, force: Force(grams: 0, x: 0.5, y: 0.5)); for g in [100.0, 101] { c.s.feed(c.t, contacts: [Contact(id: 2, x: 0.2, y: 0.3, pressure: g)]); c.t += 0.01; c.s.feed(c.t, force: Force(grams: g, x: 0.5, y: 0.5)) }; c.s.feed(c.t, contacts: []); for g in [71.0, 71, 71] { c.t += 0.008; c.s.feed(c.t, force: Force(grams: g, x: 0.5, y: 0.5)) }; let two = c.s.tries.count; c.t += 0.03; c.s.feed(c.t, contacts: [Contact(id: 3, x: 0.2, y: 0.3, pressure: 90)])
    ok(two == 2 && c.s.tries.count == 1 && c.s.last == one, "A finger back at once takes the false try out again: \(c.s.tries)") }
do { let b = Bench(); for _ in 0..<100 { b.t += 0.01; b.s.feed(b.t, contacts: [Contact(id: 1, x: 0.4, y: 0.4, pressure: 1747)]); b.s.feed(b.t, force: Force(grams: 1775, x: 0.4, y: 0.4)) }; ok(b.s.things.count == 1, "Pressing hard shows no ball")
    var p = Patience(); let ball = [Contact(id: -1, x: 0.5, y: 0.5, pressure: 50, finger: false)]; ok((0..<8).allSatisfy { _ in p.pass(ball, 1.0 / 60).isEmpty } && p.pass(ball, 0.15).count == 1 && p.pass([], 0.01).isEmpty && p.pass(ball, 0.01).isEmpty, "A ball that only flashes by is not drawn") }
do { let b = Bench(); wake(b, item: 60, after: []); ok(near(b.s.last, 60, 2), "One reading after the lift is enough"); wake(b, item: 0); ok(b.s.empty, "Touching the empty trackpad brings it back to 0") }
do { let b = Bench(); wake(b, item: 400, after: Array(repeating: 400, count: 100), sensed: true); ok(b.s.locked && near(b.s.grams, 400, 2), "A big item the trackpad still senses locks too"); b.hold(1.5, 480); ok(near(b.s.grams, 480, 2), "Adding more to it shows") }
do { let b = Bench(); var shown: [Double] = []; for g in [53.0, 31, 53, 55] { wake(b, item: g, after: [g, g, g, g]); shown.append(b.s.grams); ok(b.s.tries.count == shown.count, "Try \(shown.count) is counted"); wake(b, item: 0) }
    ok(near(shown[0], 53, 0.6) && near(shown[1], 31, 0.6) && near(shown[3], 55, 0.6), "The weight is always that try alone: \(shown)"); ok(near(b.s.average, 48, 0.6), "Every try is in the average, empty taps are not: \(b.s.average ?? 0) g")
    ok(b.s.dropTry() && b.s.tries.count == 3, "Delete drops the last try"); b.s.reset(); b.s.rezero(); b.quiet(1); ok(b.s.tries.count == 3, "Stopping and zeroing keep the tries"); b.s.nextItem(); ok(b.s.average == nil && !b.s.dropTry(), "N starts over")
    wake(b, item: 54, after: [54, 54, 54]); ok([Unit.g, .oz].allSatisfy { $0.text(b.s.average ?? 0) == $0.text(b.s.grams) }, "After one try the average reads the same as the weight") }
do { let b = Bench(); land(b, [297, 347, 393, 420, 428, 439, 442, 442, 442, 442, 300, 100, 20]); land(b, [23, 21, 24, 18, 15, 9, 4]); ok(b.s.tries.count == 1, "A knock while taking it off is not a try")
    land(b, [112, 187, 290, 368, 368, 368, 368, 250, 90]); ok(b.s.tries.count == 2 && near(b.s.grams, 368, 1) && near(b.s.average, 405, 1), "Putting it down again counts, also when it reads lower: \(b.s.tries)")
    land(b, [200, 300, 400, 400, 400, 400]); ok(b.s.tries.count == 3, "And when it reads higher")
    let c = Bench(); for v in [100.0, 200, 300, 300, 300, 300] { c.t += 0.012; c.s.feed(c.t, force: Force(grams: v, x: 0.5, y: 0.5)); c.s.tick(c.t) }; c.t += 0.1; c.s.tick(c.t); land(c, [310, 320, 320, 320, 320, 320, 320]); ok(c.s.tries.count == 1 && near(c.s.average, 320, 1), "A pause in one landing does not make it two tries: \(c.s.tries)") }
do { let b = Bench(foil: true); for g in [80.0, 82] { b.hold(1.5, 0); b.hold(4, g) }; ok(b.s.tries.count == 2 && near(b.s.average, 81), "With foil, each time it is put on is one try") }
do { let dir = FileManager.default.temporaryDirectory.appendingPathComponent("grampad-\(UUID().uuidString)"), book = Logbook(folder: dir); defer { try? FileManager.default.removeItem(at: dir) }
    ok(Logbook.clean("  Mum's phone ") == "Mum's phone" && Logbook.clean("a/b:c") == "a-b-c" && Logbook.clean("../../etc") == "-..-etc" && Logbook.clean("   ") == nil && Logbook.clean("...") == nil && Logbook.clean("🍎") == "🍎", "Names become safe file names")
    let one = try? book.save("Phone", grams: 171.2, tries: [170, 172.4]), two = try? book.save("Phone", grams: 90, tries: [90]); let text = one.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    ok(one?.lastPathComponent == "Phone.txt" && text.contains("Average: 171 g (6.04 oz)") && text.contains("170 g, 172 g"), "The logbook file holds the average and the tries"); ok(two?.lastPathComponent == "Phone 2.txt" && (try? String(contentsOf: one!, encoding: .utf8)) == text, "The same name never overwrites"); try? Data("just a note".utf8).write(to: dir.appendingPathComponent("Mine.txt")); try? Data().write(to: dir.appendingPathComponent("photo.png"))
    let list = book.entries(), phone = list.first { $0.name == "Phone" }; ok(list.count == 3 && phone?.g == "171 g" && phone?.oz == "6.04 oz" && phone?.tries == 2 && phone?.weighed.isEmpty == false, "The logbook reads its files back"); ok(list.first { $0.name == "Mine" }?.g == "", "A file someone else wrote does no harm")
    ok(Logbook(folder: dir.appendingPathComponent("none")).entries().isEmpty, "No folder yet is an empty logbook") }
/// Reports with nothing touching, 12 ms apart, then silence.
func land(_ b: Bench, _ g: [Double]) { for v in g { b.t += 0.012; b.s.feed(b.t, force: Force(grams: v, x: 0.35, y: 0.6)); b.s.tick(b.t) }; b.quiet(2) }
do { // Three real landings of a big object without a finger, from the log of 28 December 2026.
    let a = Bench(), b = Bench(), c = Bench(); land(a, [173, 188, 212, 228, 239, 263, 293, 306, 338, 355, 356, 380, 406, 406, 430, 414, 406, 395, 408, 326, 285, 270, 228, 193, 178, 153, 142, 122, 110, 93, 86, 73, 68, 64, 57, 44, 34, 28])
    land(b, [297, 347, 393, 420, 428, 439, 384, 377, 401, 394, 418, 442, 431, 444, 460, 437, 444, 415, 419, 429, 409, 424, 408, 417, 397, 406, 383, 389, 393, 367, 371, 376, 353, 357, 363, 342, 325, 298, 268, 240, 212, 190, 180, 156, 121, 71, 49, 28, 15]); land(c, [112, 87, 90, 139, 177, 207, 288, 326, 368])
    ok(near(a.s.grams, 406, 6) && near(b.s.grams, 440, 8) && near(c.s.grams, 368, 1), "No finger: real landings keep their top: \(a.s.grams), \(b.s.grams), \(c.s.grams) g"); ok(a.s.rough && a.s.last == a.s.grams && a.s.calibrationReading == nil, "They count as rough, and cannot calibrate")
    let g = b.s.grams; land(b, [23, 21, 24, 18, 15, 9, 4]); ok(b.s.grams == g, "Knocking the pad while taking it off changes nothing"); wake(b, item: 0); ok(b.s.empty && !b.s.rough, "A tap clears it") }
do { let b = Bench(); wake(b, item: 54, after: [54, 50, 50, 46, 43, 39, 35, 32, 29, 26, 23, 20, 16, 13, 9]); let g = b.s.grams; land(b, [23, 21, 24, 18, 15, 9, 4]); ok(b.s.grams == g && !b.s.rough, "A weight from a finger lift is not replaced by a knock"); land(b, [2, 1, 2]); land(b, [90, 150, 200, 210, 205, 208, 207, 160, 90]); ok(b.s.rough && near(b.s.grams, 207, 4), "But a heavier item landing is") }
do { let b = Bench(); land(b, [0, 0, 18]); ok(b.s.empty, "A single stray report is not an item") }
do { let b = Bench(); for g in [406.0, 442] { land(b, [100, 250, g, g, g, g, g, g, g, 300, 200, 90, 40]); if g == 406 { ok(b.s.tries.count == 1, "A landing without a finger counts as a try"); wake(b, item: 0) } }; ok(b.s.tries.count == 2 && near(b.s.average, 424, 1) && near(b.s.grams, 442, 1), "And they average too: \(b.s.average ?? 0) g") }
do { let b = Bench(foil: true); for i in 0..<20 { b.hold(0.2, i % 2 == 0 ? 60 : 160) }; ok(!b.s.steady && b.s.last == nil, "Pressing up and down is never steady") }
do { let b = Bench(); b.hold(1.5, 230, touches: [Contact(id: 1, x: 0.2, y: 0.5, pressure: 30)]); ok(near(b.s.grams, 230) && b.s.finger, "Touches are not counted twice")
    let ball = b.s.things.first { !$0.finger }; ok(b.s.things.count == 2 && near(ball?.x, (230 * 0.5 - 30 * 0.2) / 200, 0.02), "The ball is drawn where the item is, not at the shared balance point") }
do { let b = Bench(); for _ in 0..<200 { b.t += 0.008; b.s.feed(b.t, force: Force(grams: 0, x: 0.5, y: 0.5)); b.s.feed(b.t, contacts: [Contact(id: 3, x: 0.5, y: 0.5, pressure: (90 + noise(2)).rounded(), finger: false)]) }; ok(near(b.s.last, 90, 2), "A Mac without the whole-pad force falls back to touches") }
do { let b = Bench(foil: true); b.hold(1.5, 0); ok(b.s.calibrationReading == nil, "Nothing on the scale: cannot calibrate"); b.hold(1.5, 55); let r = b.s.calibrationReading ?? 0
    ok(b.s.calibrate(raw: r, real: 50) && near(b.s.grams, 50, 0.01), "Calibrating makes 55 read 50"); ok(!b.s.calibrate(raw: r, real: 500) && !b.s.calibrate(raw: r, real: 0) && near(b.s.factor, 50 / r, 1e-9), "A wild number is refused and changes nothing") }
do { let s = Sheet(), l = Sheet.Load(x: 60, y: 36, radius: 6, depth: 10); for _ in 0..<300 { s.advance(1 / 60, [l]) }; let mid = s.sag(x: 60, y: 36), near = s.sag(x: 80, y: 36), edge = s.sag(x: 0, y: 36)
    ok(abs(mid - 10) < 1.5 && near > 0.5 && near < mid && edge == 0, "The sheet sags under a load and is fixed at its edges"); for _ in 0..<600 { s.advance(1 / 60, []) }; ok(s.sag.allSatisfy { abs($0) < 0.05 }, "It goes flat again")
    for (x, y) in [(0.0, 0.0), (122, 74), (-5, 90)] { s.drop(x, y, 300); s.advance(1 / 60, [Sheet.Load(x: x, y: y, radius: 10, depth: 19)]) }; ok(s.sag.allSatisfy { $0.isFinite && abs($0) < 40 }, "Things at the very edge are safe"); ok(Sheet.depth(200) > Sheet.depth(20) && Sheet.depth(1e6) <= 19, "Heavier is deeper, up to a limit") }
ok(Unit.g.text(-0.3) == "0" && Unit.oz.text(100) == "3.53" && Unit.g.text(-4.2) == "-4", "Numbers are written properly")
exit(bad)
