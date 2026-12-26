import Foundation

struct Performance {
    var fps = 0
    var lastFrame = 0
    var duration = 0.0, sum = 0.0
    var inWindow = 0
    mutating func record(_ dt: Double, _ count: Int) {
        sum += dt
        if count <= lastFrame { return }
        duration += sum
        inWindow += count - lastFrame
        if duration > 0.5 {
            fps = Int((Double(inWindow) / duration).rounded())
            duration = 0
            inWindow = 0
        }
        lastFrame = count
        sum = 0
    }
}

// Timestamp successful submissions in the 3D render node, independently of
// the update loop. The GPU and the desktop compositor can buffer these.
struct SubmissionTimes: Sendable {
    var samples = [Double]()
    var last: ContinuousClock.Instant?
    var width = 0, height = 0
    mutating func stamp(width: Int, height: Int) {
        let now = ContinuousClock.now
        if self.width != width || self.height != height {
            self.width = width
            self.height = height
            samples.removeAll(keepingCapacity: true)
        } else if let last {
            let dt = last.duration(to: now).components
            samples.append(Double(dt.seconds) + Double(dt.attoseconds) * 1e-18)
        }
        last = now
    }
    func summary() -> String {
        guard samples.count > 1 else { return "No samples" }
        let sorted = samples.sorted()
        let average = Double(samples.count) / samples.reduce(0, +)
        let p50 = sorted[sorted.count / 2] * 1000
        let p95 = sorted[sorted.count * 95 / 100] * 1000
        let p99 = sorted[sorted.count * 99 / 100] * 1000
        return String(
            format: "buffer=%dx%d submissions=%d per_sec=%.1f median=%.2fms p95=%.2fms p99=%.2fms", width, height,
            samples.count, average, p50, p95, p99)
    }
}

