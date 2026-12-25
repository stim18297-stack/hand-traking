import Foundation

/// Normalized image point: x to the right, y down, 0...1 of the portrait camera frame.
typealias NormPoint = SIMD2<Double>

enum HandID: Int, CaseIterable {
    case left, right
    var title: String { self == .left ? "L" : "R" }
}

enum HandJoint: Int, CaseIterable {
    case wrist
    case thumbCMC, thumbMP, thumbIP, thumbTip
    case indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip
    case ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip

    /// Each chain starts at the wrist and ends at a fingertip.
    static let fingers: [[HandJoint]] = [
        [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
        [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
        [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip],
        [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
        [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip]
    ]
    static let palmOutline: [HandJoint] = [.wrist, .thumbCMC, .indexMCP, .middleMCP, .ringMCP, .littleMCP]
    static let palmCore: [HandJoint] = [.wrist, .indexMCP, .middleMCP, .ringMCP, .littleMCP]

    var isTip: Bool { [.thumbTip, .indexTip, .middleTip, .ringTip, .littleTip].contains(self) }
}

struct JointPoint: Equatable {
    var position: NormPoint
    var confidence: Float
    /// True when the camera did not see this joint and the position was carried over.
    var isEstimated: Bool = false
}

enum HandVisibility: String {
    case tracked    // following the real hand
    case returning  // blending back after being lost
    case held       // out of view: frozen at the last good pose
}

struct HandSkeleton: Equatable {
    let id: HandID
    var joints: [HandJoint: JointPoint]
    var confidence: Float
    var lastUpdate: TimeInterval
    var visibility: HandVisibility

    func position(_ joint: HandJoint) -> NormPoint { joints[joint]?.position ?? .zero }

    var palmCenter: NormPoint {
        HandJoint.palmCore.reduce(NormPoint.zero) { $0 + position($1) } / Double(HandJoint.palmCore.count)
    }
}

/// One hand as reported by the detector, independent of Vision.
struct HandObservation {
    var chirality: HandID?
    var joints: [HandJoint: JointPoint]
    var confidence: Float
}
