import AdaAnimation
import AdaAssets
import AdaEngine
import Foundation
import Math

// All four glTF meshes face +X. Centre them over the same gameplay anchors
// as the original animations, facing -Z in the camera's model space.
struct DemonBasis {
    let center: Vector3
    let scale, height: Float
    init(_ kind: Species) {
        switch kind {
        case .hound:     (center, scale, height) = ([0.11, 0.50, 0], 2.268, 0.008)
        case .seer:      (center, scale, height) = ([0, 0.50, 0], 2.595, 0.1167)
        case .guardDog:  (center, scale, height) = ([0.03, 0.4205465, 0], 2.697, 0.008)
        case .conductor: (center, scale, height) = ([-0.041, 0.50, 0], 2.5644, 0.008)
        }
    }

    var matrix: Transform3D {
        Transform3D([0, 0, -scale, 0], [0, scale, 0, 0], [scale, 0, 0, 0],
                    [center.z * scale, center.y * scale + height, -center.x * scale, 1])
    }
    func axis(_ v: F) -> Vector3 { [v.z, v.y, -v.x] }
    func position(_ p: F) -> Vector3 {
        let v = axis(p) + Vector3(center.z, center.y, -center.x)
        return v * scale + Vector3(0, height, 0)
    }
}

struct DemonVertex {
    let position, normal, uv, tangent, joints, weights: F
}

private extension Transform3D {
    func mixed(with next: Self, by alpha: Float) -> Self {
        if alpha <= 0 { return self }
        if alpha >= 1 { return next }
        return Self(x + (next.x - x) * alpha, y + (next.y - y) * alpha,
                    z + (next.z - z) * alpha, w + (next.w - w) * alpha)
    }
}

/// Resample the authored clips once. Each character uses its own gait,
/// attack phase and skin in Core3D, sharing these read-only keyframes.
struct DemonAsset {
    private struct Clip: Sendable {
        let duration: Double
        let frameCount, jointCount: Int
        let joints: [Transform3D]

        func sample(at phase: Float) -> (Int, Int, Float) {
            let frame = limit(phase, 0, 1) * Float(frameCount - 1)
            let first = Int(frame)
            return (first * jointCount, min(first + 1, frameCount - 1) * jointCount, frame - Float(first))
        }

        func joint(_ index: Int, at sample: (Int, Int, Float)) -> Transform3D {
            joints[sample.0 + index].mixed(with: joints[sample.1 + index], by: sample.2)
        }
    }

    let filename: String
    let geometry: ScenePart
    private let idle, move, attack: Clip
    private let run: Clip?
    private let alternate: (intent: Windup, clip: Clip)?
    private let jointCount: Int
    private let airborne: Bool
    private let stagger: [Float]

