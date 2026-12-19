import AVFoundation
import UIKit

/// 1080p @ en yüksek fps (240/120) gri (Y) kare akışı, sabit kısa pozlama, kilitli odak.
/// Tüm oturum işlemleri kendi kuyruğunda yapılır (startRunning ana iş parçacığını kilitlemesin).
final class CameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "spin.camera.session")
    private let frameQueue = DispatchQueue(label: "spin.camera.frames", qos: .userInteractive)
    private var gray = [UInt8]()
    private var device: AVCaptureDevice?
    private(set) var isRunning = false
    /// Veri çıkışının kare yönü (arka kamerada genelde .landscapeRight). Ekran yönüyle karşılaştırılıp gerekirse 180° çevrilir.
    private(set) var bufferOrientation: AVCaptureVideoOrientation = .landscapeRight
    /// Kamera ayarlandıktan sonra, akış başlamadan hemen önce (frameQueue dışında) çağrılır: (fps, focalPx, width, height)
    var onReady: ((Double, Double, Int, Int) -> Void)?
    /// gray: width*height bayt. Yalnızca çağrı süresince geçerli; saklanacaksa kopyalayın. t: saniye. frameQueue'da çağrılır.
    var onFrame: ((UnsafePointer<UInt8>, Int, Int, Double) -> Void)?
    /// Kesinti, hata, ısınma gibi durum mesajları (ana iş parçacığında).
    var onNotice: ((String, String) -> Void)?
    private var observers: [NSObjectProtocol] = []

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    func start(exposureSeconds: Double = 1.0 / 2000.0, isoFraction: Float = 0.6, completion: @escaping (Error?) -> Void) {
        sessionQueue.async {
            do {
                try self.configure(exposureSeconds: exposureSeconds, isoFraction: isoFraction)
                self.session.startRunning()
                self.isRunning = true
                DispatchQueue.main.async { completion(nil) }
            } catch {
                DispatchQueue.main.async { completion(error) }
            }
        }
    }

    private func configure(exposureSeconds: Double, isoFraction: Float) throws {
        if isRunning { return }
        guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw NSError(domain: "spin", code: 1, userInfo: [NSLocalizedDescriptionKey: "Arka kamera bulunamadı"]) }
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
        if dev.isFocusPointOfInterestSupported { dev.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }
        if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
        if fmt.isVideoHDRSupported { dev.automaticallyAdjustsVideoHDREnabled = false; dev.isVideoHDREnabled = false }
        if dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { dev.whiteBalanceMode = .continuousAutoWhiteBalance }
        let iso = fmt.minISO + (fmt.maxISO - fmt.minISO) * min(max(isoFraction, 0), 1)
        var expo = CMTime(seconds: exposureSeconds, preferredTimescale: 1_000_000)
        expo = CMTimeMaximum(CMTimeMinimum(expo, fmt.maxExposureDuration), fmt.minExposureDuration)
        dev.setExposureModeCustom(duration: expo, iso: iso, completionHandler: nil)
        dev.unlockForConfiguration()
        let fov = Double(fmt.videoFieldOfView) * .pi / 180
        let focalPx = 0.5 * 1920.0 / tan(fov / 2)

        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        let input = try AVCaptureDeviceInput(device: dev)
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw NSError(domain: "spin", code: 3, userInfo: [NSLocalizedDescriptionKey: "Kamera girişi eklenemedi"]) }
        session.addInput(input)
        let out = AVCaptureVideoDataOutput()
        out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: frameQueue)
        guard session.canAddOutput(out) else {
            session.commitConfiguration()
            throw NSError(domain: "spin", code: 4, userInfo: [NSLocalizedDescriptionKey: "Kamera çıkışı eklenemedi"]) }
        session.addOutput(out)
        if let conn = out.connection(with: .video) {
            if conn.isVideoStabilizationSupported { conn.preferredVideoStabilizationMode = .off }  // görüntüyü kaydırır/büker
            bufferOrientation = conn.videoOrientation       // kareler döndürülmez (240 fps'te maliyetli); yön Dart'ta ele alınır
        }
        session.commitConfiguration()
        // activeFormat, oturum yapılandırmasından sonra yeniden uygulanmalı (bazı cihazlarda preset sıfırlar)
        if (try? dev.lockForConfiguration()) != nil {
            if dev.activeFormat != fmt { dev.activeFormat = fmt }
            dev.activeVideoMinFrameDuration = dur; dev.activeVideoMaxFrameDuration = dur
            dev.unlockForConfiguration()
        }
        addObservers()
        onReady?(fps, focalPx, 1920, 1080)
    }

    private func addObservers() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .AVCaptureSessionWasInterrupted, object: session, queue: .main) { [weak self] _ in
            self?.onNotice?("interrupted", "Kamera kesildi (arama, başka uygulama ya da arka plan). Ölçüm duraklatıldı.") })
        observers.append(nc.addObserver(forName: .AVCaptureSessionInterruptionEnded, object: session, queue: .main) { [weak self] _ in
            self?.onNotice?("resumed", "Kamera geri geldi. Kamera oynadıysa kalibrasyonu yenile.") })
        observers.append(nc.addObserver(forName: .AVCaptureSessionRuntimeError, object: session, queue: .main) { [weak self] n in
            let e = (n.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription ?? "bilinmeyen"
            self?.onNotice?("error", "Kamera hatası: \(e)")
            self?.sessionQueue.async { self?.session.startRunning() } })
        observers.append(nc.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            let s = ProcessInfo.processInfo.thermalState
            if s == .serious || s == .critical {
                self?.onNotice?("thermal", "Telefon çok ısındı. Kare atlanabilir; gölgeye al ya da bir süre dinlendir.") } })
    }

    func stop() {
        sessionQueue.async { if self.isRunning { self.session.stopRunning(); self.isRunning = false } }
    }

    /// Işık yetersizse ISO'yu artır (0...1). Pozlama süresi değişmez.
    func setISO(_ fraction: Float) {
        sessionQueue.async {
            guard let dev = self.device else { return }
            let f = dev.activeFormat
            let iso = f.minISO + (f.maxISO - f.minISO) * min(max(fraction, 0), 1)
            guard (try? dev.lockForConfiguration()) != nil else { return }
            dev.setExposureModeCustom(duration: dev.exposureDuration, iso: iso, completionHandler: nil)
            dev.unlockForConfiguration()
        }
    }

    /// Arka plan alınırken odak ve beyaz dengesi sabitlenir (ölçüm boyunca değişmemeli).
    func lockFocusAndWB() {
        sessionQueue.async {
            guard let dev = self.device, (try? dev.lockForConfiguration()) != nil else { return }
            if dev.isFocusModeSupported(.locked) { dev.focusMode = .locked }
            if dev.isWhiteBalanceModeSupported(.locked) { dev.whiteBalanceMode = .locked }
            dev.unlockForConfiguration()
        }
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
