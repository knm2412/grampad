import Foundation
import ScaleCore

/// Reads the built-in trackpad through MultitouchSupport, a private macOS framework. It has no official header. The touch layout comes from
/// community notes, and the force layout from reading the framework's own code on macOS 26. A macOS update could move either.
final class Trackpad {
    private typealias Device = UnsafeMutableRawPointer
    private typealias Touches = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private typealias Whole = @convention(c) (Device?, UnsafeRawPointer?, UnsafeRawPointer?) -> Int32
    private static var onTouches: (([Contact], String) -> Void)?, onForce: ((Force) -> Void)?
    private static let stride = 96
    private let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private var device: Device?, running = false

    private func function<T>(_ name: String, _ type: T.Type) -> T? { guard let lib, let p = dlsym(lib, name) else { return nil }; return unsafeBitCast(p, to: type) }

    /// Both arrive on the main queue. Touches come with everything the trackpad said, as id:state:pressure, for the log. Returns what went wrong, or nil.
    func start(touches: @escaping ([Contact], String) -> Void, force: @escaping (Force) -> Void) -> String? {
        guard !running else { return nil }
        guard let create = function("MTDeviceCreateDefault", (@convention(c) () -> Device?).self),
              let senses = function("MTDeviceSupportsForce", (@convention(c) (Device) -> Bool).self),
              let register = function("MTRegisterContactFrameCallback", (@convention(c) (Device, Touches) -> Void).self),
              let begin = function("MTDeviceStart", (@convention(c) (Device, Int32) -> Int32).self) else { return "This version of macOS does not share trackpad pressure" }
        if device == nil { device = create() }
        guard let device else { return "No trackpad found" }
        guard senses(device) else { return "This trackpad does not measure pressure" }
        Self.onTouches = touches; Self.onForce = force
        register(device, Self.touches); function("MTRegisterForceCentroidCallback", (@convention(c) (Device, Whole) -> Bool).self).map { _ = $0(device, Self.whole) }
        guard begin(device, 0) == 0 else { stop(); return "The trackpad did not start" }
        running = true; return nil
    }
    func stop() {
        if let device {
            function("MTUnregisterContactFrameCallback", (@convention(c) (Device, Touches) -> Void).self)?(device, Self.touches)
            function("MTUnregisterForceCentroidCallback", (@convention(c) (Device, Whole) -> Bool).self).map { _ = $0(device, Self.whole) }
            if running { _ = function("MTDeviceStop", (@convention(c) (Device) -> Int32).self)?(device) }
        }
        running = false; Self.onTouches = nil; Self.onForce = nil
    }
    /// The old device can go quiet after sleep, so the next start asks for a new one.
    func forget() { stop(); device = nil }

    private static let touches: Touches = { _, data, count, _, _ in
        var on: [Contact] = [], said: [String] = []
        if let data { for i in 0..<Int(count) {
            let p = data + i * stride; func f(_ o: Int) -> Double { Double(p.loadUnaligned(fromByteOffset: o, as: Float.self)) }
            let id = Int(p.loadUnaligned(fromByteOffset: 16, as: Int32.self)), state = p.loadUnaligned(fromByteOffset: 20, as: Int32.self); said.append("\(id):\(state):\(f(52))")
            let finger = (3...5).contains(state)       // 3 landing, 4 touching, 5 lifting. Objects mostly stay at 2, "hovering", but still press.
            let c = Contact(id: id, x: f(32), y: f(36), pressure: f(52), finger: finger)
            if c.pressure.isFinite, c.pressure < 20000, c.pressure > 0 || finger && c.pressure == 0 { on.append(c) }
        } }
        let line = said.joined(separator: " "); DispatchQueue.main.async { onTouches?(on, line) }
        return 0
    }
    /// The whole pad: 16 and 20 are the balance point from 0 to 1, 24 and 28 the same in millimetres, 32 the force.
    private static let whole: Whole = { _, data, _ in
        guard let data else { return 0 }; func f(_ o: Int) -> Double { Double(data.loadUnaligned(fromByteOffset: o, as: Float.self)) }
        let force = Force(grams: f(32), x: f(16), y: f(20)); guard force.grams.isFinite, force.x.isFinite, force.y.isFinite, abs(force.grams) < 20000 else { return 0 }
        DispatchQueue.main.async { onForce?(force) }; return 0
    }
}
