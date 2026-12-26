import Foundation

struct Vertex: Sendable {
    var point, normal, tint: F
    init(_ p: V, _ n: V, _ mat: Int, _ rgb: V, _ group: Float = 0) {
        point = F(p, Float(mat))
        normal = F(n, group)
        tint = F(rgb, 1)
    }
}
func cross(_ a: V, _ b: V) -> V {
    V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}
struct Mesh: Sendable {
    var vertices = [Vertex]()
    var indices = [UInt32]()
    var vents = [V]()
    init() {}
    init(_ name: String) throws {
        let data = try Files.read(name + ".mesh")
        guard data.count >= 8 else { throw Failure.asset(name) }
        let count = data.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        let n = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
        let mid = 8 + count * MemoryLayout<Vertex>.stride
        guard count > 0, n > 0, n % 3 == 0, data.count == mid + n * 4 else { throw Failure.asset(name) }
        vertices = Array(unsafeUninitializedCapacity: count) { buf, filled in
            _ = data.copyBytes(to: UnsafeMutableRawBufferPointer(buf), from: 8..<mid)
            filled = count
        }
        indices = Array(unsafeUninitializedCapacity: n) { buf, filled in
            _ = data.copyBytes(to: UnsafeMutableRawBufferPointer(buf), from: mid..<data.count)
            filled = n
        }
        guard indices.allSatisfy({ $0 < count }) else { throw Failure.asset(name) }
    }
    mutating func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ n: V, _ mat: Int, _ rgb: V) {
        let base = UInt32(vertices.count)
        for p in [a, b, c, d] { vertices.append(Vertex(p, n, mat, rgb)) }
        indices += [base, base + 1, base + 2, base, base + 2, base + 3]
    }
    mutating func box(_ p: V, _ size: V, _ mat: Int, _ rgb: V, _ tilt: Float = 0) {
        let x = V(cos(tilt), sin(tilt), 0) * (size.x / 2)
        let y = V(-sin(tilt), cos(tilt), 0) * (size.y / 2)
        let z = V(0, 0, size.z / 2)
        for (u, v, w) in [(x, y, z), (y, z, x), (z, x, y)] {
            let a = p + w
            let b = p - w
            quad(a - u - v, a + u - v, a + u + v, a - u + v, unit(w), mat, rgb)
            quad(b - u - v, b - u + v, b + u + v, b + u - v, -unit(w), mat, rgb)
        }
    }
}

private let dx = V(1, 0, 0)
private let dz = V(0, 0, 1)
private let signs: [Float] = [-1, 1]
private let turn = Float.pi * 2

// FoundryWorld partitions the moving machinery at load time. Local material
// coordinates then remain attached to each rotating or suspended part.
private enum Mechanism: Int {
    case iris = 1
    case exhaust = 2
    case ladle = 3
    case cable = 4
}
private struct Grain {
    var seed: UInt64 = 527
    mutating func next() -> Float {
        seed = seed &* 2_862_933_555_777_941_757 &+ 3_037_000_493
        return Float(seed >> 40) / 16_777_216
    }
}

extension Mesh {
    fileprivate mutating func mark(_ part: Mechanism, from start: Int) {
        let value = Float(part.rawValue)
        for i in start..<vertices.count { vertices[i].normal.w = value }
    }

    fileprivate mutating func tri(_ a: V, _ b: V, _ c: V, _ n: V, _ mat: Int, _ color: V) {
        let start = UInt32(vertices.count)
        for p in [a, b, c] { vertices.append(Vertex(p, n, mat, color)) }
        indices += [start, start + 1, start + 2]
    }

    fileprivate mutating func tube(
        _ a: V, _ b: V, _ r: Float, _ mat: Int, _ rgb: V, _ sides: Int = 10,
        end: Float? = nil, caps: Bool = true, baseCap: Bool = true
    ) {
        let d = b - a
        let axis = unit(d)
        let u = unit(cross(axis, abs(axis.y) < 0.95 ? vertical : dx))
        let v = cross(axis, u)
        let r1 = end ?? r
        var m = u
        for i in 1...sides {
            let angle = Float(i) * turn / Float(sides)
            let n = u * cos(angle) + v * sin(angle)
            let normal = unit(m + n + axis * (2 * (r - r1) / length(d)))
            quad(a + m * r, a + n * r, b + n * r1, b + m * r1, normal, mat, rgb)
            if caps {
                if baseCap { tri(a, a + n * r, a + m * r, -axis, mat, rgb * 0.68) }
                tri(b, b + m * r1, b + n * r1, axis, mat, rgb)
            }
            m = n
        }
    }

    fileprivate mutating func bar(
        _ a: V, _ b: V, _ width: Float, _ depth: Float, _ mat: Int, _ color: V,
        axis: V = dz
    ) {
        let d = unit(b - a)
        let n = unit(cross(d, axis))
        let side = cross(n, d)
        let x = n * (width / 2)
        let z = side * (depth / 2)
        quad(a - x + z, b - x + z, b + x + z, a + x + z, side, mat, color)
        quad(a + x - z, b + x - z, b - x - z, a - x - z, -side, mat, color)
        quad(a - x - z, b - x - z, b - x + z, a - x + z, -n, mat, color * 0.82)
        quad(a + x + z, b + x + z, b + x - z, a + x - z, n, mat, color)
        quad(a - x + z, a + x + z, a + x - z, a - x - z, -d, mat, color)
        quad(b - x - z, b + x - z, b + x + z, b - x + z, d, mat, color)
    }

    // Extruded section of a machined wheel. U and V also set the face normal.
    fileprivate mutating func arc(
        _ center: V, _ u: V, _ v: V, _ inner: Float, _ outer: Float, _ depth: Float,
        _ mat: Int, _ color: V, _ count: Int, start: Float = 0, sweep: Float = turn, gap: Float = 0
    ) {
        let n = cross(u, v)
        let offset = n * depth
        for i in 0..<count {
            let angle = start + sweep * Float(i) / Float(count)
            let end = angle + sweep * (1 - gap) / Float(count)
            let p = u * cos(angle) + v * sin(angle)
            let q = u * cos(end) + v * sin(end)
            let a = center + p * inner
            let b = center + p * outer
            let c = center + q * outer
            let d = center + q * inner
            quad(a, b, c, d, n, mat, color)
            if depth <= 0 { continue }
            let radial = unit(p + q)
            quad(b, c, c - offset, b - offset, radial, mat, color * 0.74)
            quad(a, d, d - offset, a - offset, -radial, mat, color * 0.49)
            if gap > 0 || (sweep < turn && i == 0) {
                quad(a, b, b - offset, a - offset, cross(p, n), mat, color * 0.63)
            }
            if gap > 0 || (sweep < turn && i == count - 1) {
                quad(c, d, d - offset, c - offset, cross(n, q), mat, color * 0.63)
            }
        }
    }

    fileprivate mutating func wire(_ a: V, _ b: V, _ sag: Float, _ radius: Float, _ color: V, _ parts: Int = 12) {
        var p = a
        for i in 1...parts {
            let t = Float(i) / Float(parts)
            let q = a + (b - a) * t - vertical * (sag * 4 * t * (1 - t))
            tube(p, q, radius, 3, color, 5, caps: false)
            p = q
        }
    }

