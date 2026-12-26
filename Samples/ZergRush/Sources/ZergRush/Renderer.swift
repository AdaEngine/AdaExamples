import AdaCorePipelines
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Math
import Synchronization

struct Shot: Sendable {
    var game = Combat()
    var menu = Menu()
    var time: Float = 0
    var barrel: Float = 0
    var fps = 0
    var audio = true
    var preview = false
    var stacks = [V]()
    var preparing = false

    var backdrop: Bool { menu.backdrop(game.phase) }
    var lens: Float {
        if backdrop { return 0.54 }
        let widening = menu.settings.steady ? 0 : max(0, game.dashCD - 1) * 0.21
        return Foundation.tan(menu.settings.fov * Float.pi / 360) + widening
    }
    var roll: Float { menu.settings.steady ? 0 : game.kick * 0.012 }
}

// Capture once while gameplay and rendering meet. Rendering can then finish
// this view while the next simulation step changes the live state.
private struct SceneFrame: Resource {
    var shot = Shot()
}

private struct TakeFrame: System {
    @Res<Exchange> private var exchange
    @ResMut<SceneFrame> private var frame
    var queries: SystemQueries { SystemQueries(queries: [_exchange, _frame]) }
    init(world _: World) {}
    func update(context: UpdateContext) async {
        frame.shot = exchange.image.withLock { $0 }
    }
}

final class Exchange: Resource, Sendable {
    #if os(WASI)
    // The browser runs both worlds serially. Capture launch failures before
    // the first frame, then stop collecting per-node timings during play.
    let startup = RenderGraphDiagnostics(isEnabled: true, capacity: 4)
    #endif
    let image = Mutex(Shot())
    let failure = Mutex<String?>(nil)
    let frames = Mutex(0)
    let timings = Mutex(SubmissionTimes())
    let measure: Bool
    let metrics: Render3DPerformanceMetrics?
    init(measure: Bool, profile: Bool) {
        self.measure = measure
        metrics = profile ? Render3DPerformanceMetrics(warmupSamples: 24) : nil
    }
    func fail(_ error: Error) { failure.withLock { $0 = String(describing: error) } }
}

/// Mesh extraction, all 3D drawing, shadow maps and composition belong to
/// Core3D. Only the particle samples and the final two-dimensional HUD are ours.
struct VisorPlugin: Plugin {
    let exchange: Exchange
    let recording: Bool
    func setup(in app: borrowing AppWorlds) {
        guard let render = app.getSubworldBuilder(by: .renderWorld) else {
            exchange.fail(Failure.render("Render world missing"))
            return
        }
        render.insertResource(Visor())
        #if os(WASI)
        render.insertResource(exchange.startup)
        #endif
        render.insertResource(exchange)
        render.insertResource(SceneFrame())
        render.addSystem(TakeFrame.self, on: .extract)
        render.addSystem(EffectSamples.self, on: .prepare)
        render.insertResource(RenderPipelining(isEnabled: !recording))
        if let metrics = exchange.metrics { render.insertResource(metrics) }
        do {
            try render.getRefResource(RenderGraph.self).wrappedValue.updateSubgraph(by: .main3D) { graph in
                graph.addNode(VisorNode(exchange))
                graph.addNodeEdge(from: DebugDraw3DRenderNode.self, to: VisorNode.self)
                graph.addNodeEdge(from: VisorNode.name, to: RenderNodeLabel.Main3D.endPass)
            }
        } catch { exchange.fail(error) }
    }
}

// The stock particle node snapshots its resource when the graph updates.
// Append during preparation, after native emitter extraction, before that snapshot.
private struct EffectSamples: System {
    @Res<SceneFrame> private var frame
    @Query<Camera> private var cameras
    @ResMut<ExtractedParticles3D> private var particles
    var queries: SystemQueries { SystemQueries(queries: [_frame, _cameras, _particles]) }
    init(world _: World) {}
    func update(context: UpdateContext) async {
        var aspect: Float = 16 / 9
        cameras.forEach { camera in
            let rect = camera.viewport.rect
            if rect.height > 0 { aspect = rect.width / rect.height }
        }
        let shot = frame.shot
        particles.samples.append(contentsOf: Plumes.make(shot, stacks: shot.stacks, aspect: aspect))
    }
}

