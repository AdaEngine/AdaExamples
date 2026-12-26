import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Math
import func Math.sin
import func Math.cos

extension SIMD3 where Scalar == Float {
    var ada: Vector3 { [x, y, z] }
}

struct ScenePart {
    let mesh: AdaRender.Mesh
    let surfaces: [Material]
    var edges: [PBRMaterial] = []
    var component: Mesh3DComponent {
        Mesh3DComponent(mesh: mesh, materials: surfaces)
    }
}

/// One object-space field drives alpha testing and an incandescent strip.
/// The main, shadow, and velocity passes all sample native masked PBR.
enum Burn {
    static let steps = 80
    static let heatSteps = 12
    static func furnace(pulse: Float, warning: Float) -> Int {
        let energy = limit(0.29 * pulse + 0.65 * warning, 0, 1)
        let step = Int((energy * Float(heatSteps)).rounded())
        return step > 0 ? steps + step : 0
    }
    static func birth(_ age: Float) -> Int {
        guard age < 0.4 else { return 0 }
        return index(0.86 - age * (0.735 / 0.4))
    }
    static func death(_ fraction: Float) -> Int {
        index(0.125 + 0.76 * fraction)
    }
    private static func index(_ cutoff: Float) -> Int {
        min(steps, max(1, Int((cutoff * Float(steps)).rounded())))
    }
    static func field(_ p: Vector3) -> Float {
        let wave: Float = 0.041 * sin(p.x * 9.1) + 0.032 * sin(p.y * 13.4) + 0.037 * sin(p.z * 15.3)
        let lattice = floor(p.x * 31) * 14.773 + floor(p.y * 31) * 6.52 + floor(p.z * 31) * 8.85
        let noise = sin(lattice) * 184.32
        return limit((0.82 + wave - 0.246 * p.y + 0.133 * (noise - floor(noise))) / 1.12, 0.02, 0.98)
    }
}

/// A second UV set selects metallic/roughness and emission without breaking up
/// skinned meshes into a separate draw for every trim colour. Texture UVs remain
/// in object space so the fine wear moves with the skin.
private struct FinishTable {
    var slots: [SIMD4<UInt8>: Int] = [:]
    var emission = [UInt8]()
    var surface = [UInt8]()

    mutating func index(_ material: Int, _ rgb: V) -> Int {
        let light = material == 6 ? rgb : .zero
        func channel(_ v: Float) -> UInt8 {
            UInt8(limit(pow(max(0, v / 2), 1 / 2.2) * 255 + 0.5, 0, 255))
        }
        let key = SIMD4<UInt8>(channel(light.x), channel(light.y), channel(light.z), UInt8(clamping: material))
        if let n = slots[key] { return n }
        let n = slots.count
        slots[key] = n
        emission += [key.x, key.y, key.z, 255]
        switch material {
        case 2: surface += [255, 104, 141, 255]
        case 3: surface += [255, 81, 194, 255]
        case 4: surface += [255, 117, 153, 255]
        case 5, 8: surface += [255, 105, 10, 255]
        default: surface += [255, 183, 0, 255]
        }
        return n
    }

    func apply(_ m: PBRMaterial, strength: Float) throws {
        func dataMap(_ bytes: [UInt8]) throws -> Texture2D {
            let rgba = AdaRender.Image(width: bytes.count / 4, height: 1, data: Data(bytes))
            var settings = TextureImportSettings()
            settings.generateMipmaps = false
            settings.purpose = .data
            return Texture2D(descriptor: try settings.prepare(rgba).descriptor)
        }
        m.metallicFactor = 1
        m.roughnessFactor = 1
        m.metallicRoughnessTexture = try dataMap(surface)
        m.emissiveTexture = try dataMap(emission)
        m.emissiveStrength = strength
        m.textureCoordinates = [0, 1, 0, 0, 1]
    }

