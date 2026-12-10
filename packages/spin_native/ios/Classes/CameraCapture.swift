import AVFoundation

/// 1080p @ en yüksek fps (240/120) gri (Y) kare akışı, sabit kısa pozlama, kilitli odak.
final class CameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "spin.camera", qos: .userInteractive)
    private var gray = [UInt8]()
    private var device: AVCaptureDevice?
    /// Kamera ayarlandıktan sonra, akış başlamadan hemen önce çağrılır: (fps, focalPx, width, height)
    var onReady: ((Double, Double, Int, Int) -> Void)?
    /// gray: width*height bayt. Yalnızca çağrı süresince geçerli; saklanacaksa kopyalayın. t: saniye.
    var onFrame: ((UnsafePointer<UInt8>, Int, Int, Double) -> Void)?

    func start(exposureSeconds: Double = 1.0 / 2000.0, isoFraction: Float = 0.6) throws {
        guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw NSError(domain: "spin", code: 1, userInfo: [NSLocalizedDescriptionKey: "Arka kamera yok"]) }
        var best: (AVCaptureDevice.Format, Double)?
        for f in dev.formats {
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard d.width == 1920, d.height == 1080 else { continue }
            for r in f.videoSupportedFrameRateRanges where r.maxFrameRate >= 120 {
                if best == nil || r.maxFrameRate > best!.1 { best = (f, r.maxFrameRate) } }
        }
        guard let (fmt, maxFps) = best else {
            throw NSError(domain: "spin", code: 2, userInfo: [NSLocalizedDescriptionKey: "Bu cihaz 1080p 120/240 fps desteklemiyor"]) }
        let fps = min(maxFps, 240)
        device = dev
        try dev.lockForConfiguration()
        dev.activeFormat = fmt
        let dur = CMTime(value: 1, timescale: CMTimeScale(fps))
        dev.activeVideoMinFrameDuration = dur; dev.activeVideoMaxFrameDuration = dur
        // Görüntü geometrisini bozan/oynatan otomatikleri kapat (stabilizasyon, HDR); odak ve beyaz dengesi önce otomatik, sonra kilitlenir.
        if dev.isFocusPointOfInterestSupported { dev.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }
        if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
        if fmt.isVideoHDRSupported { dev.automaticallyAdjustsVideoHDREnabled = false; dev.isVideoHDREnabled = false }
        if dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { dev.whiteBalanceMode = .continuousAutoWhiteBalance }
        let iso = fmt.minISO + (fmt.maxISO - fmt.minISO) * isoFraction
        var expo = CMTime(seconds: exposureSeconds, preferredTimescale: 1_000_000)
        expo = CMTimeMaximum(CMTimeMinimum(expo, fmt.maxExposureDuration), fmt.minExposureDuration)
        dev.setExposureModeCustom(duration: expo, iso: iso, completionHandler: nil)
        dev.unlockForConfiguration()
        let fov = Double(fmt.videoFieldOfView) * .pi / 180
        let focalPx = 0.5 * 1920.0 / tan(fov / 2)

        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        session.addInput(try AVCaptureDeviceInput(device: dev))
        let out = AVCaptureVideoDataOutput()
        out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(out)
        if let conn = out.connection(with: .video), conn.isVideoStabilizationSupported {
            conn.preferredVideoStabilizationMode = .off      // stabilizasyon görüntüyü kaydırır/büker -> ölçümü bozar
        }
        session.commitConfiguration()
        onReady?(fps, focalPx, 1920, 1080)
        session.startRunning()
    }
    func stop() { session.stopRunning() }

    /// Işık yetersizse ISO'yu artır (0...1). Pozlama süresi değişmez.
    func setISO(_ fraction: Float) {
        guard let dev = device else { return }
        let f = dev.activeFormat
        let iso = f.minISO + (f.maxISO - f.minISO) * min(max(fraction, 0), 1)
        guard (try? dev.lockForConfiguration()) != nil else { return }
        dev.setExposureModeCustom(duration: dev.exposureDuration, iso: iso, completionHandler: nil)
        dev.unlockForConfiguration()
    }
    /// Arka plan alınırken odak ve beyaz dengesi sabitlenir (ölçüm boyunca değişmemeli).
    func lockFocusAndWB() {
        guard let dev = device, (try? dev.lockForConfiguration()) != nil else { return }
        if dev.isFocusModeSupported(.locked) { dev.focusMode = .locked }
        if dev.isWhiteBalanceModeSupported(.locked) { dev.whiteBalanceMode = .locked }
        dev.unlockForConfiguration()
    }

    func captureOutput(_ o: AVCaptureOutput, didOutput sb: CMSampleBuffer, from c: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let w = CVPixelBufferGetWidthOfPlane(pb, 0), h = CVPixelBufferGetHeightOfPlane(pb, 0)
        let bpr = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return }
        let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
        if gray.count != w * h { gray = [UInt8](repeating: 0, count: w * h) }
        gray.withUnsafeMutableBufferPointer { dst in
            for y in 0..<h { memcpy(dst.baseAddress! + y * w, base + y * bpr, w) }
            onFrame?(UnsafePointer(dst.baseAddress!), w, h, t)
        }
    }
}
