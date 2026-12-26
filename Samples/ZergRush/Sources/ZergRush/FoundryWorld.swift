import AdaAssets
import AdaCorePipelines
import AdaEngine
@_spi(Internal) import AdaRender
import AdaScene
import Foundation
import Math
import func Math.atan2
import func Math.sin
import func Math.cos

private func viewTurn(yaw: Float, pitch: Float, roll: Float = 0) -> Quat {
    // Yaw around world Y, then local negative X, then local Z. This must
    // match the hitscan basis for every heading, including steep jumps.
    let c = cos(yaw * 0.5), s = sin(yaw * 0.5)
    let a = cos(pitch * 0.5), b = sin(-pitch * 0.5)
    let u = cos(roll * 0.5), v = sin(roll * 0.5)
    return Quat(x: c * b * u + s * a * v, y: s * a * u - c * b * v,
                z: c * a * v - s * b * u, w: c * a * u + s * b * v)
}

private struct ViewStyle: Equatable {
    let title: Bool
    let night: Bool
    let fast: Bool
    let motion: BlurLevel

    init(_ shot: Shot) {
        title = shot.backdrop
        night = !title && shot.game.endless
        fast = shot.menu.settings.fastGraphics
        motion = shot.game.phase == .fighting ? shot.menu.settings.motion : .off
    }
    func environment(_ sky: AssetHandle<Texture2D>, probe: AssetHandle<ImageBasedLighting3D>, options: Launch) -> Environment3D {
        var env = Environment3D()
        env.globalIllumination = .off
        if !options.args.contains("--no-ibl") {
            env.skyboxUsesImageBasedLighting = false
            let intensity = options.option("--ibl", title ? 0.53 : night ? 0.55 : 0.78)
            env.imageBasedLighting = ImageBasedLightingSettings(asset: probe, intensity: intensity)
            if !title && !options.args.contains("--infinite-probe") {
                env.localEnvironmentProbe = LocalEnvironmentProbe3D(
                    capturePosition: [0, 3.2, 0], minimum: [-28, -1.5, -36], maximum: [28, 17, 36])
            }
        }
        env.antiAliasing = fast ? .none : .fxaa
        env.shadows = .init(isEnabled: !options.args.contains("--no-shadows"), cascadeCount: 1, resolution: fast ? 1024 : 2048)
        env.screenSpaceReflection = .init(
            isEnabled: !fast && !title && !options.args.contains("--no-ssr"), maxDistance: 15, stride: 0.39,
            thickness: 0.065, maxSteps: 21, intensity: 0.26)
        env.ambientOcclusion = .init(
            isEnabled: !fast && !options.args.contains("--no-ao"), radius: 0.51, intensity: 1.14, bias: 0.019,
            sampleCount: 10, temporalAccumulation: false)
        env.skybox.texture = night ? nil : sky
        env.skybox.zenithColor = night ? Color(0.06, 0.13, 0.22, 1) : Color(0.23, 0.34, 0.43, 1)
        env.skybox.horizonColor = night ? Color(0.19, 0.29, 0.49, 1) : Color(0.91, 0.48, 0.23, 1)
        env.skybox.groundColor = Color(0.16, 0.08, 0.065, 1)
        env.skybox.intensity = title ? 0.08 : night ? 0.53 : 4
        env.skybox.starfield.isEnabled = night
        env.atmosphere.isEnabled = false
        env.fog = Fog3D(
            isEnabled: true, color: title ? Color(0.019, 0.023, 0.035, 1) : night ? Color(0.076, 0.156, 0.228, 1) : Color(0.239, 0.174, 0.13, 1),
            density: title ? 0.071 : night ? 0.010 : 0.0084, heightFalloff: 0.013, startDistance: title ? 4.1 : 1.5, maximumOpacity: 0.98,
            skyInfluence: 0.37, sunInscattering: title ? 0 : night ? 0.018 : 0.069, sunExponent: 12)
        env.fog.volumetric = .init(isEnabled: !fast && !title && !options.args.contains("--no-volume"),
                                   intensity: 0.26, anisotropy: 0.31, steps: 10, maxDistance: 46)
        env.fog.volumetric.localLightLimit = 0
        if !fast && !title && options.args.contains("--contact") {
            env.contactShadows = ContactShadows3D(isEnabled: true, rayLength: 0.34, thickness: 0.052,
                                                  bias: 0.007, steps: 8, maxDistance: 19)
        }
        env.postProcess.bloom.isEnabled = !options.args.contains("--no-bloom")
        env.postProcess.bloom.threshold = 1.43
        env.postProcess.bloom.intensity = 0.15
        env.postProcess.vignette.intensity = title ? 0.45 : 0.22
        var blur = motion
        if options.test && !title && motion != .off {
            if options.args.contains("--no-blur") { blur = .off }
            if options.args.contains("--strong-blur") { blur = .strong }
        }
        // Native velocity includes rigid, skinned and camera movement. The
        // depth-aware filter precedes our HUD so the beat marks stay sharp.
        env.postProcess.motionBlur = MotionBlur3D(
            isEnabled: blur != .off, shutterAngle: blur == .strong ? 248 : 158,
            maximumVelocity: blur == .strong ? 30 : 15,
            sampleCount: blur == .strong ? 10 : fast ? 5 : 6)
        env.autoExposureEnabled = false
        env.exposureEV = title ? -0.35 : night ? -0.19 : options.option("--ev", -0.39)
        env.saturation = 1.01
        env.contrast = title ? 1.065 : 1.039
        if let n = options.args.firstIndex(of: "--inspect"), options.args.indices.contains(n+1),
            let mode = DebugView3D(rawValue: options.args[n+1]) {
            env.debugView = mode
        }
        return env
    }
}

