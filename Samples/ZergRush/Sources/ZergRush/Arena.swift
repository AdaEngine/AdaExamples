import Foundation

typealias V = SIMD3<Float>
typealias F = SIMD4<Float>

func dot(_ a: V, _ b: V) -> Float { (a * b).sum() }
func length(_ a: V) -> Float { sqrt(dot(a, a)) }
func unit(_ a: V) -> V { a / max(0.00001, length(a)) }
func flat(_ a: V) -> V { V(a.x, 0, a.z) }
func limit(_ x: Float, _ low: Float, _ high: Float) -> Float { min(high, max(low, x)) }
let vertical = V(0, 1, 0)

struct Solid: Sendable {
    let center, half: V
    let material: Int
    var top: Float { center.y + half.y }

    init(_ x: Float, _ z: Float, _ w: Float, _ d: Float, _ h: Float, _ id: Int = 1) {
        center = V(x, h / 2, z)
        half = V(w / 2, h / 2, d / 2)
        material = id
    }

    func contains(_ p: V, _ radius: Float) -> Bool {
        abs(p.x - center.x) < half.x + radius && abs(p.z - center.z) < half.z + radius
    }

    func intersect(_ p: V, _ direction: V, padding: Float = 0) -> Float {
        let q = center - p
        let extents = half + V(padding, 0, padding)
        var near: Float = 0
        var far: Float = 180
        for axis in 0..<3 {
            if abs(direction[axis]) < 0.00001 {
                if abs(q[axis]) > extents[axis] { return 180 }
            } else {
                let v = q[axis] / direction[axis]
                let h = extents[axis] / abs(direction[axis])
                near = max(near, v - h)
                far = min(far, v + h)
                if near > far { return 180 }
            }
        }
        return near
    }
}

enum Arena {
    static let entries: [V] = {
        var points = [
            V(0, 0, -6), V(-5, 0, 1), V(6, 0, 1), V(2, 0, 14), V(-5, 0, 16), V(18, 3.8, 0),
            V(-18, 3.8, -6), V(-4, 0, -17), V(9, 0, -16), V(-6, 0, 26), V(0, 0, 0),
        ]
        for side: Float in [-1, 1] {
            for z: Float in [-30, -24, -15, -6, 0, 6, 15, 24, 30] {
                let p = V(side * 13.8, 0, z)
                points.append(p + vertical * ground(p, r: 0.43))
            }
            for x: Float in [-20, -10, 0, 10, 20] {
                let p = V(x, 0, side * 32)
                points.append(p + vertical * ground(p, r: 0.43))
            }
        }
        return points
    }()
    static let pads: [V] = [V(-12, 0, -12), V(12, 0, 12), V(12, 0, -12), V(-12, 0, 12)]
    static let supplies: [V] = [
        V(-3, 0, -7), V(0, 0, 19), V(18, 3.8, 4), V(-18, 3.8, 0),
        V(-8, 0, 0), V(8, 0, 0), V(0, 2.4, -30), V(0, 2.4, 30),
    ]
    static let solids: [Solid] = {
        var list = [
            Solid(0, 36, 54, 2, 18), Solid(0, -36, 54, 2, 18), Solid(-27, 0, 2, 72, 16), Solid(27, 0, 2, 72, 16),
        ]
        for s: Float in [-1, 1] {
            list.append(Solid(s * 19, 0, 8, 35, 3.8, 2))
            list.append(Solid(0, s * 31.5, 23, 7, 2.4, 2))
            for i in 0..<8 {
                list.append(Solid(0, s * (20.5 + Float(i)), 7, 1, 0.3 * Float(i + 1), 2))
            }
            for t: Float in [-1, 1] {
                list.append(Solid(8 * s, 10 * t, 3, 4, 10))
                list.append(Solid(17 * s, 24 * t, 4, 4, 12))
                list.append(Solid(s * 13.8, t * 4, 2.4, 4, 1.9, 2))
                list.append(Solid(s * 11, t * 20, 3.8, 2, 1.2, 2))
                for i in 0..<10 {
                    list.append(Solid(s * 20, t * (27 - Float(i)), 5, 1, 0.38 * Float(i + 1), 2))
                }
            }
        }
        return list
    }()