    func edgeMaterials(_ source: PBRMaterial) throws -> [PBRMaterial] {
        // The palette occupies columns. Rows encode distance above the burn
        // threshold. The UV transform follows the threshold without re-uploading
        // the mesh, texture or joint palette. Reuse these materials across foes.
        let height = 256
        var pixels = [UInt8]()
        pixels.reserveCapacity(emission.count * height)
        for row in 0..<height {
            let d = (Float(row) + 0.5) * 2 / Float(height) - 1
            let t = limit((d - 0.010) / 0.098, 0, 1)
            let heat = 1 - t * t * (3 - 2 * t)
            let flame: [Float] = [192, 49 + 34 * heat, 8 + 14 * heat]
            for i in emission.indices {
                let c = i % 4
                let base = Float(emission[i])
                pixels.append(c == 3 ? 255 : UInt8(max(base, flame[c] * heat)))
            }
        }
        let atlas = AdaRender.Image(width: emission.count / 4, height: height, data: Data(pixels))
        var settings = TextureImportSettings()
        settings.generateMipmaps = false
        settings.purpose = .data
        settings.sampler = .init(minFilter: .linear, magFilter: .linear, addressModeU: .clampToEdge, addressModeV: .clampToEdge)
        let heat = Texture2D(descriptor: try settings.prepare(atlas).descriptor)
        var result = [source]
        for step in 1...Burn.steps {
            let cutoff = Float(step) / Float(Burn.steps)
            let m = PBRMaterial()
            m.baseColorTexture = source.baseColorTexture
            m.baseColorFactor = source.baseColorFactor
            m.metallicFactor = source.metallicFactor
            m.roughnessFactor = source.roughnessFactor
            m.metallicRoughnessTexture = source.metallicRoughnessTexture
            m.occlusionTexture = source.occlusionTexture
            m.occlusionStrength = source.occlusionStrength
            m.normalTexture = source.normalTexture
            m.normalScale = source.normalScale
            m.emissiveStrength = source.emissiveStrength
            m.emissiveTexture = heat
            m.textureCoordinates = source.textureCoordinates
            m.textureTransforms[4] = PBRTextureTransform(offset: [0, 0.5 - cutoff * 0.5], scale: [1, 0.5])
            m.alphaMode = .mask
            m.alphaCutoff = cutoff
            result.append(m)
        }
        return result
    }
}

private struct AttributeWriter {
    var positions: [Vector3] = []
    var normals: [Vector3] = []
    var uv: [Vector2] = []
    var tangents: [Vector4] = []
    var colors: [Color] = []
    var bones: [Vector4] = []
    var weights: [Vector4] = []
    var finishes: [Int] = []
    var table = FinishTable()
    var ids: [UInt32] = []

    // One chart per face. Selecting axes per smoothed corner lets the UVs
    // jump across a whole texture within a single triangle on a bevel.
    private struct Projection {
        let u, v: V
        let sign: Float
        let key: UInt64

        init(_ normal: V) {
            let x = abs(normal.x), y = abs(normal.y), z = abs(normal.z)
            let side = x > z && x >= y
            let top = y > x && y > z
            u = side ? V(0, 0, 1) : V(1, 0, 0)
            v = top ? V(0, 0, 1) : vertical
            sign = dot(cross(u, v), normal) < 0 ? -1 : 1
            key = (side ? 0 : top ? 2 : 4) + (sign < 0 ? 1 : 0)
        }
    }

