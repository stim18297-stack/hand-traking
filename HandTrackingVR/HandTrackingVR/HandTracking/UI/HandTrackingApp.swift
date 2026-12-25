import SwiftUI
import Combine

/// Wires the independent modules together.
final class AppModel: ObservableObject {
    let settings = AppSettings()
    let camera = CameraManager()
    let store = TrackingStore()
    let tracking: HandTrackingManager
    private var subscription: AnyCancellable?

    init() {
        let manager = HandTrackingManager(store: store)
        tracking = manager
        camera.onFrame = { buffer, time in manager.process(buffer, time: time) }
        subscription = settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.apply() }
        apply()
    }

    private func apply() {
        tracking.update(.init(fps: settings.processingFPS,
                              swapHands: settings.swapHands,
                              minConfidence: Float(settings.minConfidence),
                              smoothing: settings.smoothing))
        camera.apply(quality: settings.quality, frameRate: settings.processingFPS)
    }

    func setActive(_ active: Bool) {
        UIApplication.shared.isIdleTimerDisabled = active
        if active {
            camera.start(quality: settings.quality, frameRate: settings.processingFPS)
        } else {
            camera.stop()
        }
    }
}

@main
struct HandTrackingApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            HomeView(model: model, camera: model.camera, store: model.store)
                .preferredColorScheme(.dark)
                .onAppear { model.setActive(true) }
                .onChange(of: scenePhase) { phase in
                    if phase == .active { model.setActive(true) }
                    if phase == .background { model.setActive(false) }
                }
        }
    }
}