private struct MovingPart {
    let entity: Entity
    let drive: Int
    let pivot: Vector3
    let rate: Float

    func animate(_ time: Float) {
        let angle: Float
        let axis: Vector3
        switch drive {
        case 1: angle = time * 0.24; axis = [0, 0, 1]
        case 2: angle = time * rate; axis = .right
        case 3: angle = 0.059 * sin(1.17 * time); axis = [0, 0, 1]
        default: angle = 0.006 * sin(1.06 * time); axis = [0, 0, 1]
        }
        let q = Quat(axis: axis, angle: angle)
        let at = pivot - (Transform3D(quat: q) * Vector4(pivot, 1)).xyz
        entity.components[Transform.self] = Transform(rotation: q, position: at)
    }
}

/// All placements of one prop share their vertex, index and material data.
@MainActor private struct Props {
    let entity: Entity
    let item: ScenePart
    let shadows: Bool
    var items: [Mesh3DInstance] = []
    init(_ world: World, _ parent: Entity, _ label: String, _ item: ScenePart, shadows: Bool) {
        self.item = item
        self.shadows = shadows
        entity = world.spawn(label) { Transform() }
        parent.addChild(entity)
    }
    mutating func place(_ p: V, _ q: Quat, _ size: Float) {
        let matrix = Transform3D(translation: p.ada, rotation: q, scale: Vector3(size))
        items.append(Mesh3DInstance(id: UInt64(items.count + 1), transform: matrix))
    }
    mutating func submit() {
        entity.components[Mesh3DInstancesComponent.self] = Mesh3DInstancesComponent(
            mesh: item.mesh, materials: item.surfaces, instances: items, castShadows: shadows)
        items.removeAll(keepingCapacity: true)
    }
}

@MainActor private struct Cast {
    let geometry: ScenePart
    let name: String
    let parent: Entity
    let weapon: Bool
    struct Slot {
        let entity: Entity
        var owner: Int?
        var edge = 0
        var submitted = false
    }
    var slots: [Slot] = []

