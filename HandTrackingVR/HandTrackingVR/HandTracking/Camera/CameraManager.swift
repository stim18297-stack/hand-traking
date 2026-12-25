import AVFoundation
import Combine

/// Owns the capture session. Only the rear Ultra Wide camera is ever used.
final class CameraManager: NSObject, ObservableObject {
    enum State: Equatable {
        case idle, running, denied
        case unavailable(String)

        var message: String? {
            switch self {
            case .denied: return "Нет доступа к камере. Разрешите его в Настройках iOS."
            case .unavailable(let reason): return reason
            default: return nil
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var info: [(String, String)] = []

    let session = AVCaptureSession()
    /// Called on the video queue. Late frames are dropped by AVFoundation, so no backlog builds up.
    var onFrame: ((CVPixelBuffer, TimeInterval) -> Void)?

    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let videoQueue = DispatchQueue(label: "camera.video", qos: .userInteractive)
    private let output = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private var configured = false
    private var quality = TrackingQuality.medium
    private var frameRate = 30

    func start(quality: TrackingQuality, frameRate: Int) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                DispatchQueue.main.async { self.state = .denied }
                return
            }
            self.sessionQueue.async {
                self.quality = quality
                self.frameRate = max(30, frameRate)
                if !self.configured { self.configure() }
                guard self.configured else { return }
                self.applyFormat()
                if !self.session.isRunning { self.session.startRunning() }
                DispatchQueue.main.async { self.state = .running }
            }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { if self.state == .running { self.state = .idle } }
        }
    }

    func apply(quality: TrackingQuality, frameRate: Int) {
        sessionQueue.async {
            let rate = max(30, frameRate)
            guard self.configured, quality != self.quality || rate != self.frameRate else { return }
            self.quality = quality
            self.frameRate = rate
            self.applyFormat()
        }
    }

    private func fail(_ reason: String) {
        DispatchQueue.main.async { self.state = .unavailable(reason) }
    }

    private func configure() {
        // No silent fallback to the wide camera.
        guard let camera = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) else {
            fail("Задняя сверхширокоугольная камера (0.5x) на этом устройстве недоступна.")
            return
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        do {
            let input = try AVCaptureDeviceInput(device: camera)
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:
                                        kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            output.setSampleBufferDelegate(self, queue: videoQueue)
            guard session.canAddInput(input), session.canAddOutput(output) else {
                fail("Не удалось подключить камеру к сессии.")
                return
            }
            session.addInput(input)
            session.addOutput(output)
            if let c = output.connection(with: .video), c.isVideoStabilizationSupported {
                c.preferredVideoStabilizationMode = .off
            }
            device = camera
            configured = true
        } catch {
            fail("Ошибка камеры: \(error.localizedDescription)")
        }
    }

    private func applyFormat() {
        guard let device = device else { return }
        let preset: AVCaptureSession.Preset
        switch quality {
        case .low: preset = .vga640x480
        case .medium: preset = .hd1280x720
        case .high: preset = .hd1920x1080
        }
        session.beginConfiguration()
        if session.canSetSessionPreset(preset) { session.sessionPreset = preset }
        session.commitConfiguration()

        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        let maxRate = ranges.map { $0.maxFrameRate }.max() ?? 30
        let rate = min(Double(frameRate), maxRate)
        if (try? device.lockForConfiguration()) != nil {
            let duration = CMTime(value: 1, timescale: CMTimeScale(rate))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
        }
        let size = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let rows: [(String, String)] = [
            ("Камера", device.localizedName),
            ("Тип", "Ultra Wide 0.5x, задняя"),
            ("Разрешение", "\(size.width) × \(size.height)"),
            ("Частота", "\(Int(rate)) FPS"),
            ("Поле зрения формата", String(format: "%.1f° (по длинной стороне)", device.activeFormat.videoFieldOfView)),
            ("Диафрагма", String(format: "f/%.1f", device.lensAperture))
        ]
        DispatchQueue.main.async { self.info = rows }
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame?(buffer, CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds)
    }
}
