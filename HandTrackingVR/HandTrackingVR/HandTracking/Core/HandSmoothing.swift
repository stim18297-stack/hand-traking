import Foundation

/// One Euro filter: strong smoothing for a still hand, almost none for a fast one.
struct OneEuroFilter {
    var minCutoff: Double
    var beta: Double
    var derivativeCutoff = 1.0
    private var value: NormPoint?
    private var velocity = NormPoint.zero
    private var time: TimeInterval = 0

    init(minCutoff: Double, beta: Double) {
        self.minCutoff = minCutoff
        self.beta = beta
    }

    private func alpha(_ cutoff: Double, _ dt: Double) -> Double {
        let tau = 1.0 / (2.0 * Double.pi * cutoff)
        return 1.0 / (1.0 + tau / dt)
    }

    mutating func filter(_ x: NormPoint, at t: TimeInterval) -> NormPoint {
        guard let previous = value, t > time else {
            value = x
            velocity = .zero
            time = t
            return x
        }
        let dt = t - time
        time = t
        let raw = (x - previous) / dt
        velocity += (raw - velocity) * alpha(derivativeCutoff, dt)
        let speed = (velocity * velocity).sum().squareRoot()
        let result = previous + (x - previous) * alpha(minCutoff + beta * speed, dt)
        value = result
        return result
    }
}

struct HandSmoother {
    private var filters: [HandJoint: OneEuroFilter] = [:]

    mutating func reset() { filters.removeAll() }

    /// strength: 0 (almost raw) ... 1 (very smooth).
    mutating func smooth(_ joints: [HandJoint: JointPoint], at time: TimeInterval,
                         strength: Double) -> [HandJoint: JointPoint] {
        let minCutoff = 4.0 - 3.3 * min(max(strength, 0), 1)
        var result = joints
        for (joint, point) in joints {
            var f = filters[joint] ?? OneEuroFilter(minCutoff: minCutoff, beta: 8)
            f.minCutoff = minCutoff
            result[joint]?.position = f.filter(point.position, at: time)
            filters[joint] = f
        }
        return result
    }
}
