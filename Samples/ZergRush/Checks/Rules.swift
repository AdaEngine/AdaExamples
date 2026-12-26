import Foundation

@main struct Trials {
    static func survival() {
        var g = Combat()
        g.start(easy: true, endless: true)
        var lastWave = 0
        for i in 0..<16200 where g.phase == .fighting {
            g.tick(Pilot.controls(g, frame: i), seconds: 1 / 60, music: Double(i) / 60, offset: 0)
            g.cues.removeAll(keepingCapacity: true)
            if g.waveNumber != lastWave {
                lastWave = g.waveNumber
                print(
                    "Survival wave", lastWave, "kills", g.kills, "clock", g.elapsed, "health", g.health, "ammo",
                    g.supply)
            }
        }
        print("Survival", g.phase, "wave", lastWave, "kills", g.kills)
        precondition(g.phase != .cleared && lastWave >= 5 && g.kills > 49 && g.cycles > 0)
        g.start()
        precondition(!g.endless && g.waveNumber == 1 && g.packs.isEmpty && g.health == 100)
    }
    static func pilotRuns() {
        for easy in [true, false] {
            for steady in [true, false] {
                for offset in [-10, 0, 20] {
                    var g = Combat()
                    g.start(easy: easy)
                    g.steady = steady
                    var fired = Set<Int>()
                    var maxHusks = 0
                    var jumps = 0
                    var dashes = 0
                    for i in 0..<9000 where g.phase == .fighting {
                        g.tick(Pilot.controls(g, frame: i), seconds: 1 / 60, music: Double(i) / 60, offset: offset)
                        for event in g.cues {
                            if event.cue == .gun || event.cue == .cannon { fired.insert(g.gun) }
                            if event.cue == .jump { jumps += 1 }
                            if event.cue == .dash { dashes += 1 }
                        }
                        maxHusks = max(maxHusks, g.husks.count)
                        g.cues.removeAll(keepingCapacity: true)
                    }
                    print(
                        "Pilot", easy, steady, offset, g.phase, "seconds", g.elapsed, "kills", g.kills, "dash", dashes,
                        "jump", jumps)
                    precondition(g.phase == .cleared && g.kills == 49 && maxHusks >= 1 && fired.count == 2)
                    precondition(jumps > 0 && dashes > 0 && g.peak > 1 && g.score > 0)
                }
            }
        }
    }
    static func packTests() {
        for crate in Arena.supplies {
            precondition(!Arena.entries.contains { length($0 - crate) < 1.8 }, "Spawn overlaps a crate")
            precondition(abs(Arena.ground(crate) - crate.y) < 0.02, "Floating crate anchor")
        }
        var g = Combat()
        g.start()
        g.foes = [Foe(.hound, V(0, 0, -16.3), beat: 3)]
        g.foes[0].born = 1
        g.beat = 2
        g.updateFoes(0.01)
        precondition(g.foes[0].telegraph > 0 && g.health == 100)
        g.beat = 2.8
        g.updateFoes(0.01)
        precondition(g.foes[0].telegraph > 0.75 && g.health == 100)
        g.player.x = 5
        g.beat = 3
        g.updateFoes(0.01)
        precondition(g.foes[0].telegraph == 0 && g.health == 100, "dodged a committed attack")
        g.start()
        g.gun = 1
        g.foes = [Foe(.hound, V(-0.49, 0, -12), beat: 6), Foe(.hound, V(0.69, 0, -12), beat: 6, spawnID: 1)]
        g.shoot(true)
        precondition(g.kills == 2 && g.chain == 1 && g.rounds[1] == 7)
        precondition(Set(g.husks.map(\.spawnID)) == [0, 1], "Each collapsing opponent keeps its motion history")
        g.start()
        g.wave = 2
        g.foes.removeAll()
        g.spawnWave()
        precondition(g.foes.count == 10 && g.pendingCount == 8)
        g.beat = Double(g.rushBeat) - 0.02
        g.advancePack()
        precondition(g.foes.count == 10)
        g.beat += 0.02
        g.advancePack()
        precondition(g.foes.count == 14 && g.pendingCount == 4 && g.rushBanner > 0)
        precondition(
            g.foes.suffix(4).contains(where: { $0.p.x > 0 }) && g.foes.suffix(4).contains(where: { $0.p.x < 0 }))
        precondition(g.foes.suffix(4).allSatisfy { length($0.p - g.player) > 9 })
        g.start()
        g.wave = 3
        g.foes.removeAll()
        g.spawnWave()
        g.foes[0].hp = 539
        g.beat = 16
        g.advancePack()
        g.advancePack()
        precondition(g.rushBeat == 20 && g.pendingCount == 4)
        g.beat = 20
        g.advancePack()
        precondition(g.pendingCount == 0 && g.foes.count == 14)
    }