    mutating func pose(_ world: World, owner: Int, transform: Transform, joints: [Transform3D], edge: Int = 0) throws {
        // Core3D tracks the previous transform by entity. Keep the same slot
        // when an actor moves from the live list into the dissolving list.
        let index = slots.firstIndex { $0.owner == owner } ?? slots.firstIndex { $0.owner == nil } ?? slots.count
        if index == slots.count {
            var mesh = geometry.component
            mesh.castShadows = !weapon
            mesh.receiveShadows = !weapon
            let entity = world.spawn(name + " \(index + 1)") { Transform() }
            entity.components[Mesh3DComponent.self] = mesh
            entity.components[SkinnedMesh3DComponent.self] = FoundryRig.skin(root: entity.id, joints: joints.count)
            parent.addChild(entity)
            slots.append(Slot(entity: entity))
        }
        let entity = slots[index].entity
        if edge != slots[index].edge {
            entity.components[Mesh3DComponent.self]?.materials = [geometry.edges[edge]]
            slots[index].edge = edge
        }
        if slots[index].owner == nil {
            slots[index].owner = owner
            entity.components[Visibility.self] = .visible
        }
        slots[index].submitted = true
        entity.components[Transform.self] = transform
        if var skin = entity.components[SkinnedMesh3DComponent.self] {
            try FoundryRig.apply(joints, to: &skin)
            entity.components[SkinnedMesh3DComponent.self] = skin
        }
    }
    mutating func finish() {
        for i in slots.indices where slots[i].owner != nil {
            if slots[i].submitted {
                slots[i].submitted = false
            } else {
                slots[i].entity.components[Visibility.self] = .hidden
                slots[i].owner = nil
            }
        }
    }
}

@MainActor final class FoundryWorld {
    let camera: Entity
    let options: Launch
    let sky: AssetHandle<Texture2D>
    let probe: AssetHandle<ImageBasedLighting3D>
    let stacks: [V]
    private var style: ViewStyle?
    private var lastLens: Float = -1
    private var cuts: UInt64 = 0
    private var cast: [Cast] = []
    private let demons: [DemonAsset]
    private var machinery: [MovingPart] = []
    private var boxes: [Props] = []
    private var lamps: [Entity] = []
    private let sun, fill, rim, muzzle, hazard, hit: Entity

