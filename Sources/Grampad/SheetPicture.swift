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

/// Draws the sheet as satin in perspective, far edge first so near parts cover what is behind them.
final class SheetPicture {
    private struct Corner { var at: SIMD2<Float>, pad = SIMD2<Float>(0, 0), color: SIMD4<Float> }
    /// One point of the cloth: where it lands in the picture, where it is on the sheet in millimetres, how steep and deep it is, and how much a ball shades it.
    private struct Thread { var at: SIMD2<Float>, place: SIMD2<Float>, slope: SIMD2<Float>, sag: Float, shade: Float }
    private struct Look { var size: SIMD2<Float>, sheet = SIMD2(Float(Sheet.width), Float(Sheet.height)), base: SIMD4<Float>, sun: SIMD4<Float>, line = SIMD4<Float>(1, 0, 0, 0) }
    private static let fine = 3, n = (Sheet.columns - 1) * fine + 1, m = (Sheet.rows - 1) * fine + 1       // cloth points, three times as close as the physics
    private let device: MTLDevice, queue: MTLCommandQueue, pipe: MTLRenderPipelineState, silk: MTLRenderPipelineState, weave: MTLBuffer
    private var smooth: MTLTexture?, flat: MTLTexture?, corners: [Corner] = [], threads: [Thread] = [], store: MTLBuffer?, cloth: MTLBuffer?, pixels: MTLBuffer?
    /// What to draw, in order: a run of plain triangles, or rows of cloth.
    private enum Part { case plain(Range<Int>), rows(Range<Int>) }
    private var parts: [Part] = []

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

