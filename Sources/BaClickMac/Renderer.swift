import AppKit
import Metal
import MetalKit
import MetalPerformanceShaders
import QuartzCore
import simd

/// Vertex payloads are built from float4 lanes only, so the Swift layout is
/// guaranteed to match the MSL struct byte-for-byte (no packed/alignment doubt).
struct TexturedVertex {
    var a: SIMD4<Float> // position.xy
    var b: SIMD4<Float> // uv.xy
    var c: SIMD4<Float> // color.rgb + particleAlpha
    var d: SIMD4<Float> // coverageFactor

    init(position: SIMD2<Float>, uv: SIMD2<Float>, color: SIMD3<Float>, particleAlpha: Float, coverageFactor: Float) {
        self.a = SIMD4(position.x, position.y, 0, 0)
        self.b = SIMD4(uv.x, uv.y, 0, 0)
        self.c = SIMD4(color.x, color.y, color.z, particleAlpha)
        self.d = SIMD4(coverageFactor, 0, 0, 0)
    }
}

/// Builds a continuous trail ribbon. Adjacent segments share a mitered
/// joint so the strip does not split at corners; extra hue-gradient slices
/// reuse that joint instead of opening a new gap.
enum TrailRibbonGeometry {
    /// Floor in view points. A quad thinner than ~1pt is rasterized as
    /// disconnected pixels, which is the dying-tail "dotted line".
    static let minHalfWidth: Float = 1.0

    static func sideNormal(_ tangent: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(-tangent.y, tangent.x)
    }

    static func segmentTangent(from: SIMD2<Float>, to: SIMD2<Float>) -> SIMD2<Float>? {
        let delta = to - from
        let length = simd_length(delta)
        guard length > 0.0001 else { return nil }
        return delta / length
    }

    /// Offset direction that keeps ribbon width at a vertex. Incoming and
    /// outgoing tangents must be unit length. Sharp turns clamp the miter
    /// so the joint cannot invert into a hole.
    static let miterLimit: Float = 2

    static func miterOffset(incoming: SIMD2<Float>, outgoing: SIMD2<Float>) -> SIMD2<Float> {
        let n0 = sideNormal(incoming)
        let n1 = sideNormal(outgoing)
        var merged = n0 + n1
        let length = simd_length(merged)
        if length < 0.0001 {
            return n0
        }
        merged /= length
        let keep = simd_dot(merged, n0)
        if abs(keep) < 1 / miterLimit {
            return n0
        }
        let miter = merged / keep
        let miterLength = simd_length(miter)
        if miterLength > miterLimit {
            return miter * (miterLimit / miterLength)
        }
        return miter
    }

    /// Width in view points after age taper. Never collapse below
    /// `minHalfWidth` while the point is still alive; expiry is alpha, not
    /// a sub-pixel needle.
    static func scaledHalfWidth(ageFade: Float, halfWidth: Float) -> Float {
        guard ageFade > 0 else { return 0 }
        return max(halfWidth * ageFade, minHalfWidth)
    }

    /// Extra slices along a long segment so a fading needle quad still
    /// rasterizes as a ribbon instead of two endpoint dots.
    static func sliceCount(length: Float, hueSteps: Int, halfWidth: Float) -> Int {
        let spacing = max(halfWidth * 4, 8)
        let lengthSteps = max(1, Int(ceil(Double(length / max(spacing, 0.0001)))))
        return max(max(1, hueSteps), lengthSteps)
    }
}

struct RingVertex {
    var a: SIMD4<Float> // position.xy
    var b: SIMD4<Float> // uv.xy
    var c: SIMD4<Float> // color.rgb + dissolveThreshold
    var d: SIMD4<Float> // coverageOpacity

    init(position: SIMD2<Float>, uv: SIMD2<Float>, color: SIMD3<Float>, dissolveThreshold: Float, coverageOpacity: Float) {
        self.a = SIMD4(position.x, position.y, 0, 0)
        self.b = SIMD4(uv.x, uv.y, 0, 0)
        self.c = SIMD4(color.x, color.y, color.z, dissolveThreshold)
        self.d = SIMD4(coverageOpacity, 0, 0, 0)
    }
}

final class Renderer: NSObject, MTKViewDelegate {
    let particleSystem = ParticleSystem()

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let sampler: MTLSamplerState

    private let sceneDiskPipeline: MTLRenderPipelineState
    private let sceneRingPipeline: MTLRenderPipelineState
    private let sceneTrailPipeline: MTLRenderPipelineState
    private let diskPipeline: MTLRenderPipelineState
    private let ringPipeline: MTLRenderPipelineState
    private let trailPipeline: MTLRenderPipelineState
    private let trianglePipeline: MTLRenderPipelineState
    private let svgPipeline: MTLRenderPipelineState
    private let bloomAddPipeline: MTLRenderPipelineState
    private let prefilterPipeline: MTLRenderPipelineState
    private let downsamplePipeline: MTLRenderPipelineState
    private let upsamplePipeline: MTLRenderPipelineState
    let bloomEnabled: Bool
    /// BA_BLOOM_DEBUG_VIEW=1 shows only the bloom pyramid (no core), to
    /// verify the glow itself is being generated.
    let bloomDebugView: Bool
    var debugBloomLevels: Int { bloomLevelCount }
    var debugBloomSampleScale: Float { bloomSampleScale }
    var debugBloomIntensityFactor: Float {
        Float(Foundation.exp(Double(settings.bloomStrength) / 10.0 * 0.6931471805599453) - 1.0)
    }
    /// Timestamp (CACurrentMediaTime) of the last successful draw callback.
    /// AppDelegate's watchdog uses this to detect a stalled display link.
    private(set) var lastDrawTime: TimeInterval = 0
    /// True while the previous frame's command buffer is still executing on
    /// the GPU. Starting another frame then risks blocking the main thread in
    /// `view.currentDrawable` (CAMetalLayer waits up to ~1s for a free
    /// drawable when the pool is exhausted) — which freezes sampling and lets
    /// the trail head lag the cursor. Callers skip the frame instead.
    ///
    /// Written from Metal's completion queue, read from the main thread; a
    /// word-sized Bool store is effectively atomic on our targets.
    /// True while the previous frame's command buffer is still executing on
    /// the GPU. Starting another frame then risks blocking the main thread in
    /// `view.currentDrawable` (CAMetalLayer waits up to ~1s for a free
    /// drawable when the pool is exhausted) — which freezes sampling and lets
    /// the trail head lag the cursor. Callers skip the frame instead.
    ///
    /// Written from Metal's completion queue, read from the main thread; a
    /// word-sized Bool store is effectively atomic on our targets.
    private(set) var isFrameInFlight = false
    /// Fraction of NATIVE pixels the bloom/scene textures render at. The
    /// core particles are ALWAYS drawn at full drawable resolution (the
    /// bloom-add pass takes its glow solely from the pyramid texture), so
    /// this only ever softens the halo — the one thing that tolerates it.
    /// Default 0.5 ("bloom is soft"); the app drops it to 0.25 under GPU
    /// pressure. Changing it re-runs updateProjection via
    /// `refreshBloomResolution()`.
    var bloomResolutionScale: CGFloat = 0.5

