import BeatClock
import Foundation

enum Files {
    static let base: URL = {
        #if os(WASI)
        // The web exporter preopens the asset directory in the WASI filesystem.
        return URL(fileURLWithPath: "/Assets", isDirectory: true)
        #else
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        for dir in [exe, cwd, exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()] {
            let path = dir.appendingPathComponent("Assets")
            if FileManager.default.fileExists(atPath: path.appendingPathComponent("Choir.wav").path) { return path }
        }
        return cwd.appendingPathComponent("Assets")
        #endif
    }()
    static func read(_ name: String) throws -> Data {
        try Data(contentsOf: base.appendingPathComponent(name))
    }
}
@MainActor final class Sound {
    var available = false
    var volume: Float = 0.62 { didSet { zg_volume(volume) } }
    var effects: Float = 0.68
    private var fallback: Double = 0
    private var last: Double = 0
    private var silent = false

    func prepare(mute: Bool) throws {
        silent = mute
        available = !mute && zg_open() != 0
        guard available else { return }
        var clips = Cue.allCases.map { ($0.rawValue + 1, String(describing: $0)) }
        #if !os(WASI)
        // The browser decodes the two full tracks directly into Web Audio.
        clips += [(0, "Choir"), (23, "Furnace")]
        #endif
        for (i, name) in clips {
            let wav = try Files.read(name + ".wav")
            guard wav.count > 44, wav[22] == 2, wav[34] == 16, wav[24] == 128, wav[25] == 187,
                wav[36..<40] == Data("data".utf8)
            else { throw Failure.asset(name) }
            wav.withUnsafeBytes { buf in
                zg_load(Int32(i), buf.bindMemory(to: UInt8.self).baseAddress! + 44, Int32(wav.count - 44))
            }
        }
    }
    func start(second: Bool, gain: Float = 1) {
        fallback = 0
        last = 0
        if available { zg_play(second ? 23 : 0, volume * gain, 1) }
    }
    func pause(_ value: Bool) { if available { zg_pause(value ? 1 : 0) } }
    func time(_ dt: Float) -> Double {
        fallback += Double(dt)
        if available {
            let t = zg_time()
            if t > last {
                last = t
                fallback = t
            }
            if fallback - last < 0.35 { return last }
            available = false
            zg_pause(1)
        }
        return fallback
    }
    func play(_ cue: Cue) { play(SoundEvent(cue)) }
    func play(_ event: SoundEvent) {
        guard available && !silent else { return }
        let cue = event.cue
        let pitch: Float = cue == .tick || cue == .confirm ? 1 : Float.random(in: 0.93...1.07)
        zg_play_stereo(Int32(cue.rawValue + 1), effects, pitch, event.left, event.right)
    }
}
enum Failure: Error {
    case asset(String)
    case render(String)
}
