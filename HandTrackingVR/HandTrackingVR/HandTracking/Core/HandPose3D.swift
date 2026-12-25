import Foundation

/// Engine-independent 3D hand: this is what a future VR engine should consume.
/// Units: image heights. x right, y up, z towards the camera, relative to the wrist.
struct HandPose3D {
    var joints: [HandJoint: SIMD3<Double>]
    /// Apparent palm length (wrist to middle MCP) as a fraction of image height.
    var palmScale: Double
    var backFacesCamera: Bool

    /// Bone length leading to each joint, in palm lengths.
    static let boneLength: [HandJoint: Double] = [
        .thumbCMC: 0.40, .thumbMP: 0.48, .thumbIP: 0.35, .thumbTip: 0.30,
        .indexMCP: 0.98, .indexPIP: 0.45, .indexDIP: 0.27, .indexTip: 0.22,
        .middleMCP: 1.00, .middlePIP: 0.50, .middleDIP: 0.31, .middleTip: 0.24,
        .ringMCP: 0.94, .ringPIP: 0.46, .ringDIP: 0.30, .ringTip: 0.24,
        .littleMCP: 0.88, .littlePIP: 0.36, .littleDIP: 0.22, .littleTip: 0.22
    ]

    /// Vision gives 2D only, so depth is estimated from how much each bone is foreshortened.
    static func estimate(from hand: HandSkeleton, aspect: Double) -> HandPose3D {
        func flat(_ j: HandJoint) -> SIMD2<Double> {
            let p = hand.position(j)
            return SIMD2(p.x * aspect, -p.y)
        }
        func length(_ v: SIMD2<Double>) -> Double { (v * v).sum().squareRoot() }

        // The least foreshortened palm segment gives the scale.
        var scale = 0.02
        for j in [HandJoint.indexMCP, .middleMCP, .ringMCP, .littleMCP] {
            scale = max(scale, length(flat(j) - flat(.wrist)) / boneLength[j]!)
        }
        scale = max(scale, length(flat(.indexMCP) - flat(.littleMCP)) / 0.65)

        let a = flat(.indexMCP) - flat(.wrist)
        let b = flat(.littleMCP) - flat(.wrist)
        let cross = a.x * b.y - a.y * b.x
        let back = hand.id == .right ? cross < 0 : cross > 0
        let flexSign: Double = back ? -1 : 1

        var result: [HandJoint: SIMD3<Double>] = [.wrist: .zero]
        for chain in HandJoint.fingers {
            for i in 1..<chain.count {
                let parent = chain[i - 1], joint = chain[i]
                let bone = boneLength[joint]! * scale
                var d = flat(joint) - flat(parent)
                let seen = length(d)
                var dz = 0.0
                if seen > bone {
                    d *= bone / seen
                } else if seen < bone * 0.92 {
                    dz = (bone * bone - seen * seen).squareRoot() * (i == 1 ? -0.5 : flexSign)
                }
                var v = SIMD3(d.x, d.y, dz)
                let n = (v * v).sum().squareRoot()
                v = n > 1e-9 ? v * (bone / n) : SIMD3(0, bone, 0)
                result[joint] = result[parent]! + v
            }
        }
        return HandPose3D(joints: result, palmScale: scale, backFacesCamera: back)
    }
}