    static func routes() {
        var failures = 0
        var trials = 0
        for target in [V(0, 0, 0), V(-18, 3.8, 0), V(18, 3.8, 10), V(0, 2.4, -30), V(25, 0, 27), V(8, 0, -13)] {
            for (index, start) in Arena.entries.enumerated() where length(start - target) > 7 {
                var g = Combat()
                g.player = target
                g.foes = [Foe(.hound, start, beat: 999, spawnID: index)]
                for _ in 0..<900 {
                    if length(g.foes[0].p - target) < 2.2 { break }
                    for _ in 0..<3 { g.updateFoes(0.01) }
                }
                trials += 1
                let f = g.foes[0]
                if length(f.p - target) > 2.2 {
                    failures += 1
                    if failures < 12 {
                        print("Route", start, target, f.p, f.direction, g.pursuit.waypoint(f.p, target))
                    }
                }
            }
        }
        print("Route tests", trials, "failures", failures)
        precondition(failures == 0)
    }
    static func chargeTest() {
        var g = Combat()
        g.start()
        g.foes = [Foe(.guardDog, V(0, 0, -12), beat: 3)]
        g.foes[0].born = 2
        g.beat = 2
        g.updateFoes(0.01)
        precondition(g.foes[0].intent == .charge && g.cues.contains(where: { $0.cue == .roar }))
        g.beat = 3
        for _ in 0..<32 { g.updateFoes(0.01) }
        precondition(g.health == 82 && !g.foes[0].charging)
        g.start()
        g.foes = [Foe(.seer, V(0, 1.8, -8), beat: 3)]
        g.foes[0].born = 2
        g.beat = 2
        g.updateFoes(0.01)
        precondition(g.foes[0].intent == .volley)
        g.player.x = 4
        g.beat = 3
        for _ in 0..<115 { g.updateFoes(0.01) }
        precondition(g.health == 100 && !g.bolts.isEmpty && abs(g.bolts[0].v.x) < 0.1)
        g.start(easy: true)
        g.gun = 1
        g.player = V(8, 0, -18)
        g.foes = [Foe(.hound, V(8, 0, 2), beat: 10)]
        g.shoot(true)
        precondition(g.foes[0].hp == 56, "shelter against cone")
    }

    static func coverTests() {
        for gun in [0, 1] {
            for easy in [true, false] {
                var g = Combat()
                g.start(easy: easy)
                g.gun = gun
                g.player = V(11, 0, 13)
                g.foes = [Foe(.hound, V(11, 0, 22), beat: 10)]
                let axis = g.foes[0].center - g.eye
                precondition(Arena.wall(g.eye, unit(axis)) < length(axis))
                precondition(Arena.wall(g.eye, g.gaze) > length(axis))
                g.shoot(true)
                precondition(g.kills == 1 && g.target.z < 22, "An exposed head is a valid direct hit")
                g.start(easy: easy)
                g.gun = gun
                g.player = V(11, 0, 13)
                g.foes = [Foe(.hound, V(11.69, 0, 22), beat: 10)]
                g.shoot(true)
                precondition(g.foes.first?.hp == 56, "A cone or assist cannot bend around cover")
                g.start(easy: easy)
                g.gun = gun
                g.player = V(11, 0, 13)
                g.pitch = -0.07
                g.foes = [Foe(.hound, V(11, 0, 22), beat: 10)]
                g.shoot(true)
                precondition(g.foes.first?.hp == 56, "Aiming below the crate edge hits the crate")
            }
        }
    }

