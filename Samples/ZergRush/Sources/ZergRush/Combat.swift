import Foundation

enum Cue: Int, CaseIterable, Sendable {
    case gun, cannon, impact, death, reload, click, hurt, dash, jump, lift, pickup, salvo, roar, confirm, tick, foot
    case flyby, clink, claw
}

struct SoundEvent: Sendable {
    let cue: Cue
    let left, right: Float

    init(_ cue: Cue, relative source: V? = nil, axis: V = .zero) {
        self.cue = cue
        guard let source else {
            left = 1
            right = 1
            return
        }
        // Equal-power stereo stays centered for head-on shots. Preserve a little
        // crossfeed so that a flanker is still audible through either earbud.
        let pan = limit(dot(unit(source), axis), -1, 1) * 0.83
        let distance = max(0, length(source) - 3)
        let level: Float = 0.86 / (1 + distance * 0.045)
        left = sqrt(1 - pan) * level
        right = sqrt(1 + pan) * level
    }
}
struct Controls {
    var move = V.zero, look = V.zero
    var jump = false, dash = false, trigger = false, fire = false, reload = false
    var swap = false
    var select: Int?
    var pressDelay: Double = 0
}

enum Phase: Sendable { case title, fighting, paused, fallen, cleared, settings, calibrating, guide }
enum Species: Int, CaseIterable, Sendable {
    case hound, seer, guardDog, conductor
    var size: Float { [0.94, 0.93, 1.34, 2.1][rawValue] }
    var life: Int { [56, 48, 160, 1080][rawValue] }
    var pace: Float { [5.1, 3.8, 2.7, 3.4][rawValue] }
    func vitality(cycle: Int) -> Int { life + life * min(10, cycle) / 6 }
}
enum Windup: Sendable { case swipe, charge, volley }

struct DemonMotion: Sendable {
    let age, stride, gait: Float
    let attack: Float?
    let intent: Windup?
}

struct Foe: Sendable {
    static let strikeDuration: Float = 0.39
    var kind: Species
    var p: V
    var hp: Int
    var nextAttack: Int
    var stride: Float = 0, flash: Float = 0, strike: Float = 0, born: Float = 0
    var dash = V.zero
    // Unique for this run, including the time spent dissolving after a kill.
    let spawnID: Int
    var heading: Float?
    var intent: Windup?
    var aim = V.zero
    var telegraph: Float = 0
    var cooldown: Float = 0
    var direction = V.zero
    var clear = false
    var recovery: Float = 0
    var strideSpeed: Float = 0
    var gait: Float = 0
    var charging = false
    var animationWindupBeats: Double = 0
    var strikeIntent: Windup?
    var center: V { p + vertical * kind.size * 1.18 }
    var radius: Float { kind.size * 0.63 }
    func demonMotion(at beat: Double) -> DemonMotion {
        let move = intent ?? (strike > 0 ? strikeIntent : nil)
        // The authored key that meets the beat: charge launch, bolt release, or swipe contact.
        let contact: Float
        switch move {
        case .charge: contact = 0.48
        case .volley: contact = 0.60
        default: contact = 0.54
        }
        let attack: Float?
        if intent != nil && animationWindupBeats > 0 {
            attack = contact * limit(Float(1 - (Double(nextAttack) - beat) / animationWindupBeats), 0, 1)
        } else if strike > 0 {
            attack = contact + (1 - contact) * (1 - strike / Self.strikeDuration)
        } else {
            attack = nil
        }
        return DemonMotion(age: born, stride: stride, gait: gait, attack: attack, intent: move)
    }
    init(_ k: Species, _ pos: V, beat: Int, spawnID: Int = 0) {
        self.spawnID = spawnID
        kind = k
        hp = k.life
        p = pos
        nextAttack = beat
    }
}
struct Bolt: Sendable {
    var p, v: V
    var age: Float = 0
    var passed = false
}
struct Spark: Sendable {
    var p, v: V
    var life, width: Float
    var kind: Int
}
struct EmberHusk: Sendable {
    let spawnID: Int
    let species: Species
    let origin: V
    let floor, yaw: Float
    let demonMotion: DemonMotion
    var age: Float = 0
    var duration: Float { species == .conductor ? 0.94 : 0.54 }
}
struct Drop: Sendable {
    var p: V
    var heal: Bool
    var cooldown: Float = 0
}

