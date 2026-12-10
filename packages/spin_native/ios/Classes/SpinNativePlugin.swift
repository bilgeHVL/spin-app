import Flutter
import UIKit
import AVFoundation

@objc(SpinNativePlugin)
public class SpinNativePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private let camera = CameraCapture()
    private var analyzer: ShotAnalyzer?
    private var sink: FlutterEventSink?
    private var wantBackground = false
    private var wantSnapshot = false
    private let speech = AVSpeechSynthesizer()

    public static func register(with registrar: FlutterPluginRegistrar) {
        let inst = SpinNativePlugin()
        let ch = FlutterMethodChannel(name: "spin/control", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(inst, channel: ch)
        FlutterEventChannel(name: "spin/results", binaryMessenger: registrar.messenger()).setStreamHandler(inst)
        registrar.register(PreviewFactory(session: inst.camera.session), withId: "spin/preview")
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "start":
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async {
                    guard ok else { result(FlutterError(code: "perm", message: "Kamera izni verilmedi", details: nil)); return }
                    do { try self.startCamera(); result(nil) }
                    catch { result(FlutterError(code: "cam", message: error.localizedDescription, details: nil)) }
                }
            }
        case "captureBackground": camera.lockFocusAndWB(); wantBackground = true; result(nil)
        case "setIso": camera.setISO(Float((call.arguments as? Double) ?? 0.6)); result(nil)
        case "speak":
            if let t = call.arguments as? String {
                let u = AVSpeechUtterance(string: t); u.voice = AVSpeechSynthesisVoice(language: "tr-TR"); u.rate = 0.5
                speech.speak(u) }
            result(nil)
        case "snapshot": wantSnapshot = true; result(nil)
        case "setTable":
            guard let a = call.arguments as? [String: Any], let img = a["img"] as? [Double], let tab = a["tab"] as? [Double],
                  let an = analyzer else { result(FlutterError(code: "arg", message: "Kamera başlatılmadı veya nokta yok", details: nil)); return }
            if let rms = an.setTable(img: img, tab: tab) { result(["ok": true, "rms": rms]) } else { result(["ok": false, "rms": 0.0]) }
        case "stop": camera.stop(); result(nil)
        default: result(FlutterMethodNotImplemented)
        }
    }

    private func startCamera() throws {
        camera.onReady = { [weak self] fps, f, w, h in
            guard let self = self else { return }
            let a = ShotAnalyzer(width: w, height: h, fps: fps, focalPx: f)
            a.onResult = { [weak self] r, msg in
                var m: [String: Any] = ["type": "result", "message": msg, "ok": r != nil]
                if let r = r {
                    m["speedKmh"] = r.speedMS * 3.6; m["topspinRpm"] = r.topspinRPM; m["sidespinRpm"] = r.sidespinRPM
                    m["gyroRpm"] = r.gyroRPM; m["totalRpm"] = r.totalRPM; m["reliable"] = r.reliable; m["frames"] = r.frames
                    m["cost"] = r.fitCost
                    m["hasTable"] = r.hasTable; m["bounced"] = r.bounced; m["bounceU"] = r.bounceU; m["bounceV"] = r.bounceV
                    m["inTable"] = r.inTable; m["crossedNet"] = r.crossedNet; m["netClear"] = r.netClear; m["maxH"] = r.maxH
                }
                self?.sink?(m)
            }
            self.analyzer = a
            let r1 = Int(f * 0.02 / 1.0), r15 = Int(f * 0.02 / 1.5), r2 = Int(f * 0.02 / 2.0)
            self.sink?(["type": "info", "message": "\(w)x\(h) @ \(Int(fps)) fps. Top yarıçapı: 1 m'de \(r1) px, 1.5 m'de \(r15) px, 2 m'de \(r2) px (en az ~15 px hedefle)"])
        }
        camera.onFrame = { [weak self] g, w, h, t in
            guard let self = self, let a = self.analyzer else { return }
            if self.wantSnapshot { self.wantSnapshot = false
                if let jpg = SpinNativePlugin.jpeg(g, w, h) {
                    DispatchQueue.main.async { self.sink?(["type": "snapshot", "jpeg": FlutterStandardTypedData(bytes: jpg), "w": w, "h": h, "message": "Kare alındı"]) } } }
            if self.wantBackground { self.wantBackground = false; a.setBackground(g)
                DispatchQueue.main.async { self.sink?(["type": "background", "message": "Arka plan alındı"]) } }
            else { a.process(g, time: t) }
        }
        try camera.start()
    }

    static func jpeg(_ g: UnsafePointer<UInt8>, _ w: Int, _ h: Int) -> Data? {
        guard let ctx = CGContext(data: UnsafeMutableRawPointer(mutating: g), width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let img = ctx.makeImage() else { return nil }
        return UIImage(cgImage: img).jpegData(compressionQuality: 0.85)
    }

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? { sink = events; return nil }
    public func onCancel(withArguments arguments: Any?) -> FlutterError? { sink = nil; return nil }
}

final class PreviewUIView: UIView { override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self } }
final class PreviewPlatformView: NSObject, FlutterPlatformView {
    private let v = PreviewUIView()
    init(session: AVCaptureSession) {
        super.init()
        let l = v.layer as! AVCaptureVideoPreviewLayer
        l.session = session; l.videoGravity = .resizeAspect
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
