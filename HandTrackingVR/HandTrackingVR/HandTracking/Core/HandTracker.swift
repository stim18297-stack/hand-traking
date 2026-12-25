import Foundation

struct TrackerConfig {
    var minConfidence: Float = 0.3
    var smoothing: Double = 0.4
    var minReliableJoints = 12
    /// Palm center closer to the frame border than this counts as "out of view".
    var edgeMargin = 0.03
    var returnDuration: TimeInterval = 0.25
    /// Consecutive good frames needed before a lost hand is accepted again.
    var reacquireFrames = 2
}

/// Turns raw detections into two persistent hands: identity, smoothing, freeze and return.
final class HandTracker {
    var config = TrackerConfig()

    private struct Slot {
        var skeleton: HandSkeleton?
        var smoother = HandSmoother()
        var blendFrom: [HandJoint: JointPoint]?
        var blendStart: TimeInterval = 0
        var goodFrames = 0
        var disagreement = 0
    }

    private var slots: [HandID: Slot] = [.left: Slot(), .right: Slot()]

    func reset() { slots = [.left: Slot(), .right: Slot()] }

    func process(_ observations: [HandObservation], time: TimeInterval) -> [HandSkeleton] {
        let valid = Array(observations.filter(isUsable).sorted { $0.confidence > $1.confidence }.prefix(2))
        let assigned = assign(valid, time: time)
        for id in HandID.allCases {
            if let obs = assigned[id] { update(id, with: obs, time: time) } else { markLost(id) }
        }
        return HandID.allCases.compactMap { slots[$0]?.skeleton }
    }

    private func isUsable(_ o: HandObservation) -> Bool {
        let reliable = o.joints.values.filter { $0.confidence >= config.minConfidence }.count
        guard reliable >= config.minReliableJoints,
              let wrist = o.joints[.wrist], wrist.confidence >= config.minConfidence else { return false }
        let palm = HandJoint.palmCore.compactMap { o.joints[$0]?.position }
        let c = palm.reduce(NormPoint.zero, +) / Double(max(palm.count, 1))
        let m = config.edgeMargin
        return c.x > m && c.x < 1 - m && c.y > m && c.y < 1 - m
    }

    private func cost(_ o: HandObservation, _ id: HandID, time: TimeInterval) -> Double {
        let slot = slots[id]!
        var distance = 0.25
        if let s = slot.skeleton, time - s.lastUpdate < 0.4, let w = o.joints[.wrist] {
            let d = w.position - s.position(.wrist)
            distance = (d * d).sum().squareRoot()
        }
        // Vision kept saying this is the other hand: stop trusting continuity.
        if slot.disagreement > 10 { distance = 0.25 }
        let mismatch = o.chirality.map { $0 != id } ?? false
        return distance + (mismatch ? 0.15 : 0)
    }

    private func assign(_ obs: [HandObservation], time: TimeInterval) -> [HandID: HandObservation] {
        if obs.count == 1 {
            let o = obs[0]
            return cost(o, .left, time: time) <= cost(o, .right, time: time) ? [.left: o] : [.right: o]
        }
        if obs.count == 2 {
            let straight = cost(obs[0], .left, time: time) + cost(obs[1], .right, time: time)
            let crossed = cost(obs[1], .left, time: time) + cost(obs[0], .right, time: time)
            return straight <= crossed ? [.left: obs[0], .right: obs[1]] : [.left: obs[1], .right: obs[0]]
        }
        return [:]
    }

    private func markLost(_ id: HandID) {
        slots[id]!.goodFrames = 0
        slots[id]!.blendFrom = nil
        slots[id]!.skeleton?.visibility = .held
    }

    private func update(_ id: HandID, with o: HandObservation, time: TimeInterval) {
        var slot = slots[id]!
        defer { slots[id] = slot }

        if let c = o.chirality, c != id { slot.disagreement += 1 } else { slot.disagreement = 0 }
        slot.goodFrames += 1

        let previous = slot.skeleton
        if previous?.visibility == .held {
            if slot.goodFrames < config.reacquireFrames { return }
            slot.smoother.reset()
            slot.blendFrom = previous?.joints
            slot.blendStart = time
        }

        // Unseen joints follow the wrist instead of jumping.
        var joints = o.joints
        for joint in HandJoint.allCases {
            let current = o.joints[joint]
            if let current = current, current.confidence >= config.minConfidence { continue }
            if let old = previous?.joints[joint], let wristNow = o.joints[.wrist] {
                let shift = wristNow.position - previous!.position(.wrist)
                joints[joint] = JointPoint(position: old.position + shift,
                                           confidence: current?.confidence ?? 0, isEstimated: true)
            } else {
                let fallback = current?.position ?? o.joints[.wrist]!.position
                joints[joint] = JointPoint(position: fallback, confidence: current?.confidence ?? 0,
                                           isEstimated: true)
            }
        }
        joints = slot.smoother.smooth(joints, at: time, strength: config.smoothing)

        var visibility = HandVisibility.tracked
        if let from = slot.blendFrom {
            let t = (time - slot.blendStart) / max(config.returnDuration, 0.001)
            if t < 1 {
                let s = t * t * (3 - 2 * t)
                for (joint, point) in joints {
                    if let a = from[joint]?.position {
                        joints[joint]?.position = a + (point.position - a) * s
                    }
                }
                visibility = .returning
            } else {
                slot.blendFrom = nil
            }
        }
        slot.skeleton = HandSkeleton(id: id, joints: joints, confidence: o.confidence,
                                     lastUpdate: time, visibility: visibility)
    }
}
