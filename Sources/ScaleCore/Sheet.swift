import Foundation

/// The trackpad as a stretched sheet that sags under weight and ripples when something lands. Only for the picture: readings never come from here.
public final class Sheet {
    public struct Load { public var x: Double, y: Double, radius: Double, depth: Double     // millimetres from the bottom-left corner
        public init(x: Double, y: Double, radius: Double, depth: Double) { self.x = x; self.y = y; self.radius = radius; self.depth = depth } }
    public static let cell = 2.0, columns = 62, rows = 38      // points, two millimetres apart
    public static let width = Double(columns - 1) * cell, height = Double(rows - 1) * cell
    private static let step = 1.0 / 240, speed = 250.0
    public private(set) var sag = [Double](repeating: 0, count: columns * rows)
    private var velocity = [Double](repeating: 0, count: columns * rows), owed = 0.0
    public var damping = 2.4
    private let smooth = 22.0 / (cell * cell)       // cloth does not like short, sharp waves, so they die first
    public init() {}

    /// Light things still have to show, so depth grows slower than weight.
    public static func depth(_ grams: Double) -> Double { min(19, 17 * pow(max(0, grams) / 1000, 0.42)) }

    public func advance(_ seconds: Double, _ loads: [Load]) {
        owed = min(owed + seconds, 0.05); let n = Self.columns, c = Self.speed * Self.speed / (Self.cell * Self.cell), h = Self.step
        while owed >= h {
            owed -= h
            for j in 1..<Self.rows - 1 { for i in 1..<n - 1 { let k = j * n + i
                velocity[k] += h * (c * (sag[k - 1] + sag[k + 1] + sag[k - n] + sag[k + n] - 4 * sag[k]) - damping * velocity[k] + smooth * (velocity[k - 1] + velocity[k + 1] + velocity[k - n] + velocity[k + n] - 4 * velocity[k]))
            } }
            for l in loads { each(within: l.radius, of: l.x, l.y) { k, _ in velocity[k] += h * (9000 * (l.depth - sag[k]) - 90 * velocity[k]) } }
            for k in sag.indices { sag[k] += h * velocity[k] }
        }
    }
    /// A tap, for the start screen.
    public func drop(_ x: Double, _ y: Double, _ push: Double) { each(within: 7, of: x, y) { k, d in velocity[k] += push * (1 - d / 7) } }
    private func each(within r: Double, of x: Double, _ y: Double, _ body: (Int, Double) -> Void) {
        let r = max(r, Self.cell), c = Self.cell
        func span(_ v: Double, _ last: Int) -> ClosedRange<Int> { let a = min(last, max(1, Int((v - r) / c))); return a...max(a, min(last, Int((v + r) / c) + 1)) }
        for j in span(y, Self.rows - 2) { for i in span(x, Self.columns - 2) {
            let d = hypot(Double(i) * c - x, Double(j) * c - y); if d <= r { body(j * Self.columns + i, d) }
        } }
    }
    public func sag(x: Double, y: Double) -> Double { sag[min(Self.rows - 1, max(0, Int((y / Self.cell).rounded()))) * Self.columns + min(Self.columns - 1, max(0, Int((x / Self.cell).rounded())))] }
}
