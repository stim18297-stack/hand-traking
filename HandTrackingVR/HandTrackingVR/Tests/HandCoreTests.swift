import XCTest
@testable import HandCore

final class HandCoreTests: XCTestCase {
    /// An open right hand seen from the back, centred on (x, y).
    private func observation(x: Double, y: Double, side: HandID = .right) -> HandObservation {
        let mirror: Double = side == .right ? 1 : -1
        var joints: [HandJoint: JointPoint] = [:]
        for (f, chain) in HandJoint.fingers.enumerated() {
            for (i, joint) in chain.enumerated() {
                let dx = mirror * Double(f - 2) * 0.025 * Double(min(i, 2))
                joints[joint] = JointPoint(position: NormPoint(x + dx, y + 0.08 - Double(i) * 0.04),
                                           confidence: 0.9)
            }
        }
        return HandObservation(chirality: side, joints: joints, confidence: 0.9)
    }

    func testLostHandStaysFrozen() {
        let tracker = HandTracker()
        let before = tracker.process([observation(x: 0.7, y: 0.5)], time: 0)
        let after = tracker.process([], time: 1)
        XCTAssertEqual(after.first?.visibility, .held)
        XCTAssertEqual(after.first?.joints, before.first?.joints)
        XCTAssertEqual(tracker.process([], time: 60).first?.joints, before.first?.joints)
    }

    func testReturnIsSmooth() {
        let tracker = HandTracker()
        let start = tracker.process([observation(x: 0.3, y: 0.5)], time: 0)[0].position(.wrist).x
        _ = tracker.process([], time: 1)
        var previous = start
        for i in 0..<20 {
            let hand = tracker.process([observation(x: 0.8, y: 0.5)], time: 2 + Double(i) / 30)[0]
            let x = hand.position(.wrist).x
            XCTAssertLessThan(x - previous, 0.15)
            previous = x
        }
        XCTAssertEqual(previous, start + 0.5, accuracy: 0.01)
    }

    func testTwoHandsKeepIdentity() {
        let tracker = HandTracker()
        let l = observation(x: 0.3, y: 0.5, side: .left)
        let r = observation(x: 0.7, y: 0.5, side: .right)
        _ = tracker.process([l, r], time: 0)
        let hands = tracker.process([r, l], time: 0.033)
        XCTAssertEqual(hands.count, 2)
        XCTAssertEqual(hands[0].id, .left)
        XCTAssertLessThan(hands[0].position(.wrist).x, hands[1].position(.wrist).x)
    }

    func testHandAtEdgeIsNotFollowed() {
        let tracker = HandTracker()
        let before = tracker.process([observation(x: 0.7, y: 0.5)], time: 0)
        let after = tracker.process([observation(x: 0.995, y: 0.5)], time: 0.033)
        XCTAssertEqual(after[0].visibility, .held)
        XCTAssertEqual(after[0].joints, before[0].joints)
    }

    func testFilterReducesJitter() {
        var filter = OneEuroFilter(minCutoff: 1, beta: 8)
        var spread = 0.0
        for i in 0..<60 {
            let noisy = NormPoint(0.5 + (i % 2 == 0 ? 0.003 : -0.003), 0.5)
            let out = filter.filter(noisy, at: Double(i) / 30)
            if i > 30 { spread = max(spread, abs(out.x - 0.5)) }
        }
        XCTAssertLessThan(spread, 0.0015)
    }

    func testBoneLengthsStayAnatomical() {
        let hand = HandTracker().process([observation(x: 0.5, y: 0.5)], time: 0)[0]
        let pose = HandPose3D.estimate(from: hand, aspect: 9.0 / 16.0)
        XCTAssertTrue(pose.backFacesCamera)
        for chain in HandJoint.fingers {
            for i in 1..<chain.count {
                let d = pose.joints[chain[i]]! - pose.joints[chain[i - 1]]!
                let length = (d * d).sum().squareRoot()
                XCTAssertEqual(length, HandPose3D.boneLength[chain[i]]! * pose.palmScale, accuracy: 1e-6)
            }
        }
    }
}
