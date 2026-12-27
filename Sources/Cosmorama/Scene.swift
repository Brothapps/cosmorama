import AppKit
import MetalKit
import SwiftUI

/// The family's scale: blue is little, red is a lot. 50 MB is blue, 10 GB is red.
enum Heat {
    static let ramp: [SIMD3<Float>] = [[0.22, 0.40, 1], [0.08, 0.72, 0.92], [0.24, 0.80, 0.42], [1, 0.82, 0.14], [1, 0.48, 0.10], [1, 0.17, 0.20]]
    static func level(_ b: Int64) -> Float { min(1, max(0, Float(log10(max(1, Double(b)) / 5e7) / log10(200)))) }
    static func rgb(_ b: Int64) -> SIMD3<Float> { let x = level(b) * 5, k = min(4, Int(x)), t = x - Float(k); return ramp[k] * (1 - t) + ramp[k + 1] * t }
    static func color(_ b: Int64) -> Color { let c = rgb(b); return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }
}

private struct Uni { var size: SIMD2<Float>, hole: SIMD2<Float>, holeR: Float, time: Float, scale: Float, feed: Float }
private struct GPlanet { var pos: SIMD2<Float>, r: Float, seed: Float; var color: SIMD4<Float>; var dim, eat, dir, hover: Float }
private struct GPart { var planet: UInt32, seed: Float, a: Float, b: Float }

let eatTime = 2.6
struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
/// Projects are planets around a black hole. Area = space that could be recovered; what circles each planet is its leftovers.
final class SceneView: MTKView, MTKViewDelegate {
    struct Body { var id: String, name: String, bytes: Int64, seed: Float, goal: SIMD2<Float>, goalR: Float, pos: SIMD2<Float>, r: Float, dim: Float, goalDim: Float, note: String, parts: Int, eat: Double?, back: Bool, was: Int64 = 0, label: CATextLayer, ship: Ship? = nil }
    private(set) var bodies: [Body] = []
    private var queue: MTLCommandQueue!, sky: MTLRenderPipelineState!, planet: MTLRenderPipelineState!, part: MTLRenderPipelineState!, partBuf: MTLBuffer?, partCount = 0
    private let born = CACurrentMediaTime(); private var last = 0.0, feed: Float = 0, hover: String?, laid = CGSize.zero, mealSeen = 0, model: Model, key = "", settled = false
    private(set) var frames = 0
    /// In sight while you work in another app: the hole turns slowly, so fewer pictures look the same and cost a third. Tests never come to the front, so they ask for it with `--calm`.
    private static let asked = CommandLine.arguments.contains("--calm")
    private static var calm: Bool { Model.testing ? asked : !NSApp.isActive || ProcessInfo.processInfo.isLowPowerModeEnabled }
    static var gpu = 0.0        // seconds of graphics work, only counted while testing
    private var holeAt: SIMD2<Float> { [Float(bounds.width) / 2, Float(bounds.height) / 2] }; private var holeR: Float { Float(min(bounds.width, bounds.height)) * 0.072 }

