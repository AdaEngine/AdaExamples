import Foundation

struct HUDPoint: Sendable { var xyuv, tone: F }
// Display-referred colours. The visor is drawn after Core3D tone mapping.
private let ivory = F(0.953, 0.94, 0.91, 1)
private let dull = F(0.81, 0.83, 0.85, 1)
private let amber = F(1, 0.759, 0.192, 1)
private let ink = F(0.016, 0.018, 0.027, 1)
private let sea = F(0.32, 0.89, 0.97, 1)
private let red = F(1, 0.245, 0.128, 1)
private func alpha(_ c: F, _ a: Float) -> F { F(c.x, c.y, c.z, a) }

struct HUD {
    typealias P = SIMD2<Float>
    let canvas: Canvas
    let widths: [Float]
    var tris: [HUDPoint] = []
    var w: Float { canvas.w }
    var h: Float { canvas.h }
    var x: Float { w * 0.5 }
    var y: Float { h * 0.5 }
    init(width: Float, height: Float, widths: [Float]) {
        self.canvas = Canvas(width: width, height: height)
        self.widths = widths
        tris.reserveCapacity(2304)
    }
    func vertex(_ p: P, _ u: Float, _ v: Float, _ c: F) -> HUDPoint {
        HUDPoint(xyuv: F(p.x * 2 / w - 1, 1 - p.y * 2 / h, u, v), tone: c)
    }
    mutating func quad(_ a: P, _ b: P, _ c: P, _ d: P, _ color: F, _ end: F? = nil, uv: F = F(repeating: -1)) {
        let v0 = vertex(a, uv.x, uv.y, color)
        let v1 = vertex(b, uv.z, uv.y, end ?? color)
        let v2 = vertex(c, uv.z, uv.w, end ?? color)
        let v3 = vertex(d, uv.x, uv.w, color)
        tris.append(contentsOf: [v0, v1, v2, v0, v2, v3])
    }
    mutating func rect(
        _ a: Float, _ b: Float, _ width: Float, _ height: Float, _ c: F, _ skew: Float = 0, _ end: F? = nil
    ) {
        quad([a + skew, b], [a + width + skew, b], [a + width, b + height], [a, b + height], c, end)
    }
    mutating func line(_ p: P, _ q: P, _ r: Float, _ c: F) {
        let v = q - p
        let n = P(-v.y, v.x) * (r * 0.5 / max(0.01, sqrt((v * v).sum())))
        quad(p - n, q - n, q + n, p + n, c)
    }
    func index(_ s: Unicode.Scalar) -> Int {
        let k = Int(s.value)
        return k < 128 ? k : (1024..<1152).contains(k) ? k - 896 : 63
    }
    func measure(_ text: String, _ size: Float, _ tracking: Float = 0) -> Float {
        text.unicodeScalars.reduce(Float(0)) { $0 + widths[index($1)] * size / 79 + tracking }
    }
    mutating func label(
        _ text: String, _ a: Float, _ b: Float, _ size: Float, _ c: F = ivory,
        align: Float = 0, track: Float = 0, slant: Float = 0, outline: Bool = false
    ) {
        let scale = size / 79
        var px = a - align * measure(text, size, track) - scale * 4
        let py = b - 28 * scale
        let side = scale * 128
        if outline {
            for q: P in [[-1, -1], [1, -1], [-1, 1.4], [1, 1.4]] {
                label(text, a + q.x, b + q.y, size, ink, align: align, track: track, slant: slant)
            }
        }
        for scalar in text.unicodeScalars {
            let code = index(scalar)
            if code != 32 {
                let u = Float(code % 16) / 16
                let v = Float(code / 16) / 16
                let box = F(u + 0.0003, v + 0.0003, u + 0.0622, v + 0.0622)
                quad([px + slant, py], [px + side + slant, py], [px + side, py + side], [px, py + side], c, uv: box)
            }
            px += widths[code] * scale + track
        }
    }