struct Rhythm {
    static let period: Double = 0.4
    static let lead: Double = 0.027
    static func beats(_ time: Double, _ offset: Int) -> Double {
        (time + lead - Double(offset) * 0.001) / period
    }
    static func error(_ b: Double) -> Double { (b - b.rounded()) * period }
    // Measure phases on a circle. Adjacent taps on either side of the
    // half-beat boundary are close together, even though their signs differ.
    static func calibratedOffset(_ samples: [Double]) -> Int {
        guard !samples.isEmpty else { return 0 }
        func distance(_ phase: Double) -> Double {
            samples.reduce(0) { $0 + abs(error(($1 - phase) / period)) }
        }
        let pivot = samples.min { distance($0) < distance($1) } ?? 0
        let offsets = samples.map { error(($0 - pivot) / period) }.sorted()
        let phase = pivot + (offsets[(offsets.count - 1) / 2] + offsets[offsets.count / 2]) * 0.5
        let cycle = Int((period * 1000).rounded())
        var ms = Int((phase * 1000).rounded())
        // Prefer lag when the two directions are exactly equivalent.
        if ms <= -cycle / 2 { ms += cycle }
        if ms > cycle / 2 { ms -= cycle }
        return min(180, max(-180, ms))
    }
    static func grade(_ b: Double, gentle: Bool = false) -> Int {
        let d = abs(error(b))
        return d <= (gentle ? 0.080 : 0.052) ? 2 : d <= (gentle ? 0.14 : 0.112) ? 1 : 0
    }
}

struct Combat: Sendable {
    static let capacity = [56, 8]
    static let loadTime: [Float] = [1.32, 1.02]
    static let vanguard: [[Species]] = [
        [.hound, .hound, .seer, .hound, .hound],
        [.guardDog, .seer, .hound, .hound, .seer, .hound, .hound, .seer],
        [.seer, .guardDog, .hound, .guardDog, .hound, .seer, .hound, .seer, .hound, .guardDog],
        [.conductor, .hound, .seer, .hound, .seer, .guardDog],
    ]
    // Reserve groups break from the flanks on four-beat boundaries.
    static let rushes: [[[Species]]] = [
        [],
        [[.hound, .hound, .hound, .hound]],
        [[.hound, .hound, .seer, .hound], [.guardDog, .hound, .hound, .hound]],
        [[.hound, .hound, .hound, .hound], [.seer, .hound, .hound, .guardDog]],
    ]
    static let waves = vanguard.indices.map { vanguard[$0] + rushes[$0].flatMap { $0 } }
    static let overtime: [[Species]] = [
        [.seer, .hound, .hound, .guardDog],
        [.guardDog, .hound, .hound, .seer, .hound],
        [.hound, .seer, .guardDog, .seer, .hound, .hound],
    ]
    var endless = false, cycles = 0
    var waveNumber: Int { cycles * 4 + wave + 1 }
    var waveTitle: String { endless ? "ВЫЖИВАНИЕ   \(waveNumber)" : "ВОЛНА  \(waveNumber) / 4" }
    var packs: [[Species]] = []
    var nextRush = 0, rushBeat = 0
    var rushBanner: Float = 0
    var pendingCount: Int { packs.dropFirst(nextRush).reduce(0) { $0 + $1.count } }
    var phase: Phase = .title
    var player = V(0, 0, -18)
    var velocity = V.zero
    var pitch: Float = 0, yaw: Float = 0
    var health = 100, score = 0, chain = 0, peak = 0, accents = 0, presses = 0, kills = 0
    var beat = 0.0, elapsed: Float = 0, step: Float = 0, dashCD: Float = 0
    var kick: Float = 0, flash: Float = 0, wound: Float = 0, painDir: Float = 0
    var cd: Float = 0, loading: Float = 0, changing: Float = 0, lastMark: Float = 0
    var marker: Float = 0, frag = false, grade = 0, lastBeat = -100, onGround = true
    var gun = 0, rounds = capacity, supply = [224, 40], wave = 0
    var foes: [Foe] = [], bolts: [Bolt] = [], sparks: [Spark] = [], cues: [SoundEvent] = []
    var husks: [EmberHusk] = []
    var drops = Arena.supplies.enumerated().map { Drop(p: $0.element, heal: $0.offset % 2 == 0) }
    var banner: Float = 0, nextWave: Float = 0
    var target: V = .zero
    var tracerOrigin: V = .zero
    var strikeBonus = 0
    var impulse = V.zero
    var airJump = true, landing: Float = 0
    var grace: Float = 0, jumpBuffer: Float = 0, onPad = false
    var cadence: Float = 0
    var pursuit = Pursuit()
    var seed: UInt64 = 79
    var gentle = false
    var steady = false
    var nextClink: Float = 0
    var nextPass: Float = 0