    init(_ world: World, options: Launch) throws {
        self.options = options
        let surfaces = try FoundrySurfaces(device: RenderEngine.shared.renderDevice)
        demons = try Species.allCases.map { try DemonAsset($0, surfaces: surfaces) }
        sky = AssetHandle(surfaces.sky)
        #if os(WASI)
        probe = AssetHandle(try Self.webProbe())
        #else
        probe = try AssetsManager.loadSync(ImageBasedLighting3D.self, at: Files.base.appendingPathComponent("Foundry/Hall.ibl").absoluteString)
        #endif
        let works = Foundry.build()
        stacks = works.vents
        camera = world.spawn("Gunner", bundle: Camera3D(camera: Camera()))
        let hall = world.spawn("Литейная") { Transform() }
        let actors = world.spawn("Демоны") { Transform() }
        let gear = world.spawn("Оружие") { Transform() }
        let lights = world.spawn("Свет") { Transform() }
        func lamp(_ name: String) -> Entity {
            let item = world.spawn(name) { Transform() }
            lights.addChild(item)
            return item
        }
        sun = lamp("Солнце")
        fill = lamp("Свет небосвода")
        rim = lamp("Контровой свет")
        muzzle = lamp("Выстрел")
        hazard = lamp("Пламя")
        hit = lamp("Попадание")
        let centers: [V] = [
            V(0, 5, 31), V(0, 5, -31), V(-23, 4.8, 0), V(23, 4.8, 0),
            V(6.6, 0.75, -9), V(-6.6, 0.75, -9), V(6.6, 0.75, 9), V(-6.6, 0.75, 9)]
        for (i,p) in centers.enumerated() {
            let fire = lamp("Горн \(i+1)")
            fire.components[Transform.self] = Transform(position: p.ada)
            lamps.append(fire)
        }

        // Separate moving parts only. A single native mesh holds the static
        // architecture with a PBR slot per surface, including the wet floor.
        var drives = [Int: [Int]]()
        for i in stride(from: 0, to: works.indices.count, by: 3) {
            let v = works.vertices[Int(works.indices[i])]
            var group = Int(v.normal.w)
            if group == 2 {
                let z = Int(floor(v.point.z / 8))
                group = 100 + (v.point.x > 0 ? 20 : 0) + z
            }
            drives[group,default:[]].append(i)
        }
        for k in drives.keys.sorted() {
            guard let cells = drives[k] else { continue }
            let name = k == 0 ? "Корпус" : "Механизм \(k)"
            let part = try surfaces.building(works, triangles: cells, name: name)
            let entity = world.spawn(name) { Transform() }
            entity.components[Mesh3DComponent.self] = part.component
            hall.addChild(entity)
            if k != 0 {
                let rotor = k > 50
                let positive = k > 110
                let z = Float(k - (positive ? 120 : 100)) * 8 + 4
                let pivot: Vector3 = rotor ? [0, 6.27, z] : k == 1 ? [0, 11.637, 0] : [-4.07, 19.614, 0]
                let rate: Float = (positive ? 1 : -1) * (0.88 + 0.009 * abs(z))
                machinery.append(MovingPart(entity: entity, drive: rotor ? 2 : k, pivot: pivot, rate: rate))
            }
        }
        for demon in demons {
            cast.append(Cast(geometry: demon.geometry, name: demon.filename, parent: actors, weapon: false))
        }
        for name in ["Mill", "Breaker"] {
            let item = try surfaces.object(Mesh(name), name: name, skinned: true, weapon: true)
            cast.append(Cast(geometry: item, name: name, parent: gear, weapon: true))
        }
        var cinders = Mesh()
        cinders.box(.zero, V(1, 0.72, 0.54), 3, Foundry.black)
        let props = [Mesh.supplyCase(heal: true), Mesh.supplyCase(heal: false), cinders, Mesh.brass()]
        for (i,name) in ["Аптечки", "Патроны", "Шлак", "Гильзы"].enumerated() {
            let item = try surfaces.object(props[i], name: name, skinned: false)
            boxes.append(Props(world, hall, name, item, shadows: i < 2))
        }
        report("FOUNDRY triangles=\(works.indices.count / 3) machinery=\(machinery.count) sky=\(surfaces.sky.width)")
    }

    private func light(_ entity: Entity, _ p: V, _ color: Vector3, _ power: Float, _ range: Float) {
        entity.components[Transform.self] = Transform(position: p.ada)
        entity.components[PointLightComponent.self] = PointLightComponent(
            radiance: color, intensity: power, castShadows: false, range: range)
    }

    private func direct(_ entity: Entity, _ direction: V, _ color: Vector3, _ power: Float, shadows: Bool) {
        let d = -unit(direction)
        entity.components[Transform.self] = Transform(rotation: viewTurn(yaw: atan2(d.x, d.z), pitch: Foundation.asin(d.y)))
        entity.components[DirectionalLightComponent.self] = DirectionalLightComponent(
            radiance: color, intensity: power, castShadows: shadows, shadowDistance: 47,
            shadowBias: 0.00052, shadowSlopeBias: 0.0016)
    }

    private func setup(_ mode: ViewStyle) {
        style = mode
        cuts &+= 1
        camera.components[Environment3D.self] = mode.environment(sky, probe: probe, options: options)
        if var cam = camera.components[Camera.self] {
            cam.temporalUpscaling = mode.fast ? TemporalUpscalingSettings(renderScale: 0.75, resetGeneration: cuts) : nil
            camera.components[Camera.self] = cam
        }
        let day = !mode.night
        direct(sun, V(-0.51, 1, 0.38), day ? [1, 0.83, 0.69] : [0.26, 0.46, 1],
            mode.title ? 0.44 : day ? 5.2 : 3.42, shadows: true)
        direct(fill, V(-0.7, 0.53, -0.5), [0.42, 0.62, 1], mode.title ? 2.18 : day ? 1.58 : 1.56, shadows: false)
        direct(rim, V(0.74, 0.36, 0.61), [1, 0.26, 0.081], mode.title ? 6.1 : 0.60, shadows: false)
        for (i, fire) in lamps.enumerated() {
            let strength: Float = i < 4 ? 265 : 12
            fire.components[PointLightComponent.self] = PointLightComponent(
                radiance: [1, 0.169, 0.027], intensity: mode.title || (mode.fast && i >= 4) ? 0 : strength,
                castShadows: false, range: i < 4 ? 22 : 4.7)
        }
    }