    // The swept wire has one shared ring per station. The rings at x = ±25.8
    // stay exactly fixed at the anchor even during the maximum lateral gust.
    fileprivate mutating func span(_ a: V, _ b: V, _ sag: Float, _ radius: Float, _ color: V) {
        let first = vertices.count
        let sides = 6
        let segments = 22
        for j in 0...segments {
            let t = Float(j) / Float(segments)
            let center = a + (b - a) * t - vertical * (sag * 4 * t * (1 - t))
            let axis = unit(b - a - vertical * (sag * 4 * (1 - 2 * t)))
            for i in 0..<sides {
                let angle = Float(i) * turn / Float(sides)
                let radial = dz * cos(angle) + vertical * sin(angle)
                let normal = unit(radial - axis * dot(radial, axis))
                vertices.append(Vertex(center + radial * radius, normal, 3, color))
                guard j > 0 else { continue }
                let current = UInt32(first + sides * j + i)
                let next = UInt32(first + sides * j + (i + 1) % sides)
                let prev = current - UInt32(sides)
                let adjacent = next - UInt32(sides)
                indices += [prev, current, next, prev, next, adjacent]
            }
        }
        mark(.cable, from: first)
    }

    // Curved stamped vanes share their trailing contour with a folded leading edge.
    // The two radii are inset under the bearings and outside shroud respectively.
    fileprivate mutating func impeller(_ hub: V, _ u: V, _ v: V, primary: Bool, phase: Float) {
        let n = cross(u, v)
        let blades = primary ? 18 : 8
        let slices = primary ? 7 : 5
        let height: Float = primary ? 0.015 : 0.027
        let depth: Float = primary ? 0.021 : 0.033
        let radius: Float = primary ? 2.19 : 0.646
        let tip: Float = primary ? 5.607 : 2.55
        let sweep: Float = primary ? -0.624 : 0.489
        let mat = primary ? 4 : 3
        let leading = primary ? Foundry.rust : Foundry.iron * 1.77
        for i in 0..<blades {
            let alpha = Float(i) * turn / Float(blades) + phase
            let color = Foundry.iron * (i % 3 == 2 ? 0.86 : 1)
            var lastA = V.zero
            var lastB = V.zero
            var lastC = V.zero
            for j in 0...slices {
                let t = Float(j) / Float(slices)
                let r = radius + (tip - radius) * t
                let angle = alpha + sweep * t * (1.46 - 0.46 * t)
                let half = (primary ? 0.107 : 0.179) * (1.08 - t * 0.32 + 0.14 * sin(Float.pi * t))
                let shift = sin(Float.pi * t) * height * 0.25
                let root = hub + n * shift
                let sign: Float = primary ? -1 : 1
                let low = angle - sign * half
                let high = angle + sign * half
                let edge = angle + sign * half * 0.74
                let a = root + (u * cos(low) + v * sin(low)) * r - n * height
                let b = root + (u * cos(edge) + v * sin(edge)) * r + n * height
                let c = root + (u * cos(high) + v * sin(high)) * r + n * (height * 0.73)
                if j > 0 {
                    let middle = unit(cross(a - lastA, lastB - lastA)) * sign
                    let lip = unit(cross(b - lastB, lastC - lastB)) * sign
                    let face = unit(cross(c - lastC, n)) * sign
                    quad(lastA, a, b, lastB, middle, mat, color)
                    quad(lastB, b, c, lastC, lip, 3, leading)
                    quad(lastC, c, c - n * depth, lastC - n * depth, -face, 3, Foundry.black)
                    quad(lastA, a, a - n * depth * 0.34, lastA - n * depth * 0.34, face, 3, Foundry.black)
                    if j == slices {
                        let end = u * cos(angle) + v * sin(angle)
                        quad(a, c, c - n * depth, a - n * depth * 0.34, end, mat, color)
                    }
                }
                lastA = a
                lastB = b
                lastC = c
            }
        }
    }

    // A chipped lip around a paving slab catches light at grazing angles.
    fileprivate mutating func slab(_ p: V, _ width: Float, _ depth: Float, _ lip: Float, _ mat: Int, _ color: V) {
        let a = dx * (width / 2 - lip)
        let b = dz * (depth / 2 - lip)
        if mat == 0 {
            let nx = Int(ceil(width / 0.61))
            let nz = Int(ceil(depth / 0.61))
            let base = UInt32(vertices.count)
            for z in 0...nz {
                let foot = p - a + b * (Float(z * 2) / Float(nz) - 1)
                for x in 0...nx {
                    let q = foot + a * (Float(x * 2) / Float(nx))
                    let tint = color * Foundry.contact(q)
                    vertices.append(Vertex(q, vertical, mat, tint))
                    guard x > 0 && z > 0 else { continue }
                    let d = base + UInt32(z * (nx + 1) + x)
                    let c = d - UInt32(nx + 1)
                    indices += [c - 1, d - 1, d, c - 1, d, c]
                }
            }
        } else {
            quad(p - a - b, p - a + b, p + a + b, p + a - b, vertical, mat, color)
        }
        for (u, v) in [(a, b), (b, a)] {
            for s in signs {
                let edge = p + u * s
                let n = unit(u) * s
                let low = edge + (n - vertical) * lip
                let out = v + unit(v) * lip
                quad(edge - v, edge + v, low + out, low - out, unit(n + vertical), mat, color * 0.67)
            }
        }
    }

    fileprivate mutating func flatPlate(_ p: V, _ w: Float, _ d: Float, _ mat: Int, _ color: V, shear: Float = 0) {
        let a = dx * (0.5 * w)
        let b = dz * (0.5 * d) + dx * shear
        quad(p - a - b, p - a + b, p + a + b, p + a - b, vertical, mat, color)
    }
}

