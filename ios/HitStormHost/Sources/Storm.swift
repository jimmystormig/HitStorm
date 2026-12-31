import MetalKit
import SwiftUI

/// Fills the TV with light that streams out from the ring and moves with the music.
struct Storm: UIViewRepresentable {
    let motion: MusicMotion
    let hue: Double
    /// Where the light comes from, from the top left corner, and the radius there. In parts of the height.
    let center: CGPoint
    let radius: Double
    let levels: () -> [Float]?

    func makeCoordinator() -> Renderer { Renderer(self) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.device)
        view.delegate = context.coordinator
        view.preferredFramesPerSecond = 60
        // Soft light doesn't need every pixel of the TV, and the iPhone stays cooler.
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 1280, height: 720)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.storm = self
    }

    @MainActor final class Renderer: NSObject, @preconcurrency MTKViewDelegate {
        fileprivate var storm: Storm
        let device = MTLCreateSystemDefaultDevice()
        private let queue: MTLCommandQueue?
        private var pipeline: MTLRenderPipelineState?
        private var hue: Double
        private var source: SIMD3<Double>
        private var shownSince: Double?

        init(_ storm: Storm) {
            self.storm = storm
            hue = storm.hue
            source = storm.source
            queue = device?.makeCommandQueue()
            super.init()
            Task { [weak self, device] in
                // Compiled here instead of by Xcode, which then doesn't need its separate Metal toolchain.
                do {
                    guard let library = try await device?.makeLibrary(source: Storm.shader, options: nil) else { return }
                    let descriptor = MTLRenderPipelineDescriptor()
                    descriptor.vertexFunction = library.makeFunction(name: "corner")
                    descriptor.fragmentFunction = library.makeFunction(name: "storm")
                    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                    self?.pipeline = try await device?.makeRenderPipelineState(descriptor: descriptor)
                } catch {
                    print("[storm] \(error)") // The plain background is still there.
                }
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let motion = storm.motion
            motion.update(at: .now, levels: storm.levels())
            guard let pipeline, view.bounds.height > 0, let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable, let buffer = queue?.makeCommandBuffer(),
                  let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            let since = shownSince ?? motion.time
            shownSince = since
            // The shortest way around the colour wheel to the next turn's colour.
            hue += (storm.hue - hue - (storm.hue - hue).rounded()) * 0.03
            source += (storm.source - source) * 0.05

            // The order must match `Input` in the shader.
            var input: [Float] = [
                Float(view.bounds.width / view.bounds.height), Float(source.x), Float(source.y), Float(source.z),
                Float(motion.time), Float(motion.distance), Float(hue), Float(motion.bass),
                Float(motion.pulse), Float(motion.energy), Float(min(motion.time - since, 1)), 0,
            ]
            input += (0..<MusicMotion.maxBeats).map { Float($0 < motion.beatAges.count ? motion.beatAges[$0] : 9) }
            var bands = (0..<Storm.bandCount).map { Float(motion.smooth(at: Double($0) / Double(Storm.bandCount - 1))) }
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&input, length: input.count * MemoryLayout<Float>.stride, index: 0)
            encoder.setFragmentBytes(&bands, length: bands.count * MemoryLayout<Float>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }
    }

    private static let bandCount = 48

    private var source: SIMD3<Double> { [center.x, center.y, radius] }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Input {
        float aspect, x, y, radius;
        float time, distance, hue, bass;
        float pulse, energy, shown, unused;
        float beats[4];
    };
    struct Corner { float4 position [[position]]; float2 uv; };

    vertex Corner corner(uint id [[vertex_id]]) {
        float2 uv = float2((id << 1) & 2, id & 2);
        return { float4(uv * float2(2, -2) + float2(-1, 1), 0, 1), uv };
    }

    float3 colour(float hue, float saturation) {
        float3 c = saturate(abs(fract(hue + float3(0, 2, 1) / 3) * 6 - 3) - 1);
        return mix(float3(1), c, saturation);
    }

    float random(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    fragment float4 storm(Corner in [[stage_in]], constant Input &m [[buffer(0)]], constant float *bands [[buffer(1)]]) {
        float2 p = in.uv * float2(m.aspect, 1) - float2(m.x, m.y);
        float r = max(length(p), 0.001);
        float2 direction = p / r;

        // Every beat sends a wave outwards that bends the picture as it passes.
        float wave = 0;
        for (int i = 0; i < 4; i++) {
            float age = m.beats[i];
            float gap = (r - m.radius - age * 0.95) / (0.035 + 0.07 * age);
            float strength = exp(-gap * gap - age * 2.1);
            wave += strength;
            p -= direction * strength * gap * 0.03;
        }
        r = max(length(p), 0.001);
        float outside = max(r - m.radius, 0.0);

        // The bass at the bottom and the treble at the top, on both sides, like the ring.
        float angle = atan2(p.x, p.y);
        float position = abs(angle) / M_PI_F * 47;
        int band = min(int(position), 46);
        float level = mix(bands[band], bands[band + 1], smoothstep(0.0, 1.0, position - band));

        // Clouds of light in a tunnel that we fly through.
        float depth = log(r + 0.08);
        float turn = angle + depth * 0.5 + m.time * 0.03;
        float3 q = float3(cos(turn) * 1.6, sin(turn) * 1.6, depth * 1.9 - m.distance * 1.5);
        for (int i = 1; i < 5; i++) {
            q += sin(q.yzx * (1.1 + 0.35 * i) + float3(0, 1.7, 3.1) * i + m.time * 0.11) * (0.95 / i);
        }
        float cloud = 0.5 + 0.5 * sin(q.x + q.y * 0.8);
        float strand = pow(1 - abs(sin(q.z * 1.3 + q.x)), 5.0);
        float3 light = colour(m.hue + 0.09 * sin(q.y), 0.80) * cloud * cloud * (0.20 + 0.20 * m.energy + 0.16 * m.bass);
        light += colour(m.hue + 0.14 + 0.06 * sin(q.x), 0.62) * strand * (0.07 + 0.34 * level + 0.10 * m.energy);

        // Each part of the ring shines all the way to the edges when its tones are heard.
        float streaks = 0.65 + 0.35 * sin(angle * 46 + 2.0 * sin(depth * 3 - m.distance * 4));
        light += colour(m.hue + 0.22 * abs(angle) / M_PI_F, 0.70) * level * streaks * exp(-outside * (3.4 - 1.6 * level)) * 0.62;

        // Sparks that fly past, faster near the edges.
        for (int layer = 0; layer < 3; layer++) {
            float sectors = 46 + layer * 34;
            float across = (angle / (2 * M_PI_F) + 0.5) * sectors;
            float id = floor(across);
            float seed = random(float2(id + 1, layer * 7 + 3));
            float travel = seed * 17 + m.distance * (0.45 + 0.5 * random(float2(id + 9, layer + 1)));
            float away = fract(travel);
            // A new place in the sector each time.
            float side = 0.2 + 0.6 * random(float2(id + 3, floor(travel) + layer * 13));
            float at = m.radius * exp(away * 2.3);
            float sideways = (fract(across) - side) / sectors * 2 * M_PI_F * r;
            float along = (r - at) / (0.010 + 0.05 * away * (0.4 + m.energy + m.pulse));
            float size = 0.0012 + 0.0024 * away;
            float spark = exp(-sideways * sideways / (size * size) - along * along);
            light += colour(m.hue + 0.10 * seed, 0.25) * spark * smoothstep(0.0, 0.15, away) * (0.35 + 0.65 * m.energy);
        }

        light += colour(m.hue + 0.06, 0.45) * wave * (0.16 + 0.22 * m.energy);
        light *= 0.90 + 0.18 * m.pulse * m.energy;

        // Darker behind the timeline, and in the corners with text.
        light *= 1 - 0.74 * smoothstep(0.60, 0.78, in.uv.y);
        light *= 1 - 0.40 * smoothstep(0.35, 0.95, abs(in.uv.x - 0.5) * 2);
        // Bright light gets softer instead of turning flat.
        light = 1 - exp(-light * 1.25);
        light += float3(0.03, 0.02, 0.08) * (1 - light);
        return float4(light * m.shown, m.shown);
    }
    """
}