    @MainActor init(_ species: Species, surfaces: FoundrySurfaces) throws {
        let filename: String
        let clipNames: (idle: String, move: String, run: String?, attack: String, alternate: (Windup, String)?)
        switch species {
        case .hound:
            filename = "HornedStalker.glb"
            clipNames = ("Idle", "Walk", "Run", "Attack", nil)
        case .seer:
            filename = "HoodedReaper.glb"
            clipNames = ("Hover", "Glide", nil, "Cast", nil)
        case .guardDog:
            filename = "RamJuggernaut.glb"
            clipNames = ("Idle", "Walk", nil, "Attack", (.charge, "Charge"))
        case .conductor:
            filename = "FurnaceKnight.glb"
            clipNames = ("Idle", "Walk", nil, "Attack", (.volley, "Cast"))
        }
        self.filename = filename
        airborne = species == .seer
        let asset = try NativeGLTFLoader().load(
            data: Files.read(filename), allowExternalResources: false)
        guard let node = asset.nodes.first(where: { $0.skinIndex != nil && $0.meshIndex != nil }),
            let meshIndex = node.meshIndex, let skinIndex = node.skinIndex,
            asset.meshes.indices.contains(meshIndex), asset.skins.indices.contains(skinIndex),
            asset.meshes[meshIndex].primitives.count == 1,
            let primitive = asset.meshes[meshIndex].primitives.first, primitive.mode == .triangles,
            let skinning = primitive.skinning, let indices = primitive.indices,
            let materialIndex = primitive.materialIndex, asset.materials.indices.contains(materialIndex),
            let positions = primitive.attributes[.position]?.vector3Values(), !positions.isEmpty,
            let normals = primitive.attributes[.normal]?.vector3Values(), normals.count == positions.count,
            let uvs = primitive.attributes[.texCoord(0)]?.vector2Values(), uvs.count == positions.count,
            let tangents = primitive.attributes[.tangent]?.vector4Values(), tangents.count == positions.count,
            skinning.jointIndices.count == positions.count, skinning.weights.count == positions.count,
            indices.allSatisfy({ $0 < positions.count })
        else { throw Failure.asset("\(filename) geometry or skin") }
        let skin = asset.skins[skinIndex]
        jointCount = skin.joints.count
        guard !skin.joints.isEmpty, skin.joints.count == skin.inverseBindMatrices.count,
            skinning.jointIndices.allSatisfy({ $0.max() < skin.joints.count })
        else { throw Failure.asset("\(filename) joints") }
        let vertices = positions.indices.map { i in
            let p = positions[i]
            let n = normals[i]
            let uv = uvs[i]
            let t = tangents[i]
            let j = skinning.jointIndices[i]
            let w = skinning.weights[i]
            return DemonVertex(
                position: F(p.x, p.y, p.z, 1), normal: F(n.x, n.y, n.z, 0), uv: F(uv.x, uv.y, 0, 0),
                tangent: F(t.x, t.y, t.z, t.w), joints: F(Float(j.x), Float(j.y), Float(j.z), Float(j.w)),
                weights: F(w.x, w.y, w.z, w.w))
        }
        let material = asset.materials[materialIndex]
        let textureIndices = [
            material.baseColorTextureIndex, material.normalTextureIndex, material.metallicRoughnessTextureIndex,
        ]
        let textures: [Data] = try textureIndices.map {
            guard let index = $0, asset.textures.indices.contains(index) else {
                throw Failure.asset("\(filename) material")
            }
            let source = asset.textures[index].source
            guard asset.images.indices.contains(source), let image = asset.images[source].data else {
                throw Failure.asset("\(filename) texture")
            }
            return image
        }
        let align = DemonBasis(species)
        geometry = try surfaces.demon(species, name: filename, vertices: vertices, indices: indices,
                                      textures: textures, basis: align)
        let basis = align.matrix
        let inverse = basis.inverse
        stagger = skin.inverseBindMatrices.map { bind in
            let y = (basis * bind.inverse).w.y
            let t = limit((y - 0.91) / 0.57, 0, 1)
            return t * t * (3 - 2 * t)
        }
        let rig = try GLTFAnimationAdapter.makeRig(nodes: asset.nodes, meshes: asset.meshes)
        let clips = try GLTFAnimationAdapter.makeClips(asset.animations, nodes: asset.nodes, meshes: asset.meshes)
        var player = try SkeletalAnimationPlayer(rig: rig, clips: clips)
        player.repeats = false
        // Share sampled joint transforms across every instance. Only the blended palette is uploaded per frame.
        func sample(_ name: String) throws -> Clip {
            guard let clip = clips.first(where: { $0.name == name }), clip.duration > 0 else {
                throw Failure.asset("\(filename) animation \(name)")
            }
            try player.play(name, transitionDuration: 0)
            let intervals = max(1, Int((clip.duration * 60).rounded()))
            var joints = [Transform3D]()
            joints.reserveCapacity((intervals + 1) * skin.joints.count)
            for frame in 0...intervals {
                player.seek(to: clip.duration * Double(frame) / Double(intervals))
                for (node, bind) in zip(skin.joints, skin.inverseBindMatrices) {
                    joints.append(basis * (player.globalTransforms[node] * bind) * inverse)
                }
            }
            return Clip(
                duration: clip.duration, frameCount: intervals + 1, jointCount: skin.joints.count, joints: joints)
        }
        idle = try sample(clipNames.idle)
        move = try sample(clipNames.move)
        run = try clipNames.run.map(sample)
        attack = try sample(clipNames.attack)
        alternate = try clipNames.alternate.map { (intent: $0.0, clip: try sample($0.1)) }
    }

    func pose(_ motion: DemonMotion, hit: Float = 0, collapse: Float = 0) -> [Transform3D] {
        var joints: [Transform3D] = []
        joints.reserveCapacity(jointCount)
        let fall = smooth(0, 0.93, collapse)
        let lean = Transform3D(translation: [0, -0.24 * fall, 0.22 * fall]) *
            Transform3D(quat: Quat(axis: .right, angle: 1.08 * fall))
        let idlePhase = (motion.age / Float(idle.duration)).truncatingRemainder(dividingBy: 1)
        // Walk and run follow distance on the ground. The flying clip follows time, even while strafing slowly.
        let moveCycles = airborne ? motion.age / Float(move.duration) : motion.stride / (2 * Float.pi)
        let movePhase = moveCycles.truncatingRemainder(dividingBy: 1)
        let idleSample = idle.sample(at: idlePhase)
        let moveSample = move.sample(at: movePhase)
        let runSample = run?.sample(at: movePhase)
        let moveWeight = smooth(0.06, 0.46, motion.gait)
        let runWeight = smooth(0.51, 0.95, motion.gait)
        let attackPhase = motion.attack ?? 0
        let attackWeight = smooth(0, 0.16, attackPhase) * (1 - smooth(0.82, 1, attackPhase))
        let action = alternate.flatMap { $0.intent == motion.intent ? $0.clip : nil } ?? attack
        let attackSample = action.sample(at: attackPhase)
        for joint in 0..<jointCount {
            var moving = move.joint(joint, at: moveSample)
            if let run, let runSample { moving = moving.mixed(with: run.joint(joint, at: runSample), by: runWeight) }
            let pose = idle.joint(joint, at: idleSample).mixed(with: moving, by: moveWeight)
            var matrix = pose
            if attackWeight > 0 {
                matrix = pose.mixed(with: action.joint(joint, at: attackSample), by: attackWeight)
            }
            if fall > 0 { matrix = lean * matrix }
            if hit > 0 {
                let recoil = hit * stagger[joint]
                matrix.w += Vector4(0, 0.035 * recoil, 0.094 * recoil, 0)
            }
            joints.append(matrix)
        }
        return joints
    }

    private func smooth(_ lo: Float, _ hi: Float, _ value: Float) -> Float {
        let t = limit((value - lo) / (hi - lo), 0, 1)
        return t * t * (3 - 2 * t)
    }
}
