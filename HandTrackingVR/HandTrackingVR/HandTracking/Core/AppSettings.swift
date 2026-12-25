import Foundation
import Combine

enum TrackingQuality: String, CaseIterable, Identifiable {
    case low, medium, high
    var id: String { rawValue }
    var title: String {
        switch self {
        case .low: return "480p"
        case .medium: return "720p"
        case .high: return "1080p"
        }
    }
}

final class AppSettings: ObservableObject {
    private let store = UserDefaults.standard

    @Published var showPoints: Bool { didSet { store.set(showPoints, forKey: "points") } }
    @Published var showLines: Bool { didSet { store.set(showLines, forKey: "lines") } }
    @Published var showPalm: Bool { didSet { store.set(showPalm, forKey: "palm") } }
    @Published var showLabels: Bool { didSet { store.set(showLabels, forKey: "labels") } }
    @Published var swapHands: Bool { didSet { store.set(swapHands, forKey: "swap") } }
    @Published var processingFPS: Int { didSet { store.set(processingFPS, forKey: "fps") } }
    @Published var quality: TrackingQuality { didSet { store.set(quality.rawValue, forKey: "quality") } }
    @Published var smoothing: Double { didSet { store.set(smoothing, forKey: "smoothing") } }
    @Published var minConfidence: Double { didSet { store.set(minConfidence, forKey: "confidence") } }

    init() {
        let d = UserDefaults.standard
        showPoints = d.object(forKey: "points") as? Bool ?? true
        showLines = d.object(forKey: "lines") as? Bool ?? true
        showPalm = d.object(forKey: "palm") as? Bool ?? true
        showLabels = d.object(forKey: "labels") as? Bool ?? false
        swapHands = d.object(forKey: "swap") as? Bool ?? false
        processingFPS = d.object(forKey: "fps") as? Int ?? 30
        quality = TrackingQuality(rawValue: d.string(forKey: "quality") ?? "") ?? .medium
        smoothing = d.object(forKey: "smoothing") as? Double ?? 0.4
        minConfidence = d.object(forKey: "confidence") as? Double ?? 0.3
    }
}
