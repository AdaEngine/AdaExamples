#if os(WASI)
import BeatClock
import Foundation

/// Mado delivers physical keys, buttons and pointer motion through AdaInput.
/// The browser must grant pointer lock during the original user gesture,
/// before the next game update can handle the corresponding menu action.
enum BrowserInput {
    static func publish(_ menu: Menu, phase: Phase, width: Float, height: Float) {
        guard phase != .fighting, width > 0, height > 0 else {
            zg_input_layout(phase == .fighting ? 1 : 0, 0, 0, 0, 0, 0, 0)
            return
        }
        let canvas = Canvas(width: width, height: height)
        let layout = menu.layout(phase)
        var rows: Int32 = 0
        for (index, entry) in menu.entries(phase).enumerated() {
            switch entry.action {
            case .start, .resume, .survival: rows |= 1 << index
            default: break
            }
        }
        // Fractions of the actual viewport keep the HUD and DOM hit areas
        // aligned even when CSS sizing and the drawing buffer differ.
        let x = 84 + canvas.padX
        zg_input_layout(
            0, rows, Int32(menu.selected), x / canvas.w, (x + layout.width) / canvas.w,
            (canvas.padY + layout.top) / canvas.h, layout.row / canvas.h)
    }

    static func loadSettings() -> Data? {
        var bytes = [UInt8](repeating: 0, count: 4096)
        let count = bytes.withUnsafeMutableBufferPointer {
            Int(zg_settings_load($0.baseAddress, Int32($0.count)))
        }
        guard count > 0, count <= bytes.count else { return nil }
        return Data(bytes.prefix(count))
    }

    private enum SaveError: Error { case unavailable }

    static func saveSettings(_ data: Data) throws {
        let saved = data.withUnsafeBytes { bytes in
            zg_settings_save(bytes.bindMemory(to: UInt8.self).baseAddress, Int32(bytes.count))
        }
        if saved == 0 { throw SaveError.unavailable }
    }
}
#endif