    static func easyRun() {
        var g = Combat()
        g.start(easy: true)
        var largest = 0
        for frame in 0..<7200 where g.phase == .fighting {
            var input = Controls()
            let t = Double(frame) / 60
            largest = max(largest, g.foes.count)
            // Deliberately late, imperfect aim with no cadence management.
            if frame % 15 == 0,
                let f = g.foes.filter({
                    let r = $0.center - g.eye
                    return Arena.wall(g.eye, unit(r)) > length(r) - 0.02
                }).min(by: { length($0.center - g.eye) < length($1.center - g.eye) })
            {
                let aim = unit(f.center - g.eye)
                input.look.x = atan2(aim.x, aim.z) - g.yaw + 0.026 * sin(Float(t))
                input.look.y = asin(aim.y) - g.pitch + 0.015
            }
            input.move.x = sin(Float(t) * 0.98)
            input.fire = true
            input.trigger = frame == 0
            g.tick(input, seconds: 1 / 60, music: t, offset: 0)
            g.cues.removeAll(keepingCapacity: true)
        }
        print(
            "Easy sustained fire", g.phase, "seconds", g.elapsed, "health", g.health, "kills", g.kills, "peak enemies",
            largest)
        if g.phase != .cleared {
            print("ammo", g.rounds, g.supply, g.player)
            for f in g.foes { print(f.kind, f.p, f.direction, "sight", f.clear, f.hp) }
        }
        precondition(g.phase == .cleared && g.kills == Combat.waves.flatMap { $0 }.count)
    }
    static func timingTests() {
        func offset(_ milliseconds: [Int]) -> Int {
            Rhythm.calibratedOffset(milliseconds.map { Rhythm.error(Double($0) * 0.001 / Rhythm.period) })
        }
        precondition(offset([185, 190, 195, 198, 202, 205, 210, 215]) == 180)
        precondition(offset([-185, -193, -190, -195, -186, -201, -212, -207]) == -180)
        precondition(offset([0, 0, 1, -3, -2, 0, 3, 5]) == 0)
        // -174 ms is +226 ms on the cycle containing this cluster.
        precondition(offset([54, 60, 59, 56, 88, 59, 57, -174]) == 59)
        precondition(offset([54, 60, 59, 56, 88, 59, 57, 14]) == 58)
        precondition(offset([-38, -40, -41, -38, -37, -42, -40, -44]) == -40)
        var delayed = Combat()
        delayed.start()
        var edge = Controls()
        edge.trigger = true
        edge.pressDelay = 0.073
        delayed.tick(edge, seconds: 0.08, music: 0.446, offset: 0)
        precondition(delayed.grade == 2 && delayed.beat > 1.17, "Respect the queued event time")
        precondition(Rhythm.grade(0.18) == 1 && Rhythm.grade(0.18, gentle: true) == 2)
        precondition(Rhythm.grade(0.31) == 0 && Rhythm.grade(0.31, gentle: true) == 1)
        for fps in [30, 60, 90, 120, 144, 240] {
            var g = Combat()
            g.start()
            var c = Controls()
            c.fire = true
            g.pitch = 1.24
            for frame in 0..<(fps * 3) {
                g.tick(c, seconds: 1 / Float(fps), music: Double(frame) / Double(fps), offset: 0)
            }
            let shots = Combat.capacity[0] - g.rounds[0]
            precondition(shots == 30, "pack cadence")
        }
        for easy in [true, false] {
            var g = Combat()
            g.start(easy: easy)
            for i in 0..<3600 where g.phase == .fighting {
                g.tick(Controls(), seconds: 1 / 30, music: Double(i) / 30, offset: 0)
                g.cues.removeAll(keepingCapacity: true)
            }
            print("Idle", easy ? "easy" : "normal", g.phase, "seconds", g.elapsed)
            precondition(g.phase == .fallen)
        }
    }
    static func spatialAudio() {
        var g = Combat()
        g.start()
        g.foes = []
        let p = g.eye + V(2, 0, 0)
        g.emit(.salvo, at: p)
        g.yaw = .pi
        g.emit(.salvo, at: p)
        g.emit(.salvo, at: p + V(24, 0, 0))
        g.emit(.tick)
        let a = g.cues[0], b = g.cues[1], c = g.cues[2], d = g.cues[3]
        precondition(a.right > 2 * a.left && b.left > 2 * b.right)
        precondition(c.left < b.left && d.left == 1 && d.right == 1)
        g.bolts = [Bolt(p: g.eye + V(1, 0, 1), v: V(0, 0, -12))]
        for _ in 0..<18 { g.updateFoes(0.01) }
        let nearby = g.cues.filter { $0.cue == .flyby }
        precondition(nearby.count == 1 && nearby[0].left > nearby[0].right && g.health == 100)
        g.sparks = [Spark(p: g.player + V(0.5, 0.1, 0), v: V(0, -7, 0), life: 0.8, width: 0.065, kind: 3)]
        for _ in 0..<60 { g.updateEffects(0.01) }
        precondition(g.cues.filter { $0.cue == .clink }.count == 1)
        print("PASS stereo direction, distance, near miss, centered tick, brass bounce")
    }

