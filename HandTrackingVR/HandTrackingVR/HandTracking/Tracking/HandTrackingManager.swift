import Foundation
import Vision
import CoreVideo

/// Vision hand pose detection. `process` runs on the camera's video queue.
final class HandTrackingManager {
    struct Options {
        var fps = 30
        var swapHands = false
        var minConfidence: Float = 0.3
        var smoothing = 0.4
    }

    let store: TrackingStore
    private let tracker = HandTracker()
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()

    private let lock = NSLock()
    private var options = Options()
    private var needsReset = false

    private var nextTime: TimeInterval = 0
    private var windowStart: TimeInterval = 0
    private var framesIn = 0
    private var framesDone = 0
    private var cameraFPS = 0
    private var trackingFPS = 0

    init(store: TrackingStore) { self.store = store }

    func update(_ new: Options) {
        lock.lock(); options = new; lock.unlock()
    }

    func reset() {
        lock.lock(); needsReset = true; lock.unlock()
    }

    private static let jointMap: [(VNHumanHandPoseObservation.JointName, HandJoint)] = [
        (.wrist, .wrist),
        (.thumbCMC, .thumbCMC), (.thumbMP, .thumbMP), (.thumbIP, .thumbIP), (.thumbTip, .thumbTip),
        (.indexMCP, .indexMCP), (.indexPIP, .indexPIP), (.indexDIP, .indexDIP), (.indexTip, .indexTip),
        (.middleMCP, .middleMCP), (.middlePIP, .middlePIP), (.middleDIP, .middleDIP), (.middleTip, .middleTip),
        (.ringMCP, .ringMCP), (.ringPIP, .ringPIP), (.ringDIP, .ringDIP), (.ringTip, .ringTip),
        (.littleMCP, .littleMCP), (.littlePIP, .littlePIP), (.littleDIP, .littleDIP), (.littleTip, .littleTip)
    ]

    func process(_ buffer: CVPixelBuffer, time: TimeInterval) {
        lock.lock()
        let opts = options
        let reset = needsReset
        needsReset = false
        lock.unlock()
        if reset { tracker.reset(); nextTime = 0 }

        framesIn += 1
        if time - windowStart >= 1 {
            cameraFPS = framesIn
            trackingFPS = framesDone
            framesIn = 0
            framesDone = 0
            windowStart = time
        }

        var limit = opts.fps
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal == .serious { limit = min(limit, 15) }
        if thermal == .critical { limit = min(limit, 10) }

        // Tolerance keeps timestamp jitter from halving the rate.
        let interval = 1.0 / Double(max(limit, 1))
        guard time >= nextTime - 0.004 else { return }
        nextTime = max(nextTime + interval, time)

        let started = ProcessInfo.processInfo.systemUptime
        // The sensor is landscape; .right makes Vision see an upright portrait image.
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .right, options: [:])
        var observations: [HandObservation] = []
        do {
            try handler.perform([request])
            observations = (request.results ?? []).compactMap { convert($0, swap: opts.swapHands) }
        } catch {
            NSLog("Hand pose failed: \(error.localizedDescription)")
        }

        tracker.config.minConfidence = opts.minConfidence
        tracker.config.smoothing = opts.smoothing
        let hands = tracker.process(observations, time: time)
        framesDone += 1

        store.publish(TrackingFrame(
            hands: hands,
            aspect: Double(CVPixelBufferGetHeight(buffer)) / Double(CVPixelBufferGetWidth(buffer)),
            cameraFPS: cameraFPS,
            trackingFPS: trackingFPS,
            processingMs: (ProcessInfo.processInfo.systemUptime - started) * 1000,
            thermalLimited: limit < opts.fps))
    }

    private func convert(_ o: VNHumanHandPoseObservation, swap: Bool) -> HandObservation? {
        guard let points = try? o.recognizedPoints(.all) else { return nil }
        var joints: [HandJoint: JointPoint] = [:]
        for (name, joint) in Self.jointMap {
            guard let p = points[name], p.confidence > 0 else { continue }
            // Vision's origin is bottom-left; ours is top-left.
            joints[joint] = JointPoint(position: NormPoint(Double(p.location.x), 1 - Double(p.location.y)),
                                       confidence: p.confidence)
        }
        var side: HandID?
        switch o.chirality {
        case .left: side = swap ? .right : .left
        case .right: side = swap ? .left : .right
        default: side = nil
        }
        // observation.confidence is coarse, so report the mean joint confidence.
        let mean = joints.values.reduce(0) { $0 + $1.confidence } / Float(max(joints.count, 1))
        return HandObservation(chirality: side, joints: joints, confidence: mean)
    }
}