    static func ground(_ p: V, r: Float = 0.32) -> Float {
        var y: Float = 0
        for b in solids where b.contains(p, r) { y = max(y, b.top) }
        return y
    }

    static func move(_ p: V, _ delta: V, radius: Float = 0.32, step: Float = 0.42) -> V {
        var q = p
        for i in [0, 2] {
            q[i] += delta[i]
            for b in solids where b.top > q.y + step && b.contains(q, radius) {
                q[i] = b.center[i] + (p[i] > b.center[i] ? 1 : -1) * (b.half[i] + radius + 0.001)
            }
        }
        q.x = limit(q.x, -26 + radius, 26 - radius)
        q.z = limit(q.z, -35 + radius, 35 - radius)
        q.y = max(ground(q, r: radius), q.y + delta.y)
        return q
    }

    static func wall(_ p: V, _ d: V) -> Float {
        var hit = d.y < -0.0001 ? -p.y / d.y : 180
        for b in solids { hit = min(hit, b.intersect(p, d)) }
        return hit
    }

    static func canWalk(_ p: V, _ d: V, _ distance: Float) -> Bool {
        let feet = p + vertical * 0.421
        for b in solids where b.top >= feet.y {
            if b.intersect(feet, d, padding: 0.43) < distance { return false }
        }
        return true
    }
}

// One cached field serves the whole pack, including routes around the four piers.
struct Pursuit: Sendable {
    static let width = 53
    static let count = width * 71
    static func index(_ v: V) -> Int {
        Int(limit(v.x.rounded() + 26, 0, 52)) + width * Int(limit(v.z.rounded() + 35, 0, 70))
    }
    static func point(_ i: Int) -> V { V(Float(i % width - 26), 0, Float(i / width - 35)) }
    static let floor = (0..<count).map { Arena.ground(point($0), r: 0.43) }
    // Trace backwards from the target. Stairs allow ascent, drops only descent.
    static let inbound: [[Int]] = (0..<count).map { here in
        let neighbors = [1, -1, width, -width, width + 1, width - 1, 1 - width, -1 - width]
        var result: [Int] = []
        for offset in neighbors {
            let other = here + offset
            guard other >= 0, other < count, abs(here % width - other % width) <= 1,
                floor[other] < 6, floor[here] <= floor[other] + 0.42
            else { continue }
            if abs(offset) > 1 && abs(offset) != width {
                let side = other % width - here % width
                if floor[here + side] > floor[other] + 0.42 || floor[other - side] > floor[other] + 0.42 { continue }
            }
            result.append(other)
        }
        return result
    }

    static func walkCell(_ p: V) -> Int {
        let n = index(p)
        if floor[n] <= p.y + 0.42 && floor[n] < 6 { return n }
        var best = n
        var distance: Float = 100
        for offset in [1, -1, width, -width, width + 1, width - 1, 1 - width, -1 - width] {
            let k = n + offset
            guard k >= 0, k < count, floor[k] < 6, floor[k] <= p.y + 0.42 else { continue }
            let v = point(k) - flat(p)
            if dot(v, v) < distance {
                best = k
                distance = dot(v, v)
            }
        }
        return best
    }
    var next = [Int](repeating: -1, count: count)
    var goal = -1
    mutating func update(_ target: V) {
        let node = Self.walkCell(target)
        guard goal != node else { return }
        goal = node
        next = [Int](repeating: -1, count: Self.count)
        next[node] = node
        var open = [node]
        var i = 0
        while i < open.count {
            let at = open[i]
            i += 1
            for n in Self.inbound[at] where next[n] == -1 {
                next[n] = at
                open.append(n)
            }
        }
    }
    func waypoint(_ p: V, _ target: V) -> V {
        let cell = Self.walkCell(p)
        let n = next[cell]
        guard n >= 0, n != goal else { return target }
        let step = Self.point(n) - flat(p)
        if !Arena.canWalk(p, unit(step), length(step)) { return Self.point(cell) }
        return Self.point(n)
    }
}
