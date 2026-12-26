import AdaCorePipelines
import Foundation
import struct Math.Vector3

enum Plumes {
    static func make(_ shot: Shot, stacks: [V], aspect: Float) -> [Particle3DSample] {
        let title = shot.backdrop
        var g = shot.game
        if title {
            g.player = V(-0.74, 0, 0)
            g.pitch = 0.141
            g.yaw = -0.086
        }
        let settings = shot.menu.settings
        let roll = shot.roll
        let side = g.right * cos(roll) + g.up * sin(roll)
        let lift = g.up * cos(roll) - g.right * sin(roll)
        var field = Field(
            eye: g.eye, forward: g.gaze, right: side, up: lift, lens: shot.lens, aspect: aspect,
            time: shot.time, fast: settings.fastGraphics,
            heat: (settings.steady ? 0.56 : 1) * (g.endless ? 0.76 : 1))
        field.samples.reserveCapacity(240 + g.sparks.count + g.bolts.count * 10)
        field.cinders()
        if !title {
            if !field.fast { field.exhaust(stacks, night: g.endless) }
            field.launchPads()
            field.combustion(g)
            field.attacks(g)
            if g.flash > 0 && g.changing <= 0 { field.gunfire(g, steady: settings.steady) }
        }
        return field.samples
    }

    // Phases belong to the arena. Turning around or switching graphics presets
    // must not reseed the embers or advance a second simulation clock.
    private struct Ember: Sendable {
        let x, z, height, speed, diameter, phase: Float
        init(_ index: Int) {
            let k = Float(index)
            x = sin(k * 357.17) * 24
            z = sin(k * 17.155) * 31
            height = (k * 11.37).truncatingRemainder(dividingBy: 14)
            speed = 0.55 + 0.46 * sin(k)
            diameter = 0.033 + 0.016 * cos(k * 8)
            phase = k * 4
        }
    }

    private static let embers = (0..<460).map(Ember.init)
    private enum Style: Int { case haze, streak, glow, smoke }

    // Approximate the cross-sections of the four bind meshes. In particular,
    // release ash from each boot and the tips of the horns, not the gap between.
    private static func surface(_ kind: Species, height h: Float, x: Float, z: Float) -> V {
        let sign: Float = x < 0 ? -1 : 1
        let armored = kind == .guardDog || kind == .conductor
        if h < 0.4 {
            let depth: Float = kind == .seer ? 0.32 : (h < 0.2 ? -0.07 : 0.074)
            return V(sign * (0.32 + z * 0.08), h, depth + 0.16 * z)
        }
        if h < 1.65 && abs(x) > 0.73 {
            let reach: Float = armored ? 0.88 : 0.78
            let depth = min(0, (h - 1.12) * 0.68) - 0.09
            return V(reach * x, h, depth + 0.15 * z)
        }
        if h < 0.91 { return V(sign * (0.29 + z * 0.1), h, -0.13 + z * 0.16) }
        if h < 1.65 { return V(x * 0.47, h, -0.084 + z * 0.3) }
        if kind == .conductor && h > 1.84 {
            let width = max(0.44, 1.26 - (h - 1.84) * 1.54)
            return V(sign * width * (0.84 + 0.16 * z), h, 0.24 + 0.18 * z)
        }
        if kind == .seer && h > 2.16 {
            let wing = abs(x) > 0.72
            return V(wing ? 1.22 * x : 0.23 * sign, h, wing ? 0.31 : 0.074 + z * 0.16)
        }
        return V(x * (armored ? 0.47 : 0.31), h, -0.18 + 0.26 * z)
    }

    private struct Field {
        let eye, forward, right, up: V
        let lens, aspect, time: Float
        let fast: Bool
        let heat: Float
        var samples = [Particle3DSample]()

        // Core3D uses full diameters. Only streaks have an aspect ratio.
        // The particle node projects their velocity and sorts all styles together.
        mutating func emit(
            _ style: Style, _ p: V, _ diameter: Float, _ rgb: V, _ opacity: Float,
            soft: Float = 0.035, angle: Float = 0, ratio: Float = 1, velocity: V = .zero
        ) {
            let delta = p - eye
            let z = dot(delta, forward)
            let reach = diameter * 0.5
            guard z > 0.05, opacity > 0.002, diameter > 0.0001,
                abs(dot(delta, right)) < z * lens * aspect + reach,
                abs(dot(delta, up)) < z * lens + reach
            else { return }
            samples.append(
                Particle3DSample(
                    position: Vector3(p.x, p.y, p.z), size: diameter, color: Vector3(rgb.x, rgb.y, rgb.z),
                    opacity: opacity, rotation: angle, softDistance: soft, style: style.rawValue,
                    aspectRatio: ratio, velocity: Vector3(velocity.x, velocity.y, velocity.z)))
        }