        struct Thread { float2 at; float2 place; float2 slope; float sag; float shade; };
        struct Look { float2 size; float2 sheet; float4 base; float4 sun; float4 line; };
        struct Cloth { float4 at [[position]]; float2 place; float2 slope; float sag; float shade; };
        vertex Cloth drape(const device Thread *c [[buffer(0)]], constant Look &k [[buffer(1)]], uint i [[vertex_id]]) {
            return { float4(c[i].at.x / k.size.x * 2 - 1, 1 - c[i].at.y / k.size.y * 2, 0, 1), c[i].place, c[i].slope, c[i].sag, c[i].shade };
        }
        // Satin: soft light all over, and a sheen that runs along the folds because the threads all lie one way.
        fragment float4 satin(Cloth in [[stage_in]], constant Look &k [[buffer(1)]]) {
            float3 n = normalize(float3(in.slope * 2.4 / (1 + 0.55 * length(in.slope)), 1)), eye = normalize(float3(0, -0.64, 0.77)), sun = normalize(float3(-0.60, 0.46, 0.66)), between = normalize(eye + sun);
            float3 yarn = normalize(float3(0.92, 0.39, 0)); yarn = normalize(yarn - n * dot(n, yarn));
            float lit = dot(n, sun) * 0.62 + 0.38, along = dot(yarn, between), face = saturate(dot(n, between));
            float sheen = pow(saturate(1 - along * along), 11.0) * pow(face, 9.0), glint = pow(face, 90.0) * pow(saturate(1 - along * along), 30.0), graze = pow(1 - saturate(dot(n, eye)), 3.0);
            float3 base = k.base.rgb, deep = base * 0.24, body = base * 1.02 + 0.035, bright = saturate(base * 1.30 + 0.24);
            float3 c = mix(deep, body, smoothstep(0.16, 0.86, lit));
            c = mix(c, bright, saturate(sheen * 0.95 + graze * 0.30)); c += (1 - c) * glint * 0.42;
            c = mix(c, c * 0.55 + k.sun.rgb * 0.50, saturate((in.sag - 3) / 20) * 0.60);       // warm where something presses
            c *= 1 - in.shade;
            c += (fract(sin(dot(in.at.xy, float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 160;       // hides steps between close colours
            // The board's grid is woven in, so it bends with every fold. Lines keep their width in pixels, however steep the cloth is.
            float2 one = max(fwidth(in.place), 0.0001), gap = k.sheet / float2(20, 12), off = abs(fract(in.place / gap + 0.5) - 0.5) * gap / one, wide = k.line.x * 0.55;
            float2 on = 1 - smoothstep(wide - 0.5, wide + 0.7, off); float grid = max(on.x, on.y) * (0.24 + 0.50 * saturate(abs(in.sag) / 9)) * (0.55 + 0.45 * saturate(lit));
            c = mix(c, float3(1), grid);
            float2 rim = min(in.place, k.sheet - in.place) / one; c = mix(c, float3(1), 0.95 * (1 - smoothstep(k.line.x * 2.2 - 0.6, k.line.x * 2.2 + 0.6, min(rim.x, rim.y))));
            return float4(saturate(c), 1);
        }
        """
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(), let lib = try? d.makeLibrary(source: source, options: nil) else { return nil }
        func made(_ v: String, _ f: String) -> MTLRenderPipelineState? {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: f); p.rasterSampleCount = 4
            let c = p.colorAttachments[0]!; c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? d.makeRenderPipelineState(descriptor: p)
        }
        var order: [UInt32] = []; let n = Self.n
        for j in stride(from: Self.m - 2, through: 0, by: -1) { for i in 0..<n - 1 { let a = UInt32(j * n + i), b = a + 1, c = a + UInt32(n), d = c + 1; order += [a, b, d, a, d, c] } }
        guard let a = made("place", "paint"), let b = made("drape", "satin"), let w = d.makeBuffer(bytes: order, length: order.count * 4, options: .storageModeShared) else { return nil }
        device = d; queue = q; pipe = a; silk = b; weave = w
    }

    private func color(_ t: Tone, _ a: Float = 1) -> SIMD4<Float> { SIMD4(t.r, t.g, t.b, a) }
    private func triangle(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ p: SIMD4<Float>, _ q: SIMD4<Float>, _ r: SIMD4<Float>) { corners.append(Corner(at: a, color: p)); corners.append(Corner(at: b, color: q)); corners.append(Corner(at: c, color: r)) }
    /// A filled ellipse that fades from one colour in the middle to another at the rim. The bright middle can sit off centre.
    private func disc(_ o: SIMD2<Float>, _ r: SIMD2<Float>, _ stops: [(Float, SIMD4<Float>)], shift: SIMD2<Float> = SIMD2(0, 0)) {
        let n = 56; func p(_ i: Int, _ k: Float) -> SIMD2<Float> { let a = Float(i) / Float(n) * 2 * .pi; return o + shift * (1 - k) + SIMD2(cos(a), sin(a)) * r * k }
        for (a, b) in zip(stops, stops.dropFirst()) { for i in 0..<n { triangle(p(i, a.0), p(i, b.0), p(i + 1, b.0), a.1, b.1, b.1); triangle(p(i, a.0), p(i + 1, b.0), p(i + 1, a.0), a.1, b.1, a.1) } }
    }

    /// The picture for a box of this size, clear around the sheet. Time moves the folds.
    func image(_ sheet: Sheet, _ things: [Contact], _ size: CGSize, _ base: Tone, scale: CGFloat, time: Double = 0, line: Float = 1) -> CGImage? {
        guard size.width > 4, size.height > 4 else { return nil }
        build(sheet, things, size, base, Float(time)); return render(size, scale, base, line)
    }

    /// The physics on a finer grid, with the loose folds of cloth on top and pleats that pull in towards the deepest point.
    private func drape(_ sheet: Sheet, _ time: Float) -> [Float] {
        let n = Self.n, m = Self.m, f = Self.fine, sag = sheet.sag.map(Float.init), wide = Sheet.columns; var z = [Float](repeating: 0, count: n * m), y = z
        for j in 0..<m { for i in 0..<n {
            let a = i / f, b = j / f, c = min(a + 1, wide - 1), d = min(b + 1, Sheet.rows - 1), u = Float(i % f) / Float(f), v = Float(j % f) / Float(f)
            z[j * n + i] = (sag[b * wide + a] * (1 - u) + sag[b * wide + c] * u) * (1 - v) + (sag[d * wide + a] * (1 - u) + sag[d * wide + c] * u) * v
        } }
        // Two soft passes, so no corner of the coarse grid is left to see.
        for _ in 0..<5 {
            for j in 0..<m { for i in 0..<n { let r = j * n; y[r + i] = (z[r + max(0, i - 2)] + z[r + min(n - 1, i + 2)] + 4 * (z[r + max(0, i - 1)] + z[r + min(n - 1, i + 1)]) + 6 * z[r + i]) / 16 } }
            for j in 0..<m { let a = max(0, j - 2) * n, b = max(0, j - 1) * n, r = j * n, c = min(m - 1, j + 1) * n, d = min(m - 1, j + 2) * n; for i in 0..<n { z[r + i] = (y[a + i] + y[d + i] + 4 * (y[b + i] + y[c + i]) + 6 * y[r + i]) / 16 } }
        }
        let step = Float(Sheet.cell) / Float(f), most = z.max() ?? 0; var center = SIMD2<Float>(0, 0), weight: Float = 0
        if most > 1 { for j in 0..<m { for i in 0..<n { let k = max(0, z[j * n + i] - most * 0.75); center += SIMD2(Float(i), Float(j)) * step * k; weight += k } }; center /= max(weight, 0.001) }
        let o = center
        let pull = most * min(1, max(0, (most - 2) / 5)) * 0.075
        z.withUnsafeMutableBufferPointer { all in nonisolated(unsafe) let z = all; DispatchQueue.concurrentPerform(iterations: m) { j in for i in 0..<n {
            let x = Float(i) * step, y = Float(j) * step
            // Long diagonal folds that bend and wander, with smaller ones between them.
            let bend = 1.7 * sin(0.034 * x - 0.030 * y + 0.16 * time) + 1.1 * sin(0.062 * y + 0.021 * x - 0.11 * time + 2), p = 0.098 * x + 0.088 * y + bend + 0.24 * time
            var fold = 0.80 * sin(p) + 0.20 * sin(2 * p + 0.9) + 0.30 * sin(-0.060 * x + 0.150 * y + 1.4 * bend - 0.19 * time) + 0.13 * sin(0.21 * x + 0.16 * y - 1.6 * bend + 0.31 * time)
            if pull > 0 { let d = SIMD2(x, y) - o, r = (d * d).sum().squareRoot(), a = atan2(d.y, d.x); fold += pull * { $0 * $0 * (3 - 2 * $0) }(min(1, max(0, (r - 6) / 14))) * exp(-r / 36) * (sin(7 * a + 1.3 * sin(2 * a + 0.6)) + 0.5 * sin(11 * a + 2 + 0.9 * sin(3 * a))) }
            // Pinned along the frame, so the board keeps its straight edges.
            let side = min(x, Float(Sheet.width) - x), end = min(y, Float(Sheet.height) - y); func soft(_ d: Float) -> Float { let q = min(1, max(0, d)); return q * q * (3 - 2 * q) }; func ease(_ over: Float) -> Float { soft(side / over) * soft(end / over) }
            z[j * n + i] = z[j * n + i] * ease(3) + fold * ease(11)
        } } }
        return z
    }

    private func build(_ sheet: Sheet, _ things: [Contact], _ size: CGSize, _ base: Tone, _ time: Float) {
        corners.removeAll(keepingCapacity: true); threads.removeAll(keepingCapacity: true); parts = []
        let n = Self.n, m = Self.m, w = Float(Sheet.width), h = Float(Sheet.height), cell = Float(Sheet.cell) / Float(Self.fine), tilt: Float = 0.88, far: Float = 230, up = sin(tilt), back = cos(tilt)
        let s = min(Float(size.width) / (w * 1.13), Float(size.height) / 68), mid = SIMD2(Float(size.width) / 2, Float(size.height) / 2 - 3 * s)
        func at(_ x: Float, _ y: Float, _ sag: Float) -> SIMD2<Float> { let y = y - h / 2, p = far / (far + y * back - sag * up * 0.6); return mid + SIMD2(x - w / 2, sag * back * 1.5 - y * up) * s * p }
        func radius(_ t: Contact) -> Float { t.finger ? 5.5 : 5 + 5 * Float(min(1, pow(max(0, t.pressure) / 1500, 0.4))) }
        let dark = base.dark, z = drape(sheet, time), balls = things.filter { !$0.finger }.map { (at: SIMD2(Float($0.x) * w + 1.5, Float($0.y) * h - 1), r: radius($0)) }
        for j in 0..<m { for i in 0..<n {
            let k = j * n + i, l = max(0, i - 1), r = min(n - 1, i + 1), b = max(0, j - 1), t = min(m - 1, j + 1), spot = SIMD2(Float(i), Float(j)) * cell; var shade: Float = 0
            for o in balls { let d = (spot - o.at) / (o.r * 2.1), q = max(0, 1 - (d * d).sum().squareRoot()); shade = max(shade, 0.78 * q * q * (3 - 2 * q)) }
            threads.append(Thread(at: at(spot.x, spot.y, z[k]), place: spot, slope: SIMD2((z[j * n + r] - z[j * n + l]) / (Float(r - l) * cell), (z[t * n + i] - z[b * n + i]) / (Float(t - b) * cell)), sag: z[k], shade: shade))
        } }
        func plain(_ draw: () -> Void) { let from = corners.count; draw(); parts.append(.plain(from..<corners.count)) }
        // A ball waits until the rows under it are drawn. Its row is the near side of its foot.
        let placed = things.map { t -> (t: Contact, r: Float, row: Int) in let r = radius(t); return (t, r, min(m - 2, max(0, Int((Float(t.y) * h - r) / cell)))) }.sorted { $0.row > $1.row }
        var drawn = 0       // rows, counted from the far edge
        for (t, r, row) in placed {
            let upTo = m - 1 - row; if upTo > drawn { parts.append(.rows(drawn..<upTo)); drawn = upTo }
            let x = Float(t.x) * w, y = Float(t.y) * h, foot = at(x, y, z[min(m - 1, max(0, Int((y / cell).rounded()))) * n + min(n - 1, max(0, Int((x / cell).rounded())))]), r = r * s
            plain {
                if t.finger { disc(foot, SIMD2(r, r * up), [(0.76, color(.white, 0)), (0.84, color(.white, 0.95)), (0.94, color(.white, 0.95)), (1, color(.white, 0))]) }
                else {
                    disc(foot - SIMD2(0, r * 0.8), SIMD2(r, r), [(0, color(.white)), (0.18, color(Tone.sun.mix(.white, 0.7))), (0.55, color(.sun)), (0.88, color(Tone.sun.mix(base, 0.5))), (1, color(Tone.sun.mix(dark, 0.7)))], shift: SIMD2(-r * 0.36, -r * 0.42))
                }
            }
        }
        if drawn < m - 1 { parts.append(.rows(drawn..<m - 1)) }
    }

    private func render(_ size: CGSize, _ scale: CGFloat, _ base: Tone, _ line: Float) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale), row = (w * 4 + 255) / 256 * 256
        if flat?.width != w || flat?.height != h {
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); t.usage = .renderTarget; t.storageMode = .private; flat = device.makeTexture(descriptor: t)
            t.textureType = .type2DMultisample; t.sampleCount = 4; smooth = device.makeTexture(descriptor: t); pixels = device.makeBuffer(length: row * h, options: .storageModeShared)
        }
        let bytes = corners.count * MemoryLayout<Corner>.stride; if store == nil || store!.length < bytes { store = device.makeBuffer(length: max(4096, bytes * 5 / 4), options: .storageModeShared) }
        let span = threads.count * MemoryLayout<Thread>.stride; if (cloth?.length ?? 0) < span { cloth = device.makeBuffer(length: span, options: .storageModeShared) }
        guard let store, let cloth, let flat, let smooth, let pixels, let run = queue.makeCommandBuffer() else { return nil }
        if bytes > 0 { corners.withUnsafeBytes { store.contents().copyMemory(from: $0.baseAddress!, byteCount: bytes) } }; threads.withUnsafeBytes { cloth.contents().copyMemory(from: $0.baseAddress!, byteCount: span) }
        let pass = MTLRenderPassDescriptor(), c = pass.colorAttachments[0]!; c.texture = smooth; c.resolveTexture = flat; c.loadAction = .clear; c.storeAction = .multisampleResolve; c.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let e = run.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var look = Look(size: SIMD2(Float(size.width), Float(size.height)), base: color(base), sun: color(.sun), line: SIMD4(line * Float(scale), 0, 0, 0)); let row6 = (Self.n - 1) * 6
        for p in parts {
            switch p {
            case .plain(let r): e.setRenderPipelineState(pipe); e.setVertexBuffer(store, offset: 0, index: 0); e.setVertexBytes(&look.size, length: 8, index: 1); if !r.isEmpty { e.drawPrimitives(type: .triangle, vertexStart: r.lowerBound, vertexCount: r.count) }
            case .rows(let r): e.setRenderPipelineState(silk); e.setVertexBuffer(cloth, offset: 0, index: 0); e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1); e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
                e.drawIndexedPrimitives(type: .triangle, indexCount: r.count * row6, indexType: .uint32, indexBuffer: weave, indexBufferOffset: r.lowerBound * row6 * 4)
            }
        }
        e.endEncoding()
        guard let copy = run.makeBlitCommandEncoder() else { return nil }
        copy.copy(from: flat, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1), to: pixels, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * h); copy.endEncoding()
        run.commit(); run.waitUntilCompleted()
        guard let data = CGDataProvider(data: Data(bytes: pixels.contents(), count: row * h) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
