import AdaEngine
@_spi(Internal) import AdaPlatform
@_spi(Internal) import AdaRender
@_spi(Internal) import AdaUI
import BeatClock
import Foundation
import Math

func report(_ line: String) {
    #if os(WASI)
    print(line)
    #else
    FileHandle.standardError.write(Data((line + "\n").utf8))
    #endif
}
struct Launch: Sendable {
    let args = CommandLine.arguments
    var playtest: Bool { args.contains("--playtest") }
    var inputCheck: Bool { args.contains("--input-check") }
    // A profile test uses the real settings path in its own LOCALAPPDATA.
    // Keep its posted Win32 events separate from pointer capture on the desktop.
    var postedInput: Bool { inputCheck || args.contains("--posted-input") }
    var trace: Bool { args.contains("--trace") || inputCheck }
    var test: Bool { args.contains("--tour") || args.contains("--benchmark") || inputCheck || playtest }
    var recording: Bool { playtest && args.contains("--film") }
    var muted: Bool { args.contains("--mute") || recording }
    func option(_ name: String, _ def: Float) -> Float {
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return def }
        return Float(args[i + 1]) ?? def
    }
}
@main struct Player {
    #if os(WASI)
    // AdaApp installs JavaScriptEventLoop and yields to the browser on WASI.
    @MainActor static func main() { GameWindow.main() }
    #else
    @MainActor static func main() async {
        defer { zg_close() }
        let options = Launch()
        let serial = options.args.contains("--serial") || options.args.contains("--gpu-profile")
        let requested = zg_configure_vulkan(serial ? 1 : 0)
        if requested < 0 { report("Could not set the process-local Vulkan preference") }
        else { report("Vulkan pipeline requested=\(requested)") }
        let exchange = Exchange(measure: options.test && !options.inputCheck, profile: options.args.contains("--gpu-profile"))
        RenderEngine.presentationMode = .uncapped
        report("Zerg Rush | AdaEngine | " + Files.base.path)
        do {
            try await AppRuntime.run(GameWindow(exchange: exchange, options: options))
        } catch {
            report("Zerg Rush: " + String(describing: error))
            exit(1)
        }
    }
    #endif
}

private struct GameWindow: App {
    let exchange: Exchange
    let options: Launch
    #if os(WASI)
    init() {
        options = Launch()
        exchange = Exchange(measure: options.test, profile: false)
    }
    #endif
    var body: some AppScene {
        DefaultAppWindow()
            .window(
                with: UIWindow.Configuration(
                    title: "Zerg Rush",
                    frame: Rect(
                        x: 40, y: 48, width: options.option("--width", 1152), height: options.option("--height", 648)),
                    minimumSize: Size(width: 800, height: 510))
            )
            .addPlugins(GamePlugin(exchange: exchange, options: options))
    }
}
private struct GamePlugin: Plugin {
    let exchange: Exchange
    let options: Launch
    func setup(in app: AppWorlds) {
        // The uncapped primary swapchain waits at acquisition when both
        // slots are busy. Recording alone needs a CPU readback between steps.
        VisorPlugin(exchange: exchange, recording: options.recording).setup(in: app)
        app.insertResource(Session(exchange: exchange, options: options))
        app.addSystem(PlaySystem.self, on: .update)
    }
}
private struct PlaySystem: System {
    @Res<Session> private var session
    @ResMut<Input> private var input
    var queries: SystemQueries { SystemQueries(queries: [_session, _input, ExclusiveWorldAccess()]) }
    init(world _: World) {}
    @MainActor func update(context: UpdateContext) async {
        do {
            #if !os(WASI)
            if session.options.recording { try await session.awaitRecordingStep() }
            #endif
            try session.frame(context.world, &input)
        } catch {
            report("Zerg Rush: " + String(describing: error))
            #if os(WASI)
            zg_close()
            Application.shared.terminate()
            #else
            exit(1)
            #endif
        }
        #if !os(WASI)
        if !session.options.test && session.live && session.g.phase != .fighting && session.g.phase != .calibrating {
            let active = Application.shared.windowManager.activeWindow?.isActive == true
            let deadline = session.last.advanced(by: .milliseconds(active ? 12 : 90))
            try? await Task.sleep(until: deadline, clock: .continuous)
        }
        #endif
    }
}