    private let circleTexture: MTLTexture
    private let ringTexture: MTLTexture
    private let triangleTexture: MTLTexture
    private let trailTexture: MTLTexture
    private var themeTextures: [String: MTLTexture] = [:]

    private var hdrSceneTexture: MTLTexture?
    private var bloomDownTextures: [MTLTexture] = []
    private var bloomUpTextures: [MTLTexture] = []
    private var bloomLevelCount: Int = 4
    private var bloomSampleScale: Float = 1.0
    private var lastBloomLevels: Int = 16
    private var lastBloomDiffusion: Float = 7.0
    private var sceneSize: CGSize = .zero
    // Reused render pass descriptors (set per pass every frame) to avoid
    // per-frame allocation churn.
    private let scenePassDescriptor = MTLRenderPassDescriptor()
    private let prefilterPassDescriptor = MTLRenderPassDescriptor()
    private let downsamplePassDescriptor = MTLRenderPassDescriptor()
    private let upsamplePassDescriptor = MTLRenderPassDescriptor()
    private weak var currentView: MTKView?
    private(set) var settings: FXSettings

    private var viewportSize = SIMD2<Float>(1, 1)
    private var scale: Float = 1

    init?(view: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else {
            dlog("[renderer] failed to create Metal device or command queue")
            return nil
        }
        guard let library = try? device.makeLibrary(source: ShaderSource.source, options: nil) else {
            dlog("[renderer] FAILED to compile Metal shaders")
            return nil
        }
        guard let texturedVertex = library.makeFunction(name: "textured_vertex"),
              let ringVertex = library.makeFunction(name: "ring_vertex"),
              let diskFragment = library.makeFunction(name: "disk_fragment"),
              let ringFragment = library.makeFunction(name: "ring_fragment"),
              let triangleFragment = library.makeFunction(name: "triangle_fragment"),
              let svgFragment = library.makeFunction(name: "svg_fragment"),
              let trailFragment = library.makeFunction(name: "trail_fragment"),
              let trailSceneFragment = library.makeFunction(name: "trail_scene_fragment"),
              let diskSceneFragment = library.makeFunction(name: "disk_scene_fragment"),
              let ringSceneFragment = library.makeFunction(name: "ring_scene_fragment"),
              let prefilterFragment = library.makeFunction(name: "prefilter_fragment"),
              let downsampleFragment = library.makeFunction(name: "downsample_fragment"),
              let upsampleFragment = library.makeFunction(name: "upsample_fragment"),
              let fullscreenVertex = library.makeFunction(name: "fullscreen_vertex"),
              let bloomAddFragment = library.makeFunction(name: "bloom_add_fragment") else {
            return nil
        }

        self.device = device
        self.commandQueue = commandQueue
        // Bloom now works, default ON; disable with BA_DISABLE_BLOOM=1.
        self.bloomEnabled = getenv("BA_DISABLE_BLOOM") == nil
        self.bloomDebugView = getenv("BA_BLOOM_DEBUG_VIEW") != nil
        self.settings = FXSettings.load()
        dlog("[renderer] bloomEnabled=\(self.bloomEnabled) settings=disk\(settings.diskScale) ring\(settings.ringScale)")

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            return nil
        }
        self.sampler = sampler

        // Load the original game-derived textures from the web project.
        guard let circle = Renderer.loadTexture(device: device, name: "circle", ext: "rgba", width: 512, height: 512, pixelFormat: .rgba8Unorm_srgb),
              let ring = Renderer.loadTexture(device: device, name: "ring", ext: "raw", width: 256, height: 128, pixelFormat: .r8Unorm),
              let triangle = Renderer.loadTexture(device: device, name: "triangle", ext: "rgba", width: 256, height: 128, pixelFormat: .rgba8Unorm_srgb),
              let trail = Renderer.loadTexture(device: device, name: "trail", ext: "rgba", width: 512, height: 512, pixelFormat: .rgba8Unorm_srgb) else {
            return nil
        }
        self.circleTexture = circle
        self.ringTexture = ring
        self.triangleTexture = triangle
        self.trailTexture = trail

