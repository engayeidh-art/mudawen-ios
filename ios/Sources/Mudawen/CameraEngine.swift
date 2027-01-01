import AVFoundation
import UIKit

/// The phone's own camera, drawn behind the page in the rectangle the page leaves open for it.
/// Photos are full captures (not video frames), cropped to what that rectangle shows.
final class CameraEngine: NSObject {
    enum Failure: String, LocalizedError {
        case denied = "camera_denied", unavailable = "camera_unavailable", noPhoto = "no_photo", stopped = "camera_stopped"
        var errorDescription: String? { rawValue }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    let view = PreviewView()
    private(set) var isOn = false

    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "app.mudawen.camera")
    private var device: AVCaptureDevice?
    /// videoZoomFactor that shows the normal 1× lens (2 on phones whose back camera starts at the ultra-wide).
    private var zoomBase: CGFloat = 1
    private var turn = 0
    private var shots: [Int64: Shot] = [:]

    override init() {
        super.init()
        view.isHidden = true
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.layer.cornerRadius = 12
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(runtimeError), name: .AVCaptureSessionRuntimeError, object: session)
        nc.addObserver(self, selector: #selector(active), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    // MARK: On / off

    @MainActor
    func start(front: Bool, frame: CGRect) async throws -> [String: Any] {
        turn += 1
        let mine = turn
        place(frame)
        #if targetEnvironment(simulator)
        // No camera in the simulator: a flat picture stands in so the page can be tried
        isOn = true
        view.backgroundColor = .systemTeal
        view.isHidden = false
        return ["torch": false, "minZoom": 1, "maxZoom": 4, "systemSound": false]
        #else
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Failure.denied }
        guard mine == turn else { throw Failure.stopped }
        let info: [String: Any] = try await withCheckedThrowingContinuation { c in
            queue.async { c.resume(with: Result { try self.configure(front: front) }) }
        }
        // Closed (or switched) while the camera was starting
        guard mine == turn else {
            if !isOn { queue.async { self.session.stopRunning() } }
            throw Failure.stopped
        }
        isOn = true
        rotate()
        view.isHidden = false
        UIApplication.shared.isIdleTimerDisabled = true
        return info
        #endif
    }

    @MainActor
    func stop() {
        turn += 1
        isOn = false
        view.isHidden = true
        UIApplication.shared.isIdleTimerDisabled = false
        queue.async {
            self.setTorch(false)
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    @MainActor
    func place(_ frame: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.frame = frame
        CATransaction.commit()
        rotate()
    }

    private func configure(front: Bool) throws -> [String: Any] {
        let types: [AVCaptureDevice.DeviceType] = front
            ? [.builtInTrueDepthCamera, .builtInWideAngleCamera]
            : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        let position: AVCaptureDevice.Position = front ? .front : .back
        // The list keeps the order of `types`: the camera with the most lenses first
        guard let cam = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: position).devices.first
        else { throw Failure.unavailable }

        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        session.sessionPreset = .photo
        guard let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else {
            session.commitConfiguration()
            throw Failure.unavailable
        }
        session.addInput(input)
        if !session.outputs.contains(output), session.canAddOutput(output) { session.addOutput(output) }
        output.maxPhotoQualityPrioritization = .balanced
        session.commitConfiguration()

        device = cam
        let startsWide = cam.constituentDevices.first?.deviceType == .builtInUltraWideCamera
        zoomBase = startsWide ? CGFloat(cam.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue ?? 1) : 1
        try? cam.lockForConfiguration()
        cam.videoZoomFactor = clamp(zoomBase, cam)
        if cam.isFocusModeSupported(.continuousAutoFocus) { cam.focusMode = .continuousAutoFocus }
        if cam.isExposureModeSupported(.continuousAutoExposure) { cam.exposureMode = .continuousAutoExposure }
        cam.unlockForConfiguration()
        if !session.isRunning { session.startRunning() }

        var silent = false
        if #available(iOS 18.0, *) { silent = output.isShutterSoundSuppressionSupported }
        return [
            "torch": cam.hasTorch,
            "minZoom": Double(cam.minAvailableVideoZoomFactor / zoomBase),
            "maxZoom": Double(min(cam.maxAvailableVideoZoomFactor / zoomBase, 10)),
            "systemSound": !silent,
        ]
    }

    /// The preview and the photo follow the way the screen is held (iPad turns, iPhone stays upright).
    private func rotate() {
        guard let o = view.window?.windowScene?.interfaceOrientation else { return }
        let angle: CGFloat
        let legacy: AVCaptureVideoOrientation
        switch o {
        case .landscapeRight: (angle, legacy) = (0, .landscapeRight)
        case .landscapeLeft: (angle, legacy) = (180, .landscapeLeft)
        case .portraitUpsideDown: (angle, legacy) = (270, .portraitUpsideDown)
        default: (angle, legacy) = (90, .portrait)
        }
        for c in [view.preview.connection, output.connection(with: .video)].compactMap({ $0 }) {
            if #available(iOS 17.0, *) {
                if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
            } else if c.isVideoOrientationSupported {
                c.videoOrientation = legacy
            }
        }
    }

    // MARK: Zoom and light