        mutating func cinders() {
            for ash in embers.prefix(fast ? 230 : 460) {
                let height = (ash.height + time * ash.speed).truncatingRemainder(dividingBy: 14)
                let x = ash.x + 0.38 * sin(time * 1.3 + ash.phase)
                let p = V(x, height, ash.z)
                let z = dot(p - eye, forward)
                if z <= 0.7 { continue }
                let fade = min(1, z - 0.7, height, 14 - height)
                emit(.glow, p, ash.diameter, V(4.2, 0.83, 0.055), fade * 0.86)
            }
        }

        mutating func exhaust(_ stacks: [V], night: Bool) {
            // Reserve lit volumetric particles for the distant chimney plumes.
            for (i, stack) in stacks.enumerated() {
                for j in 0..<5 {
                    let seed = Float(i) * 0.672 + Float(j) * 0.2
                    let age = (time * 0.095 + seed).truncatingRemainder(dividingBy: 1)
                    let breeze = V(17 * age + sin(seed * 27 + time), 23, 4 + cos(seed * 12 + time))
                    let density = min(1, age * 22) * (1 - age)
                    emit(
                        .smoke, stack + breeze * age, 4.9 + age * 18, V(0.26, 0.217, 0.193), density * 0.43,
                        soft: 1.4, angle: seed * 3.1 + time * 0.13)
                }
            }

            // Grate steam cools as it rises. Fade before the player crosses a plume.
            for j in 0..<14 {
                let k = Float(j)
                let pressure = sin(k * 4.2 + time * 1.36)
                if pressure <= 0.02 { continue }
                let vent = V(j.isMultiple(of: 2) ? 6.58 : -6.58, 0.04, Float((j * 7) % 13 - 6) * 3.1)
                for n in 0..<3 {
                    let seed = k * 2.7 + Float(n) / 3
                    let age = (time * 0.73 + seed).truncatingRemainder(dividingBy: 1)
                    let p = vent + V(age * 0.32, age * (1.16 + pressure * 0.89), sin(time + seed) * 0.24)
                    let near = limit((length(p - eye) - 2) / 3, 0, 1)
                    let tint = V(0.48 - 0.21 * age, 0.21 + 0.094 * age, 0.12 + 0.22 * age)
                    let color = night ? tint * V(0.47, 0.62, 0.81) : tint
                    let alpha = pressure * min(1, age * 8) * (1 - age) * near
                    emit(.haze, p, 0.77 + age * 0.78, color, 0.19 * alpha, soft: 0.24, angle: seed + time * 0.29)
                }
            }
        }

        mutating func launchPads() {
            for pad in Arena.pads {
                for j in 0..<5 {
                    let angle = time * 2 + Float(j) * 1.257
                    let radial = V(sin(angle), 0, cos(angle))
                    let base = pad + radial
                    let lift = 1 + sin(angle * 2 + time) * 0.17
                    let axis = vertical + radial * 0.083
                    emit(
                        .streak, base + axis * (0.83 * lift), 1.97 * lift, V(0.19, 1.04, 2.35), 0.16,
                        soft: 0.16, ratio: 0.19, velocity: axis)
                    emit(.glow, base + vertical * 0.19, 0.55, V(0.12, 1.12, 3.1), 0.24, soft: 0.12)
                }
            }
        }

        // Keep impact sprays legible at range and leave room for the hit marker
        // when a charging enemy crosses the muzzle.
        mutating func fleck(
            _ style: Style, _ p: V, _ diameter: Float, _ color: V, _ alpha: Float,
            angle: Float = 0, velocity: V = .zero
        ) {
            let d = p - eye
            let z = dot(d, forward)
            guard z > 0.38 else { return }
            let span = z * lens
            let x = dot(d, right), y = dot(d, up)
            let peripheral = min(1, (x * x + y * y) / (span * span * 0.013))
            let fade = min(1, z - 0.38) * (0.36 + 0.64 * peripheral)
            let mist = style == .haze
            let size = limit(diameter, span * (style == .streak ? 0.012 : 0.006), span * (mist ? 0.27 : 0.14))
            let width = limit(span * 0.0038 / size, 0.17, 0.42)
            emit(style, p, size, color, alpha * fade * heat, soft: mist ? 0.14 : 0.018,
                 angle: angle, ratio: style == .streak ? width : 1, velocity: velocity)
        }

