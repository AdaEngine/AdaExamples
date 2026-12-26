import AdaAnimation
import AdaAssets
import AdaScene
import Math

/// The GLB animations and the weapon rigs share a palette upload path. Bind vertices
/// already live in model space, so each joint maps directly from that space.
enum FoundryRig {
    static func skin(root: Entity.ID, joints: Int) -> SkinnedMesh3DComponent {
        precondition(joints > 0)
        let binding = GLTFImportResult.Skin(
            name: nil, joints: Array(1...joints), skeletonRootIndex: 0,
            inverseBindMatrices: Array(repeating: .identity, count: joints))
        return SkinnedMesh3DComponent(modelRoot: root, meshNodeIndex: 0, skin: binding)
    }

    static func apply(_ pose: [Transform3D], to skin: inout SkinnedMesh3DComponent) throws {
        guard pose.count == skin.skin.joints.count else { throw SkeletalAnimationError.invalidHierarchy }
        guard pose != skin.matrices else { return }
        // Keep the mesh root at identity. Poses include the full joint chain,
        // so the remaining nodes are siblings and use matrix-authored rests.
        var nodes: [SkeletalRig.Node] = []
        nodes.reserveCapacity(pose.count + 1)
        nodes.append(.init(parentIndex: nil, restPose: nil, restMatrix: .identity))
        for matrix in pose {
            nodes.append(.init(parentIndex: 0, restPose: nil, restMatrix: matrix))
        }
        let player = try SkeletalAnimationPlayer(rig: SkeletalRig(nodes: nodes), clips: [])
        skin.updateMatrices(using: player)
    }

    private static func smooth(_ low: Float, _ high: Float, _ x: Float) -> Float {
        let t = min(1, max(0, (x - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    private static func turn(_ angle: Float, axis: Vector3, about pivot: Vector3 = .zero) -> Transform3D {
        var rotation = Transform3D(quat: Quat(axis: axis, angle: angle))
        let center = Vector4(pivot, 1)
        rotation.w += center - rotation * center
        return rotation
    }

    static func weapon(_ shot: Shot, shown: Int) -> [Transform3D] {
        let game = shot.game
        let reload = game.loading > 0 ? 1 - game.loading / Combat.loadTime[game.gun] : 0
        let cycle = game.changing > 0 ? 0 : min(1, max(0, game.cd / (shown == 0 ? 0.1 : 0.365)))
        let raised = smooth(0, 0.31, reload) * (1 - smooth(0.72, 1, reload))
        let opened = smooth(0.13, 0.41, reload) * (1 - smooth(0.58, 0.79, reload))
        let rack = smooth(0.71, 0.81, reload) * (1 - smooth(0.825, 0.925, reload))
        let drop = max(0, sin(game.changing / 0.22 * .pi))
        let sway: Float = shot.menu.settings.steady ? 0 : 1
        let bob = sin(game.step * 2) * 0.008 + sin(shot.time * 2.7) * 0.0026
        let offset = Vector3(
            0.225 + sin(game.step) * 0.014 * sway - 0.062 * raised,
            -0.241 + (bob - game.landing * 0.026) * sway - 0.17 * drop,
            0.084 - 0.083 * game.kick + 0.046 * raised)
        let pitch = drop * 0.87 - game.kick * 0.165 - raised * 0.143
        let roll = -0.46 * raised + 0.05 * rack + 0.11 * drop
        let barrelAxis: Vector3 = [0, 0, 1]
        let body = Transform3D(translation: offset) * turn(pitch, axis: .right) * turn(roll, axis: barrelAxis)
        var joints = [Transform3D](repeating: body, count: 19)
        let stroke = max(rack, sin(cycle * .pi))
        joints[15] = body * Transform3D(translation: [0, 0, -0.059 * stroke])
        if shown == 0 {
            joints[7] = body * turn(shot.barrel, axis: barrelAxis)
            let feed = -0.284 * smooth(0.1, 0.75, cycle)
            joints[13] = body * turn(feed, axis: barrelAxis, about: [-0.119, -0.034, 0])
            joints[14] = body * turn(-1.18 * opened, axis: barrelAxis, about: [-0.073, 0.07, 0])
            joints[18] = body * Transform3D(translation: Vector3(-0.011, -0.09, -0.085) * opened)
        } else {
            let pump = smooth(0.1, 0.37, cycle) * (1 - smooth(0.43, 0.69, cycle))
            joints[16] = body * Transform3D(translation: [0, 0, -0.092 * max(rack, pump)])
            let fraction = Float(game.rounds[shown]) / Float(Combat.capacity[shown])
            let pressure = fraction + (1 - fraction) * smooth(0.28, 0.92, reload)
            let angle = -2.19 + 3.03 * pressure + 0.14 * cycle * sin(29 * cycle)
            joints[17] = body * turn(angle, axis: [-0.23, 0.509, -0.843], about: [-0.126, 0.093, 0.316])
        }
        return joints
    }
}