    mutating func emit(_ cue: Cue, at source: V? = nil) {
        cues.append(SoundEvent(cue, relative: source.map { $0 - eye }, axis: right))
    }

    var gaze: V { V(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) }
    var right: V { V(cos(yaw), 0, -sin(yaw)) }
    var up: V { V(-sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch)) }
    var eye: V { player + vertical * (steady ? 1.62 : 1.62 + sin(step * 2) * 0.028 - landing * 0.1) }
    var fraction: Float { Float(beat - floor(beat)) }
    var pulse: Float { exp(-fraction * 8) }
    var accuracy: Int { accents * 100 / max(presses, 1) }
    var multiplier: Int { min(5, 1 + chain / 4) }
    mutating func random() -> Float {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Float(seed >> 40) / 8_388_608 - 1
    }
    mutating func start(easy: Bool = false, endless: Bool = false) {
        self = Combat()
        gentle = easy
        self.endless = endless
        phase = .fighting
        spawnWave()
    }
    mutating func spawnWave() {
        nextRush = 0
        packs = Self.rushes[wave]
        if endless {
            for i in 0...min(cycles, 2) {
                packs.append(Self.overtime[(i + wave + cycles) % Self.overtime.count])
            }
        }
        rushBeat = (Int(floor(beat / 4)) + 4) * 4
        rushBanner = 0
        addPack(Self.vanguard[wave], flanking: false)
        banner = 1.65
        if waveNumber > 1 {
            health = min(100, health + (gentle ? 45 : 25))
            supply[0] = min(336, supply[0] + 112)
            supply[1] = min(56, supply[1] + 12)
            emit(.roar)
        }
    }

    mutating func addPack(_ pack: [Species], flanking: Bool) {
        let points = Arena.entries
        for (i, k) in pack.enumerated() {
            var best = points[0]
            var bestScore = -Float.infinity
            let wing: Float = (i + nextRush).isMultiple(of: 2) ? 1 : -1
            for j in points.indices {
                let p = points[(j + wave * 3 + (endless ? 5 + cycles * 7 : 0)) % points.count]
                let to = flat(p - player)
                guard length(to) > 9, !foes.contains(where: { length(flat($0.p - p)) < 3 }) else { continue }
                if !flanking && k != .conductor {
                    best = p
                    break
                }
                let aim = k == .conductor ? unit(flat(gaze)) : right * wing
                let score = dot(unit(to), aim) * 15 - abs(length(to) - 15) - (p.y > 0 ? 6 : 0)
                if score > bestScore {
                    bestScore = score
                    best = p
                }
            }
            if k == .seer { best.y += 2.4 }
            var f = Foe(k, best, beat: Int(ceil(beat)) + (flanking ? 3 : 5) + i % 4,
                        spawnID: kills + foes.count)
            f.hp = k.vitality(cycle: cycles)
            foes.append(f)
            burst(best + vertical, 14, 1)
        }
    }

    mutating func advancePack() {
        guard nextRush < packs.count else { return }
        let now = Int(floor(beat))
        let bossPhase = foes.contains { $0.kind == .conductor && $0.hp <= $0.kind.vitality(cycle: cycles) / 2 }
        if foes.isEmpty || (bossPhase && nextRush == 1) {
            rushBeat = min(rushBeat, (now / 4 + 1) * 4)
        }
        guard now >= rushBeat else { return }
        addPack(packs[nextRush], flanking: true)
        nextRush += 1
        rushBanner = 1.2
        rushBeat = now + (endless ? max(4, 12 - min(cycles, 2) * 4) : 16)
        emit(.roar, at: foes.last?.center)
    }

    mutating func tick(_ input: Controls, seconds: Float, music: Double, offset: Int) {
        guard phase == .fighting else { return }
        let dt = min(0.1, max(0, seconds))
        beat = Rhythm.beats(music, offset)
        elapsed += dt
        yaw += input.look.x
        pitch = limit(pitch + input.look.y, -1.45, 1.45)
        for k in [\Self.flash, \Self.marker, \Self.wound, \Self.lastMark, \Self.banner, \Self.dashCD, \Self.changing] {
            self[keyPath: k] = max(0, self[keyPath: k] - dt)
        }
        kick *= exp(-dt * 13)
        landing *= exp(-dt * 12)
        rushBanner = max(0, rushBanner - dt)
        cadence = cd > 0 && input.fire ? min(0, cd - dt) : 0
        cd = max(0, cd - dt)
        if loading > 0 {
            loading = max(0, loading - dt)
            if loading == 0 {
                let amount = min(supply[gun], Self.capacity[gun] - rounds[gun])
                rounds[gun] += amount
                supply[gun] -= amount
                emit(.confirm)
            }
        }
        if input.swap || input.select != nil {
            let swapTo = input.select ?? 1 - gun
            if swapTo != gun {
                gun = swapTo
                loading = 0
                changing = 0.22
                emit(.click)
            }
        }
        if input.reload { reload() }
        grace = onGround ? 0.095 : max(0, grace - dt)
        jumpBuffer = input.jump ? 0.105 : max(0, jumpBuffer - dt)
        if jumpBuffer > 0 && (grace > 0 || airJump) {
            if grace <= 0 { airJump = false }
            velocity.y = 10.2
            grace = 0
            jumpBuffer = 0
            onGround = false
            emit(.jump)
        }
        let wish = unit(flat(gaze)) * input.move.z + right * input.move.x
        if input.dash && dashCD <= 0 {
            dashCD = 1.28
            impulse = unit(length(wish) > 0 ? wish : flat(gaze)) * 38
            emit(.dash)
        }
        let slices = max(1, Int(ceil(dt * 100)))
        let h = dt / Float(slices)
        for _ in 0..<slices {
            move(wish, h)
            updateFoes(h)
            updateEffects(h)
        }
        if health <= 0 {
            phase = .fallen
            return
        }
        if (input.trigger || input.fire) && loading <= 0 && changing <= 0 {
            if rounds[gun] == 0 {
                if gentle && supply[gun] == 0 && rounds[1 - gun] + supply[1 - gun] > 0 {
                    gun = 1 - gun
                    changing = 0.22
                    emit(.click)
                } else if input.trigger {
                    emit(.click)
                }
                if rounds[gun] == 0 { reload() }
            } else if cd <= 0 || (input.trigger && cd < 0.047) {
                shoot(input.trigger, delay: input.pressDelay)
            }
        }
        advancePack()
        if foes.isEmpty && pendingCount == 0 {
            if wave == Self.waves.count - 1 && !endless {
                phase = .cleared
                return
            }
            if nextWave == 0 { nextWave = endless ? 1.6 : 2.6 }
            nextWave -= dt
            if nextWave <= 0 {
                wave += 1
                if wave >= Self.waves.count {
                    wave = 0
                    cycles += 1
                }
                nextWave = 0
                spawnWave()
            }
        }
        if Int(floor(beat)) > lastBeat + 6 { chain = 0 }
    }

    mutating func reload() {
        guard rounds[gun] < Self.capacity[gun], loading == 0, supply[gun] > 0 else { return }
        loading = Self.loadTime[gun]
        emit(.reload)
    }
    mutating func move(_ wish: V, _ dt: Float) {
        velocity += (unit(wish) * 9.4 - flat(velocity)) * min(1, dt * (onGround ? 26 : 9))
        velocity.y -= dt * 26
        impulse *= exp(-dt * 7)
        let old = player
        player = Arena.move(player, (velocity + impulse) * dt)
        if player.y <= Arena.ground(player) + 0.001 && velocity.y <= 0 {
            if velocity.y < -8 {
                landing = 1
                emit(.foot)
            }
            airJump = true
            onGround = true
            velocity.y = 0
            let last = Int(step / Float.pi)
            step += length(flat(player - old)) * 1.15
            if Int(step / Float.pi) > last { emit(.foot) }
            let touch = Arena.pads.contains(where: { length($0 - player) < 1.6 })
            if touch && !onPad {
                velocity.y = 19.8
                onGround = false
                grace = 0
                emit(.lift)
            }
            onPad = touch
        } else {
            onGround = false
        }
        for i in drops.indices {
            if drops[i].cooldown > 0 {
                drops[i].cooldown -= dt
                continue
            }
            if length(drops[i].p - player) > 1.65 { continue }
            if drops[i].heal {
                if health == 100 { continue }
                health = min(100, health + 38)
            } else {
                if supply[0] >= 224 && supply[1] >= 40 { continue }
                supply[0] = min(336, supply[0] + 112)
                supply[1] = min(56, supply[1] + 16)
            }
            emit(.pickup)
            drops[i].cooldown = 11
        }
    }
}
