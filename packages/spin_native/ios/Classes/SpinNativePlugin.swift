import Flutter
import UIKit
import AVFoundation

/// Kamera karesinde yapılacak tek seferlik işler (ana iş parçacığı yazar, kamera kuyruğu okur).
private final class FrameTasks {
    private let lock = NSLock()
    private var background: ((Bool) -> Void)?
    private var snapshot: ((Data?, Int, Int) -> Void)?
    private var ball: ((UnsafePointer<UInt8>) -> Void)?
    func setBackground(_ f: @escaping (Bool) -> Void) { lock.lock(); background = f; lock.unlock() }
    func setSnapshot(_ f: @escaping (Data?, Int, Int) -> Void) { lock.lock(); snapshot = f; lock.unlock() }
    func setBall(_ f: @escaping (UnsafePointer<UInt8>) -> Void) { lock.lock(); ball = f; lock.unlock() }
    func take() -> (((Bool) -> Void)?, ((Data?, Int, Int) -> Void)?, ((UnsafePointer<UInt8>) -> Void)?) {
        lock.lock(); defer { lock.unlock() }
        let r = (background, snapshot, ball); background = nil; snapshot = nil; ball = nil; return r
    }
}

@objc(SpinNativePlugin)
public class SpinNativePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private let camera = CameraCapture()
    private var analyzer: ShotAnalyzer?
    private var sink: FlutterEventSink?
    private let tasks = FrameTasks()
    private let speech = AVSpeechSynthesizer()
    private let link = LinkService()
    private var pendingTable: sc_table?          // çözülen ama henüz onaylanmamış masa (göz kontrolü)
    private var savedBrightness: CGFloat?
    private var cameraInfo: [String: Any]?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let inst = SpinNativePlugin()
        let ch = FlutterMethodChannel(name: "spin/control", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(inst, channel: ch)
        FlutterEventChannel(name: "spin/results", binaryMessenger: registrar.messenger()).setStreamHandler(inst)
        registrar.register(PreviewFactory(session: inst.camera.session), withId: "spin/preview")
        inst.link.onEvent = { [weak inst] m in
            var e = m; e["type"] = "link"; inst?.sink?(e)
        }
        inst.camera.onNotice = { [weak inst] code, msg in inst?.sink?(["type": "notice", "code": code, "message": msg]) }
    }

    /// Arayüz yönü (AVCaptureVideoOrientation olarak).
    static func interfaceVideoOrientation() -> AVCaptureVideoOrientation {
        let o = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation ?? .landscapeRight
        switch o {
        case .landscapeLeft: return .landscapeLeft
        case .portrait: return .portrait
        case .portraitUpsideDown: return .portraitUpsideDown
        default: return .landscapeRight
        }
    }
    /// Kamera karesi ekranda 180° ters mi görünür? (Yatay kilitte iki yatay yön arasındaki fark.)
    private func frameFlipped() -> Bool {
        let a = camera.bufferOrientation, b = SpinNativePlugin.interfaceVideoOrientation()
        return (a == .landscapeLeft && b == .landscapeRight) || (a == .landscapeRight && b == .landscapeLeft)
    }

    private func err(_ code: String, _ msg: String) -> FlutterError { FlutterError(code: code, message: msg, details: nil) }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let a = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "start":
            if let info = cameraInfo, camera.isRunning { result(info); return }
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async {
                    guard ok else { result(self.err("perm", "Kamera izni verilmedi. Ayarlar › Spin Ölçer › Kamera'yı aç.")); return }
                    self.startCamera(result)
                }
            }
        case "stop":
            camera.stop(); result(nil)
        case "captureBackground":
            guard analyzer != nil else { result(err("cam", "Kamera başlatılmadı")); return }
            camera.lockFocusAndWB()
            // odak/beyaz dengesi kilidinin oturması için kısa bekleme, sonra bir sonraki kare arka plan olur
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self.tasks.setBackground { ok in DispatchQueue.main.async { result(ok) } }
            }
        case "setIso":
            camera.setISO(Float((call.arguments as? Double) ?? 0.6)); result(nil)
        case "snapshot":
            guard analyzer != nil else { result(err("cam", "Kamera başlatılmadı")); return }
            tasks.setSnapshot { jpg, w, h in
                DispatchQueue.main.async {
                    guard let jpg = jpg else { result(self.err("img", "Kare alınamadı")); return }
                    result(["jpeg": FlutterStandardTypedData(bytes: jpg), "w": w, "h": h, "flip": self.frameFlipped()])
                }
            }
        case "solveTable":
            guard let an = analyzer else { result(err("cam", "Kamera başlatılmadı")); return }
            let pts = (a["points"] as? [Double]) ?? [], tab = (a["pointsTab"] as? [Double]) ?? []
            let lines = (a["lines"] as? [Double]) ?? [], kinds = ((a["lineKinds"] as? [Int]) ?? []).map { Int32($0) }
            let lc = (a["lineC"] as? [Double]) ?? [], half = Int32((a["half"] as? Int) ?? 0)
            guard pts.count == tab.count, lines.count == kinds.count * 2, kinds.count == lc.count else {
                result(err("arg", "Kalibrasyon verisi tutarsız")); return }
            let r = an.solveTable(points: pts, pointsTab: tab, lines: lines, lineKinds: kinds, lineC: lc, half: half)
            pendingTable = r.code == 1 ? r.table : nil
            // göz kontrolü için masa çizgilerini izdüşür: uç çizgileri, kenarlar, orta çizgi, ağ dibi ve ağ üstü
            let L = 2.74, W = 1.525, NH = 0.1525
            let segs: [Double] = [0,0,0, 0,W,0,  L,0,0, L,W,0,  0,0,0, L,0,0,  0,W,0, L,W,0,  0,W/2,0, L,W/2,0,
                                  1.37,0,0, 1.37,W,0,  1.37,0,NH, 1.37,W,NH]
            let proj = an.project(r.table, segs).map { $0.isNaN ? -1e6 : $0 }
            result(["code": Int(r.code), "rms": r.rms, "cam": r.cam, "lines": proj])
        case "confirmTable":
            guard let an = analyzer, let T = pendingTable else { result(false); return }
            var c = an.config; c.table = T; an.config = c; result(true)
        case "clearTable":
            if let an = analyzer { var c = an.config; c.table = nil; c.ballRadiusPx = 0; c.radiusScale = 1; an.config = c }
            pendingTable = nil; result(nil)
        case "measureBall":
            guard let an = analyzer else { result(err("cam", "Kamera başlatılmadı")); return }
            let table = an.config.table
            tasks.setBall { g in
                let m = an.measureBall(g, table: table)
                DispatchQueue.main.async { result(m) }
            }
        case "setBall":
            guard let an = analyzer, let r = a["r"] as? Double, let s = a["scale"] as? Double, r > 0, s > 0.5, s < 2 else {
                result(err("arg", "Top ölçümü geçersiz")); return }
            var c = an.config; c.ballRadiusPx = r; c.radiusScale = s; an.config = c; result(nil)
        case "speak":
            if let t = call.arguments as? String, !t.isEmpty {
                if speech.isSpeaking { speech.stopSpeaking(at: .immediate) }
                let u = AVSpeechUtterance(string: t); u.voice = AVSpeechSynthesisVoice(language: "tr-TR"); u.rate = 0.52
                speech.speak(u) }
            result(nil)
        case "keepAwake":
            UIApplication.shared.isIdleTimerDisabled = (call.arguments as? Bool) ?? true; result(nil)
        case "dim":
            let on = (call.arguments as? Bool) ?? false
            if on { if savedBrightness == nil { savedBrightness = UIScreen.main.brightness }; UIScreen.main.brightness = 0.15 }
            else if let b = savedBrightness { UIScreen.main.brightness = b; savedBrightness = nil }
            result(nil)
        case "deviceName":
            result(UIDevice.current.name)
        case "linkStart":
            link.start(role: (a["role"] as? String) ?? "display", name: (a["name"] as? String) ?? UIDevice.current.name); result(nil)
        case "linkStop":
            link.stop(); result(nil)
        case "linkInvite":
            result(link.invite((a["peer"] as? String) ?? ""))
        case "linkSend":
            result(link.send((a["data"] as? String) ?? "", to: a["peer"] as? String))
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func startCamera(_ result: @escaping FlutterResult) {
        camera.onReady = { [weak self] fps, f, w, h in
            guard let self = self else { return }
            let an = ShotAnalyzer(width: w, height: h, fps: fps, focalPx: f)
            an.onStarted = { [weak self] in self?.sink?(["type": "shotStarted"]) }
            an.onNotice = { [weak self] msg in self?.sink?(["type": "notice", "code": "skip", "message": msg]) }
            an.onDrift = { [weak self] msg in self?.sink?(["type": "drift", "message": msg]) }
            an.onResult = { [weak self] r, msg in
                var m: [String: Any] = ["type": "result", "message": msg, "ok": r != nil]
                if let r = r {
                    m["speedKmh"] = r.speedMS * 3.6; m["topspinRpm"] = r.topspinRPM; m["sidespinRpm"] = r.sidespinRPM
                    m["gyroRpm"] = r.gyroRPM; m["totalRpm"] = r.totalRPM; m["reliable"] = r.reliable; m["frames"] = r.frames
                    m["cost"] = r.fitCost
                    m["hasTable"] = r.hasTable; m["bounced"] = r.bounced; m["bounceU"] = r.bounceU; m["bounceV"] = r.bounceV
                    m["inTable"] = r.inTable; m["crossedNet"] = r.crossedNet; m["netClear"] = r.netClear; m["maxH"] = r.maxH
                    m["trajU"] = r.trajU; m["trajH"] = r.trajH
                }
                self?.sink?(m)
            }
            self.analyzer = an
            self.cameraInfo = ["fps": fps, "focal": f, "w": w, "h": h]
        }
        camera.onFrame = { [weak self] g, w, h, t in
            guard let self = self, let an = self.analyzer else { return }
            let (bg, snap, ball) = self.tasks.take()
            if let snap = snap { snap(SpinNativePlugin.jpeg(g, w, h), w, h) }
            if let ball = ball { ball(g) }
            if let bg = bg { an.setBackground(g); bg(true); return }
            an.process(g, time: t)
        }
        camera.start { [weak self] e in
            guard let self = self else { return }
            if let e = e { result(self.err("cam", e.localizedDescription)); return }
            var info = self.cameraInfo ?? [:]; info["flip"] = self.frameFlipped(); result(info)
        }
    }

    static func jpeg(_ g: UnsafePointer<UInt8>, _ w: Int, _ h: Int) -> Data? {
        // kare tamponu yeniden kullanıldığından önce kopyala
        let data = Data(bytes: g, count: w * h) as CFData
        guard let prov = CGDataProvider(data: data),
              let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: img).jpegData(compressionQuality: 0.85)
    }

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? { sink = events; return nil }
    public func onCancel(withArguments arguments: Any?) -> FlutterError? { sink = nil; return nil }
}

