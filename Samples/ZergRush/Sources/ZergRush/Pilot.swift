import Foundation

// Deterministic demo at 60 Hz. Only the normal Combat.tick input path can change the world.
enum Pilot {
    static func controls(_ g: Combat, frame: Int) -> Controls {
        var c = Controls()
        guard g.phase == .fighting else { return c }
        // Start each burst at the closest simulation tick to the music accent.
        let ticks = Int((60 * Rhythm.period).rounded())
        let corrected = frame + Int((60 * Rhythm.lead).rounded())
        let beat = corrected / ticks
        let phase = corrected % ticks
        let forward = unit(flat(g.gaze))
        var lock: Foe?
        var best = -Float.infinity
        var near: Float = 100
        var pack = 0
        var armored = false
        for f in g.foes {
            let delta = f.center - g.eye
            let range = length(delta)
            guard Arena.wall(g.eye, unit(delta)) > range - 0.02 else { continue }
            near = min(near, range)
            if range < 10 { pack += 1 }
            if f.kind == .guardDog && range < 16 { armored = true }
            let facing = dot(g.gaze, unit(delta))
            let tracking = 14 * facing + 6 * max(0, (facing - 0.89) / 0.11)
            let threat = max(0, 7 - range) * 0.7 + 1.5 * f.telegraph
            let priority = tracking + threat - min(range, 32) * 0.68 + (f.kind == .conductor ? 4 : 0)
            if priority > best {
                best = priority
                lock = f
            }
        }

        // Lead the pan by its settling time. Limit turn speed even on a flank.
        let focus: V
        if let f = lock {
            let relative = f.direction * f.strideSpeed - g.velocity
            focus = f.center - g.eye + vertical * f.kind.size * 0.19 + relative * 0.11
        } else {
            focus = V(0, 1.9, 0) - g.eye
        }
        let bearing = atan2(dot(focus, g.right), dot(focus, forward))
        let elevation = atan2(focus.y, max(1.7, length(flat(focus)))) - g.pitch
        let pan = lock == nil ? Float(0.014) : 0.032
        let follow = g.frag ? 1 - g.marker / 0.13 : 1
        c.look.x = follow * limit(bearing * 0.14, -pan, pan)
        c.look.y = follow * limit(elevation * 0.14, -0.021, 0.021)

        // Keep a moving firing lane through the open nave, stepping back when crowded.
        let p = g.player
        let x: Float = 4.7
        let z: Float = 19
        let orbit = V(p.x / x, 0, p.z / z)
        let tangent = unit(V(-orbit.z, 0, orbit.x * (z / x)))
        let radial = unit(V(orbit.x * (z / x), 0, orbit.z))
        var wish = tangent - radial * limit((length(orbit) - 1) * 2.1, -1.2, 1.2)
        if let f = lock {
            let delta = flat(f.center - p)
            wish += unit(delta) * limit((length(delta) - 10) * 0.1, -0.58, 0.4)
            // Peel off before running through a target and having to reverse the camera.
            if length(delta) < 10 && dot(unit(delta), tangent) > 0.6 { wish -= unit(delta) * 0.85 }
        }
        if near < 4 { wish -= forward * 0.2 }
        let run = unit(wish)
        if frame > 30 {
            c.move = V(dot(run, g.right), 0, dot(run, forward))
            c.jump = phase == 0 && g.onGround && beat % 8 == 4 && (near < 9 || !g.bolts.isEmpty || beat % 24 == 4)
            if phase == 0 && !g.onGround && g.airJump && g.velocity.y < 2 && near < 5 { c.jump = true }
            c.dash =
                phase == 0 && g.dashCD <= 0 && beat % 4 == 2 && (near < 5 || (beat % 12 == 6 && near < 19))
                && Arena.canWalk(p, run, 6)
        }

        // Reload between waves. Keep a heavy volley together through clustered threats.
        if g.loading > 0 || g.changing > 0 { return c }
        if g.nextWave > 0 && g.gun == 1 && g.rounds[1] == Combat.capacity[1] {
            c.swap = true
            return c
        }
        if g.rounds[g.gun] + g.supply[g.gun] == 0 {
            c.swap = g.rounds[1 - g.gun] + g.supply[1 - g.gun] > 0
            return c
        }
        if g.nextWave > 0 || g.rounds[g.gun] == 0 {
            c.reload = g.rounds[g.gun] < Combat.capacity[g.gun] && g.supply[g.gun] > 0
            return c
        }
        guard let f = lock else { return c }
        let heavy = f.kind == .conductor ? f.hp <= 360 : armored || pack >= 2
        if phase == 8 && beat % 8 == 2 && heavy != (g.gun == 1) && g.rounds[1 - g.gun] + g.supply[1 - g.gun] > 0 {
            c.swap = true
            return c
        }
        let delta = f.center - g.eye
        let radius = f.radius + (g.gun == 1 ? min(1.5, length(delta) * 0.1) : 0)
        let axis = dot(delta, g.gaze)
        if phase == 0 && beat > 1 && f.born > 0.55 && axis > 0 && length(delta - g.gaze * axis) < radius * 1.12 {
            c.trigger = true
        }
        if g.gun == 0 && g.lastBeat == beat && phase <= 14 && axis > 0 { c.fire = true }
        return c
    }
}