    private mutating func append(
        _ value: Vertex, projection: Projection, scale: Float, skinned: Bool, packed: Bool
    ) {
        let p = V(value.point.x, value.point.y, value.point.z)
        let n = unit(V(value.normal.x, value.normal.y, value.normal.z))
        let id = Int(value.point.w)
        var rgb = V(value.tint.x, value.tint.y, value.tint.z)
        let along = projection.u - n * dot(projection.u, n)
        let tangent = unit(dot(along, along) > 0.0001 ? along : cross(projection.v, n) * projection.sign)
        positions.append(p.ada)
        normals.append(n.ada)
        uv.append([dot(p, projection.u) * scale, dot(p, projection.v) * scale])
        tangents.append([tangent.x, tangent.y, tangent.z, projection.sign])
        if skinned {
            bones.append([value.normal.w, 0, 0, 0])
            weights.append([1, 0, 0, 0])
        }
        if packed {
            finishes.append(table.index(id, rgb))
            // The skin and glove material shares the neutral wear map with
            // steel. Match the lighter diffuse base used by the rock projection.
            if id == 5 { rgb *= 1.53 }
            if id == 6 { rgb *= 0.15 }
        }
        colors.append(Color(rgb.x, rgb.y, rgb.z, 1))
    }

    mutating func project(
        _ source: Mesh, faces: some Sequence<Int>, scale: Float, skinned: Bool, packed: Bool
    ) {
        var remap: [UInt64: UInt32] = [:]
        let count = faces.underestimatedCount
        remap.reserveCapacity(min(source.vertices.count, count * 2))
        ids.reserveCapacity(count * 3)
        func xyz(_ p: F) -> V { V(p.x, p.y, p.z) }
        for face in faces {
            let a = source.indices[face], b = source.indices[face + 1], c = source.indices[face + 2]
            let i = source.vertices[Int(a)], j = source.vertices[Int(b)], k = source.vertices[Int(c)]
            let geometric = cross(xyz(j.point - i.point), xyz(k.point - i.point))
            let flip = dot(geometric, xyz(i.normal + j.normal + k.normal)) < 0
            let plane = Projection(flip ? -geometric : geometric)
            // Share all corners on the same signed chart, including UV1,
            // vertex colours, bone indices and weights on the animated assets.
            func index(_ original: UInt32) -> UInt32 {
                let key = (UInt64(original) << 3) | plane.key
                if let mapped = remap[key] { return mapped }
                let next = UInt32(positions.count)
                append(source.vertices[Int(original)], projection: plane, scale: scale, skinned: skinned, packed: packed)
                remap[key] = next
                return next
            }
            let p = index(a), q = index(b), r = index(c)
            ids.append(p)
            ids.append(flip ? r : q)
            ids.append(flip ? q : r)
        }
    }

    func descriptor(_ name: String, burnable: Bool = false) -> MeshDescriptor {
        var d = MeshDescriptor(name: name)
        d.positions = MeshBuffer(positions)
        d.normals = MeshBuffer(normals)
        d.textureCoordinates = MeshBuffer(uv)
        d.tangents = MeshBuffer(tangents)
        let field = burnable ? positions.map(Burn.field) : []
        d.colors = MeshBuffer(burnable ? colors.indices.map { colors[$0].opacity(field[$0]) } : colors)
        if !finishes.isEmpty {
            let n = Float(table.slots.count)
            let uv1: [Vector2] = finishes.indices.map { i in
                [(Float(finishes[i]) + 0.5) / n, burnable ? field[i] : 0.5]
            }
            d[MeshDescriptor.textureCoordinates1] = MeshBuffer(uv1)
        }
        if !bones.isEmpty {
            d[MeshDescriptor.jointIndices] = MeshBuffer(bones)
            d[MeshDescriptor.jointWeights] = MeshBuffer(weights)
        }
        d.indicies = ids
        return d
    }
}

struct FoundrySurfaces {
    let device: RenderDevice
    let maps: [Texture2D]
    let sky: Texture2D

    private let steelColor, steelFinish, floorFinish: Texture2D

    private static func texture(_ source: AdaRender.Image, mip: Bool = true, normal: Bool = false) throws -> Texture2D {
        var settings = TextureImportSettings()
        // The Core3D material shader decodes albedo and emission from sRGB.
        // Leave those bytes encoded and renormalize tangent normals at each mip.
        settings.purpose = normal ? .normal : .data
        settings.generateMipmaps = mip
        settings.sampler = .init(
            minFilter: .linear, magFilter: .linear, mipFilter: .linear, addressModeU: .repeat, addressModeV: .repeat)
        return Texture2D(descriptor: try settings.prepare(source).descriptor)
    }

