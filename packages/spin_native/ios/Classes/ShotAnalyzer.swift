import Foundation

struct ShotResult {
    let speedMS: Double, topspinRPM: Double, sidespinRPM: Double, gyroRPM: Double
    let totalRPM: Double, fitCost: Double, reliable: Bool, frames: Int
    let hasTable: Bool, bounced: Bool, bounceU: Double, bounceV: Double, inTable: Bool
    let crossedNet: Bool, netClear: Double, maxH: Double
    let trajU: [Double], trajH: [Double]
}

/// Masa ve top kalibrasyonunun analiz tarafındaki kopyası (kilitle korunur).
struct AnalyzerConfig {
    var table: sc_table? = nil
    var ballRadiusPx: Double = 0          // top kalibrasyonunda ölçülen görüntü yarıçapı (izleme referansı)
    var radiusScale: Double = 1           // beklenen / ölçülen yarıçap: tespit eğilimini düzeltir (hız ve yer için)
}

/// Kayıt-sonra-analiz: 240 fps'te kare atlamamak için kareler yalnızca ucuzca kaydedilir
/// (hafif hareket tetikleyici); top tespiti ve spin hesabı vuruştan sonra arka planda yapılır.
/// İş parçacıkları: process/setBackground kamera kuyruğunda; config kilitle; analiz kendi kuyruğunda.
final class ShotAnalyzer {
    let w: Int, h: Int, fps: Double, focalPx: Double
    var ppx: Double { Double(w) / 2 }
    var ppy: Double { Double(h) / 2 }

    private let lock = NSLock()
    private var _cfg = AnalyzerConfig()
    var config: AnalyzerConfig {
        get { lock.lock(); defer { lock.unlock() }; return _cfg }
        set { lock.lock(); _cfg = newValue; lock.unlock() }
    }