        mutating func combustion(_ g: Combat) {
            for foe in g.foes where foe.born < 0.4 || foe.flash > 0 {
                let seed = Float(foe.spawnID) * 1.714
                if foe.born < 0.4 {
                    let delta = eye - foe.center
                    let heading = foe.heading ?? atan2(delta.x, -delta.z)
                    burn(foe.kind, at: foe.p, yaw: heading, seed: seed,
                         age: foe.born, duration: 0.4, drift: foe.direction * foe.strideSpeed)
                }
                if foe.flash > 0 {
                    impact(foe.center, size: foe.kind.size, age: 0.095 - foe.flash, seed: seed, target: g.target)
                }
            }
            for husk in g.husks {
                let seed = husk.origin.x * 2.71 + husk.origin.z * 3.18
                burn(husk.species, at: husk.origin, yaw: husk.yaw, seed: seed,
                     age: husk.age, duration: husk.duration, floor: husk.floor)
                if husk.age < 0.095 {
                    let center = husk.origin + vertical * (1.18 * husk.species.size)
                    impact(center, size: husk.species.size, age: husk.age, seed: seed, target: g.target)
                }
            }
        }

        mutating func burn(
            _ kind: Species, at origin: V, yaw: Float, seed: Float, age: Float, duration: Float,
            drift: V = .zero, floor: Float? = nil
        ) {
            let scale = kind.size
            let forming = floor == nil
            let side = V(cos(yaw), 0, sin(yaw))
            let back = V(-side.z, 0, side.x)
            let height: Float = kind == .seer ? 2.71 : (kind == .conductor ? 2.57 : 2.28)
            let count = kind == .conductor ? 64 : 36
            if forming {
                let pulse = min(1, age * 29) * (1 - age / duration)
                let base = origin + (vertical * 0.12 - back * 0.18) * scale
                for sign: Float in [-1, 1] {
                    let foot = base + side * (sign * 0.26 * scale)
                    fleck(.glow, foot, scale * 0.96, V(4.4, 0.61, 0.043), pulse * 0.68)
                    let dust = foot + (side * sign + vertical * 0.37 - drift * 0.42) * age
                    fleck(.haze, dust, scale * (0.5 + age * 2.7), V(1.1, 0.42, 0.16), pulse * 0.48,
                          angle: seed + sign * (1.6 + age * 1.7))
                }
            }

            // Invert the mask at the brightest part of the burning edge. Each
            // particle leaves a fixed bind height once, independent of frame rate.
            for i in stride(from: 0, to: count, by: fast ? 2 : 1) {
                let u = (Float(i) + 0.5) / Float(count)
                let h = height * (forming ? u : 1 - u)
                let threshold = (0.886 - 0.246 * h) / 1.12 - 0.02
                let release = duration * (forming ? (0.86 - threshold) / 0.735 : (threshold - 0.125) / 0.76)
                let t = age - release
                if t < 0 { break }
                let mist = i.isMultiple(of: 7)
                let life = min(duration - release, duration * (mist ? 0.61 : 0.38))
                if t >= life { continue }
                let phase = seed + Float(i) * 2.4
                let s = sin(phase), c = cos(phase)
                let point = surface(kind, height: h, x: c, z: s)
                var p: V
                if let floor {
                    // Reconstruct FoundryRig's pose at release. Detached ash
                    // keeps its world position while the body rolls backwards.
                    let a = min(1, release / (duration * 0.93))
                    let fall = a * a * (3 - 2 * a)
                    let tilt = fall * 1.08
                    let dy = h * cos(tilt) - point.z * sin(tilt) - fall * 0.24
                    let dz = h * sin(tilt) + point.z * cos(tilt) + fall * 0.22
                    p = origin + (side * point.x + back * dz) * scale
                    let root = max(floor, origin.y - release * release * 8.6)
                    p.y = max(floor + 0.052, root + dy * scale)
                } else {
                    p = origin + (side * point.x + vertical * h + back * point.z) * scale - drift * t
                }
                let f = t / life
                let fade = min(1, t * 90) * (1 - f * f)
                let radial = side * c + back * s
                let noise = sin(phase * 7.3)
                let buoyancy: Float = forming ? 2.5 : 1.54
                let velocity = radial * (1.36 + noise * 0.47) + vertical * (buoyancy - noise * 1.2)
                let drag = 1 / (1 + t * 2.1)
                p += velocity * (t * drag)
                if mist {
                    let color = V(1.58, 0.49, 0.13) * (1 - f) + V(0.21, 0.166, 0.142) * f
                    fleck(.haze, p, scale * (0.36 + 0.86 * f), color, fade * 0.38, angle: phase + t * noise * 3)
                } else {
                    let streak = i.isMultiple(of: 3)
                    let gravity: Float = streak ? 9.81 : 2.4
                    p.y -= 0.5 * gravity * t * t
                    let v = velocity * (drag * drag) - vertical * (gravity * t)
                    let color = V(6.7 - 4.8 * f, 2.24 - 2.02 * f, 0.32 * (1 - f))
                    let diameter = (streak ? 0.11 : 0.066) * (1.12 + noise * 0.24 - 0.35 * f)
                    fleck(streak ? .streak : .glow, p, diameter, color, fade * 0.9, velocity: v)
                }
            }
        }