extension Mesh {
    static func supplyCase(heal: Bool) -> Mesh {
        var mesh = Mesh()
        let rubber = Foundry.black * 0.59
        let steel = V(0.82, 0.85, 0.86)
        let shell = heal ? V(0.76, 0.89, 0.84) : V(0.35, 0.39, 0.26)
        let enamel = heal ? V(0.054, 0.91, 0.57) : V(1.33, 0.571, 0.093)
        let light = heal ? V(0.013, 0.97, 0.43) : V(1, 0.427, 0.045)

        // Join clipped profiles to form the pressed shell, rolled edges and gasket.
        func outline(_ p: V, _ u: V, _ v: V, _ x: Float, _ y: Float, _ cut: Float) -> [V] {
            let a = u * x, b = v * y
            let c = u * (x - cut), d = v * (y - cut)
            return [p - c - b, p + c - b, p + a - d, p + a + d,
                    p + c + b, p - c + b, p - a + d, p - a - d]
        }
        func join(_ lower: [V], _ upper: [V], _ color: V) {
            for i in lower.indices {
                let j = (i + 1) % lower.count
                let n = unit(cross(lower[j] - lower[i], upper[i] - lower[i]))
                mesh.quad(lower[i], lower[j], upper[j], upper[i], n, 3, color)
            }
        }
        func cap(_ rim: [V], _ normal: V, _ color: V) {
            for j in 2..<rim.count { mesh.tri(rim[0], rim[j - 1], rim[j], normal, 3, color) }
        }

        let corner: Float = heal ? 0.096 : 0.062
        var rim = outline(vertical * -0.351, dx, -dz, 0.456, 0.302, corner)
        cap(rim.reversed(), -vertical, rubber)
        func band(_ y: Float, _ x: Float, _ z: Float, _ color: V) {
            let next = outline(vertical * y, dx, -dz, x, z, corner)
            join(rim, next, color)
            rim = next
        }
        band(-0.326, 0.504, 0.346, Foundry.iron)
        band(-0.276, 0.504, 0.346, rubber)
        band(-0.254, 0.499, 0.341, steel)
        band(-0.229, 0.467, 0.308, Foundry.iron)
        band(0.178, 0.467, 0.308, shell)
        band(0.191, 0.489, 0.333, steel)
        band(0.208, 0.489, 0.333, rubber)
        band(0.222, 0.508, 0.35, Foundry.iron)
        band(0.281, 0.508, 0.35, enamel)
        band(0.314, 0.472, 0.314, enamel * 1.18)
        cap(rim, vertical, enamel * 0.78)

        // Each face carries a recessed light with a metal bezel. The top mark
        // is offset from the folded handle so a player above it can read it.
        func badge(_ p: V, _ u: V, _ v: V) {
            let n = cross(u, v)
            let base = outline(p, u, v, 0.204, 0.194, 0.044)
            let edge = outline(p + n * 0.016, u, v, 0.193, 0.183, 0.038)
            let face = p + n * 0.012
            let inner = outline(face, u, v, 0.186, 0.176, 0.033)
            join(base, edge, Foundry.iron)
            join(edge, inner, steel)
            cap(inner, n, rubber)
            let lift = n * 0.006
            let origin = face + lift
            func inlay(_ x: Float, _ profile: [(y: Float, half: Float)], groove: Int? = nil) {
                let left = profile.map { origin + u * (x - $0.half) + v * $0.y }
                let right = profile.map { origin + u * (x + $0.half) + v * $0.y }
                let contour = right + left.dropLast(profile.last?.half == 0 ? 1 : 0).reversed()
                join(contour.map { $0 - lift }, contour, enamel)
                for i in 1..<profile.count where profile[i].y > profile[i - 1].y {
                    let a = left[i - 1], b = right[i - 1]
                    if profile[i].half == 0 {
                        mesh.tri(a, b, right[i], n, 6, light)
                    } else if i == groove {
                        mesh.quad(a, b, right[i], left[i], n, 3, rubber)
                    } else {
                        mesh.quad(a, b, right[i], left[i], n, 6, light)
                    }
                }
            }
            if heal {
                inlay(0, [
                    (-0.162, 0.057), (-0.057, 0.057), (-0.057, 0.166),
                    (0.057, 0.166), (0.057, 0.057), (0.162, 0.057),
                ])
            } else {
                for j in -1...1 {
                    inlay(Float(j) * 0.12, [
                        (-0.153, 0.041), (-0.129, 0.041), (-0.118, 0.04),
                        (0.039, 0.04), (0.069, 0.028), (0.161, 0),
                    ], groove: 2)
                }
            }
        }
        badge(V(0, 0.314, 0.079), dx, -dz)
        for s in signs {
            badge(V(0, -0.025, s * 0.308), dx * s, vertical)
            badge(V(s * 0.467, -0.025, 0), -dz * s, vertical)
        }

        // Metal shoes protect the corners. The two straps run from the rear
        // hinge knuckles over the lid to the front draw latches.
        for s in signs {
            let x = s * (heal ? 0.289 : 0.34)
            for z in signs {
                let outward = unit(V(s, 0, z))
                let tangent = cross(vertical, outward)
                let cornerMid = V(s * (0.467 - corner / 2), -0.025, z * (0.308 - corner / 2))
                let foot = outline(cornerMid, tangent, vertical, corner * 0.64, 0.204, 0.017)
                let shoe = outline(cornerMid + outward * 0.023, tangent, vertical, corner * 0.51, 0.187, 0.012)
                join(foot, shoe, steel)
                cap(shoe, outward, Foundry.iron)
                mesh.box(V(x, -0.36, z * 0.217), V(0.162, 0.039, 0.124), 3, rubber)
                mesh.box(V(x, -0.027, z * 0.316), V(0.113, 0.416, 0.028), 3, rubber)
                mesh.box(V(x, -0.029, z * 0.332), V(0.078, 0.409, 0.012), 3, Foundry.iron)
                let bolt = V(x, -0.173, z * 0.337)
                mesh.tube(bolt, bolt + dz * (z * 0.009), 0.022, 3, steel, 6, baseCap: false)
            }
            mesh.box(V(x, 0.317, 0), V(0.124, 0.019, 0.58), 3, Foundry.iron)
            mesh.box(V(x, 0.328, 0), V(0.082, 0.012, 0.527), 3, rubber)
            let hinge = V(x, 0.194, -0.343)
            mesh.box(V(x, 0.164, -0.334), V(0.102, 0.18, 0.038), 3, Foundry.iron)
            mesh.tube(hinge - dx * 0.081, hinge + dx * 0.081, 0.032, 3, steel, 8)
            mesh.tube(hinge - dx * 0.038, hinge + dx * 0.038, 0.037, 3, Foundry.iron, 8)
            let latch = V(x, 0.139, 0.35)
            mesh.box(V(x, 0.197, 0.343), V(0.086, 0.139, 0.034), 3, steel)
            mesh.tube(latch - dx * 0.066, latch + dx * 0.066, 0.023, 3, Foundry.iron, 8)
            let lever = outline(V(x, 0.042, 0.337), dx, vertical, 0.054, 0.103, 0.016)
            let top = outline(V(x, 0.042, 0.365), dx, vertical, 0.045, 0.095, 0.013)
            join(lever, top, Foundry.iron)
            cap(top, dz, steel)
            mesh.box(V(x, 0.045, 0.367), V(0.049, 0.068, 0.008), 3, rubber)
            mesh.box(V(x, -0.025, 0.37), V(0.085, 0.021, 0.012), 3, enamel)
        }

        let grip = V(0, 0.361, -0.17)
        mesh.tube(grip - dx * 0.195, grip + dx * 0.195, 0.024, 3, steel, 8)
        mesh.tube(grip - dx * 0.141, grip + dx * 0.141, 0.033, 3, rubber, 10)
        for s in signs {
            let axle = V(s * 0.187, 0.339, -0.259)
            mesh.box(axle - vertical * 0.014, V(0.073, 0.037, 0.079), 3, Foundry.iron)
            mesh.tube(axle - dx * 0.044, axle + dx * 0.044, 0.024, 3, steel, 8)
            mesh.tube(axle, grip + dx * (s * 0.187), 0.021, 3, Foundry.iron, 8, caps: false)
            let collar = grip + dx * (s * 0.146)
            mesh.tube(collar - dx * 0.011, collar + dx * 0.011, 0.035, 3, steel, 8)
        }
        return mesh
    }
}

enum Foundry {
    static let iron = V(0.35, 0.41, 0.46)
    static let black = V(0.083, 0.097, 0.116)
    static let rust = V(0.72, 0.345, 0.17)
    static let basalt = V(0.5, 0.53, 0.56)
    static let lamp = V(1, 0.35, 0.042)
    static let white = V(0.67, 0.82, 1)
    private static let cast = V(0.24, 0.255, 0.275)
    private static let copper = V(0.71, 0.39, 0.17)
    private static let steel = V(0.68, 0.71, 0.72)
    private static let hazard = V(1.09, 0.59, 0.084)
    private static let cold = V(0.04, 0.68, 1)

