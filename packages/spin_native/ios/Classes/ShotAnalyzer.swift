import Foundation

struct ShotResult {
    let speedMS: Double, topspinRPM: Double, sidespinRPM: Double, gyroRPM: Double
    let totalRPM: Double, fitCost: Double, reliable: Bool, frames: Int
    let hasTable: Bool, bounced: Bool, bounceU: Double, bounceV: Double, inTable: Bool
    let crossedNet: Bool, netClear: Double, maxH: Double
}

/// Kayıt-sonra-analiz: 240 fps'te kare atlamamak için kareler yalnızca ucuzca kaydedilir
/// (hafif hareket tetikleyici); top tespiti ve spin hesabı vuruştan sonra arka planda yapılır.
final class ShotAnalyzer {
    private let w: Int, h: Int, fps: Double, focalPx: Double
    private var background = [UInt8]()
    private var frames = [UnsafeMutablePointer<UInt8>](), times = [Double](), quiet = 0
    private let work = DispatchQueue(label: "spin.analysis", qos: .userInitiated)
    private var table: sc_table?

    /// Masa noktaları: img = [x0,y0,x1,y1...] piksel, tab = [u0,v0,...] metre. Dönüş: yeniden izdüşüm hatası (px) veya nil.
    func setTable(img: [Double], tab: [Double]) -> Double? {
        var T = sc_table(); var rms = 0.0
        guard img.count == tab.count, img.count >= 8,
              sc_table_from_points(img, tab, Int32(tab.count / 2), focalPx, Double(w) / 2, Double(h) / 2, &T, &rms) == 1 else { return nil }
        table = T; return rms
    }
    var up: [Double] = [0, -1, 0]            // kamera düz varsayımı (TODO: CoreMotion)
    var maxDegPerFrame = 100.0               // 240 fps'te ≈4000 rpm; üstü aliasing (testlerde doğrulandı)
    var maxFrames = 30
    var onResult: ((ShotResult?, String) -> Void)?   // (sonuç, durum mesajı)

    init(width: Int, height: Int, fps: Double, focalPx: Double) { w = width; h = height; self.fps = fps; self.focalPx = focalPx }
    var hasBackground: Bool { background.count == w * h }
    func setBackground(_ g: UnsafePointer<UInt8>) { background = Array(UnsafeBufferPointer(start: g, count: w * h)) }

    /// Ucuz tetikleyici: her 6. pikselde arka plan farkı.
    private func motion(_ g: UnsafePointer<UInt8>) -> Int {
        var n = 0
        background.withUnsafeBufferPointer { bg in
            var y = 0
            while y < h { var x = 0; let row = y * w
                while x < w { if abs(Int(g[row + x]) - Int(bg[row + x])) > 25 { n += 1 }; x += 6 }
                y += 6 }
        }
        return n
    }

    func process(_ g: UnsafePointer<UInt8>, time: Double) {
        guard hasBackground else { return }
        let active = motion(g) >= 8
        if active || !frames.isEmpty {
            if active { quiet = 0 } else { quiet += 1 }
            let p = UnsafeMutablePointer<UInt8>.allocate(capacity: w * h); memcpy(p, g, w * h)
            frames.append(p); times.append(time)
            if quiet >= 3 || frames.count >= maxFrames { finish() }
        }
    }

    private func finish() {
        let fr = frames, ts = times; frames = []; times = []; quiet = 0
        work.async { [self] in
            defer { fr.forEach { $0.deallocate() } }
            // 1) top tespiti; art arda en uzun geçerli dizi
            var seq = [(Int, sc_ball)](), bestSeq = [(Int, sc_ball)]()
            for (i, p) in fr.enumerated() {
                var b = sc_ball()
                if sc_detect(p, background, Int32(w), Int32(h), 20, &b) == 1, b.r > 6, b.r < 80,
                   seq.isEmpty || i == seq.last!.0 + 1 { seq.append((i, b)) }
                else { if seq.count > bestSeq.count { bestSeq = seq }; seq = []
                    var b2 = sc_ball(); if sc_detect(p, background, Int32(w), Int32(h), 20, &b2) == 1, b2.r > 6, b2.r < 80 { seq = [(i, b2)] } }
            }
            if seq.count > bestSeq.count { bestSeq = seq }
            guard bestSeq.count >= 6 else { report(nil, "Top net izlenemedi (\(bestSeq.count) kare)"); return }
            // 2) kare aralığı düzgün mü (atlanan kare var mı)
            let idx = bestSeq.map { $0.0 }, dt = 1.0 / fps
            for k in 1..<idx.count where abs((ts[idx[k]] - ts[idx[k-1]]) - dt) > 0.4 * dt {
                report(nil, "Kare atlandı, ölçüm geçersiz"); return }
            let bl = bestSeq.map { $0.1 }
            var v = [Double](repeating: 0, count: 3)
            guard sc_velocity(bl, Int32(bl.count), fps, focalPx, Double(w) / 2, Double(h) / 2, &v) == 1 else {
                report(nil, "Hız hesaplanamadı"); return }
            // 3) spin
            let ptrs: [UnsafePointer<UInt8>?] = bestSeq.map { UnsafePointer(fr[$0.0]) }
            var rv = [Double](repeating: 0, count: 3); var cost = 0.0
            let ok = ptrs.withUnsafeBufferPointer { p in
                sc_estimate_spin(p.baseAddress, bl, Int32(bl.count), Int32(w), Int32(h), maxDegPerFrame, &rv, &cost) } == 1
            guard ok else { report(nil, "Spin hesaplanamadı"); return }
            let omega = rv.map { $0 / (2 * Double.pi) * fps }
            var d = [Double](repeating: 0, count: 3)
            sc_decompose(omega, v, up, &d)
            let speed = (v[0]*v[0] + v[1]*v[1] + v[2]*v[2]).squareRoot()
            let rad = (rv[0]*rv[0] + rv[1]*rv[1] + rv[2]*rv[2]).squareRoot()
            var pl = sc_placement()
            if var T = table { _ = sc_placement_analyze(&T, bl, Int32(bl.count), fps, focalPx, Double(w) / 2, Double(h) / 2, &pl) }
            let res = ShotResult(speedMS: speed, topspinRPM: d[0], sidespinRPM: d[1], gyroRPM: d[2],
                                 totalRPM: rad / (2 * Double.pi) * fps * 60, fitCost: cost,
                                 reliable: cost < 0.35 && rad * 180 / Double.pi < maxDegPerFrame * 0.95, frames: bl.count,
                                 hasTable: table != nil, bounced: pl.bounced == 1, bounceU: pl.u, bounceV: pl.v,
                                 inTable: pl.in_table == 1, crossedNet: pl.crossed_net == 1, netClear: pl.net_clear, maxH: pl.max_h)
            report(res, "Tamam")
        }
    }
    private func report(_ r: ShotResult?, _ msg: String) { DispatchQueue.main.async { self.onResult?(r, msg) } }
}
