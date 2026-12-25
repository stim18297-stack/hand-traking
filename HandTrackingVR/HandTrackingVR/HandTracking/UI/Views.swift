import SwiftUI

enum TrackingMode: String, CaseIterable, Identifiable {
    case reality = "REALITY TRACKING"
    case virtual = "VIRTUAL HANDS"
    var id: String { rawValue }
}

struct HomeView: View {
    let model: AppModel
    @ObservedObject var camera: CameraManager
    @ObservedObject var store: TrackingStore
    @State var mode: TrackingMode?
    @State var showSettings = false
    @State var showInfo = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if mode != nil {
                TrackingScreen(model: model, camera: camera, store: store,
                               settings: model.settings, mode: $mode)
            } else {
                menu
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView(settings: model.settings) }
        .sheet(isPresented: $showInfo) { CameraInfoView(camera: camera) }
    }

    private var menu: some View {
        VStack(spacing: 16) {
            Text("HAND TRACKING").font(.title.bold().monospaced())
            Text("FPS камеры \(store.frame.cameraFPS) · трекинг \(store.frame.trackingFPS)")
                .font(.footnote.monospaced()).foregroundColor(.secondary)
            if let message = camera.state.message {
                Text(message).foregroundColor(.red).multilineTextAlignment(.center)
            }
            ForEach(TrackingMode.allCases) { m in
                button(m.rawValue) { mode = m }
            }
            button("Настройки") { showSettings = true }
            button("Информация о камере") { showInfo = true }
        }
        .padding(32)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body.monospaced()).frame(maxWidth: .infinity).padding(.vertical, 10)
        }
        .buttonStyle(.bordered)
    }
}

struct TrackingScreen: View {
    let model: AppModel
    @ObservedObject var camera: CameraManager
    @ObservedObject var store: TrackingStore
    @ObservedObject var settings: AppSettings
    @Binding var mode: TrackingMode?

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button { mode = nil } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                Picker("Режим", selection: Binding(get: { mode ?? .reality }, set: { mode = $0 })) {
                    Text("Reality").tag(TrackingMode.reality)
                    Text("Virtual").tag(TrackingMode.virtual)
                }
                .pickerStyle(.segmented)
            }
            status

            ZStack {
                if (mode ?? .reality) == .reality {
                    CameraPreview(session: camera.session)
                    RealityRenderer(store: store, settings: settings)
                } else {
                    VirtualHandsView(store: store)
                }
                if let message = camera.state.message {
                    Text(message).foregroundColor(.red).padding().multilineTextAlignment(.center)
                }
            }
            .aspectRatio(CGFloat(store.frame.aspect), contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if mode == .reality {
                HStack {
                    Toggle("Точки", isOn: $settings.showPoints)
                    Toggle("Линии", isOn: $settings.showLines)
                    Toggle("Подписи", isOn: $settings.showLabels)
                }
                .toggleStyle(.button)
            }
        }
        .padding(.horizontal, 8)
    }

    private var status: some View {
        let f = store.frame
        return VStack(spacing: 2) {
            HStack(spacing: 6) {
                Circle().fill(camera.state == .running ? Color.green : Color.red).frame(width: 8, height: 8)
                Text("ULTRA WIDE 0.5x · кам \(f.cameraFPS) · трек \(f.trackingFPS) FPS · \(Int(f.processingMs)) мс")
            }
            Text("Рук в кадре: \(f.visibleCount)   " + f.hands.map { hand in
                hand.visibility == .held ? "\(hand.id.title): стоп" : "\(hand.id.title): \(Int(hand.confidence * 100))%"
            }.joined(separator: "  "))
            if f.thermalLimited { Text("Перегрев: частота снижена").foregroundColor(.orange) }
        }
        .font(.caption.monospaced())
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Производительность") {
                    Picker("Частота обработки", selection: $settings.processingFPS) {
                        ForEach([15, 30, 60], id: \.self) { Text("\($0) FPS").tag($0) }
                    }
                    Picker("Качество", selection: $settings.quality) {
                        ForEach(TrackingQuality.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Сглаживание: \(Int(settings.smoothing * 100))%") {
                    Slider(value: $settings.smoothing, in: 0...1)
                }
                Section("Порог уверенности: \(Int(settings.minConfidence * 100))%") {
                    Slider(value: $settings.minConfidence, in: 0.1...0.7)
                }
                Section("Отображение") {
                    Toggle("Точки", isOn: $settings.showPoints)
                    Toggle("Линии", isOn: $settings.showLines)
                    Toggle("Контур ладони", isOn: $settings.showPalm)
                    Toggle("Подписи", isOn: $settings.showLabels)
                    Toggle("Поменять левую и правую", isOn: $settings.swapHands)
                }
            }
            .navigationTitle("Настройки")
            .toolbar { Button("Готово") { dismiss() } }
        }
    }
}

struct CameraInfoView: View {
    @ObservedObject var camera: CameraManager

    var body: some View {
        List {
            if let message = camera.state.message { Text(message).foregroundColor(.red) }
            ForEach(camera.info, id: \.0) { row in
                HStack {
                    Text(row.0)
                    Spacer()
                    Text(row.1).foregroundColor(.secondary)
                }
            }
        }
    }
}