    static func build() -> Mesh {
        var m = Mesh()
        m.vertices.reserveCapacity(328000)
        m.indices.reserveCapacity(486000)
        pavement(&m)
        for solid in Arena.solids {
            if solid.top >= 16 {
                m.box(solid.center, solid.half * 2, 1, basalt * 0.86)
            } else if solid.top >= 9 {
                pier(&m, solid)
            } else {
                platform(&m, solid)
            }
        }
        for p in Arena.pads { lift(&m, p) }
        for side in signs {
            flank(&m, side)
            furnace(&m, side)
        }
        encroachment(&m)
        crane(&m)
        skyline(&m)
        return m
    }

    // Clearance and two scales of wind-blown soot baked once into the concrete.
    fileprivate static func contact(_ p: V) -> Float {
        var reach: Float = 12
        for b in Arena.solids {
            let dx = max(0, abs(p.x - b.center.x) - b.half.x)
            let dz = max(0, abs(p.z - b.center.z) - b.half.z)
            let decay = min(1.37, b.top * 0.68)
            reach = min(reach, (dx * dx + dz * dz) / (decay * decay))
        }
        let dark = 0.245 + 0.755 * (1 - exp(-sqrt(reach) * 2.65))
        let sector = sin(p.z * 1.711 + sin(p.x * 0.94) * 1.6) + cos(p.x * 0.83 - p.z * 0.45)
        let dust = 0.86 + sector * 0.087 + 0.075 * cos(p.z * 2.85 + p.x * 4.15)
        return dark * dust
    }

    private static func pavement(_ m: inout Mesh) {
        var noise = Grain()
        m.flatPlate(V(0, -0.032, 0), 54, 72, 3, black)
        let boundaries: [Float] = [-26, -22, -18, -14, -10, -6.58, -4.21, 0, 4.21, 6.58, 10, 14, 18, 22, 26]
        for (left, right) in zip(boundaries, boundaries.dropFirst()) {
            let x = (left + right) * 0.5
            var start: Float = -35
            while start < 34.99 {
                var end = start + 3 + noise.next() * 2
                if end > 33 { end = 35 }
                let p = V(x, 0, (start + end) / 2)
                let exposure = min(1, (26 - abs(x)) * 0.48, (35 - abs(p.z)) * 0.43)
                let tone = V(0.51, 0.54, 0.568) * (0.86 + noise.next() * 0.22) * exposure
                m.slab(p, right - left - 0.017, end - start - 0.021, 0.032, 0, tone)
                start = end
            }
        }
        for s in signs {
            for i in -8...8 {
                let z = Float(i) * 4
                let track = V(s * 4.21, 0.009, z)
                m.flatPlate(track, 0.65, 4, 3, black)
                m.slab(track + vertical * 0.027, 0.48, 3.966, 0.025, 2, iron * 0.8)
                for k in signs {
                    m.flatPlate(track + V(0.19 * k, 0.031, 0), 0.05, 3.9, 3, steel)
                    m.flatPlate(track + V(0, 0.031, 1.79 * k), 0.32, 0.11, 3, black)
                }
                if i % 2 == 0 {
                    m.flatPlate(track + V(0, 0.033, 0), 0.1, 0.94, 6, lamp * 0.43)
                }
                let vent = V(s * 6.58, 0.006, z)
                m.flatPlate(vent, 0.76, 4, 3, black)
                m.flatPlate(vent + vertical * 0.005, 0.44, 3.91, 7, lamp)
                for k in signs {
                    m.slab(vent + V(0.296 * k, 0.032, 0), 0.15, 3.96, 0.019, 4, iron)
                }
                for j in -8...8 {
                    let p = vent + V(0, 0.021, Float(j) * 0.233)
                    m.slab(p, 0.544, 0.134, 0.011, 3, cast)
                }
                if abs(i) == 4 || i == 0 {
                    for j in -4...4 {
                        m.flatPlate(track + V(-s * 0.574, 0, Float(j) * 0.438), 0.337, 0.193, 1, hazard, shear: 0.11)
                    }
                }
            }
        }
        let hub = V(0, 0.014, 0)
        m.tube(.zero, hub, 3.51, 3, black, 64)
        m.arc(hub + vertical * 0.022, dz, dx, 2.77, 3.47, 0.019, 2, iron, 40, gap: 0.036)
        m.arc(hub + vertical * 0.027, dz, dx, 3.35, 3.401, 0, 3, copper, 64)
        m.arc(hub + vertical * 0.017, dz, dx, 2.02, 2.665, 0, 3, cast, 24, gap: 0.052)
        m.arc(hub + vertical * 0.011, dz, dx, 2.704, 2.738, 0, 6, lamp * 0.44, 40, gap: 0.23)
        m.arc(hub + vertical * 0.026, dz, dx, 0.52, 1.94, 0.014, 2, iron, 16, gap: 0.024)
        m.tube(hub, hub + vertical * 0.042, 0.44, 3, copper, 8)
        for i in 0..<40 {
            let a = Float(i) * turn / 40 + 0.0785
            let p = hub + V(cos(a) * 3.103, 0.024, sin(a) * 3.103)
            m.tube(p, p + vertical * 0.022, 0.056, 3, black, 6)
        }

        // Silica slag and broken clinker collect where foot traffic is low.
        for _ in 0..<187 {
            let s: Float = noise.next() > 0.5 ? 1 : -1
            let z = noise.next() * 68 - 34
            let x = s * (24.85 + noise.next() * 1.08)
            let r = noise.next() * 0.12 + 0.03
            let tip = V(x + 0.044, r * (0.64 + noise.next()), z + 0.018)
            m.tube(V(x, -0.03, z), tip, r, 8, basalt * (0.35 + noise.next()), 5, end: r * 0.49, baseCap: false)
        }
        for b in Arena.solids where b.top >= 9 && b.top < 16 {
            for s in signs {
                for t in signs {
                    let foot = V(b.center.x + s * b.half.x, 0, b.center.z + t * b.half.z)
                    for _ in 0..<12 {
                        let r = noise.next() * 0.083 + 0.016
                        let v = V(s * noise.next(), 0, t * noise.next()) * (1.72 - noise.next() * 1.39)
                        let q = foot + v
                        let tip = q + V(noise.next() * r, r * 0.7, noise.next() * r)
                        m.tube(
                            q - vertical * 0.012, tip, r, 8, basalt * (0.29 + noise.next()), 5, end: r * 0.37,
                            baseCap: false)
                    }
                }
            }
        }
    }

    private static func lift(_ m: inout Mesh, _ p: V) {
        m.tube(p, p + vertical * 0.055, 1.785, 3, black, 48, end: 1.689)
        let top = p + vertical * 0.101
        m.arc(top, dz, dx, 1.38, 1.68, 0.045, 3, iron, 24, gap: 0.09)
        m.arc(top, dz, dx, 1.20, 1.335, 0.045, 6, cold, 48)
        m.arc(top, dz, dx, 0.66, 1.145, 0.04, 2, cast, 12, gap: 0.072)
        m.arc(top, dz, dx, 0.535, 0.624, 0, 6, cold * 0.56, 24)
        m.tube(p, top, 0.484, 2, iron, 12)
        for i in 0..<12 {
            let a = Float(i) * turn / 12 + 0.24
            let axis = V(sin(a), 0, cos(a))
            let start = top + axis * 0.75
            m.bar(start, start + axis * 0.321, 0.085, 0.018, 6, cold * 0.63, axis: vertical)
            let at = top + axis * 1.52
            m.tube(at, at + vertical * 0.036, 0.067, 3, black, 6)
        }
    }