    init(_ m: Model) {
        model = m; super.init(frame: .zero, device: MTLCreateSystemDefaultDevice()); delegate = self; wantsLayer = true
        colorPixelFormat = .bgra8Unorm; clearColor = MTLClearColor(red: 0.02, green: 0.02, blue: 0.05, alpha: 1); preferredFramesPerSecond = 60; mealSeen = m.meal.id
        guard let d = device, let lib = try? d.makeLibrary(source: shaders, options: nil) else { return }; queue = d.makeCommandQueue()
        func pipe(_ v: String, _ f: String, _ add: Bool) -> MTLRenderPipelineState { let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: f); let c = p.colorAttachments[0]!; c.pixelFormat = colorPixelFormat; c.isBlendingEnabled = v != "skyV"; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = add ? .one : .oneMinusSourceAlpha; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha; return try! d.makeRenderPipelineState(descriptor: p) }
        sky = pipe("skyV", "skyF", false); planet = pipe("planetV", "planetF", false); part = pipe("partV", "partF", true)
    }
    required init(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self)) }
    private func hit(_ e: NSEvent) -> String? { let p = convert(e.locationInWindow, from: nil), q = SIMD2(Float(p.x), Float(isFlipped ? p.y : bounds.height - p.y)); return bodies.filter { simd_distance($0.pos, q) < max(16, $0.r * 1.25) }.min { simd_distance($0.pos, q) < simd_distance($1.pos, q) }?.id }
    override func mouseMoved(with e: NSEvent) { let h = hit(e); if h != hover { hover = h; (h == nil ? NSCursor.arrow : .pointingHand).set(); labels() } }
    override func mouseExited(with e: NSEvent) { hover = nil; labels() }
    override func mouseDown(with e: NSEvent) { let h = hit(e); MainActor.assumeIsolated { withAnimation(.easeOut(duration: 0.2)) { model.selected = model.selected == h ? nil : h } } }
    func swallow(_ ids: [String]) { for i in bodies.indices where ids.contains(bodies[i].id) { bodies[i].eat = CACurrentMediaTime(); bodies[i].back = false; bodies[i].was = bodies[i].bytes } }
    /// For the self-test: where a planet is, in this view
    func place(_ id: String) -> CGPoint? { bodies.first { $0.id == id }.map { CGPoint(x: CGFloat($0.goal.x), y: CGFloat($0.goal.y)) } }

    // ── From the model to the sky ──
    @MainActor func sync() {
        let shown = model.shown.prefix(60), now = CACurrentMediaTime(), meal = model.meal, fresh = meal.id != mealSeen; mealSeen = meal.id
        let k = shown.map { "\($0.path)\(model.bytes($0))\(model.hold($0))" }.joined() + "\(bounds.size)\(model.selected ?? "")\(model.agents.map(\.pid))"; if k == key && !fresh { return }; key = k
        let gone = Dictionary(model.held.map { ($0.project, $0.item.bytes) }, uniquingKeysWith: +); var next: [Body] = []
        for p in shown { let b = model.bytes(p), g = model.hold(p); var dim: Float = 1; switch g { case .no: dim = 0.12; case .ask: dim = 0.3; case .ready: dim = model.ready(p).isEmpty ? 0.35 : 1 }; let note = b >= 1_000_000 ? size(b) : L("net")
            if var o = bodies.first(where: { $0.id == p.path }) { if fresh && meal.projects.contains(p.path) { o.eat = now; o.back = meal.back; o.was = meal.back ? b : o.bytes; if meal.back { o.parts = Self.parts(b) } } else if o.eat == nil { o.parts = Self.parts(b) }; o.bytes = b; o.goalDim = dim; o.note = note; next.append(o) }
            else { let l = CATextLayer(); l.contentsScale = 2; l.alignmentMode = .center; l.shadowOpacity = 1; l.shadowRadius = 3; l.shadowOffset = .zero; layer?.addSublayer(l)
                next.append(Body(id: p.path, name: p.name, bytes: b, seed: Float(abs(p.name.utf8.reduce(5381) { ($0 &* 33) &+ Int($1) }) % 997) / 997, goal: holeAt, goalR: 1, pos: holeAt, r: 0, dim: 0, goalDim: dim, note: note, parts: Self.parts(b), eat: nil, back: false, label: l)) } }
        // A project left with nothing stays until its last leftovers have been swallowed
        for var o in bodies where !next.contains(where: { $0.id == o.id }) { if fresh && meal.projects.contains(o.id) && !meal.back { o.eat = now; o.back = false; o.was = o.bytes }; if o.eat != nil { o.bytes = 0; o.note = L("net"); o.goalDim = 0.35; next.append(o) } else { o.label.removeFromSuperlayer(); o.ship?.removeFromSuperlayer() } }
        _ = gone; bodies = next; pack(); refill(); labels(); settled = false
    }
    private static func parts(_ b: Int64) -> Int { b < 1_000_000 ? 0 : min(2600, 40 + Int(Double(b) / 5e6)) }
    /// Largest first, each as close to the hole as it fits, with room for its name.
    private func pack() {
        let w = Float(bounds.width), h = Float(bounds.height); laid = bounds.size; guard w > 80, h > 80, !bodies.isEmpty else { return }
        let order = bodies.indices.sorted { (bodies[$0].bytes, bodies[$0].id) > (bodies[$1].bytes, bodies[$1].id) }, top = sqrt(Float(max(1, bodies[order[0]].bytes))); var full = min(w, h) * 0.15
        while true {
            var put: [(p: SIMD2<Float>, r: Float, lab: Float)] = [], ok = true
            for i in order { let r = max(5, full * sqrt(Float(bodies[i].bytes)) / top), named = r > 11 || order.count < 16, lab = named ? max(r * 1.5, min(62, Float(bodies[i].name.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E7F ? 2 : 1) }) * 3.7 + 6)) : r * 1.6, tail: Float = named ? 34 : 4; var done = false
                var a = bodies[i].seed * 6.283, d = holeR * 2.9 + r
                for _ in 0..<2600 { a += 0.37; d += 0.28; let c = SIMD2(w / 2 + cos(a) * d * min(1.45, w / h), h / 2 + sin(a) * d * min(1.45, h / w * 1.1)); let up = r * 1.7, down = r * 1.25 + tail
                    if c.x - lab < 10 || c.x + lab > w - 10 || c.y - up < 12 || c.y + down > h - 36 || simd_distance(c, holeAt) < holeR * 3.1 + r * 1.3 { continue }
                    if put.contains(where: { q in let qt: Float = q.lab > q.r * 1.61 || q.r > 11 ? 34 : 4; return abs(q.p.x - c.x) < q.lab + lab + 4 && c.y - up < q.p.y + q.r * 1.25 + qt && q.p.y - q.r * 1.7 < c.y + down }) { continue }
                    put.append((c, r, lab)); done = true; break }
                if !done { ok = false; break } }
            if ok || full < 9 { for (k, q) in put.enumerated() { bodies[order[k]].goal = q.p; bodies[order[k]].goalR = q.r }; return }; full *= 0.93
        }
    }
    private func refill() {
        var a: [GPart] = []; for (k, b) in bodies.enumerated() { var g = Dice(s: UInt64(b.seed * 1e6) + 1); for _ in 0..<b.parts { a.append(GPart(planet: UInt32(k), seed: .random(in: 0..<1, using: &g), a: .random(in: 0..<6.2832, using: &g), b: .random(in: 0..<1, using: &g))) } }
        partCount = a.count; partBuf = a.isEmpty ? nil : device?.makeBuffer(bytes: a, length: a.count * MemoryLayout<GPart>.stride)
    }
    private func labels() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let crew = MainActor.assumeIsolated { model.agents }, eyesOnly = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for i in bodies.indices { let there = !eyesOnly && Agents.at(bodies[i].id, crew) != nil; if there, bodies[i].ship == nil { let s = Ship(); layer?.addSublayer(s); bodies[i].ship = s } else if !there, let s = bodies[i].ship { s.removeFromSuperlayer(); bodies[i].ship = nil }
            if let s = bodies[i].ship { let q = CGFloat(max(bodies[i].r, 8)) * 1.45 + 5, y = isFlipped || layer?.isGeometryFlipped == true ? CGFloat(bodies[i].pos.y) : bounds.height - CGFloat(bodies[i].pos.y); s.fly(CGRect(x: CGFloat(bodies[i].pos.x) - q, y: y - q * 0.55, width: q * 2, height: q * 1.1)) } }
        for b in bodies { let on = b.goalR > 11 || bodies.count < 16 || hover == b.id, sel = MainActor.assumeIsolated { model.selected == b.id }
            let s = NSMutableAttributedString(string: b.name + "\n", attributes: [.font: NSFont.systemFont(ofSize: b.goalR > 40 ? 14 : 12, weight: .semibold), .foregroundColor: NSColor.white.withAlphaComponent(sel || hover == b.id ? 1 : 0.88)])
            s.append(NSAttributedString(string: b.note, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: b.goalR > 40 ? 13 : 11, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.62)])); b.label.string = s; b.label.opacity = on ? 1 : 0; b.label.zPosition = hover == b.id ? 2 : 1; b.label.shadowColor = .black; b.label.truncationMode = .end
            let y = CGFloat(b.pos.y + max(b.r, b.goalR) * 1.25 + 4), W: CGFloat = 150; b.label.frame = CGRect(x: CGFloat(b.pos.x) - W / 2, y: isFlipped || layer?.isGeometryFlipped == true ? y : bounds.height - y - 36, width: W, height: 36) }
        CATransaction.commit()
    }

    func mtkView(_ v: MTKView, drawableSizeWillChange s: CGSize) {}
    func draw(in v: MTKView) {
        MainActor.assumeIsolated { sync() }; guard bounds.width > 80, queue != nil, let pass = currentRenderPassDescriptor, let dr = currentDrawable, let cb = queue.makeCommandBuffer(), let e = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime(), dt = Float(min(0.05, max(0.001, now - last))); last = now; frames += 1; let k = 1 - exp(-dt * 5); var eating = false, moved = false, ended = false
        for i in bodies.indices { let slow: Float = bodies[i].eat != nil && !bodies[i].back ? 0.35 : 1; let old = bodies[i].pos; bodies[i].pos += (bodies[i].goal - old) * k; bodies[i].r += (bodies[i].goalR - bodies[i].r) * k * slow; bodies[i].dim += (bodies[i].goalDim - bodies[i].dim) * k; if simd_distance(old, bodies[i].goal) > 0.3 { moved = true }
            if let t = bodies[i].eat { if now - t > eatTime { bodies[i].eat = nil; ended = true } else { eating = true } } }
        if ended { key = "" }; if moved || !settled { labels(); settled = !moved }
        feed += ((eating ? 1 : 0) - feed) * (1 - exp(-dt * 3)); let want = eating || moved ? 120 : Self.calm ? 20 : 60; if preferredFramesPerSecond != want { preferredFramesPerSecond = want }
        var u = Uni(size: [Float(bounds.width), Float(bounds.height)], hole: holeAt, holeR: holeR, time: Float(now - born), scale: Float(drawableSize.width / bounds.width), feed: feed)
        let sel = MainActor.assumeIsolated { model.selected }
        var g = bodies.map { b -> GPlanet in let live = b.eat != nil ? b.was : b.bytes, c = Heat.rgb(live); return GPlanet(pos: b.pos, r: b.r, seed: b.seed, color: [c.x, c.y, c.z, live < 1_000_000 ? 1 : 0], dim: b.dim, eat: b.eat.map { Float(now - $0) } ?? -1, dir: b.back ? -1 : 1, hover: hover == b.id || sel == b.id ? 1 : 0) }
        e.setVertexBytes(&u, length: MemoryLayout<Uni>.stride, index: 0); e.setFragmentBytes(&u, length: MemoryLayout<Uni>.stride, index: 0)
        e.setRenderPipelineState(sky); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if !g.isEmpty { let pb = device!.makeBuffer(bytes: &g, length: g.count * MemoryLayout<GPlanet>.stride); e.setVertexBuffer(pb, offset: 0, index: 1)
            func dust(_ front: Float) { guard let b = partBuf, partCount > 0 else { return }; var f = front; e.setRenderPipelineState(part); e.setVertexBuffer(b, offset: 0, index: 2); e.setVertexBytes(&f, length: 4, index: 3); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: partCount) }
            dust(0); e.setRenderPipelineState(planet); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: g.count); dust(1) }
        e.endEncoding(); cb.present(dr); if Model.testing { cb.addCompletedHandler { c in let t = c.gpuEndTime - c.gpuStartTime; DispatchQueue.main.async { SceneView.gpu += t } } }; cb.commit()
    }
}
struct SceneBox: NSViewRepresentable { let view: SceneView; func makeNSView(context: Context) -> SceneView { view }; func updateNSView(_ v: SceneView, context: Context) {} }

