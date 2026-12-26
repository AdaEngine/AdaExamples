import BeatClock
import Foundation

enum BlurLevel: Int, Codable, Sendable {
    case off, light, strong
    var title: String {
        switch self {
        case .off: "Выкл."
        case .light: "Лёгкое"
        case .strong: "Сильное"
        }
    }
}

struct Settings: Codable, Sendable {
    var sense = 5, music = 6, effects = 7, offset = 0, record = 0
    var steady = false, easy = true, showFPS = false
    var secondTrack = false
    var survivalRecord = 0
    var fastGraphics = false
    // Older profiles have no blur field. Keep their progress and respect
    // reduced motion until the player explicitly selects a shutter setting.
    var blur: BlurLevel?
    var motion: BlurLevel { blur ?? (steady ? .off : .light) }
    var fov: Float = 72
    #if !os(WASI)
    static var path: URL {
        let base =
            ProcessInfo.processInfo.environment["LOCALAPPDATA"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        return base.appendingPathComponent("ZergRush", isDirectory: true).appendingPathComponent("settings.json")
    }
    #endif
    static func read() -> Self {
        #if os(WASI)
        let data = BrowserInput.loadSettings()
        #else
        let data = try? Data(contentsOf: path)
        #endif
        guard let data, let saved = try? JSONDecoder().decode(Self.self, from: data),
            (1...15).contains(saved.sense), (0...10).contains(saved.music), (0...10).contains(saved.effects),
            (-180...180).contains(saved.offset), (58...100).contains(saved.fov), saved.record >= 0,
            saved.survivalRecord >= 0
        else {
            var fresh = Self()
            fresh.steady = zg_reduced_motion() != 0
            #if os(WASI)
            // Browser rendering and the Swift simulation share the main thread.
            // Detail is available in Settings and persists across visits.
            fresh.fastGraphics = true
            #endif
            return fresh
        }
        return saved
    }
    func save() throws {
        #if os(WASI)
        try BrowserInput.saveSettings(JSONEncoder().encode(self))
        #else
        let file = Self.path
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        #endif
    }
}

enum Action: Sendable, Equatable {
    case start, survival, resume, guide, settings, home, back, calibrate, tap
    #if !os(WASI)
    case close
    #endif
    case change(Int)
}
struct Entry {
    var name: String
    var action: Action
    var value: String
    init(_ name: String, _ action: Action, _ value: String = "") {
        self.name = name
        self.action = action
        self.value = value
    }
}
struct Menu: Sendable {
    var settings = Settings()
    var selected = 0
    var pressed = false
    var from: Phase = .title
    var samples: [Double] = []
    var calibration: Double = 0
    var saved = true
    var lastOffset: Int?
    var lastTap: Double = 0
    var calibrationBlocked = false
    var previous = SIMD2<Float>(repeating: -1)
    var diagnostic = false

    func backdrop(_ phase: Phase) -> Bool {
        phase == .title || ((phase == .settings || phase == .guide || phase == .calibrating) && from == .title)
    }
    func entries(_ phase: Phase) -> [Entry] {
        switch phase {
        case .title:
            var items = [
                Entry("В бой", .start), Entry("Выживание", .survival), Entry("Как играть", .guide),
                Entry("Настройки", .settings),
            ]
            items.append(Entry("Трек", .change(8), settings.secondTrack ? "Напор" : "Литьё"))
            #if !os(WASI)
            items.append(Entry("Выход", .close))
            #endif
            return items
        case .paused:
            return [
                Entry("Продолжить", .resume), Entry("Как играть", .guide), Entry("Настройки", .settings),
                Entry("Начать заново", .start), Entry("Главное меню", .home),
            ]
        case .settings:
            return [
                Entry("Чувствительность", .change(0), "\(settings.sense)"),
                Entry("Угол обзора", .change(1), "\(Int(settings.fov))"),
                Entry("Музыка", .change(2), "\(settings.music*10)%"),
                Entry("Эффекты", .change(3), "\(settings.effects*10)%"),
                Entry("Сдвиг ритма", .change(4), "\(settings.offset) мс"),
                Entry("Калибровка", .calibrate),
                Entry("Тряска камеры", .change(5), settings.steady ? "Нет" : "Да"),
                Entry("Сложность", .change(6), settings.easy ? "Легко" : "Норма"),
                Entry("Счётчик кадров", .change(7), settings.showFPS ? "Да" : "Нет"),
                Entry("Графика", .change(9), settings.fastGraphics ? "Быстро" : "Детали"),
                Entry("Размытие в движении", .change(10), settings.motion.title),
                Entry("Назад", .back),
            ]
        case .calibrating: return [Entry("Назад", .back)]
        case .guide: return [Entry("Назад", .back)]
        case .fallen, .cleared: return [Entry("Ещё раз", .start), Entry("Главное меню", .home)]
        case .fighting: return []
        }
    }
    func layout(_ phase: Phase) -> (top: Float, row: Float, width: Float) {
        switch phase {
        case .title: return (319, 55, 342)
        case .paused: return (247, 62, 405)
        case .settings: return (112, 44, 503)
        case .calibrating, .guide: return (604, 57, 280)
        default: return (496, 62, 395)
        }
    }
    func hit(_ phase: Phase, _ x: Float, _ y: Float) -> Int? {
        let l = layout(phase)
        guard x >= 84, x <= 84 + l.width, y >= l.top else { return nil }
        let i = Int((y - l.top) / l.row)
        return entries(phase).indices.contains(i) ? i : nil
    }
    mutating func change(_ index: Int, by step: Int) {
        switch index {
        case 0: settings.sense = min(15, max(1, settings.sense + step))
        case 1: settings.fov = limit(settings.fov + Float(step) * 2, 58, 100)
        case 2: settings.music = min(10, max(0, settings.music + step))
        case 3: settings.effects = min(10, max(0, settings.effects + step))
        case 4: settings.offset = min(180, max(-180, settings.offset + step * 5))
        case 5: settings.steady.toggle()
        case 6: settings.easy.toggle()
        case 7: settings.showFPS.toggle()
        case 8: settings.secondTrack.toggle()
        case 9: settings.fastGraphics.toggle()
        case 10:
            let level = (settings.motion.rawValue + step + 3) % 3
            settings.blur = BlurLevel(rawValue: level)
        default: break
        }
    }
}

struct Canvas {
    let width: Float, height: Float
    var scale: Float { min(height / 720, width / 1120) }
    var w: Float { width / scale }
    var h: Float { height / scale }
    var padX: Float { max(0, (w - 1570) * 0.25) }
    var padY: Float { (h - 720) * 0.5 }
    func local(_ x: Float, _ y: Float) -> SIMD2<Float> { [x / scale - padX, y / scale - padY] }
}