    private static func platform(_ m: inout Mesh, _ b: Solid) {
        let c = b.center
        let h = b.half
        let top = c + vertical * h.y
        m.box(c, h * 2, 3, cast)
        if h.z < 0.6 {
            let s: Float = c.z < 0 ? -1 : 1
            let approach = s * (abs(c.x) > 15 ? 1 : -1)
            let lip = top + dz * (approach * 0.49)
            m.slab(top + vertical * 0.026, h.x * 2 - 0.027, 0.98, 0.024, 2, iron)
            m.box(lip - vertical * 0.092, V(h.x * 2 + 0.065, 0.175, 0.085), 4, black)
            m.box(lip - vertical * 0.095, V(h.x * 1.35, 0.032, 0.088), 3, steel)
            for k in signs {
                let x = k * (h.x - 0.345)
                m.box(lip + V(x, -0.072, 0), V(0.42, 0.068, 0.097), 6, white * 0.37)
                m.flatPlate(top + V(x, 0.029, 0), 0.175, 0.931, 1, hazard)
            }
            return
        }
        let count = max(1, Int(round(h.z * 0.72)))
        let step = h.z * 2 / Float(count)
        for i in 0..<count {
            let center = top + V(0, 0.037, Float(i) * step - h.z + step * 0.5)
            m.slab(center, h.x * 2 - 0.033, step - 0.04, 0.038, 2, iron)
            if h.z > 6 {
                for s in signs {
                    m.flatPlate(center + V((h.x - 0.406) * s, 0.007, 0), 0.118, step - 0.113, 1, hazard)
                }
            }
        }
        for y in [Float(0.17), b.top - 0.142] {
            m.box(V(c.x, y, c.z), V(h.x * 2 + 0.136, 0.241, h.z * 2 + 0.134), 3, black)
        }
        for s in signs {
            let nz = V(0, 0, s)
            for (axis, n, span, extent) in [(dx, nz, h.x, h.z), (dz, dx * s, h.z, h.x)] {
                let center = c + n * (extent + 0.032)
                let number = max(1, Int(round(span * 0.665)))
                let width = span * 2 / Float(number)
                let y = h.y - 0.239
                for i in 0..<number {
                    let p = center + axis * (Float(i) * width - span + width * 0.5)
                    let v = axis * (width / 2 - 0.08)
                    m.bar(p - v, p + v, y * 1.91, 0.052, 4, iron, axis: n)
                    m.bar(
                        p - v - vertical * y + n * 0.056, p + v + vertical * y + n * 0.056, 0.126, 0.084, 3, cast,
                        axis: n)
                    m.bar(p - v - vertical * y, p - v + vertical * y, 0.149, 0.15, 3, iron, axis: n)
                    if i % 2 == 0 {
                        let socket = p + vertical * y
                        m.bar(socket - axis * 0.45, socket + axis * 0.45, 0.176, 0.21, 3, black, axis: n)
                        m.bar(
                            socket - axis * 0.301 + n * 0.108, socket + axis * 0.301 + n * 0.108, 0.071, 0.036, 6,
                            lamp * 0.66, axis: n)
                    }
                }
            }
        }
    }

    private static func pier(_ m: inout Mesh, _ b: Solid) {
        let c = b.center
        let h = b.half
        let head = c + vertical * h.y
        let outer = h.y > 5.5
        m.box(c, h * 2, 1, basalt * 0.73)
        for y: Float in [0.26, 0.612, 3.54, b.top - 0.525] {
            m.box(V(c.x, y, c.z), V(h.x * 2 + 0.303, 0.247, h.z * 2 + 0.303), 4, cast)
            m.box(V(c.x, y + 0.139, c.z), V(h.x * 2 + 0.359, 0.057, h.z * 2 + 0.359), 3, iron)
        }
        for s in signs {
            for t in signs {
                let p = c + V(s * (h.x - 0.106), 0, t * (h.z - 0.106))
                m.box(p, V(0.474, h.y * 2, 0.474), 3, black)
                m.box(p + V(0.172 * s, 0, 0.172 * t), V(0.147, h.y * 2, 0.147), 3, iron)
                m.box(V(p.x, 1.623, p.z + 0.241 * t), V(0.084, 1.41, 0.04), 1, hazard)
            }
            let n = dz * s
            let face = c + n * (h.z + 0.038)
            m.box(face, V(h.x * 1.37, h.y * 1.82, 0.079), 3, black)
            for i in -2...2 {
                let foot = V(c.x + Float(i) * 0.37, 0.25, face.z + 0.042 * s)
                let r: Float = i == 0 ? 0.161 : 0.099
                let color = i == 0 ? copper : steel
                m.tube(foot, foot + vertical * (2 * h.y - 0.62), r, 4, color, 9)
                for y: Float in [0.71, 2.24, 5.71, 8.52] {
                    let base = foot + vertical * y
                    m.tube(base, base + vertical * 0.127, r + 0.03, 3, iron, 9)
                }
            }
            for y: Float in [2.83, 6.42] {
                let cage = V(c.x, y, face.z + 0.101 * s)
                m.box(cage, V(h.x * 1.71, 0.56, 0.18), 3, black)
                m.box(cage + n * 0.094, V(1.63, 0.23, 0.028), 6, outer ? lamp * 0.79 : white * 0.67)
                for j in -2...2 {
                    m.box(cage + n * 0.12 + dx * (Float(j) * 0.311), V(0.04, 0.327, 0.025), 3, cast)
                }
            }
            for i in -3...3 {
                let p = V(c.x + s * (h.x + 0.043), 2.063, c.z + Float(i) * 0.387)
                m.box(p, V(0.114, 2.43, 0.245), 4, iron)
                m.box(p + dx * (s * 0.081), V(0.071, 2.31, 0.027), 3, steel)
            }
            // A cast stiffener is keyed into the upper half of the masonry pier.
            let nX = dx * s
            let socket = V(c.x + s * (h.x + 0.026), b.top * 0.625, c.z)
            let relief = socket + nX * 0.078
            let opening = b.top * 0.25 - 0.541
            for t in signs {
                let foot = socket + dz * (t * 1.314)
                let elbow = relief + dz * (t * 0.442)
                m.bar(foot + vertical * opening, elbow, 0.269, 0.147, 3, cast, axis: nX)
                m.bar(foot - vertical * opening, elbow, 0.269, 0.147, 3, cast, axis: nX)
                m.box(foot, V(0.164, opening * 2 + 0.231, 0.119), 3, copper)
            }
            m.tube(socket, relief + nX * 0.072, 0.72, 3, black, 12)
            m.arc(relief + nX * 0.095, -dz * s, vertical, 0.519, 0.676, 0.059, 4, copper, 16, gap: 0.034)
            for i in -1...1 {
                let p = relief + nX * 0.103 + dz * (Float(i) * 0.178)
                m.bar(
                    p - vertical * 0.263 - dz * 0.097, p + vertical * 0.264 + dz * 0.097, 0.082, 0.061, 3, steel,
                    axis: nX)
            }
            for i in 0..<2 {
                let origin = head + V(s * (h.x - 0.534), -0.38, Float(i * 2 - 1) * 1.34)
                let crown = origin + V(s * 0.69, 3.49, 0)
                m.bar(origin, crown, 0.49, 0.63, 4, rust)
                m.tube(crown, crown + V(s * 0.91, 3.9, 0), 0.432, 3, cast, 6, end: 0.039)
            }
        }
        m.box(head, V(h.x * 2 + 0.471, 0.53, h.z * 2 + 0.463), 3, cast)
        m.box(head + vertical * 0.43, V(h.x * 1.89, 0.35, h.z * 1.88), 3, iron)
        let side: Float = c.x > 0 ? 1 : -1
        let anchor = V(side * 26, 18, c.z)
        let spring = head + vertical * 1.819
        m.box(head + vertical * 1.133, V(h.x * 1.519, 1.228, h.z * 1.482), 4, cast)
        m.bar(spring, anchor, 1.45, 1.96, 4, iron)
        for s in signs {
            let offset = dz * s * 0.97
            m.bar(spring + offset, anchor + offset, 0.199, 0.33, 3, steel)
            m.wire(spring + offset, anchor + offset + vertical * 2.7, 1.19, 0.069, black)
        }
        m.tube(spring, spring + vertical * 4.11, 0.929, 3, cast, 12, end: 0.805)
        m.tube(spring + vertical * 4.11, spring + vertical * 4.45, 1.038, 3, copper, 12)
        m.tube(spring + vertical * 4.45, spring + vertical * 4.58, 0.82, 6, lamp, 16)
    }