/// An agent at work: a small light circling its project.
final class Ship: CALayer {
    private var at = CGRect.null
    override init() { super.init(); bounds = CGRect(x: 0, y: 0, width: 7, height: 7); cornerRadius = 3.5; backgroundColor = CGColor(red: 0.62, green: 1, blue: 0.76, alpha: 1); shadowColor = CGColor(red: 0.2, green: 1, blue: 0.5, alpha: 1); shadowOpacity = 1; shadowRadius = 6; shadowOffset = .zero; zPosition = 3 }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }
    func fly(_ r: CGRect) { guard abs(r.midX - at.midX) + abs(r.midY - at.midY) + abs(r.width - at.width) > 0.5 || at.isNull else { return }; at = r; let a = CAKeyframeAnimation(keyPath: "position"); a.path = CGPath(ellipseIn: r, transform: nil); a.duration = 3.6; a.repeatCount = .infinity; a.calculationMode = .paced; a.isRemovedOnCompletion = false; add(a, forKey: "orbit") }
}

private let shaders = """
#include <metal_stdlib>
using namespace metal;
struct Uni { float2 size, hole; float holeR, time, scale, feed; };
struct Planet { float2 pos; float r, seed; float4 color; float dim, eat, dir, hover; };
struct Part { uint planet; float seed, a, b; };
static float h21(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float noise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); return mix(mix(h21(i), h21(i + float2(1, 0)), f.x), mix(h21(i + float2(0, 1)), h21(i + 1), f.x), f.y); }
static float fbm(float2 p) { float s = 0, a = 0.5; for (int i = 0; i < 4; i++) { s += a * noise(p); p = float2(p.x * 1.6 + p.y * 1.2, p.y * 1.6 - p.x * 1.2) + 7.1; a *= 0.5; } return s; }
static float2 ndc(float2 p, constant Uni &u) { return float2(p.x / u.size.x * 2 - 1, 1 - p.y / u.size.y * 2); }

struct SkyO { float4 pos [[position]]; };
vertex SkyO skyV(uint i [[vertex_id]]) { float2 p = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1); return { float4(p, 0, 1) }; }
static float3 stars(float2 p, float cell, float dens, float t) { float2 c = floor(p / cell), f = fract(p / cell) - 0.5; float h = h21(c + cell); if (h > dens) return 0; float2 o = (float2(h21(c + 3.1), h21(c + 8.7)) - 0.5) * 0.7; float d = length(f - o) * cell, m = h21(c + 5.5); float tw = 0.75 + 0.25 * sin(t * (0.6 + m * 1.7) + m * 40); return mix(float3(0.7, 0.8, 1), float3(1, 0.88, 0.72), m) * exp(-d * d * 1.7) * (0.25 + 0.75 * m) * tw; }
// Glowing gas: d = distance in hole radii, a = angle
static float3 gas(float d, float a, float t, float feed) { float band = smoothstep(1.5, 2.0, d) * smoothstep(5.0, 2.4, d), w = t * 1.5 / pow(max(d, 1.0), 1.4); float n = fbm(float2(d * 5.0, 0) + float2(cos(a - w), sin(a - w)) * 2.6); float s = 0.35 + 1.25 * n * n * 1.8; float3 c = mix(float3(1.0, 0.36, 0.10), float3(1.0, 0.86, 0.62), smoothstep(3.6, 1.6, d)); c = mix(c, float3(0.75, 0.85, 1), feed * 0.45 * smoothstep(3.0, 1.6, d)); return c * band * s * (1 + feed * 1.6); }
fragment float4 skyF(SkyO in [[stage_in]], constant Uni &u [[buffer(0)]]) {
    float2 p = in.pos.xy / u.scale, q = p - u.hole; float R = u.holeR, r = length(q), x = r / R;
    float2 bent = u.hole + q * (1 - min(2.2 / max(x * x, 0.4), 3.0));                    // light bends around the hole
    float2 n = bent / u.size.y; float a = fbm(n * 2.3 + 3), b = fbm(n * 3.1 + a * 1.3 + 11);
    float3 c = float3(0.012, 0.014, 0.036) + float3(0.10, 0.07, 0.26) * pow(a, 2.2) * 1.1 + float3(0.02, 0.15, 0.22) * pow(b, 3.0) * 1.3 + float3(0.24, 0.05, 0.13) * pow(a * b, 2.0) * 2.0;
    c += stars(bent, 23, 0.20, u.time) * 0.8 + stars(bent + 71, 61, 0.35, u.time) * 1.2;
    c *= smoothstep(0.96, 1.15, x);
    float tilt = 0.27, ang = -0.16; float2 k = float2(q.x * cos(ang) - q.y * sin(ang), q.x * sin(ang) + q.y * cos(ang)) / R; float2 disk = float2(k.x, k.y / tilt); float d = length(disk), th = atan2(disk.y, disk.x);
    float dop = 1 - 0.55 * k.x / max(1.0, length(k));                                    // the side coming towards us is brighter
    float arc = length(k * float2(1, 1.03)); float3 halo = gas(1.5 + (arc - 1.08) * 3.2, atan2(k.y, k.x) , u.time, u.feed) * smoothstep(1.02, 1.12, arc) * smoothstep(2.0, 1.2, arc);
    c += halo * dop * mix(0.85, 0.4, smoothstep(-0.35, 0.35, k.y));                                            // the far side of the disk, seen over the top
    float ring = exp(-pow((x - 1.06) * 26, 2.0)); c += float3(1, 0.9, 0.75) * ring * 1.1 * dop;
    float3 g = gas(d, th, u.time, u.feed) * dop; float fr = smoothstep(-0.12, 0.12, k.y); c += g * mix(0.8 * smoothstep(1.0, 1.06, x), 1.15, fr);
    c += float3(1, 0.45, 0.18) * exp(-max(0.0, x - 1) * 0.85) * (0.11 + 0.20 * u.feed) * smoothstep(0.98, 1.1, x);
    float2 v = p / u.size - 0.5; c *= 1 - dot(v, v) * 0.7; c = 1 - exp(-c * 1.35); return float4(c + (h21(p) - 0.5) / 255, 1);
}
struct PO { float4 pos [[position]]; float2 q; float2 toHole; float4 color; float r, seed, dim, hover, clean, eat; };
vertex PO planetV(uint v [[vertex_id]], uint i [[instance_id]], constant Uni &u [[buffer(0)]], const device Planet *ps [[buffer(1)]]) {
    Planet p = ps[i]; float2 c = float2(v & 1 ? 1 : -1, v & 2 ? 1 : -1) * 2.1; PO o; o.pos = float4(ndc(p.pos + c * p.r, u), 0, 1); o.q = c; o.toHole = u.hole - p.pos; o.color = p.color; o.r = p.r; o.seed = p.seed; o.dim = p.dim; o.hover = p.hover; o.clean = p.color.w; o.eat = p.eat; return o; }
fragment float4 planetF(PO in [[stage_in]], constant Uni &u [[buffer(0)]]) {
    float l = length(in.q), aa = 1.2 / (in.r * u.scale) ; float3 base = mix(in.color.rgb, float3(0.28, 0.62, 0.95), in.clean); float grey = dot(base, float3(0.3, 0.5, 0.2)); base = mix(float3(grey) * float3(0.55, 0.62, 0.8), base, smoothstep(0.0, 0.6, in.dim));
    float glow = exp(-max(0.0, l - 1) * 4.2) * (0.16 + 0.34 * in.dim + 0.35 * in.hover) * smoothstep(2.1, 1.5, l); float3 outc = base * glow; float al = 0;
    float ring = in.hover * smoothstep(aa * 2.2, aa * 0.6, abs(l - 1.16) ); outc += float3(1) * ring * 0.85;
    if (l < 1 + aa) {
        float z = sqrt(max(0.0, 1 - l * l)); float3 n = float3(in.q, z); float2 t = normalize(in.toHole); float3 L = normalize(float3(t * 0.85, 0.62));
        float tilt = in.seed * 1.2 - 0.6; float3 m = float3(n.x * cos(tilt) - n.y * sin(tilt), n.x * sin(tilt) + n.y * cos(tilt), n.z); float lon = atan2(m.x, m.z) + u.time * (0.05 + 0.06 * in.seed), lat = m.y;
        float2 s = float2(cos(lon), sin(lon)) * sqrt(max(0.0, 1 - lat * lat)); float gasy = step(0.45, in.seed); float w = fbm(float2(s.x * 1.4 + in.seed * 30, lat * 7.0 + s.y * 0.9) ), k = fbm(s * 2.4 + float2(lat * 3.1, in.seed * 50));
        float tex = mix(smoothstep(0.35, 0.62, k), 0.5 + 0.5 * sin(lat * 13 + w * 5.0), gasy); float3 col = mix(base * 0.42, mix(base, float3(1), 0.22), tex);
        float dif = max(0.0, dot(n, L)), lit = 0.10 + 1.05 * smoothstep(-0.15, 1.0, dif + 0.08); col *= lit * mix(0.55, 1.0, in.dim); col += pow(max(0.0, dot(reflect(-L, n), float3(0, 0, 1))), 22.0) * 0.22; col += base * pow(1 - z, 2.6) * (0.35 + 0.65 * dif) * 0.9;
        float cov = smoothstep(1 + aa, 1 - aa, l); outc = mix(outc, col, cov); al = cov;
    }
    return float4(outc, max(al, 0.0));
}
struct DO { float4 pos [[position]]; float2 q; float3 color; };
static float2 orbit(Planet p, Part d, float t, thread float &z) { float rr = p.r * (1.28 + 0.62 * d.b * d.b + 0.05 * sin(d.seed * 90)) + 1.5, a = d.a + t * (0.55 + 0.5 * d.seed) / pow(rr / p.r, 1.5) * 0.7, k = 0.20 + 0.16 * p.seed, w = (p.seed - 0.5) * 1.3; z = sin(a); float2 o = float2(cos(a) * rr, sin(a) * rr * k); return p.pos + float2(o.x * cos(w) - o.y * sin(w), o.x * sin(w) + o.y * cos(w)); }
static float2 fall(float2 from, float2 hole, float s, float seed) { float2 q = from - hole; float d = length(q), a = atan2(q.y, q.x), e = s * s * (1.6 - 0.6 * s); return hole + float2(cos(a + e * (2.4 + seed * 1.6)), sin(a + e * (2.4 + seed * 1.6)) * mix(1.0, 0.55, e)) * d * (1 - e); }
vertex DO partV(uint v [[vertex_id]], uint i [[instance_id]], constant Uni &u [[buffer(0)]], const device Planet *ps [[buffer(1)]], const device Part *ds [[buffer(2)]], constant float &front [[buffer(3)]]) {
    Part d = ds[i]; Planet p = ps[d.planet]; DO o; o.pos = float4(2, 2, 0, 1); o.q = 0; o.color = 0; float z; float2 at = orbit(p, d, u.time, z), dir = float2(1, 0); float len = 1, w = 0.75 + 0.75 * d.seed, s = 0;
    if (p.eat >= 0) { float t = p.dir > 0 ? p.eat : \(eatTime) - p.eat; s = clamp((t - d.seed * 1.1) / 1.45, 0.0, 1.0); if (s >= 0.985) return o; }
    if (s > 0) { if (front < 0.5) return o; float2 a = fall(at, u.hole, s, d.seed), b = fall(at, u.hole, max(0.0, s - 0.022), d.seed); float2 g = a - b; float gl = length(g); dir = gl > 0.01 ? g / gl : dir; len = 1 + min(gl, 34.0) / w * 0.5; at = (a + b) * 0.5; w *= 1.15 - 0.5 * s; }
    else if ((z > 0) != (front > 0.5)) return o;
    float2 c = float2(v & 1 ? 1 : -1, v & 2 ? 1 : -1); float2 e = dir * c.x * (w * 1.9 * len) + float2(-dir.y, dir.x) * c.y * w * 1.9; o.pos = float4(ndc(at + e, u), 0, 1); o.q = c;
    float3 col = mix(p.color.rgb, float3(1, 0.92, 0.8), 0.25 + 0.35 * d.seed); col = mix(float3(0.5, 0.55, 0.66) * 0.6, col, smoothstep(0.0, 0.6, p.dim)); o.color = mix(col * (0.40 + 0.35 * z * z + 0.25 * d.b), mix(p.color.rgb, float3(1, 0.62, 0.30), s) * 0.62, smoothstep(0.0, 0.25, s)); o.color *= smoothstep(u.holeR * 0.98, u.holeR * 1.5, length(at - u.hole)) * mix(1.0, 0.5, s); return o; }
fragment float4 partF(DO in [[stage_in]]) { float a = exp(-dot(in.q, in.q) * 3.2); a *= smoothstep(1.0, 0.7, max(abs(in.q.x), abs(in.q.y))); return float4(in.color * a, 0); }
"""
extension SceneView {
    /// Self-test only: plays the swallowing for some planets without touching any file
    func preview(_ ids: [String]) { swallow(ids) }
}