@MainActor final class Session: Resource {
    let exchange: Exchange
    let options: Launch
    let sound = Sound()
    var stageWorld: FoundryWorld?
    var g = Combat(), menu = Menu()
    var keys = Set<KeyCode>()
    var left = false, right = false
    var discardMenuMotion = false
    var hoverAfter: Float = 0
    var started = false, live = false, fullscreen = false
    var time: Float = 0, barrel: Float = 0, angularSpeed: Float = 0
    var last = ContinuousClock.now
    var audioPosition = 0.0
    var meter = Performance()
    var stage = -1
    var elapsed: Float = 0
    var previousPhase: Phase?
    var previousSelection = -1
    var suppressMenuClick = false
    var lastSyncSample: Double = -1
    var pointing = false
    var pilotFrame = 0, lastWave = -1
    var finishTime: Float = 0
    var movieFrame = -1, movieReadyAt = 0
    private var frameRequested = false
    var previewLeft: Float = 0
    var ending: Float = 0
    init(exchange: Exchange, options: Launch) {
        self.exchange = exchange
        self.options = options
    }
    func setup(_ world: World) throws {
        if !options.test { menu.settings = Settings.read() }
        stageWorld = try FoundryWorld(world, options: options)
        try sound.prepare(mute: options.muted)
        apply()
        started = true
    }
    func apply() {
        sound.volume = Float(menu.settings.music) * 0.1
        sound.effects = Float(menu.settings.effects) * 0.1
        if options.inputCheck && options.args.contains("--audio-check") {
            sound.volume = 0
            sound.effects = 0
        }
        g.gentle = menu.settings.easy
        g.steady = menu.settings.steady
    }
    func persist() {
        if options.trace {
            let s = menu.settings
            report(
                "OPTIONS sense=\(s.sense) fov=\(Int(s.fov)) music=\(s.music) fx=\(s.effects) offset=\(s.offset) steady=\(s.steady) easy=\(s.easy) fps=\(s.showFPS) second=\(s.secondTrack) fast=\(s.fastGraphics) blur=\(s.motion.rawValue)"
            )
        }
        if !options.test {
            do {
                try menu.settings.save()
                menu.saved = true
            } catch { menu.saved = false }
        }
    }
    func keepRecord() {
        let old = g.endless ? menu.settings.survivalRecord : menu.settings.record
        guard g.score > old else { return }
        if g.endless { menu.settings.survivalRecord = g.score }
        else { menu.settings.record = g.score }
        persist()
    }
    func change(_ phase: Phase) {
        if previewLeft > 0 || ending > 0 {
            if phase != .fighting { sound.pause(true) }
            previewLeft = 0
            ending = 0
        }
        if g.phase == .calibrating { zg_stop_clicks() }
        if g.phase == .fighting && phase != .fighting {
            hoverAfter = elapsed + 0.10
            sound.pause(true)
            keepRecord()
        }
        if phase == .fighting {
            discardMenuMotion = true
            sound.pause(false)
        }
        g.phase = phase
        menu.selected = 0
        menu.lastOffset = nil
        menu.calibrationBlocked = false
        menu.pressed = false
        suppressMenuClick = false
    }
    func action(_ action: Action, amount: Int = 1, tapDelay: Double = 0) {
        switch action {
        case .start, .survival:
            let endless = action == .survival || (g.phase != .title && g.endless)
            g.start(easy: menu.settings.easy, endless: endless)
            audioPosition = 0
            lastSyncSample = -1
            barrel = 0
            angularSpeed = 0
            apply()
            sound.start(second: menu.settings.secondTrack)
            change(.fighting)
        case .resume: change(.fighting)
        case .guide:
            menu.from = g.phase
            change(.guide)
        case .settings:
            menu.from = g.phase
            change(.settings)
        case .home:
            g = Combat()
            change(.title)
        case .back:
            if g.phase == .calibrating {
                change(.settings)
                menu.selected = 5
            } else {
                change(menu.from)
            }
        #if !os(WASI)
        case .close:
            zg_close()
            Application.shared.terminate()
        #endif
        case .change(let i):
            menu.change(i, by: amount)
            menu.calibrationBlocked = false
            menu.lastOffset = nil
            apply()
            persist()
            if i == 8 && sound.available {
                sound.start(second: menu.settings.secondTrack, gain: 0.31)
                previewLeft = 8
            }
        case .calibrate:
            guard sound.available && sound.effects > 0 && zg_clicks(Int32(Cue.tick.rawValue + 1), sound.effects) != 0
            else {
                menu.calibrationBlocked = true
                return
            }
            change(.calibrating)
            menu.samples = []
            menu.calibration = 0
            menu.lastTap = 0
        case .tap:
            let tap = menu.calibration - tapDelay
            guard tap >= Rhythm.period, tap - menu.lastTap >= Rhythm.period * 0.6 else { return }
            menu.lastTap = tap
            let err = Rhythm.error(tap / Rhythm.period)
            menu.samples.append(err)
            if menu.samples.count == 8 {
                menu.settings.offset = Rhythm.calibratedOffset(menu.samples)
                persist()
                self.action(.back)
                menu.lastOffset = menu.settings.offset
            }
        }
    }
    #if !os(WASI)
    // Let the recorder read exactly one submission per simulation step.
    // Re-rendering a held pose would erase its velocity before readback.
    func awaitRecordingStep() async throws {
        guard live, exchange.frames.withLock({ $0 }) >= movieReadyAt else { return }
        if movieFrame >= 0 { report("FRAME \(movieFrame)") }
        while true {
            switch zg_frame_request() {
            case 0: try await Task.sleep(for: .milliseconds(1))
            case 1:
                frameRequested = true
                return
            default: exit(0)
            }
        }
    }
    #endif

