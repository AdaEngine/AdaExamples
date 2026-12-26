import Foundation
import SAGACompiler

for pair in [["Visor"]] {
    let source = try pair.map { try String(contentsOfFile: "Assets/" + $0 + ".wesl", encoding: .utf8) }.joined(
        separator: "\n")
    do {
        if case .spirv(let words) = try IndependentShaderCompiler().compile(.wgsl(source), to: .spirv) {
            print(pair, words.count, "SPIR-V words")
        }
    } catch {
        print(pair, error)
        exit(1)
    }
}