    // Hot air intake to the west. The east bays carry the cooling lines.
    private static func flank(_ m: inout Mesh, _ s: Float) {
        let n = dx * (-s)
        let hot = s < 0
        for i in -4...4 {
            let z = Float(i) * 8
            let h: Float = i % 2 == 0 ? 22.4 : 18.6
            let p = V(s * 26, 0, z)
            m.box(p + vertical * (h / 2) - n * 0.47, V(1.249, h, 1.49), 4, iron)
            m.box(p + vertical * 7.9 + n * 0.171, V(0.067, 15.8, 0.873), 3, black)
            m.box(p + vertical * 5 + n * 0.222, V(0.049, 7.23, 0.074), 3, copper)
            m.box(p + vertical * 14.9, V(2.03, 0.68, 1.898), 3, iron)
            m.bar(p + vertical * 11.95, p + vertical * 17 + n * 3.13, 0.986, 1.17, 4, rust)
            if i == 4 { continue }
            let bay = p + dz * 4
            let back = bay + vertical * 6.57
            m.box(back, V(0.098, 11.44, 6.46), 3, black)
            let sluice = hot ? i % 3 != 1 : i % 4 == 0
            let glaze = hot ? lamp : white * 0.54
            if sluice {
                let pour = back + n * 0.062
                m.box(pour, V(0.031, 10.33, 4.498), 7, lamp)
                for j in -2...2 {
                    let p = pour + dz * Float(j) + n * 0.037
                    m.box(p, V(0.113, 10.87, 0.454), 3, cast)
                }
                for j in -2...2 {
                    m.box(pour + vertical * (Float(j) * 1.97) + n * 0.132, V(0.081, 0.204, 5.41), 4, iron)
                }
            } else {
                for j in 0..<7 {
                    // Set the supply pipes behind the moving intake and its work light.
                    let foot = bay - n * 0.084 + dz * ((Float(j) - 3) * 0.78)
                    let tint = j % 3 == 0 ? copper : cast
                    m.tube(foot, foot + vertical * 13.9, 0.193, 3, tint, 7, caps: false)
                }
                let hub = bay + vertical * 6.27 + n * 0.189
                let tangent = dz * s
                m.arc(hub, tangent, vertical, 2.64, 3.08, 0.18, 3, iron, 32, gap: 0.026)
                m.arc(hub - n * 0.055, tangent, vertical, 2.35, 2.50, 0, 6, glaze, 32, gap: 0.03)
                let rotor = m.vertices.count
                m.impeller(hub, tangent, vertical, primary: false, phase: Float(i) * 0.283)
                m.tube(hub - n * 0.083, hub + n * 0.048, 0.785, 4, iron, 16, baseCap: false)
                m.arc(hub + n * 0.054, tangent, vertical, 0.503, 0.674, 0, 3, copper, 16, gap: 0.057)
                for j in 0..<3 {
                    let a = Float(j) * turn / 3
                    let bolt = hub + (tangent * cos(a) + vertical * sin(a)) * 0.365 + n * 0.047
                    m.tube(bolt, bolt + n * 0.018, 0.089, 3, steel, 6, baseCap: false)
                }
                m.mark(.exhaust, from: rotor)
            }
            for y: Float in [0.99, 2.47, 9.34, 11.57] {
                m.box(bay + vertical * y + n * 0.134, V(0.229, 0.331, 6.56), 3, black)
            }
            let roof = bay + vertical * 13.7
            m.box(roof, V(2.07, 0.613, 8), 4, cast)
            m.box(roof + n * 0.706 - vertical * 0.34, V(0.13, 0.112, 2.72), 6, glaze)
            m.box(roof + vertical * 1.94, V(2.47, 0.469, 8), 3, iron)
            for j in -3...3 {
                m.box(roof + V(0, 2.712, Float(j)) + n * 1.14, V(0.08, 1.51, 0.08), 3, iron)
            }
            for y: Float in [2.98, 3.45] {
                m.box(roof + vertical * y + n * 1.14, V(0.114, 0.084, 8), 3, rust)
            }
            if i % 2 == 0 {
                let start = p + vertical * 18.77
                for j in -1...1 {
                    let root = start + vertical * (Float(j) * 0.87)
                    m.tube(root, root + dz * 16, 0.376, 4, j == 0 ? rust : iron, 10)
                    for k in 0..<5 {
                        let joint = root + dz * (Float(k) * 3.2)
                        m.tube(joint, joint + dz * 0.25, 0.463, 3, cast)
                    }
                }
                m.wire(start + vertical * 3.37, start + vertical * 3.37 + dz * 16, 3.11, 0.08, black)
            }
        }
    }