    func update(_ world: World, _ shot: Shot) throws {
        let mode = ViewStyle(shot)
        if mode != style { setup(mode) }
        let time = shot.time
        var g = shot.game
        if mode.title {
            g.player = V(-0.74, 0, 0)
            g.pitch = 0.141
            g.yaw = -0.086
            var actor = Foe(.conductor, V(0.65, -1.59, 3.62), beat: 1000, spawnID: -1)
            actor.heading = -0.66 + sin(time * 0.68) * 0.024
            actor.born = time
            g.foes = [actor]
        }
        let lens = shot.lens
        if lens != lastLens, var cam = camera.components[Camera.self],
            case .perspective(var projection) = cam.projection {
            projection.near = 0.018
            projection.far = 240
            projection.fieldOfView = .radians(2 * Foundation.atan(lens))
            cam.projection = .perspective(projection)
            camera.components[Camera.self] = cam
            lastLens = lens
        }
        let turn = viewTurn(yaw: g.yaw, pitch: g.pitch, roll: shot.roll)
        camera.components[Transform.self] = Transform(rotation: turn, position: g.eye.ada)
        for part in machinery { part.animate(time) }

        for f in g.foes {
            let diff = g.eye - f.center
            let heading: Float = f.heading ?? atan2(diff.x, -diff.z)
            let model = Transform(rotation: Quat(axis: .up, angle: -heading), scale: Vector3(f.kind.size), position: f.p.ada)
            let index = f.kind.rawValue
            let pose = demons[index].pose(f.demonMotion(at: g.beat), hit: limit(f.flash / 0.095, 0, 1))
            var surface = mode.title ? 0 : Burn.birth(f.born)
            if f.kind == .conductor && surface == 0 {
                let glow = mode.title ? 0.5 + 0.48 * sin(time * 2.4) : g.pulse
                surface = Burn.furnace(pulse: glow, warning: f.telegraph)
            }
            try cast[index].pose(world, owner: f.spawnID, transform: model, joints: pose, edge: surface)
        }
        if !mode.title {
            for husk in g.husks {
                let fade = husk.age / husk.duration
                var root = husk.origin
                root.y = max(husk.floor, root.y - husk.age * husk.age * 8.6)
                let scale = husk.species.size
                let pose = demons[husk.species.rawValue].pose(husk.demonMotion, collapse: fade)
                let model = Transform(rotation: Quat(axis: .up, angle: -husk.yaw), scale: Vector3(scale), position: root.ada)
                try cast[husk.species.rawValue].pose(world, owner: husk.spawnID, transform: model,
                                                     joints: pose, edge: Burn.death(fade))
            }
            // Same camera and depth buffer as the world. Place the gun inside
            // the collision capsule. Preserve its framing when changing FOV.
            let shown = g.changing > 0.11 ? 1 - g.gun : g.gun
            let side = 0.26 * lens / 0.63
            let model = Transform(rotation: turn, scale: [side, side, 0.26], position: g.eye.ada)
            try cast[demons.count + shown].pose(world, owner: shown, transform: model,
                                                joints: FoundryRig.weapon(shot, shown: shown))
            for d in g.drops where d.cooldown <= 0 {
                let p = d.p + vertical * (0.73 + sin(time * 3) * 0.09)
                boxes[d.heal ? 0 : 1].place(p, Quat(axis: .up, angle: -time * 1.43), 1)
            }
            for s in g.sparks where s.kind == 2 || s.kind == 3 {
                let phase = s.kind == 3 ? max(0.4, s.life) : s.life
                let q = viewTurn(yaw: -phase * 15, pitch: -phase * 26)
                boxes[s.kind].place(s.p, q, s.width)
            }
        }
        for i in cast.indices { cast[i].finish() }
        for i in boxes.indices { boxes[i].submit() }

        let flare = limit(g.flash / (g.gun == 0 ? 0.045 : 0.081), 0, 1)
        let nearest = g.bolts.min { length(g.eye - $0.p) < length(g.eye - $1.p) }
        let warm: Vector3 = [1, 0.29, 0.047]
        if mode.title {
            light(muzzle, V(-0.81, 2.86, 1.42), [0.48, 0.67, 1], 6.5, 6)
            light(hazard, V(2.77, 3.7, 3.84), warm, 25, 6)
            light(hit, V(0.34, 1.1, 2.7), warm, 1.3, 2.6)
        } else {
            light(muzzle, g.eye + g.gaze * 0.58 + g.right * 0.18, warm,
                flare * (g.steady ? 0.73 : 1.42), 4.7)
            light(hazard, nearest?.p ?? .zero, [1, 0.15, 0.02], nearest == nil ? 0 : 6.4, 5)
            light(hit, g.target - g.gaze * 0.45, warm, g.marker * 46, 3.5)
        }
    }
}