    static func main() {
        spatialAudio()
        packTests()
        chargeTest()
        coverTests()
        routes()
        timingTests()
        easyRun()
        pilotRuns()
        survival()
        var g = Combat()
        g.start()
        precondition(g.foes.count == 5 && g.rounds[0] == 56)
        precondition(Rhythm.grade(0.02) == 2 && Rhythm.grade(1.2) == 1 && Rhythm.grade(2.4) == 0)
        precondition(Rhythm.grade(Rhythm.beats(0.51, 137)) == 2)
        var s = Controls()
        s.trigger = true
        g.tick(s, seconds: 0.01, music: 0.373, offset: 0)
        precondition(g.kills == 1 && g.chain == 1 && g.accents == 1, "perfect head shot")
        g.phase = .paused
        let frozen = g.beat
        g.tick(s, seconds: 0.09, music: 4, offset: 0)
        precondition(g.beat == frozen && g.rounds[0] == 55)
        g.start()
        g.player = V(8, 0, -18)
        g.foes = [Foe(.hound, V(8, 0, 2), beat: 10)]
        g.tick(s, seconds: 0, music: 0, offset: 0)
        precondition(g.foes[0].hp == 56, "solid cover")
        g.reload()
        for i in 0..<90 { g.tick(Controls(), seconds: 0.01667, music: Double(i) / 60, offset: 0) }
        precondition(g.rounds[0] == 56 && g.supply[0] == 223)
        g.start()
        var c = Controls()
        c.jump = true
        g.tick(c, seconds: 0.1, music: 0.1, offset: 0)
        g.tick(c, seconds: 0.1, music: 0.2, offset: 0)
        precondition(g.player.y > 1.5 && !g.airJump)
        g.player = Arena.pads[0]
        g.velocity = .zero
        g.tick(Controls(), seconds: 0.01, music: 0.21, offset: 0)
        precondition(g.velocity.y > 18)
        g.start()
        c = Controls()
        c.move.z = 1
        g.player.x = -8
        for n in 0..<50 { g.tick(c, seconds: 0.02, music: Double(n) / 50, offset: 0) }
        precondition(g.player.z < -12.3)
        g.start()
        for i in 0..<1800 where g.phase == .fighting {
            g.tick(Controls(), seconds: 1 / 30, music: Double(i) / 30, offset: 0)
        }
        precondition(g.phase == .fallen)
        g.start()
        for frame in 0..<14400 where g.phase == .fighting {
            var auto = Controls()
            let t = Double(frame) / 60
            if let f = g.foes.filter({
                let r = $0.center - g.eye
                return Arena.wall(g.eye, unit(r)) > length(r) - 0.02
            }).min(by: { length($0.center - g.eye) < length($1.center - g.eye) }) {
                let v = unit(f.center - g.eye)
                auto.look.x = atan2(v.x, v.z) - g.yaw
                auto.look.y = asin(v.y) - g.pitch + 0.006
                auto.trigger = frame % 24 == 22
                auto.fire = frame % 24 < 13
                auto.move.x = sin(Float(frame) * 0.024)
                auto.move.z = length(f.center - g.eye) < 4 ? -1 : 0
            } else {
                auto.move.z = 1
                auto.jump = frame % 40 == 0
            }
            g.tick(auto, seconds: 1 / 60, music: t, offset: 0)
            g.cues.removeAll(keepingCapacity: true)
        }
        print(
            "Run", g.phase, "seconds", g.elapsed, "health", g.health, "kills", g.kills, "remaining", g.foes.count,
            "rounds", g.rounds, g.supply)
        for f in g.foes { print(f.kind, f.p, f.hp) }
        precondition(g.phase == .cleared && g.kills == Combat.waves.flatMap { $0 }.count)
        g.start()
        precondition(g.score == 0 && g.kills == 0 && g.foes.count == 5 && g.health == 100)
        print(
            "PASS rhythm, six frame rates, pause, cover, reload, double jump, lift, navigation, telegraph, charge, dodge, flank packs, death, easy and normal victory, restart"
        )
    }
}
