import AppKit
import Metal
import ScaleCore

struct Tone { var r: Float, g: Float, b: Float
    func mix(_ o: Tone, _ t: Float) -> Tone { let t = min(1, max(0, t)); return Tone(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
    var cg: CGColor { CGColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }
    static let white = Tone(r: 1, g: 1, b: 1), sun = Tone(r: 1, g: 0.82, b: 0.32)
    var dark: Tone { Tone(r: r * 0.45, g: g * 0.45, b: b * 0.45) }
    /// The window's colour: cobalt when empty, then violet, magenta and vermilion as the weight grows. White text stays readable on all of them.
    static func heat(_ grams: Double) -> Tone {
        let ramp = [Tone(r: 0.07, g: 0.22, b: 0.84), Tone(r: 0.42, g: 0.14, b: 0.80), Tone(r: 0.70, g: 0.08, b: 0.38), Tone(r: 0.76, g: 0.20, b: 0)]
        let t = min(1, log1p(max(0, grams) / 20) / log1p(100)) * 3, i = min(2, Int(t)); return ramp[i].mix(ramp[i + 1], Float(t - Double(i)))
    }
}

/// Draws the sheet in perspective as one list of coloured triangles, far edge first so near parts cover what is behind them.
final class SheetPicture {
    private struct Corner { var at: SIMD2<Float>, pad = SIMD2<Float>(0, 0), color: SIMD4<Float> }
    private let device: MTLDevice, queue: MTLCommandQueue, pipe: MTLRenderPipelineState
    private var smooth: MTLTexture?, flat: MTLTexture?, corners: [Corner] = [], store: MTLBuffer?, pixels: MTLBuffer?

    init?() {
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct Corner { float2 at; float2 pad; float4 color; };
        struct Out { float4 at [[position]]; float4 color; };
        vertex Out place(const device Corner *c [[buffer(0)]], constant float2 &size [[buffer(1)]], uint i [[vertex_id]]) {
            return { float4(c[i].at.x / size.x * 2 - 1, 1 - c[i].at.y / size.y * 2, 0, 1), c[i].color };
        }
        fragment float4 paint(Out in [[stage_in]]) { return float4(in.color.rgb * in.color.a, in.color.a); }
        """
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(), let lib = try? d.makeLibrary(source: source, options: nil) else { return nil }
        let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: "place"); p.fragmentFunction = lib.makeFunction(name: "paint"); p.rasterSampleCount = 4
        let c = p.colorAttachments[0]!; c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let made = try? d.makeRenderPipelineState(descriptor: p) else { return nil }; device = d; queue = q; pipe = made
    }

    private func color(_ t: Tone, _ a: Float = 1) -> SIMD4<Float> { SIMD4(t.r, t.g, t.b, a) }
    private func triangle(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ p: SIMD4<Float>, _ q: SIMD4<Float>, _ r: SIMD4<Float>) { corners.append(Corner(at: a, color: p)); corners.append(Corner(at: b, color: q)); corners.append(Corner(at: c, color: r)) }
    private func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ width: Float, _ p: SIMD4<Float>, _ q: SIMD4<Float>) {
        let d = b - a, l = max(0.001, (d * d).sum().squareRoot()), n = SIMD2(-d.y, d.x) / l * width / 2; triangle(a - n, a + n, b + n, p, p, q); triangle(a - n, b + n, b - n, p, q, q)
    }
    /// A filled ellipse that fades from one colour in the middle to another at the rim. The bright middle can sit off centre.
    private func disc(_ o: SIMD2<Float>, _ r: SIMD2<Float>, _ stops: [(Float, SIMD4<Float>)], shift: SIMD2<Float> = SIMD2(0, 0)) {
        let n = 56; func p(_ i: Int, _ k: Float) -> SIMD2<Float> { let a = Float(i) / Float(n) * 2 * .pi; return o + shift * (1 - k) + SIMD2(cos(a), sin(a)) * r * k }
        for (a, b) in zip(stops, stops.dropFirst()) { for i in 0..<n { triangle(p(i, a.0), p(i, b.0), p(i + 1, b.0), a.1, b.1, b.1); triangle(p(i, a.0), p(i + 1, b.0), p(i + 1, a.0), a.1, b.1, a.1) } }
    }

    /// The picture for a box of this size, clear around the sheet.
    func image(_ sheet: Sheet, _ things: [Contact], _ size: CGSize, _ base: Tone, scale: CGFloat, line unit: Float = 1) -> CGImage? {
        guard size.width > 20, size.height > 20 else { return nil }
        build(sheet, things, size, base, unit); return render(size, scale)
    }

    private func build(_ sheet: Sheet, _ things: [Contact], _ size: CGSize, _ base: Tone, _ unit: Float) {
        corners.removeAll(keepingCapacity: true)
        let n = Sheet.columns, m = Sheet.rows, w = Float(Sheet.width), h = Float(Sheet.height), cell = Float(Sheet.cell), tilt: Float = 0.88, far: Float = 230, up = sin(tilt), back = cos(tilt)
        let s = min(Float(size.width) / (w * 1.13), Float(size.height) / 68), mid = SIMD2(Float(size.width) / 2, Float(size.height) / 2 - 3 * s)
        func at(_ x: Float, _ y: Float, _ sag: Float) -> SIMD2<Float> { let y = y - h / 2, p = far / (far + y * back - sag * up * 0.6); return mid + SIMD2(x - w / 2, sag * back * 1.5 - y * up) * s * p }
        let floor = base.mix(.white, 0.10), dark = base.dark, sag = sheet.sag.map(Float.init); var points: [SIMD2<Float>] = [], paint: [SIMD4<Float>] = []; points.reserveCapacity(n * m); paint.reserveCapacity(n * m)
        for j in 0..<m { for i in 0..<n {
            let k = j * n + i, across = (sag[j * n + min(n - 1, i + 1)] - sag[j * n + max(0, i - 1)]) / (2 * cell), away = (sag[min(m - 1, j + 1) * n + i] - sag[max(0, j - 1) * n + i]) / (2 * cell)
            // Lit from the near left: slopes facing it brighten, slopes facing away darken, and the deep part glows.
            let slope = across * 0.8 + away, glow = floor.mix(.sun, min(0.75, max(0, sag[k] - 1.5) / 15))
            points.append(at(Float(i) * cell, Float(j) * cell, sag[k])); paint.append(color(glow.mix(slope > 0 ? dark : .white, min(0.6, abs(slope) * (slope > 0 ? 0.9 : 0.6)))))
        } }
        func ink(_ k: Int) -> SIMD4<Float> { color(.white, 0.26 + 0.6 * min(1, abs(sag[k]) / 9)) }
        let rim = color(.white, 0.95)
        // A ball waits until the rows under it are drawn. Its row is the near side of its foot.
        let placed = things.map { t -> (t: Contact, r: Float, row: Int) in let r: Float = t.finger ? 5.5 : 5 + 5 * Float(min(1, pow(max(0, t.pressure) / 1500, 0.4))); return (t, r, min(m - 2, max(0, Int((Float(t.y) * h - r) / cell)))) }
        for j in stride(from: m - 2, through: 0, by: -1) {
            for i in 0..<n - 1 { let a = j * n + i, b = a + 1, c = a + n, d = c + 1; triangle(points[a], points[b], points[d], paint[a], paint[b], paint[d]); triangle(points[a], points[d], points[c], paint[a], paint[d], paint[c]) }
            for i in 0..<n where i % 3 == 0 || i == n - 1 { let a = j * n + i, side = i == 0 || i == n - 1; line(points[a + n], points[a], (side ? 2.2 : 1.1) * unit, side ? rim : ink(a + n), side ? rim : ink(a)) }
            // Lines across go on a row's far edge, so the next row cannot cover half of them.
            if (j + 1) % 3 == 0 || j == m - 2 { for i in 0..<n - 1 { let a = (j + 1) * n + i, edge = j == m - 2; line(points[a], points[a + 1], (edge ? 2.2 : 1.1) * unit, edge ? rim : ink(a), edge ? rim : ink(a + 1)) } }
            for (t, r, row) in placed where row == j {
                let x = Float(t.x) * w, y = Float(t.y) * h, foot = at(x, y, Float(sheet.sag(x: Double(x), y: Double(y)))), r = r * s
                if t.finger { disc(foot, SIMD2(r, r * up), [(0.80, color(.white, 0)), (0.82, color(.white)), (0.98, color(.white)), (1, color(.white, 0))]) }
                else {
                    disc(foot, SIMD2(r * 1.25, r * 0.7), [(0, color(dark.dark, 0.75)), (0.5, color(dark.dark, 0.55)), (1, color(dark.dark, 0))])
                    disc(foot - SIMD2(0, r * 0.8), SIMD2(r, r), [(0, color(.white)), (0.18, color(Tone.sun.mix(.white, 0.7))), (0.55, color(.sun)), (0.88, color(Tone.sun.mix(base, 0.5))), (1, color(Tone.sun.mix(dark, 0.7)))], shift: SIMD2(-r * 0.36, -r * 0.42))
                }
            }
        }
        for i in 0..<n - 1 { line(points[i], points[i + 1], 2.2 * unit, rim, rim) }
    }

    private func render(_ size: CGSize, _ scale: CGFloat) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale), row = (w * 4 + 255) / 256 * 256
        if flat?.width != w || flat?.height != h {
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); t.usage = .renderTarget; t.storageMode = .private; flat = device.makeTexture(descriptor: t)
            t.textureType = .type2DMultisample; t.sampleCount = 4; smooth = device.makeTexture(descriptor: t); pixels = device.makeBuffer(length: row * h, options: .storageModeShared)
        }
        let bytes = corners.count * MemoryLayout<Corner>.stride; if (store?.length ?? 0) < bytes { store = device.makeBuffer(length: bytes * 5 / 4, options: .storageModeShared) }
        guard let store, let flat, let smooth, let pixels, let run = queue.makeCommandBuffer() else { return nil }
        corners.withUnsafeBytes { store.contents().copyMemory(from: $0.baseAddress!, byteCount: bytes) }
        let pass = MTLRenderPassDescriptor(), c = pass.colorAttachments[0]!; c.texture = smooth; c.resolveTexture = flat; c.loadAction = .clear; c.storeAction = .multisampleResolve; c.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let e = run.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var span = SIMD2(Float(size.width), Float(size.height)); e.setRenderPipelineState(pipe); e.setVertexBuffer(store, offset: 0, index: 0); e.setVertexBytes(&span, length: 8, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: corners.count); e.endEncoding()
        guard let copy = run.makeBlitCommandEncoder() else { return nil }
        copy.copy(from: flat, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1), to: pixels, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * h); copy.endEncoding()
        run.commit(); run.waitUntilCompleted()
        guard let data = CGDataProvider(data: Data(bytes: pixels.contents(), count: row * h) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