    private func clamp(_ f: CGFloat, _ cam: AVCaptureDevice) -> CGFloat {
        min(max(f, cam.minAvailableVideoZoomFactor), cam.maxAvailableVideoZoomFactor)
    }

    func zoom(_ z: Double) {
        queue.async {
            guard let cam = self.device, (try? cam.lockForConfiguration()) != nil else { return }
            cam.videoZoomFactor = self.clamp(CGFloat(z) * self.zoomBase, cam)
            cam.unlockForConfiguration()
        }
    }

    func torch(_ on: Bool) { queue.async { self.setTorch(on) } }

    private func setTorch(_ on: Bool) {
        guard let cam = device, cam.hasTorch, (try? cam.lockForConfiguration()) != nil else { return }
        if cam.isTorchModeSupported(on ? .on : .off) { cam.torchMode = on ? .on : .off }
        cam.unlockForConfiguration()
    }

    // MARK: Photo

    /// JPEG of what the rectangle shows, its long side at most `maxDim`.
    @MainActor
    func shoot(maxDim: CGFloat, quality: CGFloat) async throws -> Data {
        guard isOn else { throw Failure.stopped }
        #if targetEnvironment(simulator)
        return Self.standIn(size: view.bounds.size, maxDim: maxDim, quality: quality)
        #else
        let visible = view.preview.metadataOutputRectConverted(fromLayerRect: view.bounds)
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.photoQualityPrioritization = .balanced
        settings.flashMode = .off
        if #available(iOS 18.0, *), output.isShutterSoundSuppressionSupported {
            settings.isShutterSoundSuppressionEnabled = true
        }
        let full: Data = try await withCheckedThrowingContinuation { c in
            let shot = Shot { [weak self] id, result in
                self?.queue.async { self?.shots[id] = nil }
                c.resume(with: result)
            }
            queue.async {
                guard self.session.isRunning, self.output.connection(with: .video)?.isActive == true else {
                    c.resume(throwing: Failure.stopped)
                    return
                }
                self.shots[settings.uniqueID] = shot
                self.output.capturePhoto(with: settings, delegate: shot)
            }
        }
        return try await Task.detached(priority: .userInitiated) {
            guard let d = Self.crop(full, to: visible, maxDim: maxDim, quality: quality) else { throw Failure.noPhoto }
            return d
        }.value
        #endif
    }

    /// `visible` is in the sensor's own unrotated coordinates, 0…1.
    private static func crop(_ data: Data, to visible: CGRect, maxDim: CGFloat, quality: CGFloat) -> Data? {
        guard let img = UIImage(data: data), let cg = img.cgImage else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let box = CGRect(x: visible.minX * w, y: visible.minY * h, width: visible.width * w, height: visible.height * h)
            .integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard box.width > 1, box.height > 1, let part = cg.cropping(to: box) else { return nil }
        return jpeg(UIImage(cgImage: part, scale: 1, orientation: img.imageOrientation), maxDim: maxDim, quality: quality)
    }

    private static func jpeg(_ img: UIImage, maxDim: CGFloat, quality: CGFloat) -> Data? {
        let k = min(1, maxDim / max(img.size.width, img.size.height))
        let size = CGSize(width: (img.size.width * k).rounded(), height: (img.size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: quality) { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    #if targetEnvironment(simulator)
    private static func standIn(size: CGSize, maxDim: CGFloat, quality: CGFloat) -> Data {
        let k = maxDim / max(size.width, size.height, 1)
        let s = CGSize(width: max(1, size.width * k), height: max(1, size.height * k))
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: s, format: f).jpegData(withCompressionQuality: quality) { c in
            UIColor.systemTeal.setFill(); c.fill(CGRect(origin: .zero, size: s))
            UIColor.white.setFill(); c.fill(CGRect(x: s.width * 0.3, y: s.height * 0.3, width: s.width * 0.4, height: s.height * 0.4))
        }
    }
    #endif

    // MARK: Coming back

    @objc private func runtimeError() {
        queue.async { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async {
                guard self.isOn else { return }
                self.queue.async { if !self.session.isRunning { self.session.startRunning() } }
            }
        }
    }

    @objc private func active() {
        guard isOn else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        #if !targetEnvironment(simulator)
        queue.async { if !self.session.isRunning { self.session.startRunning() } }
        #endif
    }

    private final class Shot: NSObject, AVCapturePhotoCaptureDelegate {
        private let finish: (Int64, Result<Data, Error>) -> Void
        private var result: Result<Data, Error> = .failure(Failure.noPhoto)
        init(_ finish: @escaping (Int64, Result<Data, Error>) -> Void) { self.finish = finish }

        func photoOutput(_ o: AVCapturePhotoOutput, didFinishProcessingPhoto p: AVCapturePhoto, error: Error?) {
            if let error { result = .failure(error) } else if let d = p.fileDataRepresentation() { result = .success(d) }
        }

        // Always the last call for a photo, also when it failed
        func photoOutput(_ o: AVCapturePhotoOutput, didFinishCaptureFor s: AVCaptureResolvedPhotoSettings, error: Error?) {
            finish(s.uniqueID, error.map { .failure($0) } ?? result)
        }
    }
}