    // The intake bears the pressure iris. The other end of the nave is a split blast door.
    private static func furnace(_ m: inout Mesh, _ s: Float) {
        let n = dz * (-s)
        let u = dx * (-s)
        let face = V(0, 0, s * 35)
        let center = face + vertical * 11.637 - n * 0.038
        let live = s > 0
        m.box(center - n * 0.76, V(19.04, 21.56, 1.623), 3, black)
        if live {
            m.tube(center, center + n * 0.087, 6.108, 7, lamp, 64)
            let rotor = m.vertices.count
            m.impeller(center + n * 0.128, u, vertical, primary: true, phase: 0.71)
            m.arc(center + n * 0.17, u, vertical, 1.817, 2.38, 0.065, 3, cast, 48, gap: 0.039)
            for i in 0..<6 {
                let angle = Float(i) * turn / 6 + 0.064
                let bearing = center + (u * cos(angle) + vertical * sin(angle)) * 2.079 + n * 0.17
                m.tube(bearing, bearing + n * 0.044, 0.124, 3, steel, 6, baseCap: false)
            }
            m.mark(.iris, from: rotor)
            m.arc(center + n * 0.175, u, vertical, 1.632, 1.721, 0, 6, lamp, 48)
            m.tube(center + n * 0.082, center + n * 0.196, 1.462, 3, black, 20)
            m.arc(center + n * 0.199, u, vertical, 0.72, 1.208, 0, 4, rust, 12, gap: 0.07)
            m.tube(center + n * 0.197, center + n * 0.222, 0.606, 6, V(1, 0.624, 0.21), 24)
            for (r1, r2, z, id, tint, sides) in [
                (Float(5.34), Float(5.81), Float(0.159), 3, iron, 48),
                (5.83, 6.04, 0.185, 6, lamp, 48),
                (6.09, 7.36, 0.209, 4, rust, 32),
                (7.47, 7.63, 0.166, 3, steel, 48),
                (7.70, 8.52, 0.215, 3, cast, 32),
            ] {
                m.arc(center + n * z, u, vertical, r1, r2, z - 0.058, id, tint, sides, gap: 0.039)
            }
            for i in 0..<32 {
                let a = Float(i) * turn / 32 + 0.094
                let v = u * cos(a) + vertical * sin(a)
                let bolt = center + v * 6.66 + n * 0.218
                m.tube(bolt, bolt + n * 0.046, 0.176, 3, steel, 6)
                if i % 2 == 0 {
                    m.bar(center + v * 7.26 + n * 0.237, center + v * 8.83 + n * 0.237, 0.452, 0.081, 3, iron)
                }
            }
        } else {
            for sign in signs {
                let slab = center + dx * (sign * 4.113) + n * 0.098
                m.box(slab, V(8.078, 16.75, 0.072), 4, cast)
                for j in -3...3 {
                    let p = slab + vertical * (Float(j) * 2.21) + n * 0.048
                    m.box(p, V(7.958, 0.161, 0.05), 3, iron)
                    m.box(p + vertical * 0.21, V(6.414, 0.088, 0.051), 3, black)
                }
                m.bar(slab + V(sign * 3.077, 7.2, 0.078), slab + V(-sign * 3.623, 1.311, 0.078), 0.874, 0.115, 3, iron)
                m.bar(
                    slab + V(sign * 3.077, -7.2, 0.078), slab + V(-sign * 3.623, -1.311, 0.078), 0.874, 0.115, 3, iron)
                m.box(slab + dx * (sign * 3.63) + n * 0.071, V(0.358, 16.66, 0.104), 1, hazard)
                m.box(slab + dx * (-sign * 3.91) + n * 0.089, V(0.105, 16.28, 0.051), 6, lamp * 0.72)
            }
            m.tube(center + n * 0.218, center + n * 0.253, 3.546, 3, black, 24)
            m.arc(center + n * 0.26, u, vertical, 2.75, 3.429, 0, 4, copper, 16, gap: 0.103)
            m.arc(center + n * 0.261, u, vertical, 2.46, 2.54, 0, 6, white, 32, gap: 0.15)
            for j in -2...2 {
                let p = center + n * 0.271 + dx * (Float(j) * 0.63)
                m.box(p, V(0.31, 3.04 - abs(Float(j)) * 0.46, 0.023), 3, steel, 0.32)
            }
        }

        // A stepped masonry archivolt carries the end wall above the molten chamber.
        m.arc(center + n * 0.8, u, vertical, 8.77, 10.92, 2.8, 1, basalt, 28, sweep: Float.pi, gap: 0.016)
        m.arc(center + n * 1.1, u, vertical, 8.72, 9.12, 0.4, 3, copper, 40, sweep: Float.pi, gap: 0.019)
        for t in signs {
            let foot = face + dx * (t * 9.85)
            m.box(foot + vertical * 5.83, V(2.054, 11.66, 0.477), 1, basalt)
            for j in 0..<8 {
                let p = foot + vertical * (Float(j) * 1.325 + 0.622) + n * 0.246
                m.box(p, V(1.947, 1.206, 0.058), 4, iron)
            }
            for j in 0..<3 {
                let base = face + dx * (t * (12.605 + Float(j) * 4.85))
                let height: Float = j == 0 ? 31.7 : (j == 1 ? 22.4 : 27.1)
                m.box(base + vertical * (height / 2) - n * 1.728, V(3.21, height, 3.606), 1, basalt)
                let top = base + vertical * height
                m.box(top, V(3.73, 1.127, 4.173), 4, iron)
                m.tube(top, top + vertical * 6.349, 1.349, 3, cast, 10, end: 0.85)
                m.tube(top + vertical * 6.349, top + vertical * 6.86, 1.055, 3, copper)
                m.tube(top + vertical * 6.861, top + vertical * 6.95, 0.871, 6, lamp * 0.74, 10)
                for k in -1...1 {
                    let p = base + dx * (Float(k) * 0.764) + n * 0.024
                    m.tube(p, p + vertical * height, 0.197, 4, k == 0 ? rust : iron)
                    for h in stride(from: Float(1), to: height, by: 4.71) {
                        let j = p + vertical * h
                        m.tube(j, j + vertical * 0.328, 0.231, 3, steel, 8)
                    }
                }
                let spill = base + dx * (t * 2.319)
                m.box(spill + vertical * 6.14 + n * 0.056, V(1.111, 12.28, 0.114), 7, lamp)
                m.box(spill + vertical * 12.33, V(1.65, 0.629, 0.57), 4, black)
                for k in 0..<4 {
                    m.box(spill + vertical * (Float(k) * 3.322 + 0.8) + n * 0.131, V(1.478, 0.148, 0.11), 4, cast)
                }
                if j == 0 {
                    m.bar(top - vertical * 6.29 + n * 0.17, center + vertical * 8.77 + n * 0.17, 1.068, 1.32, 4, iron)
                    m.wire(top, center + vertical * 12.23, 3.91, 0.107, black)
                }
            }
            let pinnacle = center + V(t * 2.331, 11.58, 0)
            m.bar(
                pinnacle - dx * t * 1.71 - vertical * 1.202, pinnacle + dx * t * 2.46 + vertical * 4.73, 0.795, 1.77, 3,
                copper)
            m.bar(
                pinnacle - dx * t * 1.67 - vertical * 1.18 + n * 0.898,
                pinnacle + dx * t * 2.46 + vertical * 4.733 + n * 0.898, 0.109, 0.067, 6, lamp)
        }
        m.box(center + vertical * 11.35, V(5.567, 2.105, 2.96), 4, cast)
    }

    private static func encroachment(_ m: inout Mesh) {
        // The casting bays sit in a fracture. Exposed strata break up the roofline.
        var grain = Grain(seed: 227)
        for side in signs {
            for (z, w, h) in [(Float(29), Float(12), Float(34)), (-14, 8, 26), (-30, 9, 38)] {
                let center = V(side * 34.8, 0, z)
                for k in -7...7 {
                    let x = side * grain.next() * 3.32
                    let foot = center + V(x, 0, Float(k) * w / 14)
                    let peak =
                        foot
                        + V(
                            -side * (8.21 + grain.next() * 4.35), h * 0.67 + grain.next() * 8.69,
                            grain.next() * 4.13 - 2)
                    let elbow = foot + (peak - foot) * 0.59
                    let tint = basalt * (0.34 + grain.next() * 0.72)
                    let size = 1.16 + 1.94 * grain.next()
                    m.tube(foot, elbow, size, 8, tint, 6, end: size * 0.78, baseCap: false)
                    m.tube(elbow - vertical * 0.9, peak, size * 0.79, 8, tint, 7, end: size * 0.49)
                }
            }
        }
    }

