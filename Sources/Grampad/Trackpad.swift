import Foundation
import ScaleCore

/// Reads the built-in trackpad through MultitouchSupport, a private macOS framework. It has no official header, so the
/// byte offsets below come from community notes and were checked on an M2 MacBook Air with macOS 26. A macOS update could move them.
final class Trackpad {
    private typealias Frame = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private static var onFrame: (([Contact], String) -> Void)?
    private static let stride = 96
    private let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private var device: UnsafeMutableRawPointer?, running = false

    private func function<T>(_ name: String, _ type: T.Type) -> T? { guard let lib, let p = dlsym(lib, name) else { return nil }; return unsafeBitCast(p, to: type) }

    /// Contacts arrive on the main queue, with everything the trackpad said as id:state:pressure for the log. Returns what went wrong, or nil.
    func start(_ handler: @escaping ([Contact], String) -> Void) -> String? {
        guard !running else { return nil }
        guard let create = function("MTDeviceCreateDefault", (@convention(c) () -> UnsafeMutableRawPointer?).self),
              let force = function("MTDeviceSupportsForce", (@convention(c) (UnsafeMutableRawPointer) -> Bool).self),
              let register = function("MTRegisterContactFrameCallback", (@convention(c) (UnsafeMutableRawPointer, Frame) -> Void).self),
              let begin = function("MTDeviceStart", (@convention(c) (UnsafeMutableRawPointer, Int32) -> Int32).self) else { return "This version of macOS does not share trackpad pressure" }
        if device == nil { device = create() }
        guard let device else { return "No trackpad found" }
        guard force(device) else { return "This trackpad does not measure pressure" }
        Self.onFrame = handler
        register(device, Self.frame)
        guard begin(device, 0) == 0 else { stop(); return "The trackpad did not start" }
        running = true; return nil
    }
    func stop() {
        if let device {
            function("MTUnregisterContactFrameCallback", (@convention(c) (UnsafeMutableRawPointer, Frame) -> Void).self)?(device, Self.frame)
            if running { _ = function("MTDeviceStop", (@convention(c) (UnsafeMutableRawPointer) -> Int32).self)?(device) }
        }
        running = false; Self.onFrame = nil
    }
    /// The old device can go quiet after sleep, so the next start asks for a new one.
    func forget() { stop(); device = nil }

    private static let frame: Frame = { _, data, count, _, _ in
        var on: [Contact] = [], said: [String] = []
        if let data { for i in 0..<Int(count) {
            let p = data + i * stride; func f(_ o: Int) -> Double { Double(p.loadUnaligned(fromByteOffset: o, as: Float.self)) }
            let state = p.loadUnaligned(fromByteOffset: 20, as: Int32.self); said.append("\(p.loadUnaligned(fromByteOffset: 16, as: Int32.self)):\(state):\(f(52))")
            let finger = (3...5).contains(state)       // 3 landing, 4 touching, 5 lifting. Objects mostly stay at 2, "hovering", but still press.
            let c = Contact(id: Int(p.loadUnaligned(fromByteOffset: 16, as: Int32.self)), x: f(32), y: f(36), major: f(60), minor: f(64), pressure: f(52), finger: finger)
            if c.pressure.isFinite, c.pressure < 20000, c.pressure > 0 || finger && c.pressure == 0 { on.append(c) }
        } }
        let line = said.joined(separator: " "); DispatchQueue.main.async { onFrame?(on, line) }
        return 0
    }
}