    static func texture(_ file: String, mip: Bool = true) throws -> Texture2D {
        try texture(AdaRender.Image.decode(from: Files.read(file)), mip: mip, normal: file.hasSuffix("_n.jpg"))
    }

    // The source is north-up. Core3D samples +Y at v=1. The JPG carries cloud
    // coverage, while the actual sky radiance follows the direction of our sun.
    // Encode 0...4 linear radiance with a matching skybox intensity at display.
    private static func eveningSky() throws -> Texture2D {
        let source = try AdaRender.Image.decode(from: Files.read("sky.jpg"))
        guard source.format == .rgba8 else { throw Failure.asset("Sky panorama") }
        let w = source.width, h = source.height
        let light = unit(V(-0.51, 1, 0.38))
        let horizontal: [Float] = (0..<w).map { x in
            let a = ((Float(x) + 0.5) / Float(w) - 0.5) * 2 * Float.pi
            return light.x * cos(a) + light.z * sin(a)
        }
        let encode: [UInt8] = (0...16384).map { k in
            let a = Float(k) / 16384
            let v: Float = a < 0.0031308 ? a * 12.92 : 1.055 * pow(a, 1 / 2.4) - 0.055
            return UInt8(limit(v * 255 + 0.5, 0, 255))
        }
        let cloud: [Float] = (0...255).map { c in
            let f = limit((Float(c) / 255 - 0.25) / 0.75, 0, 1)
            let cover = f * f * (3 - 2 * f)
            return 0.24 + 2.25 * cover * cover
        }
        let glare: [Float] = (0...4096).map { k in
            let n = Float(k) / 4096
            return pow(n, 9) * 2 + pow(n, 430) * 12
        }
        let rgb = Array(source.data)
        var result = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            let b = ((Float(y) + 0.5) / Float(h) - 0.5) * Float.pi
            let vertical = sin(b), radial = cos(b)
            let blend = limit(vertical / 0.69, 0, 1)
            let k = blend * blend * (3 - 2 * blend)
            let twilight = V(0.73, 0.285, 0.079) * (1 - k) + V(0.048, 0.089, 0.136) * k
            for x in 0..<w {
                let i = ((h - 1 - y) * w + x) * 4
                let j = (y * w + x) * 4
                let level = (42 * Int(rgb[i]) + 38 * Int(rgb[i+1]) + 20 * Int(rgb[i+2])) / 100
                let sun = limit(horizontal[x] * radial + vertical * light.y, 0, 1)
                let radiance = twilight * cloud[level] + V(1, 0.55, 0.29) * glare[Int(sun * 4096)]
                result[j] = encode[min(16384, Int(radiance.x * 4096))]
                result[j+1] = encode[min(16384, Int(radiance.y * 4096))]
                result[j+2] = encode[min(16384, Int(radiance.z * 4096))]
            }
        }
        return try texture(AdaRender.Image(width: w, height: h, data: Data(result)), mip: false)
    }

    // Bake the neutral steel and the two linear G=roughness, B=metalness
    // maps once at load. All moving parts and all arena sections share them.
    private static func finishes(_ rust: AdaRender.Image, _ rock: AdaRender.Image) throws -> (Texture2D, Texture2D, Texture2D) {
        guard rust.format == .rgba8, rock.format == .rgba8 else { throw Failure.asset("PBR texture format") }
        func byte(_ value: Float) -> UInt8 { UInt8(limit(value * 255 + 0.5, 0, 255)) }
        let silver: [Float] = (0...255).map { code in
            let v = 0.21 + 0.69 * Float(code) / 255
            return 1.055 * pow(1.16 * v * v, 1 / 2.4) - 0.055
        }
        let grain: [Float] = (0...255).map { code in
            let wear = 0.57 + 0.69 * Float(code) / 255
            return pow(wear / 0.75, 1 / 2.4)
        }
        let source = Array(rust.data)
        var color = source, finish = source
        for y in 0..<rust.height {
            // Three whole repeats keep the finer grain seamless at the tile edges.
            let row = ((3 * y) % rust.height) * rust.width
            for x in 0..<rust.width {
                let i = (y * rust.width + x) * 4
                let fine = Int(source[(row + (3 * x) % rust.width) * 4 + 1])
                let gray = byte(silver[Int(source[i])] * grain[fine])
                color[i] = gray
                color[i + 1] = gray
                color[i + 2] = gray
                finish[i] = 255
                finish[i + 1] = byte(0.25 + 0.25 * Float(source[i + 1]) / 255)
                finish[i + 2] = 194
            }
        }
        let wet: [UInt8] = (0...255).map { code in
            let x = limit((Float(code) / 255 - 0.16) / 0.22, 0, 1)
            return byte(0.24 + 0.42 * x * x * (3 - 2 * x))
        }
        var floor = Array(rock.data)
        for i in stride(from: 0, to: floor.count, by: 4) {
            floor[i + 1] = wet[Int(floor[i])]
            floor[i] = 255
            floor[i + 2] = 10
        }
        return try (
            texture(AdaRender.Image(width: rust.width, height: rust.height, data: Data(color))),
            texture(AdaRender.Image(width: rust.width, height: rust.height, data: Data(finish))),
            texture(AdaRender.Image(width: rock.width, height: rock.height, data: Data(floor)))
        )
    }

    init(device: RenderDevice) throws {
        self.device = device
        let rust = try AdaRender.Image.decode(from: Files.read("rusty_metal_04.jpg"))
        let rock = try AdaRender.Image.decode(from: Files.read("dark_rock_02.jpg"))
        (steelColor, steelFinish, floorFinish) = try Self.finishes(rust, rock)
        maps = try [
            Self.texture("concrete_floor_damaged_01.jpg"), Self.texture("concrete_floor_damaged_01_n.jpg"),
            Self.texture("concrete_wall_004.jpg"), Self.texture("concrete_wall_004_n.jpg"),
            Self.texture("metal_plate.jpg"), Self.texture("metal_plate_n.jpg"),
            Self.texture(rust), Self.texture("rusty_metal_04_n.jpg"),
            Self.texture(rock), Self.texture("dark_rock_02_n.jpg"),
        ]
        sky = try Self.eveningSky()
    }

    // Keep the artists' primary UV, normals and metal/roughness maps. The
    // extra UV and vertex alpha are reserved for the shared Core3D burn mask.
    func demon(_ species: Species, name: String, vertices: [DemonVertex], indices: [UInt32],
               textures: [Data], basis: DemonBasis) throws -> ScenePart {
        let albedo = try AdaRender.Image.decode(from: textures[0])
        let color = try Self.texture(albedo)
        let normal = try Self.texture(AdaRender.Image.decode(from: textures[1]), normal: true)
        let orm = try Self.texture(AdaRender.Image.decode(from: textures[2]))
        var a = AttributeWriter()
        let finish = a.table.index(5, .zero)
        for v in vertices {
            a.positions.append(basis.position(v.position))
            a.normals.append(basis.axis(v.normal))
            a.uv.append([v.uv.x, v.uv.y])
            a.tangents.append(Vector4(basis.axis(v.tangent), v.tangent.w))
            a.colors.append(Color(1, 1, 1, 1))
            a.bones.append([v.joints.x, v.joints.y, v.joints.z, v.joints.w])
            a.weights.append([v.weights.x, v.weights.y, v.weights.z, v.weights.w])
            a.finishes.append(finish)
        }
        a.ids = indices
        let descriptor = a.descriptor(name, burnable: true)
        let mesh = AdaRender.Mesh.generate(from: [descriptor], renderDevice: device)
        func material() -> PBRMaterial {
            let m = PBRMaterial()
            m.baseColorTexture = color
            m.metallicRoughnessTexture = orm
            m.occlusionTexture = orm
            m.occlusionStrength = 0.62
            m.normalTexture = normal
            return m
        }
        let base = material()
        base.textureCoordinates = [0, 0, 0, 0, 1]
        base.emissiveStrength = 6.4
        var variants = try a.table.edgeMaterials(base)
        base.emissiveStrength = 0
        if species == .conductor {
            // The authored colour texture contains the coals between the
            // bars. Restrict radiance to their UV islands, keeping the iron dark.
            let coals = try Self.coals(albedo, geometry: a)
            for level in 0...Burn.heatSteps {
                let glow = level == 0 ? base : material()
                glow.textureCoordinates = [0, 0, 0, 0, 0]
                glow.emissiveTexture = coals
                glow.emissiveFactor = [1.8, 0.34, 0.041]
                glow.emissiveStrength = 0.58 + Float(level) / Float(Burn.heatSteps)
                if level > 0 { variants.append(glow) }
            }
        }
        return ScenePart(mesh: mesh, surfaces: [base], edges: variants)
    }

    private static func coals(_ image: AdaRender.Image, geometry a: AttributeWriter) throws -> Texture2D {
        guard image.format == .rgba8 else { throw Failure.asset("FurnaceKnight albedo") }
        let w = image.width, h = image.height
        let rgb = Array(image.data)
        var mask = [UInt8](repeating: 0, count: w * h * 4)
        func uv(_ i: Int) -> SIMD2<Float> {
            SIMD2(a.uv[i].x * Float(w), a.uv[i].y * Float(h)) - SIMD2(repeating: 0.5)
        }
        func area(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float { u.x * v.y - u.y * v.x }
        func fade(_ lo: Float, _ hi: Float, _ x: Float) -> Float {
            let t = limit((x - lo) / (hi - lo), 0, 1)
            return t * t * (3 - 2 * t)
        }
        // Rasterize the chest once in texture space. This follows the skin
        // through a cast or a stride without a game-specific shader.
        for face in stride(from: 0, to: a.ids.count, by: 3) {
            let i = Int(a.ids[face]), j = Int(a.ids[face + 1]), k = Int(a.ids[face + 2])
            let p = a.positions[i], q = a.positions[j], r = a.positions[k]
            if max(p.y, q.y, r.y) < 1.34 || min(p.y, q.y, r.y) > 1.95 || min(p.z, q.z, r.z) > -0.12 { continue }
            let o = uv(i), b = uv(j), c = uv(k)
            let u = b - o, v = c - o, det = area(u, v)
            if abs(det) < 0.0001 { continue }
            let x0 = max(0, Int(floor(min(o.x, b.x, c.x)))), x1 = min(w - 1, Int(ceil(max(o.x, b.x, c.x))))
            let y0 = max(0, Int(floor(min(o.y, b.y, c.y)))), y1 = min(h - 1, Int(ceil(max(o.y, b.y, c.y))))
            guard x0 <= x1, y0 <= y1 else { continue }
            for y in y0...y1 {
                for x in x0...x1 {
                    let rel = SIMD2(Float(x), Float(y)) - o
                    let s = area(rel, v) / det, t = area(u, rel) / det
                    if s < 0 || t < 0 || s + t > 1 { continue }
                    let pos = p + (q - p) * s + (r - p) * t
                    let front = (1 - fade(0.15, 0.31, abs(pos.x))) * fade(0.12, 0.25, -pos.z)
                    let chest = fade(1.34, 1.53, pos.y) * (1 - fade(1.76, 1.95, pos.y))
                    let idx = (y * w + x) * 4
                    let heat = Float(Int(rgb[idx]) - Int(max(rgb[idx + 1], rgb[idx + 2]))) / 255
                    let energy = front * chest * fade(0.065, 0.24, heat)
                    let luma = UInt8(limit(pow(energy, 1 / 2.2) * 255 + 0.5, 0, 255))
                    mask[idx] = luma
                    mask[idx + 1] = luma
                    mask[idx + 2] = luma
                    mask[idx + 3] = 255
                }
            }
        }
        return try texture(AdaRender.Image(width: w, height: h, data: Data(mask)))
    }

    func object(_ source: Mesh, name: String, skinned: Bool, weapon: Bool = false) throws -> ScenePart {
        var a = AttributeWriter()
        let scale: Float = weapon ? 2.75 : 0.65
        a.project(
            source, faces: stride(from: 0, to: source.indices.count, by: 3),
            scale: scale, skinned: skinned, packed: true)
        let metal = PBRMaterial()
        metal.baseColorTexture = steelColor
        metal.baseColorFactor = weapon ? [1.32, 1.35, 1.41, 1] : [1.08, 1.08, 1.08, 1]
        metal.normalTexture = maps[7]
        metal.normalScale = weapon ? 0.34 : 0.61
        try a.table.apply(metal, strength: weapon ? 4.2 : 6.4)
        let descriptor = a.descriptor(name)
        return ScenePart(mesh: .generate(from: [descriptor], renderDevice: device), surfaces: [metal])
    }

    func building(_ source: Mesh, triangles: [Int], name: String) throws -> ScenePart {
        let materials = Dictionary(grouping: triangles) { i in Int(source.vertices[Int(source.indices[i])].point.w) }
        var descriptors: [MeshDescriptor] = []
        var surfaces: [Material] = []
        for id in materials.keys.sorted() {
            guard let offsets = materials[id], id >= 0 else { continue }
            let scale: Float = id <= 1 ? 0.185 : 0.33
            var a = AttributeWriter()
            a.project(source, faces: offsets, scale: scale, skinned: false, packed: id == 6)
            let m = PBRMaterial()
            let mapID = [0, 2, 4, 6, 6, 8, 0, 6, 8][min(8, id)]
            m.baseColorTexture = maps[mapID]
            m.normalTexture = maps[mapID+1]
            m.metallicFactor = 0.04
            m.roughnessFactor = 0.74
            m.baseColorFactor = [1.34, 1.34, 1.34, 1]
            switch id {
            case 0:
                m.baseColorFactor = [1.03, 1.21, 1.49, 1]
                m.roughnessFactor = 1
                m.metallicFactor = 1
                m.metallicRoughnessTexture = floorFinish
                m.textureTransforms[1] = PBRTextureTransform(scale: [0.27, 0.27])
                m.normalScale = 0.71
            case 2:
                m.metallicFactor = 0.59
                m.roughnessFactor = 0.38
                m.normalScale = 0.71
            case 3, 4:
                if id == 3 { m.baseColorTexture = steelColor }
                m.baseColorFactor = id == 3 ? [1, 1, 1, 1] : [1.19, 1.13, 1.13, 1]
                m.metallicFactor = 1
                m.roughnessFactor = 1
                m.metallicRoughnessTexture = steelFinish
                m.normalScale = 0.71
            case 6:
                m.baseColorTexture = nil
                m.normalTexture = nil
                try a.table.apply(m, strength: 6.5)
            case 7:
                m.emissiveTexture = maps[6]
                m.emissiveFactor = [1, 0.33, 0.06]
                m.emissiveStrength = 9.5
            case 5, 8:
                m.roughnessFactor = 0.6
                m.baseColorFactor = [1.98, 1.95, 1.95, 1]
            default: break
            }
            descriptors.append(a.descriptor(name + " \(id)"))
            surfaces.append(m)
        }
        var models = AdaRender.Mesh.generate(from: descriptors, renderDevice: device).models
        for i in descriptors.indices { models[0].parts[i].materialIndex = i }
        return ScenePart(mesh: AdaRender.Mesh(models: models), surfaces: surfaces)
    }
}