    private static func crane(_ m: inout Mesh) {
        // A ladle hangs from a trolley between the two casting cranes.
        let girder = V(0, 20.36, 9.92)
        for s in signs {
            let rail = girder + dz * s * 1.618
            for y: Float in [0, 2.23] {
                m.box(rail + vertical * y, V(53, 0.33, 0.397), 4, rust)
                m.box(rail + vertical * (y + 0.18), V(53, 0.115, 0.655), 3, cast)
            }
            for i in -10..<10 {
                let x = Float(i) * 2.6
                let a: Float = i % 2 == 0 ? 0 : 2.23
                m.bar(rail + V(x, a, 0), rail + V(x + 2.6, 2.23 - a, 0), 0.199, 0.245, 3, iron)
                if i % 2 == 0 { m.box(girder + dx * x, V(0.285, 0.226, 3.297), 3, cast) }
            }
            m.span(rail - dx * 25.8, rail + dx * 25.8, 3.158, 0.074, black)
        }
        let trolley = girder - dx * 4.07
        m.box(trolley, V(4.62, 1.116, 4.119), 3, cast)
        m.box(trolley - vertical * 0.767, V(4.486, 0.513, 3.675), 4, hazard)
        // The four pivots remain recessed inside their fixed sockets over the full swing.
        for side in signs {
            for end in signs {
                let bearing = trolley + V(side * 1.47, -1.093, end * 1.232)
                m.tube(bearing - vertical * 0.086, bearing + vertical * 0.184, 0.204, 3, black, 8)
            }
        }
        let rig = m.vertices.count
        let base = trolley - vertical * 8.34
        for sign in signs {
            for d in signs {
                let h = trolley + V(sign * 1.47, -0.746, d * 1.232)
                let q = base + V(sign * 1.532, 1.819, d * 0.385)
                m.tube(h, q, 0.069, 3, black, 8)
                m.tube(q, q + vertical * 0.58, 0.129, 3, steel, 8)
            }
            let hook = base + dx * (sign * 1.458)
            m.box(hook + vertical * 1.518, V(0.453, 0.885, 1.214), 3, rust)
            m.tube(hook + vertical * 1.523, hook + vertical * 1.523 + dx * sign * 0.371, 0.339, 3, steel)
        }
        m.tube(base, base + vertical * 2.741, 1.151, 4, iron, 20, end: 1.817)
        for i in 0..<18 {
            let a = Float(i) * turn / 18
            let radial = V(sin(a), 0, cos(a))
            let band = base + vertical * 0.211 + radial * 1.217
            let tip = base + vertical * 2.49 + radial * 1.763
            m.bar(band, tip, 0.11, 0.134, 3, cast, axis: radial)
            let stud = band + radial * 0.082 + vertical * 0.061
            m.tube(stud, stud + radial * 0.061, 0.079, 3, iron, 6)
        }
        for y: Float in [0.26, 1.503, 2.46] {
            let r = 1.316 + y * 0.244
            m.tube(base + vertical * y, base + vertical * (y + 0.154), r, 3, black, 20)
        }
        m.tube(base + vertical * 2.74, base + vertical * 2.761, 1.591, 7, lamp, 24)
        m.tube(base - vertical * 0.103, base + vertical * 0.04, 1.202, 3, black, 20)
        m.tube(base - vertical * 0.111, base - vertical * 0.103, 0.827, 7, lamp, 16)
        for j in -2...2 {
            let p = base + V(Float(j) * 0.324, -0.133, 0)
            m.box(p, V(0.103, 0.123, 1.81), 3, cast)
        }
        m.mark(.ladle, from: rig)
        // A bank of cable hangers rests on the raised return pipe rack.
        for side in signs {
            let post = V(26 * side, 18.19, -24)
            let elbow = V(26 * side, side < 0 ? 20.86 : 23.31, -24)
            let tip = elbow + dz * 3.89
            m.bar(post, elbow, 0.54, 0.75, 3, cast)
            m.bar(elbow, tip, 0.35, 0.75, 4, iron, axis: dx)
            m.bar(post, tip, 0.172, 0.253, 3, cast, axis: dx)
        }
        for i in 0..<5 {
            let a = V(-25.8, 18.653 + Float(i) * 0.356, -23.842 + Float(i) * 0.691)
            let b = V(25.8, 22.58, -22.913 + Float(i) * 0.53)
            for end in [a, b] {
                let high: Float = end.x < 0 ? 20.86 : 23.31
                m.tube(end, V(end.x, high, end.z), 0.075, 3, iron, 6, caps: false)
                m.tube(end - vertical * 0.14, end + vertical * 0.14, 0.211, 3, cast, 8)
            }
            m.span(a, b, 3.534 + Float(i % 3) * 1.488, i == 0 ? 0.142 : 0.067, black)
        }
    }

    private static func skyline(_ m: inout Mesh) {
        var grain = Grain()
        for i in 0..<95 {
            let a = Float(i) * 2.39996
            let radius = 57 + grain.next() * 44
            let p = V(sin(a), 0, cos(a)) * radius
            let h = 16 + grain.next() * 38 + 12 * sin(a * 5)
            let slope = V(grain.next() * 9 - 3, h, grain.next() * 8 - 4)
            let color = basalt * (0.62 + 0.46 * grain.next())
            let size = 8 + grain.next() * 10
            // Stacked, offset fracture planes break up the caldera silhouette.
            let ledge = p + slope * 0.56
            let peak = p + slope
            m.tube(p, ledge, size, 8, color, 7, end: size * 0.743, baseCap: false)
            m.tube(ledge - vertical * 1.62, peak, size * 0.71, 8, color, 6, end: size * 0.197)
            for _ in 0..<3 {
                let foot = p + V(grain.next() - 0.5, 0, grain.next() - 0.5) * size * 1.3
                let tip = foot + slope * (0.51 + grain.next() * 0.547)
                m.tube(
                    foot, tip, size * 0.352, 8, color * (0.63 + grain.next() * 0.346), 6, end: size * 0.142,
                    baseCap: false)
            }
        }
        for i in 0..<12 {
            let a = Float(i) * turn / 12 + 0.091
            let p = V(sin(a), 0, cos(a)) * 51
            let height = 37 + grain.next() * 24
            let peak = p + vertical * height
            m.vents.append(peak + vertical * 1.79)
            m.tube(p, peak, 3.359, 4, iron, 12, end: 2.101)
            for j in 0..<3 {
                let ring = peak - vertical * (Float(j) * 4.13)
                m.tube(ring, ring + vertical * 0.824, 2.666, 3, cast, 12)
            }
            m.tube(peak + vertical * 0.824, peak + vertical * 1.791, 1.966, 6, lamp * 0.72, 12)
            for s in signs {
                let root = p + dx * s * 3.519
                m.tube(root, root + vertical * (height * 0.83), 0.637, 4, copper, 7)
            }
        }
    }
}