private struct VisorNode: RenderNode {
    static let name: RenderNodeLabel = "ZergRush.Visor"
    let exchange: Exchange
    @Query<Entity, RenderViewTarget> private var targets
    @ResMut<Visor> private var overlay
    @Res<SceneFrame> private var frame
    @Res<Render3DVisibilityStatistics> private var statistics
    @Res<ExtractedParticles3D> private var particles
    init(_ exchange: Exchange) { self.exchange = exchange }
    func update(from world: World) {
        targets.update(from: world)
        _overlay.update(from: world)
        _frame.update(from: world)
        _statistics.update(from: world)
        _particles.update(from: world)
    }
    func execute(context: inout Context, renderContext: RenderContext) async throws -> [RenderSlotValue] {
        guard let view = context.viewEntity else { return [] }
        targets.forEach { entity, target in
            guard entity == view, let color = target.mainTexture, let scene = target.sceneColor3DTexture else { return }
            let shot = frame.shot
            do {
                try overlay.draw(color, renderContext, shot)
                let n = exchange.frames.withLock { $0 += 1; return $0 }
                if n == 1 || overlay.lastSize != scene.size {
                    overlay.lastSize = scene.size
                    report("RESOLUTION scene=\(scene.size.width)x\(scene.size.height) hud=\(color.size.width)x\(color.size.height)")
                }
                if exchange.measure {
                    exchange.timings.withLock {
                        $0.stamp(width: Int(color.size.width), height: Int(color.size.height))
                    }
                    if n == 10 || overlay.lastWave != shot.game.waveNumber && shot.game.phase == .fighting {
                        overlay.lastWave = shot.game.waveNumber
                        let mrt = target.viewPositionMetallic3DTexture != nil && target.normalRoughness3DTexture != nil
                        for (pass, counts) in statistics.snapshots.sorted(by: { $0.key < $1.key }) {
                            if counts.triangles > 0 {
                                report("CORE3D pass=\(pass) mesh=\(counts.visibleMeshes) draws=\(counts.drawCalls) triangles=\(counts.triangles) mrt=\(mrt) particles=\(particles.samples.count)")
                            }
                        }
                    }
                }
            } catch { exchange.fail(error) }
        }
        return []
    }
}

private struct Visor: Resource {
    var lastSize: SizeInt?
    var lastWave = -1
    private var pipeline: RenderPipeline?
    private var sheet: Texture2D?
    private var widths: [Float] = []
    private var slots = [BufferData<HUDPoint>]()
    private var frame = 0

    mutating func prepare(_ device: RenderDevice, _ format: PixelFormat) throws {
        let data = try Files.read("Widths.bin")
        guard data.count == 1024 else { throw Failure.asset("Widths") }
        widths = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        sheet = try FoundrySurfaces.texture("Type.png")
        let code = String(decoding: try Files.read("Visor.wesl"), as: UTF8.self)
        var ui = VertexDescriptor()
        ui.attributes[0] = .attribute(.vector4, name: "xyuv", bufferIndex: 0, offset: 0)
        ui.attributes[1] = .attribute(.vector4, name: "tone", bufferIndex: 0, offset: 16)
        ui.layouts[0] = .init(stride: MemoryLayout<HUDPoint>.stride, stepFunction: .perVertex)
        let vertex = Shader(source: code, entryPoint: "visor", stage: .vertex)
        let pixel = Shader(source: code, entryPoint: "ink", stage: .fragment)
        try vertex.compile()
        try pixel.compile()
        pipeline = device.createRenderPipeline(from: .init(
            vertex: vertex, fragment: pixel, debugName: "Visor", backfaceCulling: false, vertexDescriptor: ui,
            depthPixelFormat: .none, colorAttachments: [.init(format: format, isBlendingEnabled: true)]))
        slots = (0..<max(3, RenderEngine.configurations.maxFramesInFlight)).map { _ in
            BufferData(label: "Visor", elements: [])
        }
    }

    mutating func draw(_ color: RenderTexture, _ ctx: RenderContext, _ shot: Shot) throws {
        if pipeline == nil { try prepare(ctx.device, color.pixelFormat) }
        guard let pipeline, let sheet else { return }
        let w = Float(color.size.width), h = Float(color.size.height)
        var hud = HUD(width: w, height: h, widths: widths)
        hud.draw(shot)
        guard !hud.tris.isEmpty else { return }
        let idx = frame % slots.count
        frame += 1
        slots[idx].elements = hud.tris
        slots[idx].write(to: ctx.device)
        let command = ctx.commandQueue.makeCommandBuffer()
        command.label = "Visor"
        let pass = command.beginRenderPass(.init(
            label: "Visor", colorAttachments: [.init(texture: color, operation: .init(loadAction: .load, storeAction: .store))]))
        pass.setViewport(Rect(x: 0, y: 0, width: w, height: h))
        pass.setRenderPipelineState(pipeline)
        pass.setResourceSet(.init(bindings: [
            .init(binding: 1, shaderStages: .fragment, resource: .texture(sheet)),
            .init(binding: 2, shaderStages: .fragment, resource: .sampler(sheet.sampler))
        ]), index: 0)
        pass.setVertexBuffer(slots[idx], offset: 0, slot: 0)
        pass.draw(type: .triangle, vertexStart: 0, vertexCount: hud.tris.count, instanceCount: 1)
        pass.endRenderPass()
        command.commit()
    }
}