final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    override func layoutSubviews() {
        super.layoutSubviews()
        // Bağlantı oturum başladıktan sonra oluşur: her yerleşimde yönü ekranla eşitle
        if let c = (layer as? AVCaptureVideoPreviewLayer)?.connection, c.isVideoOrientationSupported {
            let o = SpinNativePlugin.interfaceVideoOrientation()
            if c.videoOrientation != o { c.videoOrientation = o }
        }
    }
}
final class PreviewPlatformView: NSObject, FlutterPlatformView {
    private let v = PreviewUIView()
    init(session: AVCaptureSession) {
        super.init()
        let l = v.layer as! AVCaptureVideoPreviewLayer
        l.session = session; l.videoGravity = .resizeAspect
        // Uygulama yatay (sağa) kilitli: önizleme de yatay olmalı, yoksa kalibrasyon dokunuşları ile görüntü uyuşmaz
        if let c = l.connection, c.isVideoOrientationSupported { c.videoOrientation = SpinNativePlugin.interfaceVideoOrientation() }
    }
    func view() -> UIView { v }
}
final class PreviewFactory: NSObject, FlutterPlatformViewFactory {
    private let session: AVCaptureSession
    init(session: AVCaptureSession) { self.session = session; super.init() }
    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        PreviewPlatformView(session: session)
    }
}