    mutating func draw(_ snap: Shot) {
        if snap.preparing {
            rect(0, 0, w, h, ink)
            label("ЛИТЕЙНАЯ", x, y - 12, 21, amber, align: 0.5, track: 5)
            return
        }
        if snap.game.phase == .fighting { battle(snap) } else { menu(snap) }
        if snap.menu.settings.showFPS || snap.menu.diagnostic {
            rect(w - 128, 0, 128, 30, alpha(ink, 0.87))
            label("\(snap.fps) FPS", w - 16, 7, 15, dull, align: 1)
        }
        var warnings: [String] = []
        if !snap.audio { warnings.append("Звук недоступен") }
        if !snap.menu.saved { warnings.append("Не удалось сохранить настройки") }
        for (i, text) in warnings.enumerated() {
            let cy = h - 43 - Float(i) * 33
            let cx = snap.game.phase == .fighting ? x : w - 208
            let span = measure(text, 16) + 42
            rect(cx - span / 2, cy, span, 31, alpha(ink, 0.96), 5)
            label(text, cx, cy + 7, 16, amber, align: 0.5)
        }
    }
    mutating func menu(_ snap: Shot) {
        let g = snap.game
        let phase = g.phase
        let menu = snap.menu
        let a = 84 + canvas.padX
        let b = canvas.padY
        let focus = phase == .title
        let edge = a + (focus ? 367 : 569)
        rect(0, 0, edge, h, alpha(ink, focus ? 0.953 : 0.97))
        rect(edge, 0, 442, h, alpha(ink, focus ? 0.953 : 0.97), 0, alpha(ink, 0.07))
        rect(edge + 442, 0, w - edge - 442, h, alpha(ink, 0.07))
        switch phase {
        case .title:
            let t = "ZERG RUSH"
            let size: Float = 108
            let length = measure(t, size, -2.8)
            label("ЛИТЕЙНАЯ", a + 5, b + 97, 18, amber, track: 4)
            let mark = snap.preview ? (Int(floor(g.beat)) % 4 + 4) % 4 : 0
            for i in 0..<4 { rect(a + 165 + Float(i) * 11, b + 96, 6, 20, i == mark ? amber : alpha(amber, 0.52), 4) }
            label(t, a - 8, b + 151, size, ivory, track: -2.8, slant: 21)
            rect(a - 3, b + 235, length + 13, 3, ink)
            rect(a, b + 283, 62, 4, amber, 2)
            let survival = menu.selected == 1
            let best = survival ? menu.settings.survivalRecord : menu.settings.record
            label(
                survival ? "150 BPM    /    БЕЗ КОНЦА" : "150 BPM    /    4 ВОЛНЫ", a + 80, b + 276, 16, dull, track: 1)
            if best > 0 { label("РЕКОРД   \(best)", a, b + 671, 16, dull, track: 1.1) }
        case .paused:
            label(g.waveTitle, a, b + 91, 18, amber, track: 2)
            label("Пауза", a - 4, b + 139, 65, ivory, slant: 8)
        case .settings:
            label("Настройки", a, b + 46, 46, ivory, slant: 5)
            if menu.calibrationBlocked {
                label("Включи звук эффектов или задай сдвиг вручную.", a, b + 655, 16, amber)
            } else if let offset = menu.lastOffset {
                label("Калибровка   \(offset) мс", a, b + 655, 16, amber)
            } else if menu.selected == 9 {
                label("Упрости освещение, чтобы поднять частоту кадров.", a, b + 655, 16, dull)
            } else if menu.selected == 10 {
                label("Смягчает быстрые повороты. Прицел остаётся чётким.", a, b + 655, 16, dull)
            }
        case .guide:
            label("Как играть", a, b + 63, 48, ivory, slant: 6)
            label("Стреляй, когда метки сойдутся у прицела.", a, b + 157, 21, amber)
            label("Урон вырастет. Добей в такт, чтобы вернуть здоровье.", a, b + 193, 18)
            let rows = [
                ("W A S D", "Бег"), ("Мышь / стрелки", "Прицел"), ("ЛКМ   /   E", "Выстрел или очередь"),
                ("ПКМ   /   Q", "Сменить оружие"), ("Пробел", "Прыжок, можно дважды"), ("Shift", "Рывок"),
                ("R", "Перезарядка"), ("F", "Полный экран"), ("Esc", "Пауза"),
            ]
            for (i, pair) in rows.enumerated() {
                let y = b + 253 + Float(i) * 39
                label(pair.0, a, y, 19, dull)
                label(pair.1, a + 163, y, 19)
            }
        case .calibrating:
            label("Калибровка", a, b + 76, 48, ivory, slant: 6)
            label("Нажимай пробел в такт щелчкам.", a, b + 170, 23)
            label("После восьми ударов сдвиг сохранится.", a, b + 216, 19, dull)
            for i in 0..<8 {
                rect(a + Float(i) * 55, b + 356, 46, 15, menu.samples.count > i ? amber : alpha(dull, 0.4), 4)
            }
            label("\(menu.samples.count) / 8", a, b + 396, 32)
        case .cleared, .fallen:
            label(phase == .cleared ? "Печь погасла" : "Ритм сбился", a - 4, b + 99, 60, ivory, slant: 10)
            label("\(g.score)", a, b + 204, 72, amber, slant: 8)
            label("ОЧКИ", a, b + 299, 17, dull, track: 2)
            if phase == .cleared {
                let rank =
                    g.accents < 8 ? "C" : g.accuracy >= 90 ? "S" : g.accuracy >= 75 ? "A" : g.accuracy >= 50 ? "B" : "C"
                label(rank, a + 360, b + 204, 72, ivory, align: 0.5, slant: 8)
                label("РАНГ", a + 360, b + 299, 17, dull, align: 0.5, track: 2)
            } else if g.endless {
                label("\(g.waveNumber)", a + 360, b + 204, 66, ivory, align: 0.5, slant: 8)
                label("ВОЛНА", a + 360, b + 299, 17, dull, align: 0.5, track: 2)
            }
            let values = [("Демоны", "\(g.kills)"), ("В такт", "\(g.accuracy)%"), ("Лучшая серия", "\(g.peak)")]
            for (i, pair) in values.enumerated() {
                let line = b + 349 + Float(i) * 38
                label(pair.0, a, line, 20, dull)
                label(pair.1, a + 378, line, 20, ivory, align: 1)
            }
        case .fighting: break
        }
        let l = menu.layout(phase)
        for (i, e) in menu.entries(phase).enumerated() {
            let active = i == menu.selected
            let y = b + l.top + Float(i) * l.row
            if active {
                let inset: Float = menu.pressed ? 3 : 0
                rect(
                    a - 10 + inset, y + 3 + inset, l.width - 2 * inset, l.row - 7 - 2 * inset,
                    menu.pressed ? ivory : amber, 10)
            }
            let tone = active ? ink : ivory
            let textSize: Float = phase == .settings ? 21 : 26
            let yy = y + (l.row - textSize) * 0.46
            label(e.name, a + 15, yy, textSize, tone)
            if !e.value.isEmpty {
                label(e.value, a + l.width - 93, yy, textSize, tone, align: 0.5)
                for s: Float in [-1, 1] {
                    let u = a + l.width - 93 + s * 71
                    let v = y + l.row * 0.5
                    line([u - s * 5, v - 7], [u + s * 2, v], 2.7, tone)
                    line([u + s * 2, v], [u - s * 5, v + 7], 2.7, tone)
                }
            }
        }
    }

