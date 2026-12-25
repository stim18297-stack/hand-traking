import Foundation
import Combine

struct TrackingFrame {
    var hands: [HandSkeleton] = []
    /// Width / height of the portrait camera image.
    var aspect: Double = 9.0 / 16.0
    var cameraFPS = 0
    var trackingFPS = 0
    var processingMs = 0.0
    var thermalLimited = false

    var visibleCount: Int { hands.filter { $0.visibility != .held }.count }
}

/// Keeps only the latest result. SwiftUI observes `frame`; the render thread reads `latest()`.
final class TrackingStore: ObservableObject {
    @Published private(set) var frame = TrackingFrame()

    private let lock = NSLock()
    private var newest = TrackingFrame()
    private var scheduled = false

    func latest() -> TrackingFrame {
        lock.lock(); defer { lock.unlock() }
        return newest
    }

    func publish(_ value: TrackingFrame) {
        lock.lock()
        newest = value
        let needsDispatch = !scheduled
        scheduled = true
        lock.unlock()
        guard needsDispatch else { return }
        DispatchQueue.main.async {
            self.lock.lock()
            let value = self.newest
            self.scheduled = false
            self.lock.unlock()
            self.frame = value
        }
    }
}