        mutating func impact(_ center: V, size: Float, age: Float, seed: Float, target: V) {
            // Scattergun pellets share one tracer. Keep secondary hits on their
            // own silhouettes even when the tracer stops at a nearer enemy.
            let normal = unit(eye - center)
            let offset = target - center
            let tangent = offset - normal * dot(normal, offset)
            let across = flat(tangent)
            let local = across * min(1, 0.41 * size / max(0.001, length(across)))
            let contact = center + local + vertical * limit(tangent.y, -0.78 * size, 0.84 * size)
            let secondary = limit((length(offset) / size - 0.96) / 0.28, 0, 1)
            let p = (target + normal * 0.04) * (1 - secondary) + (contact + normal * (0.56 * size)) * secondary
            let f = age / 0.095
            let fade = 1 - f
            fleck(.glow, p, 0.34 + 0.18 * f, V(6.3, 1.46, 0.21), 0.75 * fade * fade)
            fleck(.haze, p + normal * age, 0.24 + 0.59 * f, V(1.2, 0.53, 0.24),
                  0.46 * fade, angle: seed + f * 0.68)
            for i in 0..<(fast ? 2 : 4) {
                let a = seed + Float(i) * 2.4
                let v = V(cos(a), sin(a), cos(a * 2.1)) * 3.4 + normal * 2.7
                fleck(.streak, p + v * age, 0.14 * fade, V(7.4, 3.18, 0.75), 0.91 * fade, velocity: v)
            }
        }

        mutating func attacks(_ g: Combat) {
            for foe in g.foes where foe.telegraph > 0.06 {
                let size = foe.kind.size
                let charge = min(1, foe.telegraph)
                let chest = foe.center + vertical * (size * 0.41)
                let p = chest + unit(eye - chest) * (size * 0.54)
                let extent = min(size * charge, dot(p - eye, forward) * lens * 0.57)
                if extent <= 0 { continue }
                emit(.glow, p, 1.24 * extent, V(3.1, 0.23, 0.024), 0.6 * charge, soft: 0.08)
                emit(.glow, p - forward * 0.012, 0.37 * extent, V(7.5, 1.61, 0.21), 0.94)
                for j in 0..<3 {
                    let a = time * 7 + Float(j) * 2.094
                    let axis = right * cos(a) + up * sin(a)
                    emit(
                        .streak, p + axis * (0.32 * extent), extent * 0.62, V(4.5, 0.45, 0.04), charge * 0.76,
                        ratio: 0.116, velocity: axis)
                }
            }

            for bolt in g.bolts {
                let depth = dot(bolt.p - eye, forward)
                if depth < 0.05 { continue }
                let radius = limit(depth * lens * 0.38, 0.1, 0.49)
                // A white-hot core, a turbulent mantle and a sparse corona.
                // Project the curved edge even when a bolt is heading straight at the camera.
                emit(.glow, bolt.p, radius * 2.45, V(2.84, 0.32, 0.056), 0.19)
                emit(.glow, bolt.p, radius * 1.26, V(3.92, 0.41, 0.037), 0.66)
                let phase = bolt.age * 14 + sin(time * 9) * 0.22
                let rays = fast ? 5 : 9
                for j in 0..<rays {
                    let a = Float(j) * 6.28318 / Float(rays)
                    let wave = 0.5 + 0.5 * sin(a * 2.7 + phase * 1.34)
                    let axis = right * cos(a + phase * 0.26) + up * sin(a + phase * 0.26)
                    let turn = up * cos(a + phase * 0.26) - right * sin(a + phase * 0.26)
                    let p = bolt.p + axis * (radius * (0.25 + 0.12 * wave))
                    emit(.streak, p, radius * (0.59 + wave * 0.81), V(4.81, 0.76, 0.115),
                         0.52, ratio: 0.15 + 0.13 * wave, velocity: axis + turn * 0.51)
                }
                emit(.glow, bolt.p - forward * 0.014, radius * 0.65, V(9, 2.93, 0.58), 1)
                let count = fast ? 4 : 8
                for j in 1...count {
                    let age = Float(j) / Float(count)
                    let delay = 0.104 * age
                    if delay > bolt.age { break }
                    let p = bolt.p - bolt.v * delay
                    let diameter = (0.59 - age * 0.47) * (fast ? 1.26 : 1)
                    emit(.glow, p, diameter, V(3.7, 0.28, 0.025), 0.4 - age * 0.31)
                }
            }

            for spark in g.sparks where spark.kind == 0 || spark.kind == 1 {
                let size = spark.width * min(spark.life * 9, 2)
                let color = spark.kind == 1 ? V(3.2, 0.52, 0.04) : V(5.8, 3.14, 1.17)
                fleck(.streak, spark.p, size * 4.7, color, min(1, spark.life * 12), velocity: spark.v)
            }
        }