    mutating func battle(_ snap: Shot) {
        let g = snap.game
        let cx = x
        let cy = y
        let p = g.pulse
        let low = g.health <= 28
        if g.wound > 0 {
            let dx = sin(g.painDir)
            let dy = -cos(g.painDir)
            let origin = P(cx + dx * cx * 0.74, cy + dy * cy * 0.74)
            let tip = origin + P(dx, dy) * 18
            for sign: Float in [-1, 1] { line(tip, origin + P(-dy, dx) * sign * 31, 6, red) }
            rect(0, 0, w, h, alpha(red, g.wound * 0.19))
        }
        // One pair closes on the next pulse while the outer pair previews the following beat.
        let aim = P(cx, cy)
        for sign: Float in [-1, 1] {
            for j in 0..<2 {
                let d = 18 + (1 - g.fraction + Float(j)) * 93
                let intensity: Float = j == 0 ? 1 : 0.31
                let a = aim + P(d * sign, 0)
                for k: Float in [-1, 1] {
                    let b = a + P(8 * sign, k * 10)
                    line(a, b, 6, alpha(ink, intensity))
                    line(a, b, 3, alpha(j == 0 ? amber : ivory, intensity))
                }
            }
            let half = 1 + 2.6 * p
            let span = 10 + 4 * p
            rect(cx + sign * 17 - half - 1, cy - span - 1, 2 * half + 2, span * 2 + 2, ink)
            rect(cx + sign * 17 - half, cy - span, 2 * half, span * 2, p > 0.25 ? amber : ivory)
            for s: Float in [-1, 1] {
                let ray = P(sign, s)
                if g.marker > 0 { line(aim + ray * 6, aim + ray * 12, 3, g.frag ? amber : ivory) }
            }
        }
        rect(cx - 3, cy - 3, 6, 6, ink)
        rect(cx - 1.6, cy - 1.6, 3.2, 3.2, ivory)
        if g.lastMark > 0 {
            label(
                ["МИМО ТАКТА", "В ТАКТ", "ТОЧНО"][g.grade], cx, cy + 35, 15, g.grade == 2 ? amber : ivory, align: 0.5,
                track: 1, outline: true)
        }
        if g.chain > 1 {
            let bonus = g.multiplier > 1 ? "    x\(g.multiplier)" : ""
            label("СЕРИЯ  \(g.chain)" + bonus, cx, cy - 63, 15 + 2 * p, amber, align: 0.5, track: 0.65, outline: true)
        }
        rect(0, h - 124, 330, 124, alpha(ink, 0.94), 0, alpha(ink, 0.01))
        rect(w - 349, h - 124, 349, 124, alpha(ink, 0.01), 0, alpha(ink, 0.95))
        label("\(g.health)", 43, h - 100, 47, low ? red : ivory, slant: 7, outline: true)
        rect(23, h - 81, 15, 5, low ? red : amber)
        rect(28, h - 86, 5, 15, low ? red : amber)
        for i in 0..<20 {
            let a = 32 + Float(i) * 10
            rect(a, h - 41, 8, 11, ink, 3)
            if g.health > i * 5 { rect(a, h - 41, 8, 11, low ? red : amber, 3) }
        }
        rect(32, h - 23, 203, 3, ink)
        rect(32, h - 23, 203 * (1 - g.dashCD / 1.28), 3, sea)
        let number = String(g.rounds[g.gun])
        label(number, w - 111, h - 101, 53, g.rounds[g.gun] < 5 ? amber : ivory, align: 1, slant: 7, outline: true)
        label("/ \(g.supply[g.gun])", w - 29, h - 76, 23, dull, align: 1, outline: true)
        label(g.gun == 0 ? "МЕЛЬНИЦА" : "РАЗЛОМ", w - 31, h - 38, 16, amber, align: 1, track: 2, outline: true)
        if g.loading > 0 {
            rect(cx - 46, cy + 67, 92, 5, ink)
            rect(cx - 46, cy + 67, 92 * (1 - g.loading / Combat.loadTime[g.gun]), 5, ivory)
        }
        rect(0, 0, 299, 84, alpha(ink, 0.87), 0, alpha(ink, 0))
        rect(w - 230, 0, 230, 92, alpha(ink, 0), 0, alpha(ink, 0.985))
        label(g.waveTitle, 32, 26, 17, ivory, track: 1, outline: true)
        label("ОСТАЛОСЬ   \(g.foes.count + g.pendingCount)", 32, 54, 13, dull, track: 1, outline: true)
        label(
            "\(g.score)", w - 33, snap.menu.settings.showFPS || snap.menu.diagnostic ? 44 : 26, 26, ivory, align: 1,
            slant: 3, outline: true)
        if let boss = g.foes.first(where: { $0.kind == .conductor }) {
            rect(cx - 87, 17, 174, 38, alpha(ink, 0.87), 6)
            label("ДИРИЖЁР", cx, 28, 16, ivory, align: 0.5, track: 2)
            rect(cx - 182, 57, 364, 8, ink)
            let life = boss.kind.vitality(cycle: g.cycles)
            rect(cx - 180, 59, 360 * Float(boss.hp) / Float(life), 4, amber)
        }
        if g.nextWave > 0 {
            label(
                "Волна \(g.waveNumber+1) через \(Int(ceil(g.nextWave)))", cx, cy - 141, 29, ivory, align: 0.5,
                outline: true)
            if g.wave == 0 && g.gentle {
                label("Шагни вбок и стреляй в такт", cx, cy - 96, 17, amber, align: 0.5, outline: true)
            }
        }
        if g.banner > 0 && g.wave < 3 {
            label(
                ["ПОДЖИГ", "ПЕРЕГРЕВ", "КРАСНАЯ ЗОНА"][g.wave], cx, 102, 24, ivory, align: 0.5, track: 3, outline: true)
        } else if g.rushBanner > 0 {
            label("НАТИСК", cx, 102, 24, amber, align: 0.5, track: 3, outline: true)
        }
        for f in g.foes {
            let d = f.center - g.eye
            let depth = dot(d, g.gaze)
            let lateral = dot(d, g.right), high = dot(d, g.up)
            if depth > 0 && abs(lateral) < depth * snap.lens * w / h && abs(high) < depth * snap.lens { continue }
            if length(d) > 24 && g.foes.count > 1 { continue }
            let direction = P(lateral, depth < 0 ? -depth : -high)
            let dir = direction / max(0.001, sqrt((direction * direction).sum()))
            let a = aim + dir * P(cx * 0.897, cy * 0.76)
            let n = P(-dir.y, dir.x)
            for sign: Float in [-1, 1] {
                line(a + n * 6 * sign, a + dir * 9, 5, ink)
                line(a + n * 6 * sign, a + dir * 9, 2.7, amber)
            }
        }
    }
}