    // --- yalnız kamera kuyruğunda erişilir
    private var background = [UInt8]()
    private var frames = [UnsafeMutablePointer<UInt8>](), times = [Double]()
    private var quiet = 0
    private var rearmQuiet = 0                 // yeni kayıt için gereken sessiz kare sayısı (aynı topun devamı tekrar sayılmasın)
    // analiz durumu: kamera kuyruğu ve analiz kuyruğu birlikte kullanır -> kilitle
    private var _busy = false, _failedInRow = 0
    private var busy: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _busy }
        set { lock.lock(); _busy = newValue; lock.unlock() }
    }
    /// Başarısız kayıt sayacını günceller; yeni değeri döner.
    private func bumpFailed(_ reset: Bool) -> Int {
        lock.lock(); defer { lock.unlock() }
        _failedInRow = reset ? 0 : _failedInRow + 1
        return _failedInRow
    }

    var maxDegPerFrame = 100.0                 // 240 fps'te ≈4000 rpm (~67 rps); üstü aliasing
    var maxFrames = 30
    /// Analiz başladı (kayıt bitti). Ana iş parçacığında.
    var onStarted: (() -> Void)?
    /// Analiz bitti: sonuç veya nil + mesaj. Her onStarted'a tam bir onResult karşılık gelir. Ana iş parçacığında.
    var onResult: ((ShotResult?, String) -> Void)?
    /// Görüntü arka plandan sürekli farklı: kamera oynadı ya da ışık değişti. Ana iş parçacığında.
    var onDrift: ((String) -> Void)?
    /// Bilgi mesajı (ör. vuruş atlandı). Ana iş parçacığında.
    var onNotice: ((String) -> Void)?
    private var skipNoticeSent = false

    private let work = DispatchQueue(label: "spin.analysis", qos: .userInitiated)

    init(width: Int, height: Int, fps: Double, focalPx: Double) { w = width; h = height; self.fps = fps; self.focalPx = focalPx }

    var hasBackground: Bool { background.count == w * h }

    /// Kamera kuyruğunda çağrılır. Süren kaydı iptal eder.
    func setBackground(_ g: UnsafePointer<UInt8>) {
        background = Array(UnsafeBufferPointer(start: g, count: w * h))
        frames.forEach { $0.deallocate() }; frames = []; times = []
        quiet = 0; rearmQuiet = 0; _ = bumpFailed(true)
    }

    func backgroundCopy() -> [UInt8] { background }

    /// Ucuz tetikleyici: her 6. pikselde arka plan farkı. Dönüş: (fark eden örnek, toplam örnek)
    private func motion(_ g: UnsafePointer<UInt8>) -> (Int, Int) {
        var n = 0, tot = 0
        background.withUnsafeBufferPointer { bg in
            var y = 0
            while y < h {
                var x = 0; let row = y * w
                while x < w { if abs(Int(g[row + x]) - Int(bg[row + x])) > 25 { n += 1 }; tot += 1; x += 6 }
                y += 6
            }
        }
        return (n, tot)
    }

    /// Kamera kuyruğunda her karede çağrılır.
    func process(_ g: UnsafePointer<UInt8>, time: Double) {
        guard hasBackground else { return }
        let (n, tot) = motion(g)
        let active = n >= 8
        if frames.isEmpty {
            if rearmQuiet > 0 { rearmQuiet = active ? 12 : rearmQuiet - 1; return }
            if !active { return }
            if busy {                                          // önceki vuruş analizde: bu hareket kaydedilmez
                if !skipNoticeSent { skipNoticeSent = true
                    DispatchQueue.main.async { self.onNotice?("Önceki vuruş hâlâ hesaplanıyor, bu vuruş ölçülmedi. Vuruşlar arasında 2 sn bekle.") } }
                rearmQuiet = 12
                return
            }
            skipNoticeSent = false
            if n > tot / 5 {                                   // görüntünün %20'si değişmiş: top değil, sahne/kamera
                if bumpFailed(false) == 3 { report(drift: "Görüntü arka plandan çok farklı: kamera oynadı ya da ışık değişti. Kalibrasyonu yenile.") }
                rearmQuiet = 60
                return
            }
        }
        if active { quiet = 0 } else { quiet += 1 }
        let p = UnsafeMutablePointer<UInt8>.allocate(capacity: w * h); memcpy(p, g, w * h)
        frames.append(p); times.append(time)
        if quiet >= 3 || frames.count >= maxFrames { finish() }
    }

    private func finish() {
        let fr = frames, ts = times
        frames = []; times = []; quiet = 0; rearmQuiet = 12; busy = true
        let bg = background, cfg = config
        DispatchQueue.main.async { self.onStarted?() }
        work.async { [weak self] in
            guard let self = self else { fr.forEach { $0.deallocate() }; return }
            let (res, msg) = self.analyze(fr, ts, bg, cfg)
            fr.forEach { $0.deallocate() }
            DispatchQueue.main.async { self.onResult?(res, msg) }
            if self.bumpFailed(res != nil) == 5 {
                self.report(drift: "Üst üste 5 hareket top olarak izlenemedi. Kamera oynadıysa ya da ışık değiştiyse kalibrasyonu yenile.")
            }
            self.busy = false
        }
    }

    private func report(drift msg: String) { DispatchQueue.main.async { self.onDrift?(msg) } }

    private func detectAll(_ fr: [UnsafeMutablePointer<UInt8>], _ bg: [UInt8], _ cfg: AnalyzerConfig) -> [(Int, sc_ball)] {
        let rc = cfg.ballRadiusPx > 0 ? cfg.ballRadiusPx : 18
        let rmin = max(5.0, 0.35 * rc), rmax = min(140.0, 3.0 * rc)
        var seq = [(Int, sc_ball)](), best = [(Int, sc_ball)]()
        var rRef = rc
        bg.withUnsafeBufferPointer { b in
            for (i, p) in fr.enumerated() {
                var ball = sc_ball()
                let ok = sc_detect_ex(p, b.baseAddress, Int32(w), Int32(h), 20, rmin, rmax, rRef, &ball) == 1
                if ok, seq.isEmpty || i == seq.last!.0 + 1 {
                    seq.append((i, ball)); rRef = ball.r
                } else {
                    if seq.count > best.count { best = seq }
                    seq = ok ? [(i, ball)] : []
                    rRef = ok ? ball.r : rc
                }
            }
        }
        if seq.count > best.count { best = seq }
        return best
    }

    private func analyze(_ fr: [UnsafeMutablePointer<UInt8>], _ ts: [Double], _ bg: [UInt8], _ cfg: AnalyzerConfig) -> (ShotResult?, String) {
        let seq = detectAll(fr, bg, cfg)
        guard seq.count >= 6 else { return (nil, "Top net izlenemedi (\(seq.count) kare)") }
        let idx = seq.map { $0.0 }, dt = 1.0 / fps
        for k in 1..<idx.count where abs((ts[idx[k]] - ts[idx[k-1]]) - dt) > 0.4 * dt {
            return (nil, "Kare atlandı, ölçüm geçersiz") }
        let raw = seq.map { $0.1 }
        // Hız ve masa konumu için yarıçap düzeltmesi (top kalibrasyonu); spin eşleştirmesi ham yarıçapla yapılır.
        let scaled = raw.map { sc_ball(cx: $0.cx, cy: $0.cy, r: $0.r * cfg.radiusScale) }
        var v = [Double](repeating: 0, count: 3)
        guard sc_velocity(scaled, Int32(scaled.count), fps, focalPx, ppx, ppy, &v) == 1 else { return (nil, "Hız hesaplanamadı") }
        let ptrs: [UnsafePointer<UInt8>?] = seq.map { UnsafePointer(fr[$0.0]) }
        var rv = [Double](repeating: 0, count: 3); var cost = 0.0
        let ok = ptrs.withUnsafeBufferPointer { p in
            sc_estimate_spin(p.baseAddress, raw, Int32(raw.count), Int32(w), Int32(h), maxDegPerFrame, &rv, &cost) } == 1
        guard ok else { return (nil, "Spin hesaplanamadı") }
        let omega = rv.map { $0 / (2 * Double.pi) * fps }
        var up = [0.0, -1.0, 0.0]                              // masa yoksa: kamera düz varsayımı
        if var T = cfg.table { sc_table_up(&T, &up) }          // masa varsa: gerçek masa normali
        var d = [Double](repeating: 0, count: 3)
        sc_decompose(omega, v, up, &d)
        let speed = (v[0]*v[0] + v[1]*v[1] + v[2]*v[2]).squareRoot()
        let rad = (rv[0]*rv[0] + rv[1]*rv[1] + rv[2]*rv[2]).squareRoot()
        var pl = sc_placement(); var tu = [Double](), th = [Double]()
        if var T = cfg.table {
            _ = sc_placement_analyze(&T, scaled, Int32(scaled.count), fps, focalPx, ppx, ppy, &pl)
            for b in scaled {
                let Z = focalPx * 0.02 / b.r
                var P = [(b.cx - ppx) * Z / focalPx, (b.cy - ppy) * Z / focalPx, Z], q = [0.0, 0.0, 0.0]
                sc_to_table(&T, &P, &q); tu.append(q[0]); th.append(q[2])
            }
        }
        let res = ShotResult(speedMS: speed, topspinRPM: d[0], sidespinRPM: d[1], gyroRPM: d[2],
                             totalRPM: rad / (2 * Double.pi) * fps * 60, fitCost: cost,
                             reliable: cost < 0.35 && rad * 180 / Double.pi < maxDegPerFrame * 0.95, frames: raw.count,
                             hasTable: cfg.table != nil, bounced: pl.bounced == 1, bounceU: pl.u, bounceV: pl.v,
                             inTable: pl.in_table == 1, crossedNet: pl.crossed_net == 1, netClear: pl.net_clear, maxH: pl.max_h,
                             trajU: tu, trajH: th)
        return (res, "Tamam")
    }

    // --- kalibrasyon yardımcıları (kamera kuyruğunda, tek kareyle)

    /// Masada duran topu ölçer. table: kalibre masa (yoksa beklenen yarıçap hesaplanmaz).
    func measureBall(_ g: UnsafePointer<UInt8>, table: sc_table?) -> [String: Any] {
        guard hasBackground else { return ["ok": false, "message": "Önce arka planı al"] }
        var b = sc_ball()
        let found = background.withUnsafeBufferPointer { bg in
            sc_detect_ex(g, bg.baseAddress, Int32(w), Int32(h), 20, 5, 140, 0, &b) == 1 }
        guard found else { return ["ok": false, "message": "Top bulunamadı. Topu masaya koy, kadrajdan çekil, tekrar dene."] }
        var p10 = 0.0, p90 = 0.0, sat = 0.0
        _ = sc_ball_stats(g, Int32(w), Int32(h), &b, &p10, &p90, &sat)
        var m: [String: Any] = ["ok": true, "cx": b.cx, "cy": b.cy, "r": b.r, "p10": p10, "p90": p90, "sat": sat]
        if var T = table {
            var re = 0.0
            if sc_ball_expected_r(&T, focalPx, ppx, ppy, b.cx, b.cy, &re) == 1 { m["rExp"] = re; m["scale"] = re / b.r }
        }
        return m
    }

    /// Masa çözümü: köşe noktaları ve çizgi dokunuşları.
    func solveTable(points: [Double], pointsTab: [Double], lines: [Double], lineKinds: [Int32], lineC: [Double], half: Int32)
        -> (code: Int32, table: sc_table, rms: Double, cam: [Double]) {
        var T = sc_table(); var rms = 0.0; var cam = [Double](repeating: 0, count: 4)
        let pi = points.isEmpty ? [0.0] : points, pt = pointsTab.isEmpty ? [0.0] : pointsTab
        let li = lines.isEmpty ? [0.0] : lines, lk = lineKinds.isEmpty ? [Int32(0)] : lineKinds, lc = lineC.isEmpty ? [0.0] : lineC
        let code = sc_table_solve(pi, pt, Int32(pointsTab.count / 2), li, lk, lc, Int32(lineKinds.count),
                                  focalPx, ppx, ppy, half, &T, &rms, &cam)
        return (code, T, rms, cam)
    }

    /// Masa noktalarını görüntüye izdüşür (göz kontrolü çizimi için). uvh: [u0,v0,h0,...] -> [x0,y0,...] (arkada kalan: NaN)
    func project(_ T: sc_table, _ uvh: [Double]) -> [Double] {
        var out = [Double](); var TT = T
        var i = 0
        while i + 2 < uvh.count {
            var q = [uvh[i], uvh[i+1], uvh[i+2]], xy = [0.0, 0.0]
            if sc_project(&TT, focalPx, ppx, ppy, &q, &xy) == 1 { out += xy } else { out += [Double.nan, Double.nan] }
            i += 3
        }
        return out
    }
}