extension Session {
    func playtest() {
        let easy = options.args.contains("--easy")
        let idle = options.args.contains("--idle")
        if stage < 0 {
            stage = 0
            menu.settings.easy = easy
            menu.settings.secondTrack = options.args.contains("--second")
            menu.settings.fastGraphics = options.args.contains("--fast")
            menu.settings.showFPS = options.args.contains("--show-fps")
            action(options.args.contains("--survival") ? .survival : .start)
            elapsed = 0
        }
        if elapsed > 2 && stage == 0 {
            exchange.timings.withLock { $0 = SubmissionTimes() }
            stage = 1
        }
        if g.phase != .fighting {
            if elapsed > finishTime + 2.2 { exit(g.phase == (idle || g.endless ? .fallen : .cleared) ? 0 : 1) }
            return
        }
        while Double(pilotFrame) <= Double(elapsed) * 60 && g.phase == .fighting {
            let input = idle ? Controls() : Pilot.controls(g, frame: pilotFrame)
            audioPosition = Double(pilotFrame) / 60
            g.tick(input, seconds: 1 / 60, music: audioPosition, offset: 0)
            if g.waveNumber != lastWave {
                lastWave = g.waveNumber
                report("WAVE \(g.waveNumber) tick=\(pilotFrame) hp=\(g.health) kills=\(g.kills) score=\(g.score)")
                if g.endless && g.waveNumber >= 6 {
                    report("OVERTIME " + exchange.timings.withLock { $0.summary() })
                    exit(0)
                }
            }
            for event in g.cues {
                if options.recording || options.args.contains("--cue-log") {
                    report("CUE \(pilotFrame) \(event.cue) \(event.left) \(event.right)")
                }
                sound.play(event)
            }
            g.cues.removeAll(keepingCapacity: true)
            pilotFrame += 1
            if pilotFrame > 14400 {
                report("TIMEOUT")
                exit(2)
            }
        }
        if g.phase != .fighting {
            ending = 1.28
            finishTime = elapsed
            // Return to the ordinary menu input path to test the two result actions.
            if options.inputCheck { stage = 2 }
            let timings = exchange.timings.withLock { $0.summary() }
            if let metrics = exchange.metrics { report(metrics.report()) }
            report(
                "BATTLE \(g.phase) easy=\(easy) seconds=\(g.elapsed) hp=\(g.health) kills=\(g.kills) score=\(g.score) rhythm=\(g.accuracy)% streak=\(g.peak) \(timings)"
            )
        }
    }
    func showcase(_ dt: Float) {
        if options.args.contains("--benchmark") {
            if stage < 0 {
                menu.settings.fastGraphics = options.args.contains("--fast")
                g.start()
                g.wave = 2
                g.foes = []
                g.spawnWave()
                stage = 0
            }
            if elapsed > 2 && stage == 0 {
                exchange.timings.withLock { $0 = SubmissionTimes() }
                stage = 1
            }
            let t = elapsed
            g.beat = Double(t) / 0.4
            g.player = V(sin(t * 1.1) * 4.8, max(0, sin(t * 2.9)) * 2.7, cos(t * 0.68) * 17)
            g.yaw = t * 0.88
            g.pitch = 0.05 + sin(t * 0.94) * 0.22
            g.flash = g.fraction < 0.17 ? 0.01 : 0
            g.kick = g.pulse
            g.step = t * 10
            if options.args.contains("--view-test") {
                g.player = V(sin(1.63 * t) * 3.2, 1.73 - cos(4.4 * t) * 1.73, sin(1.4 * t) * 11)
                g.pitch = 0.22 * sin(t * 3.68)
                g.yaw = t * 1.57 + 0.9 * sin(t * 4)
                g.kick = 0
                g.flash = 0
                g.gun = options.args.contains("--heavy") ? 1 : 0
                g.steady = true
                menu.settings.steady = true
            }
            if options.args.contains("--pan-check") {
                // Equal angular displacement per render update on every
                // preset. Disable bob to isolate screen-space velocity.
                g.player = V(0, 0, -17)
                g.pitch = 0
                g.yaw = 0.57 * sin(Float(pilotFrame) * 0.06283185)
                g.kick = 0
                g.flash = 0
                g.banner = 0
                g.step = 0
                g.steady = true
                menu.settings.steady = true
                menu.settings.blur = .light
                pilotFrame += 1
            }
            for i in g.foes.indices {
                g.foes[i].born = 2
                g.foes[i].gait = 1
                g.foes[i].stride = t * 6 + Float(i)
            }
            if t > options.option("--duration", 16) {
                if options.args.contains("--pan-check") {
                    let draws = exchange.frames.withLock { $0 }
                    report("PAN updates=\(pilotFrame) drawn=\(draws)")
                }
                if let metrics = exchange.metrics { report(metrics.report()) }
                report("BENCH " + exchange.timings.withLock { $0.summary() })
                exit(0)
            }
            return
        }
        let span = max(0.35, options.option("--hold", 2.4))
        let step = Int(elapsed / span)
        if step != stage {
            stage = step
            menu = Menu()
            menu.settings.fastGraphics = options.args.contains("--fast")
            g = Combat()
            if step >= 1 {
                g.start()
                if options.args.contains("--survival") { g.start(endless: true) }
                g.sparks.removeAll()
                g.banner = 0
                g.elapsed = 3
                for i in g.foes.indices {
                    g.foes[i].born = 1
                    g.foes[i].stride = Float(i) * 3.1
                }
            }
            switch step {
            case 0: break
            case 1:
                g.foes[0].p.z = -11.8
                g.foes[1].p = V(-4.3, 0, -9)
                g.foes[2].p = V(4.7, 2.1, -7)
            case 2:
                g.phase = .paused
            case 3: g.phase = .settings
            case 4: g.phase = .guide
            case 5:
                g.gun = 1
                g.player = V(18.9, 3.8, -11)
                g.yaw = -0.91
                g.pitch = -0.24
            case 6:
                g.foes = [Foe(.conductor, V(0, 0, -10), beat: 900), Foe(.guardDog, V(-4, 0, -11), beat: 900)]
                g.wave = 3
                g.pitch = 0.115
                g.foes[0].born = 1
                g.foes[1].born = 1
                g.bolts = [Bolt(p: V(-0.88, 2.15, -13.7), v: V(-1, 0, -9), age: 0.31)]
            case 7, 8:
                g.start()
                for i in 0..<7200 where g.phase == .fighting {
                    let input = step == 7 ? Controls() : Pilot.controls(g, frame: i)
                    g.tick(input, seconds: 1 / 60, music: Double(i) / 60, offset: 0)
                    g.cues.removeAll(keepingCapacity: true)
                }
                g.flash = 0
                g.kick = 0
                g.husks.removeAll()
            case 9: g.phase = .calibrating
            default:
                if let metrics = exchange.metrics { report(metrics.report()) }
                report("TOUR " + exchange.timings.withLock { $0.summary() })
                exit(0)
            }
            if options.args.contains("--effects") {
                g = Combat()
                g.start()
                g.banner = 0
                g.sparks.removeAll()
                g.player = V(0, 0, -16.3)
                let anchor = V(-0.96, 0, -12.3)
                let fraction = Float(step) / 9
                var rising = Foe(.guardDog, anchor, beat: 900)
                rising.born = fraction * 0.4
                g.foes = [rising]
                var falling = EmberHusk(spawnID: 1, species: .guardDog, origin: V(1, 0, -12.3), floor: 0, yaw: -0.23,
                                        demonMotion: rising.demonMotion(at: g.beat))
                falling.age = fraction * falling.duration
                g.husks = [falling]
            }
            report("SHOT \(step) \(g.phase)")
        }
        g.beat = Double(elapsed) / 0.4
    }
}