        mutating func gunfire(_ g: Combat, steady: Bool) {
            let heavy = g.gun == 1
            let flare = limit(g.flash / (heavy ? 0.081 : 0.045), 0, 1)
            let strength: Float = steady ? 0 : 1
            let sway = sin(g.step) * 0.014 * strength
            let bob = sin(g.step * 2) * 0.008 + sin(time * 2.7) * 0.0026
            let rise = (bob - g.landing * 0.026) * strength
            let kick = g.kick * 0.165
            let barrel: Float = heavy ? 0.91 : 1.04
            let depth = barrel * cos(kick) + 0.084 - g.kick * 0.083
            let offset = right * (0.225 + sway) + up * (barrel * sin(kick) - 0.241 + rise)

            // Match the viewmodel transform. Pull the light toward the eye along
            // the same ray so the barrel and nearby cover cannot clip its centre.
            let scale: Float = 0.26
            let across = scale * lens / 0.63
            let ray = forward * (depth * scale) + offset * across
            let reach = length(ray)
            let clearance = Arena.wall(eye, unit(ray))
            let pull = min(0.934, (clearance - 0.042) / reach)
            guard pull > 0 else { return }
            let center = eye + ray * pull
            let brightness = flare * (steady ? 0.52 : 1)
            let width: Float = heavy ? 0.365 : 0.296
            let span = min(width, length(offset) * 1.5) * (0.39 + 0.61 * flare) * across * pull
            emit(.glow, center, span, V(4.2, 0.98, 0.083), 0.65 * brightness, soft: 0.006)
            emit(.glow, center - forward * 0.002, span * 0.45, V(7.9, 3.07, 0.69), brightness, soft: 0.005)
            for i in 0..<6 {
                let angle = Float(i) * 1.047 + time * 19
                let axis = right * cos(angle) + up * sin(angle)
                let p = center + axis * (span * 0.23)
                emit(
                    .streak, p, span * 0.47, V(5.6, 1.76, 0.27), brightness * 0.82,
                    soft: 0.005, ratio: 0.176, velocity: axis)
            }
            if length(g.target - g.tracerOrigin) > 2 && dot(g.target - center, forward) > 2 {
                tracer(from: center, to: g.target, age: 1 - flare, strength: brightness)
            }
        }

        // Streaks are flat in view space. Subdivide in projected coordinates
        // and interpolate reciprocal depth so the beam stays on its world ray.
        mutating func tracer(from start: V, to target: V, age: Float, strength: Float) {
            let ray = target - start
            let a = start + ray * (age * 0.76) - eye
            let b = start + ray * min(1, age + 0.34) - eye
            let near = 1 / dot(a, forward), far = 1 / dot(b, forward)
            let origin = a * near
            let line = b * far - origin
            let span = length(line)
            if span < 0.001 { return }
            let count = span > 0.06 ? 5 : 2
            for i in 0..<count {
                let u = (Float(i) + 0.5) / Float(count)
                let z = 1 / (near + u * (far - near))
                let p = eye + (origin + line * u) * z
                let size = span * z * 1.58 / Float(count)
                let width = min(0.029, z * lens * 0.005)
                emit(
                    .streak, p, size, V(4.3, 1.74, 0.28), strength * (0.25 + 0.44 * u),
                    soft: 0.012, ratio: min(1, width / size), velocity: line)
            }
        }
    }
}