    func frame(_ world: World, _ input: inout Input) throws {
        if let message = exchange.failure.withLock({ $0 }) { throw Failure.render(message) }
        #if os(WASI)
        if !live, let frame = exchange.startup.records.first(where: { $0.error != nil }), let error = frame.error {
            throw Failure.render((frame.executionOrder.last ?? frame.graphLabel) + " " + error)
        }
        #endif
        if !started { try setup(world) }
        let now = ContinuousClock.now
        let span = last.duration(to: now).components
        last = now
        let seconds = Double(span.seconds) + Double(span.attoseconds) * 1e-18
        var dt = min(0.1, Float(seconds))
        let count = exchange.frames.withLock { $0 }
        // Warm the actual combat variant (hybrid reflections, particles, the
        // masked shadow pipeline and skinning) before starting the audio clock.
        // The player should never lose the opening beat to shader compilation.
        if count < 5 {
            var sample = Combat()
            sample.start()
            var warm = menu
            if options.test { warm.settings.fastGraphics = options.args.contains("--fast") }
            for i in sample.foes.indices { sample.foes[i].born = 0.21 }
            let shot = Shot(game: sample, menu: warm, stacks: stageWorld?.stacks ?? [], preparing: true)
            try stageWorld?.update(world, shot)
            exchange.image.withLock { $0 = shot }
            return
        }
        if count >= 12 {
            if !live {
                live = true
                #if os(WASI)
                exchange.startup.isEnabled = false
                exchange.startup.clear()
                #endif
                report("READY frames=\(count) audio=\(sound.available)")
            }
            meter.record(seconds, count)
            if options.recording {
                guard frameRequested else { return }
                frameRequested = false
                movieFrame += 1
                movieReadyAt = count + 1
                dt = 1 / 60
                elapsed = Float(movieFrame) / 60 + 0.00005
            } else {
                elapsed += dt
            }
            if options.playtest && stage != 2 {
                playtest()
            } else if options.args.contains("--tour") || options.args.contains("--benchmark") {
                showcase(dt)
            } else {
                try interact(&input, dt)
            }
        }
        if previewLeft > 0 {
            previewLeft = max(0, previewLeft - dt)
            zg_volume(sound.volume * 0.31 * min(1, previewLeft * 1.6))
            if previewLeft == 0 {
                sound.pause(true)
            } else if !menu.settings.steady {
                g.beat = Rhythm.beats(zg_time(), menu.settings.offset)
            }
        }
        if ending > 0 {
            ending = max(0, ending - dt)
            if !menu.settings.steady {
                time += dt
                g.updateEffects(dt)
            } else {
                g.husks.removeAll()
                g.sparks.removeAll()
            }
            g.flash = max(0, g.flash - dt)
            g.marker = max(0, g.marker - dt)
            g.kick *= exp(-dt * 13)
            for i in g.foes.indices { g.foes[i].flash = max(0, g.foes[i].flash - dt) }
            zg_volume(sound.volume * min(1, ending * 0.83))
            if ending == 0 { sound.pause(true) }
        }
        if g.phase == .fighting || (menu.backdrop(g.phase) && !menu.settings.steady) { time += dt }
        if g.phase == .fighting {
            if g.flash > 0 && g.gun == 0 { angularSpeed = 46 }
            barrel = (barrel + dt * angularSpeed).truncatingRemainder(dividingBy: Float.pi * 2)
            angularSpeed *= exp(-dt * 5.6)
        }
        for soundID in g.cues { sound.play(soundID) }
        g.cues.removeAll(keepingCapacity: true)
        if (options.test || options.trace) && (g.phase != previousPhase || previousSelection != menu.selected) {
            report("STATE \(g.phase) focus=\(menu.selected) audio=\(audioPosition) time=\(elapsed)")
            previousPhase = g.phase
            previousSelection = menu.selected
        }
        let shot = Shot(
            game: g, menu: menu, time: time, barrel: barrel, fps: meter.fps, audio: sound.available || options.muted,
            preview: previewLeft > 0, stacks: stageWorld?.stacks ?? [])
        try stageWorld?.update(world, shot)
        exchange.image.withLock { $0 = shot }
    }
    func interact(_ input: inout Input, _ dt: Float) throws {
        let windows = Application.shared.windowManager
        #if os(WASI)
        // A tab can lose and regain focus between two animation frames.
        // Browsers also consume Escape themselves when releasing pointer lock.
        let win = windows.activeWindow ?? windows.windows.values.first?.value
        let active = zg_input_interrupted() == 0 && win?.isActive == true
        defer {
            BrowserInput.publish(menu, phase: g.phase, width: win?.frame.width ?? 0, height: win?.frame.height ?? 0)
        }
        #else
        // The QA harness posts messages to its own window, even while the desktop
        // belongs to another app. Only regular sessions capture the system cursor.
        let win = options.postedInput ? windows.windows.values.first?.value : windows.activeWindow
        let active = options.postedInput || win?.isActive == true
        #endif
        if !active && g.phase == .fighting { change(.paused) }
        if !active && g.phase == .calibrating { action(.back) }
        if !active && previewLeft > 0 {
            previewLeft = 0
            sound.pause(true)
        }
        #if os(WASI)
        // A denied lock still allows movement inside the canvas and arrow keys.
        let acquiringPointer = false
        #else
        let grab = g.phase == .fighting && active && !options.postedInput
        let acquiringPointer = grab && input.getMouseMode() == .visible
        if acquiringPointer {
            input.setMouseMode(.captured)
            if options.trace { report("POINTER \(input.getMouseMode())") }
        }
        if !grab && input.getMouseMode() == .captured { input.releasePointerCapture() }
        #endif
        let monitored: [KeyCode] = [
            .w, .a, .s, .d, .e, .r, .shift, .space, .q, .num1, .num2, .enter, .escape, .tab, .arrowUp, .arrowDown,
            .arrowLeft, .arrowRight, .f,
        ]
        guard active, let win else {
            #if os(WASI)
            // Escape or the fire button may still be held when lock ends.
            // They must not become a fresh "resume" on the next frame.
            keys = Set(monitored.filter { input.isKeyPressed($0) })
            left = input.isMouseButtonPressed(.left)
            right = input.isMouseButtonPressed(.right)
            #else
            keys.removeAll()
            left = false
            right = false
            #endif
            return
        }
        let current = Set(monitored.filter { input.isKeyPressed($0) })
        var taps = current.subtracting(keys)
        let l = input.isMouseButtonPressed(.left)
        let r = input.isMouseButtonPressed(.right)
        var click = l && !left
        var alternate = r && !right
        var eventStamp: Float?
        // A down/up pair in one frame has already disappeared from the held state.
        for event in input.getInputEvents() {
            if let key = event as? KeyEvent, key.status == .down && !key.isRepeated {
                taps.insert(key.keyCode)
                if (key.keyCode == .e && g.phase == .fighting) || (key.keyCode == .space && g.phase == .calibrating) {
                    eventStamp = key.time
                }
            } else if let mouse = event as? MouseEvent, mouse.phase == .began {
                if mouse.button == .left {
                    click = true
                    eventStamp = mouse.time
                }
                if mouse.button == .right { alternate = true }
            }
        }
        func pressDelay() -> Double {
            guard let stamp = eventStamp, stamp.ulp < 0.016 else { return 0 }
            return min(Double(dt), max(0, Time.absolute - Double(stamp) - Double(stamp.ulp) * 0.5))
        }
        defer {
            keys = current
            left = l
            right = r
        }
        #if !os(WASI)
        if taps.contains(.f) {
            fullscreen.toggle()
            win.setWindowMode(fullscreen ? .fullscreen : .windowed)
            if options.trace { report("FULLSCREEN \(fullscreen)") }
        }
        #endif
        if taps.contains(.escape) {
            switch g.phase {
            case .fighting: change(.paused)
            case .paused: action(.resume)
            case .guide, .settings, .calibrating: action(.back)
            case .cleared, .fallen: action(.home)
            case .title: break
            }
            return
        }
        if g.phase == .fighting {
            if pointing {
                Application.shared.windowManager.setCursorShape(.arrow)
                pointing = false
            }
            var c = Controls()
            // A visible pointer may still be moving to a menu button. Its
            // last absolute delta is unrelated to a turn in the arena.
            if !discardMenuMotion && !acquiringPointer {
                let delta = input.getMouseDelta()
                let sens = Float(menu.settings.sense) * 0.00042
                c.look = V(delta.x * sens, -delta.y * sens, 0)
            }
            discardMenuMotion = false
            c.look.x += (current.contains(.arrowRight) ? 1 : current.contains(.arrowLeft) ? -1 : 0) * 2.1 * dt
            c.look.y += (current.contains(.arrowUp) ? 1 : current.contains(.arrowDown) ? -1 : 0) * 1.38 * dt
            if !l || click { suppressMenuClick = false }
            c.fire = (l && !suppressMenuClick) || current.contains(.e)
            c.trigger = (click && !suppressMenuClick) || taps.contains(.e)
            c.move.x = (current.contains(.d) ? 1 : 0) - (current.contains(.a) ? 1 : 0)
            c.move.z = (current.contains(.w) ? 1 : 0) - (current.contains(.s) ? 1 : 0)
            c.jump = taps.contains(.space)
            c.dash = taps.contains(.shift)
            c.swap = taps.contains(.q) || alternate || abs(input.getScrollDelta().y) > 0
            if taps.contains(.num1) { c.select = 0 }
            if taps.contains(.num2) { c.select = 1 }
            c.reload = taps.contains(.r)
            audioPosition = sound.time(dt)
            if c.trigger { c.pressDelay = pressDelay() }
            let previousPressCount = g.presses
            g.tick(
                c, seconds: dt, music: audioPosition + (menu.settings.secondTrack ? 0.003 : 0),
                offset: menu.settings.offset)
            if options.inputCheck && options.args.contains("--audio-check") {
                if audioPosition != lastSyncSample {
                    lastSyncSample = audioPosition
                    report("DEVICE \(audioPosition)")
                }
                if previousPressCount != g.presses {
                    let delta = Rhythm.error(g.beat - c.pressDelay / Rhythm.period)
                    report("STRIKE track=\(menu.settings.secondTrack ? 2:1) music=\(audioPosition) delay=\(c.pressDelay) error=\(delta) grade=\(g.grade)")
                }
            }
            if options.trace
                && (!g.cues.isEmpty || c.trigger || c.swap || c.select != nil || c.jump || c.dash || c.reload
                    || !taps.isEmpty)
            {
                let sounds = g.cues.map { String(describing: $0.cue) }.joined(separator: ",")
                report(
                    "PLAY gun=\(g.gun) x=\(g.player.x) y=\(g.player.y) z=\(g.player.z) yaw=\(g.yaw) pitch=\(g.pitch) rounds=\(g.rounds) trigger=\(c.trigger) cues=\(sounds)"
                )
            }
            if g.phase != .fighting {
                ending = 1.28
                menu.selected = 0
                hoverAfter = elapsed + 0.10
                keepRecord()
                #if !os(WASI)
                input.releasePointerCapture()
                #endif
                if options.trace { report("RESULT kills=\(g.kills) score=\(g.score) endless=\(g.endless)") }
            }
            return
        }
        let entries = menu.entries(g.phase)
        let pos = input.getMousePosition()
        let region = Canvas(width: win.frame.width, height: win.frame.height)
        let at = region.local(pos.x, pos.y)
        let hover = menu.hit(g.phase, at.x, at.y)
        if pointing != (hover != nil) {
            pointing = hover != nil
            Application.shared.windowManager.setCursorShape(pointing ? .pointingHand : .arrow)
        }
        // Windows delivers the restored absolute cursor position just after
        // release. Keep keyboard focus while it settles. Clicks always win.
        if let i = hover, click || (elapsed >= hoverAfter && at != menu.previous) { menu.selected = i }
        menu.previous = at
        if taps.contains(.arrowUp) || taps.contains(.w) || (taps.contains(.tab) && current.contains(.shift)) {
            menu.selected = (menu.selected + entries.count - 1) % entries.count
            sound.play(.click)
        } else if taps.contains(.arrowDown) || taps.contains(.s) || taps.contains(.tab) {
            menu.selected = (menu.selected + 1) % entries.count
            sound.play(.click)
        }
        if g.phase == .calibrating {
            menu.calibration = zg_click_time()
            if taps.contains(.space) || (click && hover == nil) {
                action(.tap, tapDelay: pressDelay())
                return
            }
        }
        let item = entries[menu.selected]
        menu.pressed = (l && hover == menu.selected) || current.contains(.enter)
        let confirm = (click && hover != nil) || taps.contains(.enter) || taps.contains(.space)
        if case .change = item.action {
            let dec = taps.contains(.arrowLeft) || taps.contains(.a)
            let inc = taps.contains(.arrowRight) || taps.contains(.d)
            if dec || inc || confirm {
                action(item.action, amount: dec || (click && at.x < 84 + menu.layout(g.phase).width - 93) ? -1 : 1)
                sound.play(.click)
            }
        } else if confirm {
            sound.play(.confirm)
            action(item.action)
            suppressMenuClick = g.phase == .fighting && click && l
        }
    }
}