#if os(WASI)
private extension FoundryWorld {
    // The browser mounts all four files before Swift starts. loadSync is
    // unavailable on WASI, where waiting for another fetch would stall the UI.
    static func webProbe() throws -> ImageBasedLighting3D {
        let manifest = try JSONDecoder().decode(ImageBasedLighting3D.Manifest.self, from: Files.read("Foundry/Hall.ibl"))
        guard manifest.version == 1, (2...16).contains(manifest.specularLevels),
              manifest.specular.height.isMultiple(of: manifest.specularLevels)
        else { throw Failure.asset("Foundry/Hall.ibl") }
        func texture(_ map: ImageBasedLighting3D.Map, wrap: Bool) throws -> Texture2D {
            guard (1...4096).contains(map.width), (1...4096).contains(map.height),
                  map.file == URL(fileURLWithPath: map.file).lastPathComponent
            else { throw Failure.asset(map.file) }
            let bytes = try Files.read("Foundry/" + map.file)
            let stride = map.width * 8
            guard bytes.count == stride * map.height else { throw Failure.asset(map.file) }
            let value = Texture2D(descriptor: TextureDescriptor(
                width: map.width, height: map.height, pixelFormat: .rgba_16f, textureUsage: [.read],
                textureType: .texture2D, debugLabel: map.file,
                samplerDescription: SamplerDescriptor(minFilter: .linear, magFilter: .linear,
                    mipFilter: .notMipmapped, addressModeU: wrap ? .repeat : .clampToEdge)))
            bytes.withUnsafeBytes { buffer in
                value.replaceRegion(RectInt(x: 0, y: 0, width: map.width, height: map.height),
                                    withBytes: buffer.baseAddress!, bytesPerRow: stride)
            }
            return value
        }
        return try ImageBasedLighting3D(irradiance: texture(manifest.irradiance, wrap: true),
                                       specular: texture(manifest.specular, wrap: true),
                                       brdf: texture(manifest.brdf, wrap: false),
                                       specularLevels: manifest.specularLevels)
    }
}
#endif

private extension Mesh {
    static func brass() -> Mesh {
        var shell = Mesh()
        let brass = V(1.37, 0.79, 0.21)
        for i in 0..<10 {
            let a = Float(i) * Float.pi / 5
            let b = a + Float.pi / 5
            let x = V(cos(a), sin(a), 0)
            let y = V(cos(b), sin(b), 0)
            for (r, lo, hi) in [(Float(0.15), Float(-0.49), Float(0.49)), (0.18, -0.5, -0.41), (0.11, 0.44, 0.61)] {
                let z0 = V(0, 0, lo)
                let z1 = V(0, 0, hi)
                shell.quad(z0 + x * r, z0 + y * r, z1 + y * r, z1 + x * r, unit(x + y), 3, brass)
            }
        }
        return shell
    }
}