        do {
            // Scene (HDR bloom targets) are rendered with rgba16Float pipelines.
            self.sceneDiskPipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: texturedVertex,
                fragmentFunction: diskSceneFragment,
                pixelFormat: .rgba16Float
            )
            self.sceneRingPipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: ringVertex,
                fragmentFunction: ringSceneFragment,
                pixelFormat: .rgba16Float
            )
            self.sceneTrailPipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: texturedVertex,
                fragmentFunction: trailSceneFragment,
                pixelFormat: .rgba16Float
            )
            // Fallback (no bloom targets) pipelines target the window directly.
            // The disk is AlphaBlend_Add in the original -> over-blend, so the
            // central circle blends over the desktop instead of pure-add.
            self.diskPipeline = try Renderer.makeOverPipeline(
                device: device,
                vertexFunction: texturedVertex,
                fragmentFunction: diskFragment,
                pixelFormat: view.colorPixelFormat
            )
            self.ringPipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: ringVertex,
                fragmentFunction: ringFragment,
                pixelFormat: view.colorPixelFormat
            )
            self.trailPipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: texturedVertex,
                fragmentFunction: trailFragment,
                pixelFormat: view.colorPixelFormat
            )
            // Triangle shards and the final composite target the window.
            self.trianglePipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: texturedVertex,
                fragmentFunction: triangleFragment,
                pixelFormat: view.colorPixelFormat
            )
            self.svgPipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: texturedVertex,
                fragmentFunction: svgFragment,
                pixelFormat: view.colorPixelFormat
            )
            self.bloomAddPipeline = try Renderer.makeOverPipeline(
                device: device,
                vertexFunction: fullscreenVertex,
                fragmentFunction: bloomAddFragment,
                pixelFormat: view.colorPixelFormat
            )
            self.prefilterPipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: fullscreenVertex,
                fragmentFunction: prefilterFragment,
                pixelFormat: .rgba16Float
            )
            self.downsamplePipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: fullscreenVertex,
                fragmentFunction: downsampleFragment,
                pixelFormat: .rgba16Float
            )
            self.upsamplePipeline = try Renderer.makePipeline(
                device: device,
                vertexFunction: fullscreenVertex,
                fragmentFunction: upsampleFragment,
                pixelFormat: .rgba16Float
            )
        } catch {
            return nil
        }

        super.init()

        view.device = device
        view.delegate = self
        currentView = view
        updateProjection(view: view)
        syncParticleSettings()
        syncThemeTextures()
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        updateProjection(view: view)
    }

    /// Re-evaluate bloom texture sizes after `bloomResolutionScale` changed.
    /// Cheap no-op when the computed size is unchanged (updateProjection
    /// early-returns on matching dimensions).
    func refreshBloomResolution() {
        guard let view = currentView else { return }
        updateProjection(view: view)
    }

    /// Apply a new settings snapshot (from the management panel) immediately —
    /// no file reload. Rebuilds the bloom pyramid when its params changed.
    func applySettings(_ newSettings: FXSettings) {
        if newSettings.bloomLevels != lastBloomLevels ||
            newSettings.bloomDiffusion != lastBloomDiffusion {
            lastBloomLevels = newSettings.bloomLevels
            lastBloomDiffusion = newSettings.bloomDiffusion
            sceneSize = .zero
            if let view = currentView {
                updateProjection(view: view)
            }
        }
        settings = newSettings
        syncParticleSettings()
        syncThemeTextures()
    }

    private func syncParticleSettings() {
        particleSystem.ringScale = settings.ringScale
        particleSystem.shardScale = settings.shardScale
        particleSystem.themeAssets = settings.themeAssets
        particleSystem.shardFlickerEnabled = settings.shardFlickerEnabled
        particleSystem.particleColorMode = settings.particleColorMode
        particleSystem.particleColorHex = settings.particleColor
        particleSystem.particlePalette = settings.particlePalette
        particleSystem.trailColorMode = settings.trailColorMode
        particleSystem.trailPalette = settings.trailPalette
        particleSystem.glowColorMode = settings.glowColorMode
        particleSystem.glowPalette = settings.glowPalette
        particleSystem.diskColorMode = settings.diskColorMode
        particleSystem.diskPalette = settings.diskPalette
        particleSystem.ringColorMode = settings.ringColorMode
        particleSystem.ringPalette = settings.ringPalette
        particleSystem.trailHueSaturation = settings.trailHueSaturation
        particleSystem.trailHueValue = settings.trailHueValue
        particleSystem.trailHueStride = settings.trailHueStride
        particleSystem.glowHueSaturation = settings.glowHueSaturation
        particleSystem.glowHueValue = settings.glowHueValue
        particleSystem.glowHueStride = settings.glowHueStride
        particleSystem.diskHueSaturation = settings.diskHueSaturation
        particleSystem.diskHueValue = settings.diskHueValue
        particleSystem.ringHueSaturation = settings.ringHueSaturation
        particleSystem.ringHueValue = settings.ringHueValue
        particleSystem.particleHueSaturation = settings.particleHueSaturation
        particleSystem.particleHueValue = settings.particleHueValue
        particleSystem.diskLifetimeMs = Double(settings.diskLifetimeMs)
        particleSystem.ringLifetimeMs = Double(settings.ringLifetimeMs)
        particleSystem.clickShardLifetimeMs = Double(settings.clickShardLifetimeMs)
    }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        lastDrawTime = now

        particleSystem.update(now: now)

        var diskVertices: [TexturedVertex] = []
        var ringVertices: [RingVertex] = []
        var triangleVertices: [TexturedVertex] = []
        var svgVertices: [String: [TexturedVertex]] = [:]
        var trailVertices: [TexturedVertex] = []
        var sceneDiskVertices: [TexturedVertex] = []
        var sceneRingVertices: [RingVertex] = []
        var sceneTrailVertices: [TexturedVertex] = []

        appendDisks(to: &diskVertices, colorSource: .part)
        appendRings(to: &ringVertices, colorSource: .part)
        appendShards(triangles: &triangleVertices, svgs: &svgVertices)
        appendTrail(to: &trailVertices, now: now, source: .trail)
        if EffectColoring.isSampledMode(settings.glowColorMode) {
            appendDisks(to: &sceneDiskVertices, colorSource: .glow)
            appendRings(to: &sceneRingVertices, colorSource: .glow)
            appendTrail(to: &sceneTrailVertices, now: now, source: .glow)
        } else {
            sceneDiskVertices = diskVertices
            sceneRingVertices = ringVertices
            sceneTrailVertices = trailVertices
        }

        guard let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        // Skip all bloom work when nothing is on screen (idle = near-zero GPU).
        let hasContent = !diskVertices.isEmpty || !ringVertices.isEmpty ||
            !triangleVertices.isEmpty || !trailVertices.isEmpty ||
            svgVertices.contains(where: { !$0.value.isEmpty })

        // 1) MXFinalBloom-style multi-level bloom on a single HDR scene.
        if bloomEnabled, hasContent,
           let hdr = hdrSceneTexture,
           !bloomDownTextures.isEmpty,
           !bloomUpTextures.isEmpty {
            let scenePass = scenePassDescriptor
            scenePass.colorAttachments[0].texture = hdr
            scenePass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            scenePass.colorAttachments[0].loadAction = .clear
            scenePass.colorAttachments[0].storeAction = .store
            if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: scenePass) {
                drawParticles(
                    disk: sceneDiskVertices,
                    ring: sceneRingVertices,
                    triangle: [],
                    trail: sceneTrailVertices,
                    encoder: encoder,
                    sceneTarget: true
                )
                encoder.endEncoding()
            }

            // Prefilter bright energy, downsample, upsample.
            renderPrefilter(source: hdr, dest: bloomDownTextures[0], commandBuffer: commandBuffer)
            for i in 1..<bloomLevelCount {
                renderDownsample(source: bloomDownTextures[i - 1], dest: bloomDownTextures[i], commandBuffer: commandBuffer)
            }
            let last = bloomLevelCount - 1
            if let blit = commandBuffer.makeBlitCommandEncoder() {
                blit.copy(from: bloomDownTextures[last], to: bloomUpTextures[last])
                blit.endEncoding()
            }
            if bloomLevelCount >= 2 {
                for i in stride(from: bloomLevelCount - 2, through: 0, by: -1) {
                    renderUpsample(
                        coarse: bloomUpTextures[i + 1],
                        fine: bloomDownTextures[i],
                        dest: bloomUpTextures[i],
                        commandBuffer: commandBuffer
                    )
                }
            }
        }

        // 2) Always draw the core effect directly to the window, then add the
        //    final bloom pyramid on top.
        guard let renderPassDescriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }
        renderPassDescriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        renderPassDescriptor.colorAttachments[0].loadAction = .clear
        renderPassDescriptor.colorAttachments[0].storeAction = .store

        encoder.setVertexBytes(&viewportSize, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)

        // Sharp core. Skipped in BA_BLOOM_DEBUG_VIEW so only the raw glow shows.
        if !bloomDebugView {
            drawParticles(
                disk: diskVertices,
                ring: ringVertices,
                triangle: triangleVertices,
                svg: svgVertices,
                trail: trailVertices,
                encoder: encoder
            )
        }

        if bloomEnabled, hasContent, let finalBloom = bloomUpTextures.first, let hdrScene = hdrSceneTexture {
            encoder.setRenderPipelineState(bloomAddPipeline)
            encoder.setFragmentTexture(finalBloom, index: 0)
            encoder.setFragmentTexture(hdrScene, index: 1)
            encoder.setFragmentSamplerState(sampler, index: 0)
            var bloomTexel = SIMD2<Float>(
                1.0 / Float(max(finalBloom.width, 1)),
                1.0 / Float(max(finalBloom.height, 1))
            )
            encoder.setFragmentBytes(&bloomTexel, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            let intensityFactor = Float(Foundation.exp(Double(settings.bloomStrength) / 10.0 * 0.6931471805599453) - 1.0) * settings.bloomBoost
            var sampleScaleAndIntensity = SIMD2<Float>(bloomSampleScale, intensityFactor)
            encoder.setFragmentBytes(&sampleScaleAndIntensity, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            var falloff = settings.bloomFalloff
            encoder.setFragmentBytes(&falloff, length: MemoryLayout<Float>.size, index: 2)
            let tints: (inner: SIMD3<Float>, outer: SIMD3<Float>)
            if EffectColoring.isSampledMode(settings.glowColorMode),
               let glowTint = particleSystem.glowTint {
                let n = glowTint / 255
                tints = (n, n)
            } else {
                tints = EffectColoring.bloomTints(
                    mode: settings.glowColorMode,
                    startHex: settings.glowColor,
                    endHex: settings.glowColorEnd
                )
            }
            var bloomInner = SIMD4<Float>(tints.inner.x, tints.inner.y, tints.inner.z, 0)
            var bloomOuter = SIMD4<Float>(tints.outer.x, tints.outer.y, tints.outer.z, 0)
            encoder.setFragmentBytes(&bloomInner, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
            encoder.setFragmentBytes(&bloomOuter, length: MemoryLayout<SIMD4<Float>>.stride, index: 4)
            var bloomTintMix = EffectColoring.bloomTintMix(mode: settings.glowColorMode)
            encoder.setFragmentBytes(&bloomTintMix, length: MemoryLayout<Float>.size, index: 5)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        encoder.endEncoding()

        isFrameInFlight = true
        commandBuffer.addCompletedHandler { [weak self] _ in
            self?.isFrameInFlight = false
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func renderPrefilter(source: MTLTexture, dest: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let pass = prefilterPassDescriptor
        pass.colorAttachments[0].texture = dest
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(prefilterPipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        var texel = SIMD2<Float>(1.0 / Float(source.width), 1.0 / Float(source.height))
        encoder.setFragmentBytes(&texel, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        let linearThreshold = Renderer.gammaToLinearUnit(settings.bloomThreshold)
        let knee = linearThreshold * 0.0 + 0.00001
        var thresholdVec = SIMD4<Float>(
            linearThreshold,
            linearThreshold - knee,
            knee * 2.0,
            0.25 / knee
        )
        encoder.setFragmentBytes(&thresholdVec, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        var clampValue: Float = 65504.0
        encoder.setFragmentBytes(&clampValue, length: MemoryLayout<Float>.size, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func renderDownsample(source: MTLTexture, dest: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let pass = downsamplePassDescriptor
        pass.colorAttachments[0].texture = dest
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(downsamplePipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        var texel = SIMD2<Float>(1.0 / Float(source.width), 1.0 / Float(source.height))
        encoder.setFragmentBytes(&texel, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func renderUpsample(coarse: MTLTexture, fine: MTLTexture, dest: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let pass = upsamplePassDescriptor
        pass.colorAttachments[0].texture = dest
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(upsamplePipeline)
        encoder.setFragmentTexture(coarse, index: 0)
        encoder.setFragmentTexture(fine, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        var texel = SIMD2<Float>(1.0 / Float(coarse.width), 1.0 / Float(coarse.height))
        encoder.setFragmentBytes(&texel, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        var sampleScale = bloomSampleScale
        encoder.setFragmentBytes(&sampleScale, length: MemoryLayout<Float>.size, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func drawParticles(
        disk: [TexturedVertex],
        ring: [RingVertex],
        triangle: [TexturedVertex],
        svg: [String: [TexturedVertex]] = [:],
        trail: [TexturedVertex],
        encoder: MTLRenderCommandEncoder,
        sceneTarget: Bool = false
    ) {
        let diskPipeline = sceneTarget ? sceneDiskPipeline : self.diskPipeline
        let ringPipeline = sceneTarget ? sceneRingPipeline : self.ringPipeline
        let trailPipeline = sceneTarget ? sceneTrailPipeline : self.trailPipeline

        encoder.setVertexBytes(&viewportSize, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)

        // Separate glow source intensity for click vs trail: the HDR scene
        // brightness controls how strongly each contributes to bloom.
        // settings.clickBrightness scales the whole click effect, but the
        // VISIBLE pass never drops below 1.0 — below that only the glow
        // fades, otherwise 0 would paint the sprites BLACK (color x 0 with
        // alpha intact) instead of the plain blue "glow off" look.
        var diskEmission = BAEffect.disk.emission * (sceneTarget ? settings.clickBloomStrength : 1.0) * max(settings.clickBrightness, 1.0)
        encoder.setFragmentBytes(&diskEmission, length: MemoryLayout<Float>.size, index: 2)
        drawTextured(vertices: disk, texture: circleTexture, pipeline: diskPipeline, encoder: encoder)

        var ringEmission = BAEffect.rings.hdrIntensity * (sceneTarget ? settings.clickBloomStrength : 1.0) * max(settings.clickBrightness, 1.0)
        encoder.setFragmentBytes(&ringEmission, length: MemoryLayout<Float>.size, index: 2)
        drawRing(vertices: ring, texture: ringTexture, pipeline: ringPipeline, encoder: encoder)

        if sceneTarget {
            var trailEmission = settings.trailBloomStrength
            encoder.setFragmentBytes(&trailEmission, length: MemoryLayout<Float>.size, index: 2)
        }
        drawTextured(vertices: trail, texture: trailTexture, pipeline: trailPipeline, encoder: encoder)
        drawTextured(vertices: triangle, texture: triangleTexture, pipeline: trianglePipeline, encoder: encoder)
        if !sceneTarget {
            for (id, vertices) in svg {
                guard let texture = themeTextures[id], !vertices.isEmpty else { continue }
                drawTextured(vertices: vertices, texture: texture, pipeline: svgPipeline, encoder: encoder)
            }
        }
    }

    // MARK: - Geometry building

    private enum PartColorSource {
        case part
        case glow
    }

    private enum TrailRibbonSource {
        case trail
        case glow
    }

    private func appendDisks(to vertices: inout [TexturedVertex], colorSource: PartColorSource) {
        for burst in particleSystem.bursts {
            let progress = Float(burst.ageMs / max(particleSystem.diskLifetimeMs, 1))
            guard progress >= 0, progress < 1 else { continue }

            let alpha = BAEval.number(BAEffect.disk.alphaKeys, progress)
            guard alpha > 0.01 else { continue }

// disk.radius is a radius in px; the sprite size is the full width (2r) so
            // the disk matches the arcs' radius (both ~0.12 world units).
            let size = BAEffect.disk.radius * 2 * settings.diskScale * BAEval.hermite(BAEffect.disk.sizeKeys, progress) * scale
            let original = BAEval.color(BAEffect.disk.colorKeys, progress)
            let color: SIMD3<Float>
            if colorSource == .glow, let tint = burst.glowTint {
                color = tint
            } else if EffectColoring.isSampledMode(settings.diskColorMode), let tint = burst.diskTint {
                color = tint
            } else {
                color = EffectColoring.partColor(
                    mode: settings.diskColorMode,
                    startHex: settings.diskColor,
                    endHex: settings.diskColorEnd,
                    original: original,
                    t: progress
                )
            }
            let material = Renderer.linearEnergy(color, intensity: BAEffect.disk.emission)
            appendTexturedSprite(
                center: burst.position,
                size: size,
                angle: burst.diskRotation,
                uvMin: SIMD2(0, 0),
                uvMax: SIMD2(1, 1),
                color: material,
                particleAlpha: alpha * settings.clickDiskOpacity,
                coverageFactor: 1,
                to: &vertices
            )
        }
    }

    private func appendRings(to vertices: inout [RingVertex], colorSource: PartColorSource) {
        for burst in particleSystem.bursts {
            let progress = Float(burst.ageMs / max(particleSystem.ringLifetimeMs, 1))
            guard progress >= 0, progress < 1 else { continue }

            let sizeFactor = BAEval.hermite(BAEffect.rings.sizeKeys, progress)
            // Original Custom1.x dissolve is a linear key curve (1 -> 0 -> 1).
            let dissolve = BAEval.number(BAEffect.rings.dissolveKeys, progress)
            let original = BAEval.color(BAEffect.rings.colorKeys, progress)
            let color: SIMD3<Float>
            if colorSource == .glow, let tint = burst.glowTint {
                color = tint
            } else if EffectColoring.isSampledMode(settings.ringColorMode), let tint = burst.ringTint {
                color = tint
            } else {
                color = EffectColoring.partColor(
                    mode: settings.ringColorMode,
                    startHex: settings.ringColor,
                    endHex: settings.ringColorEnd,
                    original: original,
                    t: progress
                )
            }
            let material = Renderer.linearEnergy(color, intensity: BAEffect.rings.hdrIntensity)

            let widthMultiplier = BAEval.lerp(BAEffect.rings.widthStart, BAEffect.rings.widthEnd, progress)

            for ring in burst.rings {
                let outerRadius = ring.radius * sizeFactor
                let width = outerRadius * BAEffect.rings.bandToOuterRadius * widthMultiplier
                let radius = outerRadius - width * 0.5
                appendRingGeometry(
                    center: burst.position,
                    radius: radius,
                    width: width,
                    rotation: ring.rotation,
                    color: material,
                    dissolveThreshold: dissolve,
                    coverageOpacity: 1,
                    to: &vertices
                )
            }
        }
    }

    private func appendShards(triangles: inout [TexturedVertex], svgs: inout [String: [TexturedVertex]]) {
        for shard in particleSystem.shards {
            let progress = Float(shard.ageMs / shard.lifetimeMs)
            guard progress >= 0, progress < 1 else { continue }

            let alpha = EffectColoring.shardAlpha(
                progress: progress,
                flicker: settings.shardFlickerEnabled,
                duration: settings.shardFlickerDuration,
                frequency: settings.shardFlickerFrequency
            )
            guard alpha > 0.01 else { continue }

            let baseSize = ParticleSystem.shardDrawSize(
                spawnedSize: shard.size,
                progress: progress,
                triangleScale: settings.triangleScale
            )
            let useSVG = ThemeSampler.isUsable(shard.themeId, assets: settings.themeAssets)
                && shard.themeId.flatMap({ themeTextures[$0] }) != nil
            let size = baseSize * (useSVG ? ThemeSampler.sizeMultiplier(for: shard.themeId, assets: settings.themeAssets) : 1)
            guard size > 0.5 else { continue }

            let original = BAEval.color(BAEffect.shards.colorKeys, progress)
            let color: SIMD3<Float>
            if settings.particleColorMode == ParticleColorMode.gradient.rawValue {
                color = EffectColoring.partColor(
                    mode: TrailColorMode.gradient.rawValue,
                    startHex: settings.particleColor,
                    endHex: settings.particleColorEnd,
                    original: original,
                    t: Float(progress)
                )
            } else {
                color = shard.tint ?? original
            }
            let material = Renderer.linearEnergy(color, intensity: BAEffect.shards.hdrIntensity) * BAEffect.shards.startColor * max(settings.clickBrightness, 1.0)
            if useSVG, let id = shard.themeId {
                var batch = svgs[id] ?? []
                appendTexturedSprite(
                    center: shard.position,
                    size: size,
                    angle: ThemeSampler.rotationRadians(for: id, assets: settings.themeAssets),
                    uvMin: SIMD2(0, 0),
                    uvMax: SIMD2(1, 1),
                    color: material,
                    particleAlpha: alpha * settings.triangleOpacity,
                    coverageFactor: 1,
                    to: &batch
                )
                svgs[id] = batch
                continue
            }
            // Original FX_TEX_Triangle_02_1 is a 2x1 atlas: left frame is the
            // base triangle, right frame is its vertical flip.
            let frame = shard.textureFrame % 2
            let uMin = Float(frame) * 0.5
            let uMax = uMin + 0.5
            appendTexturedSprite(
                center: shard.position,
                size: size,
                angle: 0,
                uvMin: SIMD2<Float>(uMin, 0),
                uvMax: SIMD2<Float>(uMax, 1),
                color: material,
                particleAlpha: alpha * settings.triangleOpacity,
                coverageFactor: 1,
                to: &triangles
            )
        }
    }

    private func syncThemeTextures() {
        let ids = Set(settings.themeAssets.map(\.id))
        for id in themeTextures.keys where !ids.contains(id) {
            themeTextures.removeValue(forKey: id)
        }
        for asset in settings.themeAssets {
            if themeTextures[asset.id] != nil { continue }
            let url = ThemeLibrary.fileURL(for: asset)
            if let texture = SVGRasterizer.makeTexture(device: device, url: url) {
                themeTextures[asset.id] = texture
            } else {
                dlog("[theme] rasterize failed: \(asset.displayName)")
            }
        }
    }

    private struct TrailSlice {
        var left: SIMD2<Float>
        var right: SIMD2<Float>
        var center: SIMD2<Float>
        var tangent: SIMD2<Float>
        var color: SIMD3<Float>
        var u: Float
        var alpha: Float
    }

    private func appendTrail(to vertices: inout [TexturedVertex], now: Double, source: TrailRibbonSource) {
        let points = particleSystem.trail
        guard points.count >= 2 else { return }
        let lifetime = BAEffect.trail.lifetimeSec
        let style = trailRibbonStyle(source)

        let totalLength = zip(points, points.dropFirst()).reduce(Float(0)) { acc, pair in
            acc + simd_distance(pair.0.position, pair.1.position)
        }
        guard totalLength > 0 else { return }

        var distances: [Float] = [0]
        for i in 1..<points.count {
            distances.append(distances[i - 1] + simd_distance(points[i - 1].position, points[i].position))
        }

        let halfWidth = BAEffect.trail.width * settings.trailScale * scale * 0.5
        var fades: [Float] = []
        var colors: [SIMD3<Float>] = []
        fades.reserveCapacity(points.count)
        colors.reserveCapacity(points.count)
        for point in points {
            let age = max(0, min(1, (now - point.time) / lifetime))
            fades.append(max(Float(1 - age), 0))
            colors.append(trailBytes(age01: Float(age), tint: style.tintAt(point), style: style))
        }

        var offsets = [SIMD2<Float>](repeating: .zero, count: points.count)
        for i in points.indices {
            let incoming = i > 0
                ? TrailRibbonGeometry.segmentTangent(from: points[i - 1].position, to: points[i].position)
                : nil
            let outgoing = i + 1 < points.count
                ? TrailRibbonGeometry.segmentTangent(from: points[i].position, to: points[i + 1].position)
                : nil
            if let incoming, let outgoing {
                offsets[i] = TrailRibbonGeometry.miterOffset(incoming: incoming, outgoing: outgoing)
            } else if let incoming {
                offsets[i] = TrailRibbonGeometry.sideNormal(incoming)
            } else if let outgoing {
                offsets[i] = TrailRibbonGeometry.sideNormal(outgoing)
            }
        }

        var slices: [TrailSlice] = []
        var needAnchor = true
        for i in 1..<points.count {
            let length = simd_distance(points[i - 1].position, points[i].position)
            guard length > 0.0001 else { continue }

            let hueSteps = EffectColoring.isRandomHueMode(style.mode)
                ? EffectColoring.hueGradientSteps(colors[i - 1], colors[i])
                : 1
            let steps = TrailRibbonGeometry.sliceCount(
                length: length,
                hueSteps: hueSteps,
                halfWidth: halfWidth
            )
            let startStep = needAnchor ? 0 : 1
            for step in startStep...steps {
                let t = Float(step) / Float(steps)
                slices.append(
                    trailSlice(
                        fromIndex: i - 1,
                        toIndex: i,
                        t: t,
                        points: points,
                        distances: distances,
                        totalLength: totalLength,
                        fades: fades,
                        colors: colors,
                        offsets: offsets,
                        halfWidth: halfWidth,
                        hueInterpolate: hueSteps > 1
                    )
                )
            }
            needAnchor = false
        }
        guard slices.count >= 2 else { return }

        for s in 1..<slices.count {
            let a = slices[s - 1]
            let b = slices[s]
            let v0 = TexturedVertex(position: a.left, uv: SIMD2(a.u, 1), color: a.color, particleAlpha: a.alpha, coverageFactor: 1)
            let v1 = TexturedVertex(position: b.left, uv: SIMD2(b.u, 1), color: b.color, particleAlpha: b.alpha, coverageFactor: 1)
            let v2 = TexturedVertex(position: b.right, uv: SIMD2(b.u, 0), color: b.color, particleAlpha: b.alpha, coverageFactor: 1)
            let v3 = TexturedVertex(position: a.right, uv: SIMD2(a.u, 0), color: a.color, particleAlpha: a.alpha, coverageFactor: 1)
            vertices.append(contentsOf: [v0, v1, v2, v0, v2, v3])
        }

        appendTrailCap(slice: slices[slices.count - 1], pointingForward: true, to: &vertices)
        appendTrailCap(slice: slices[0], pointingForward: false, to: &vertices)
    }

    private func trailSlice(
        fromIndex: Int,
        toIndex: Int,
        t: Float,
        points: [TrailPoint],
        distances: [Float],
        totalLength: Float,
        fades: [Float],
        colors: [SIMD3<Float>],
        offsets: [SIMD2<Float>],
        halfWidth: Float,
        hueInterpolate: Bool
    ) -> TrailSlice {
        let from = points[fromIndex].position
        let to = points[toIndex].position
        let fade0 = fades[fromIndex]
        let fade1 = fades[toIndex]
        let half0 = TrailRibbonGeometry.scaledHalfWidth(ageFade: fade0, halfWidth: halfWidth)
        let half1 = TrailRibbonGeometry.scaledHalfWidth(ageFade: fade1, halfWidth: halfWidth)
        let left0 = from + offsets[fromIndex] * half0
        let left1 = to + offsets[toIndex] * half1
        let right0 = from - offsets[fromIndex] * half0
        let right1 = to - offsets[toIndex] * half1
        let tangent = TrailRibbonGeometry.segmentTangent(from: from, to: to) ?? SIMD2(1, 0)
        let left = left0 + (left1 - left0) * t
        let right = right0 + (right1 - right0) * t
        let center = (left + right) * 0.5
        let progress = (distances[fromIndex] + (distances[toIndex] - distances[fromIndex]) * t) / totalLength
        let bytes = ribbonSegmentColor(from: colors[fromIndex], to: colors[toIndex], t: t, hueInterpolate: hueInterpolate)
        return TrailSlice(
            left: left,
            right: right,
            center: center,
            tangent: tangent,
            color: Renderer.linearEnergy(bytes, intensity: Renderer.trailMaterialIntensity),
            u: 1 - progress,
            alpha: fade0 + (fade1 - fade0) * t
        )
    }

    private func appendTrailCap(slice: TrailSlice, pointingForward: Bool, to vertices: inout [TexturedVertex]) {
        let half = simd_length(slice.left - slice.center)
        let tip = slice.center + slice.tangent * half * (pointingForward ? 1 : -1)
        let c0 = TexturedVertex(position: slice.left, uv: SIMD2(slice.u, 1), color: slice.color, particleAlpha: slice.alpha, coverageFactor: 1)
        let c1 = TexturedVertex(position: tip, uv: SIMD2(slice.u, 0.5), color: slice.color, particleAlpha: slice.alpha, coverageFactor: 1)
        let c2 = TexturedVertex(position: slice.right, uv: SIMD2(slice.u, 0), color: slice.color, particleAlpha: slice.alpha, coverageFactor: 1)
        vertices.append(contentsOf: [c0, c1, c2])
    }

    private struct TrailRibbonStyle {
        var mode: String
        var startHex: String
        var endHex: String
        var tintAt: (TrailPoint) -> SIMD3<Float>?
    }

    private func trailRibbonStyle(_ source: TrailRibbonSource) -> TrailRibbonStyle {
        switch source {
        case .trail:
            return TrailRibbonStyle(
                mode: settings.trailColorMode,
                startHex: settings.trailColor,
                endHex: settings.trailColorEnd,
                tintAt: { $0.tint }
            )
        case .glow:
            return TrailRibbonStyle(
                mode: settings.glowColorMode,
                startHex: settings.glowColor,
                endHex: settings.glowColorEnd,
                tintAt: { $0.glowTint }
            )
        }
    }

    private func ribbonSegmentColor(
        from: SIMD3<Float>,
        to: SIMD3<Float>,
        t: Float,
        hueInterpolate: Bool
    ) -> SIMD3<Float> {
        if hueInterpolate {
            return EffectColoring.lerpHueBytes(from, to, t: t)
        }
        return from + (to - from) * t
    }

    // MARK: - Vertex builders

    private func appendTexturedSprite(
        center: SIMD2<Float>,
        size: Float,
        angle: Float,
        uvMin: SIMD2<Float>,
        uvMax: SIMD2<Float>,
        color: SIMD3<Float>,
        particleAlpha: Float,
        coverageFactor: Float,
        to vertices: inout [TexturedVertex]
    ) {
        let half = size * 0.5
        let c = cos(angle)
        let s = sin(angle)
        let corners: [(SIMD2<Float>, SIMD2<Float>)] = [
            (SIMD2(-half, -half), SIMD2(uvMin.x, uvMin.y)),
            (SIMD2(half, -half), SIMD2(uvMax.x, uvMin.y)),
            (SIMD2(half, half), SIMD2(uvMax.x, uvMax.y)),
            (SIMD2(-half, half), SIMD2(uvMin.x, uvMax.y))
        ]
        var tri: [TexturedVertex] = []
        tri.reserveCapacity(4)
        for (corner, uv) in corners {
            let rotated = SIMD2(
                corner.x * c - corner.y * s,
                corner.x * s + corner.y * c
            )
            tri.append(TexturedVertex(position: center + rotated, uv: uv, color: color, particleAlpha: particleAlpha, coverageFactor: coverageFactor))
        }
        vertices.append(contentsOf: [tri[0], tri[1], tri[2], tri[0], tri[2], tri[3]])
    }

    private func appendRingGeometry(
        center: SIMD2<Float>,
        radius: Float,
        width: Float,
        rotation: Float,
        color: SIMD3<Float>,
        dissolveThreshold: Float,
        coverageOpacity: Float,
        to vertices: inout [RingVertex]
    ) {
        let bands = BAEffect.rings.radialSamples
        let segments = BAEffect.rings.arcSamples
        let innerEdge = radius - width * 0.5
        let bandWidth = width / Float(bands)
        let uvMin = BAEffect.rings.textureUvMin
        let uvMax = BAEffect.rings.textureUvMax
        let uvSpan = uvMax - uvMin
        let direction: Float = BAEffect.rings.dissolveDirection >= 0 ? 1 : -1

        vertices.reserveCapacity(bands * segments * 6)
        for band in 0..<bands {
            let innerRadius = innerEdge + bandWidth * Float(band)
            let outerRadius = innerEdge + bandWidth * Float(band + 1)
            let innerV = uvMin + uvSpan * Float(band) / Float(bands)
            let outerV = uvMin + uvSpan * Float(band + 1) / Float(bands)

            for segment in 0..<segments {
                let angle0 = rotation + Float(segment) / Float(segments) * 2 * .pi
                let angle1 = rotation + Float(segment + 1) / Float(segments) * 2 * .pi
                let c0 = cos(angle0), s0 = sin(angle0)
                let c1 = cos(angle1), s1 = sin(angle1)

                let innerStart = center + SIMD2(c0 * innerRadius, s0 * innerRadius)
                let innerEnd = center + SIMD2(c1 * innerRadius, s1 * innerRadius)
                let outerStart = center + SIMD2(c0 * outerRadius, s0 * outerRadius)
                let outerEnd = center + SIMD2(c1 * outerRadius, s1 * outerRadius)

                let progress0 = Float(segment) / Float(segments)
                let progress1 = Float(segment + 1) / Float(segments)
                let u0 = uvMin + uvSpan * (direction > 0 ? progress0 : 1 - progress0)
                let u1 = uvMin + uvSpan * (direction > 0 ? progress1 : 1 - progress1)

                let v00 = RingVertex(position: innerStart, uv: SIMD2(u0, innerV), color: color, dissolveThreshold: dissolveThreshold, coverageOpacity: coverageOpacity)
                let v01 = RingVertex(position: innerEnd, uv: SIMD2(u1, innerV), color: color, dissolveThreshold: dissolveThreshold, coverageOpacity: coverageOpacity)
                let v11 = RingVertex(position: outerEnd, uv: SIMD2(u1, outerV), color: color, dissolveThreshold: dissolveThreshold, coverageOpacity: coverageOpacity)
                let v10 = RingVertex(position: outerStart, uv: SIMD2(u0, outerV), color: color, dissolveThreshold: dissolveThreshold, coverageOpacity: coverageOpacity)

                vertices.append(contentsOf: [v00, v01, v11, v00, v11, v10])
            }
        }
    }

    private func drawTextured(
        vertices: [TexturedVertex],
        texture: MTLTexture,
        pipeline: MTLRenderPipelineState,
        encoder: MTLRenderCommandEncoder
    ) {
        guard !vertices.isEmpty else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)

        let byteCount = MemoryLayout<TexturedVertex>.stride * vertices.count
        if byteCount <= 4096 {
            vertices.withUnsafeBytes { raw in
                encoder.setVertexBytes(raw.baseAddress!, length: raw.count, index: 0)
            }
        } else {
            guard let buffer = device.makeBuffer(length: max(byteCount, 1), options: .storageModeShared) else {
                return
            }
            vertices.withUnsafeBytes { raw in
                buffer.contents().copyMemory(from: raw.baseAddress!, byteCount: raw.count)
            }
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
    }

    private func drawRing(
        vertices: [RingVertex],
        texture: MTLTexture,
        pipeline: MTLRenderPipelineState,
        encoder: MTLRenderCommandEncoder
    ) {
        guard !vertices.isEmpty else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)

        let byteCount = MemoryLayout<RingVertex>.stride * vertices.count
        if byteCount <= 4096 {
            vertices.withUnsafeBytes { raw in
                encoder.setVertexBytes(raw.baseAddress!, length: raw.count, index: 0)
            }
        } else {
            guard let buffer = device.makeBuffer(length: max(byteCount, 1), options: .storageModeShared) else {
                return
            }
            vertices.withUnsafeBytes { raw in
                buffer.contents().copyMemory(from: raw.baseAddress!, byteCount: raw.count)
            }
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
    }

    private func updateProjection(view: MTKView) {
        let bounds = view.bounds
        viewportSize = SIMD2(Float(max(bounds.width, 1)), Float(max(bounds.height, 1)))
        scale = Float(max(bounds.height, 1)) / BAEffect.referenceHeight
        particleSystem.setViewportHeight(bounds.height)

        var pixelSize = view.drawableSize
        if pixelSize.width <= 0 || pixelSize.height <= 0 {
            let backing = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            pixelSize = CGSize(width: bounds.width * backing, height: bounds.height * backing)
        }
        guard pixelSize.width > 0, pixelSize.height > 0 else { return }

        // Bloom is soft, so render it at reduced resolution to cut memory/GPU
        // cost (0.5x native normally, 0.25x under GPU pressure).
        let bloomWidth = max(1, Int(pixelSize.width * bloomResolutionScale))
        let bloomHeight = max(1, Int(pixelSize.height * bloomResolutionScale))

        // Original MXFinalBloom: iterations and sampleScale come from the
        // diffusion parameter and the starting (half-res) texture size.
        let maxSize = Double(max(bloomWidth, bloomHeight))
        let logSize = log2(max(maxSize, 1.0))
        let logIterations = logSize + Double(settings.bloomDiffusion) - 10.0
        let iterationFloor = floor(logIterations)
        var iterations = Int(iterationFloor)
        iterations = max(1, min(iterations, 16))
        if settings.bloomLevels > 0 {
            iterations = min(iterations, settings.bloomLevels)
        }
        bloomLevelCount = iterations
        bloomSampleScale = Float(0.5 + logIterations - iterationFloor)

        if hdrSceneTexture != nil && !bloomDownTextures.isEmpty &&
            sceneSize.width == CGFloat(bloomWidth) && sceneSize.height == CGFloat(bloomHeight) {
            return
        }

        sceneSize = CGSize(width: bloomWidth, height: bloomHeight)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: bloomWidth,
            height: bloomHeight,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        hdrSceneTexture = device.makeTexture(descriptor: descriptor)

        bloomDownTextures.removeAll()
        bloomUpTextures.removeAll()
        var w = bloomWidth
        var h = bloomHeight
        for _ in 0..<bloomLevelCount {
            let levelDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float,
                width: w,
                height: h,
                mipmapped: false
            )
            levelDesc.usage = [.renderTarget, .shaderRead, .shaderWrite]
            bloomDownTextures.append(device.makeTexture(descriptor: levelDesc)!)
            bloomUpTextures.append(device.makeTexture(descriptor: levelDesc)!)
            w = max(1, w / 2)
            h = max(1, h / 2)
        }
    }

    // MARK: - Helpers

    private static func makePipeline(
        device: MTLDevice,
        vertexFunction: MTLFunction,
        fragmentFunction: MTLFunction,
        pixelFormat: MTLPixelFormat
    ) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = pixelFormat

        let attachment = descriptor.colorAttachments[0]!
        attachment.isBlendingEnabled = true
        attachment.rgbBlendOperation = .add
        attachment.alphaBlendOperation = .add
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha

        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    /// Standard "over" blend: matches the game's AlphaBlend_Add (Cross2 disk:
    /// Blend One OneMinusSrcAlpha). The disk blends over the background instead
    /// of pure-additive so it doesn't over-brighten like a solid flame.
    private static func makeOverPipeline(
        device: MTLDevice,
        vertexFunction: MTLFunction,
        fragmentFunction: MTLFunction,
        pixelFormat: MTLPixelFormat
    ) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = pixelFormat

        let attachment = descriptor.colorAttachments[0]!
        attachment.isBlendingEnabled = true
        attachment.rgbBlendOperation = .add
        attachment.alphaBlendOperation = .add
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha

        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    private func trailBytes(age01: Float, tint: SIMD3<Float>?, style: TrailRibbonStyle) -> SIMD3<Float> {
        let original = BAEval.color(BAEffect.trail.gradient, 0.98)
        if EffectColoring.isSampledMode(style.mode) {
            return tint ?? original
        }
        return EffectColoring.trailColor(
            mode: style.mode,
            headHex: style.startHex,
            tailHex: style.endHex,
            original: original,
            t: age01
        )
    }

    private func trailMaterial(age01: Float, tint: SIMD3<Float>?, style: TrailRibbonStyle) -> SIMD3<Float> {
        Renderer.linearEnergy(
            trailBytes(age01: age01, tint: tint, style: style),
            intensity: Renderer.trailMaterialIntensity
        )
    }

    private static func loadTexture(
        device: MTLDevice,
        name: String,
        ext: String,
        width: Int,
        height: Int,
        pixelFormat: MTLPixelFormat
    ) -> MTLTexture? {
        guard let url = resourceURL(name: name, ext: ext),
              let data = try? Data(contentsOf: url) else {
            dlog("[renderer] texture \(name).\(ext): file not found")
            return nil
        }

        // Validate the raw resource matches the hardcoded dimensions instead of
        // silently uploading garbage (or crashing on a force-unwrap).
        let bytesPerPixel = pixelFormat == .r8Unorm ? 1 : 4
        let expected = width * height * bytesPerPixel
        guard data.count == expected else {
            dlog("[renderer] texture \(name).\(ext): expected \(expected) bytes, found \(data.count) — refusing to upload")
            return nil
        }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            dlog("[renderer] texture \(name).\(ext): failed to create MTLTexture")
            return nil
        }

        let region = MTLRegionMake2D(0, 0, width, height)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            texture.replace(
                region: region,
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: width * bytesPerPixel
            )
        }
        return texture
    }

    private static func resourceURL(name: String, ext: String) -> URL? {
        findResourceURL(name: name, ext: ext)
    }

    /// Trail HDR emission intensity. Original material _Color is 23.97; we
    /// keep the window core readable (not blown white) while the scene energy
    /// is restored to ~24 via trailBloomStrength.
    private static let trailMaterialIntensity: Float = 6.0

    private static func srgbToLinear(_ value: Float) -> Float {
        let c = min(max(value / 255.0, 0), 1)
        if c <= 0.04045 {
            return c / 12.92
        }
        return pow((c + 0.055) / 1.055, 2.4)
    }

    /// Unity's GammaToLinearSpace for a normalized [0,1] sRGB value.
    private static func gammaToLinearUnit(_ value: Float) -> Float {
        let c = min(max(value, 0), 1)
        if c <= 0.04045 {
            return c / 12.92
        }
        return pow((c + 0.055) / 1.055, 2.4)
    }

    private static func linearEnergy(_ color: SIMD3<Float>, intensity: Float) -> SIMD3<Float> {
        SIMD3(
            srgbToLinear(color.x),
            srgbToLinear(color.y),
            srgbToLinear(color.z)
        ) * intensity
    }
}