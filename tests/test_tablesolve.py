# Masa kalibrasyonu (köşe + çizgi, bilinen odak) testleri
import ctypes as C, numpy as np, itertools
lib = C.CDLL(__import__('os').path.join(__import__('os').path.dirname(__file__), 'libspincore.so'))
class Table(C.Structure): _fields_ = [('R', C.c_double*9), ('t', C.c_double*3), ('s', C.c_double)]
dp = np.ctypeslib.ndpointer(np.float64, flags='C'); ip = np.ctypeslib.ndpointer(np.int32, flags='C')
lib.sc_table_solve.argtypes = [dp, dp, C.c_int, dp, ip, dp, C.c_int, C.c_double, C.c_double, C.c_double, C.c_int, C.POINTER(Table), C.POINTER(C.c_double), dp]
lib.sc_to_table.argtypes = [C.POINTER(Table), dp, dp]
lib.sc_project.argtypes = [C.POINTER(Table), C.c_double, C.c_double, C.c_double, dp, dp]
F, PPX, PPY, W, H = 1400., 960., 540., 1920, 1080
L, WD = 2.74, 1.525
CORN = {(0,0),(0,WD/2),(0,WD),(1.37,0),(1.37,WD/2),(1.37,WD),(L,0),(L,WD/2),(L,WD)}
LINES = [(0,0.0),(0,1.37),(0,L),(1,0.0),(1,WD/2),(1,WD)]
rng = np.random.default_rng(7)
def look(Cp,t):
    f=np.asarray(t,float)-Cp; f/=np.linalg.norm(f); x=np.cross(f,[0,0,1.]); x/=np.linalg.norm(x); return np.stack([x,np.cross(f,x),f])
def taps(Rc, Cp, noise=1.5):
    tc = -Rc @ Cp
    def pix(P):
        Pc = Rc @ np.asarray(P, float) + tc
        if Pc[2] < 0.1: return None
        q = np.array([PPX + F*Pc[0]/Pc[2], PPY + F*Pc[1]/Pc[2]])
        return q if (10 < q[0] < W-10 and 10 < q[1] < H-10) else None
    pi, pt, li, lk, lc = [], [], [], [], []
    for u, v in CORN:
        q = pix((u, v, 0))
        if q is not None: pi += list(q + rng.normal(0, noise, 2)); pt += [u, v]
    for kind, c in LINES:
        s = np.linspace(0.05, (WD if kind == 0 else L) - 0.05, 80)
        vis = [q for q in (pix((c, a, 0) if kind == 0 else (a, c, 0)) for a in s) if q is not None]
        if len(vis) >= 2 and np.linalg.norm(vis[0] - vis[-1]) > 150:
            for q in (vis[len(vis)//6], vis[-1 - len(vis)//6]): li += list(q + rng.normal(0, noise, 2)); lk.append(kind); lc.append(c)
    return pi, pt, li, lk, lc
def solve(pi, pt, li, lk, lc, half):
    T = Table(); rms = C.c_double(); cam = np.zeros(4)
    r = lib.sc_table_solve(np.array(pi, float) if pi else np.zeros(1), np.array(pt, float) if pt else np.zeros(1), len(pt)//2,
                           np.array(li, float) if li else np.zeros(1), np.array(lk, np.int32) if lk else np.zeros(1, np.int32),
                           np.array(lc, float) if lc else np.zeros(1), len(lk), F, PPX, PPY, half, C.byref(T), C.byref(rms), cam)
    return r, T, rms.value, cam
def err_mm(T, Rc, Cp, half):
    tc = -Rc @ Cp; e = []
    us = np.linspace(0.1, 1.3, 5) if half == 0 else np.linspace(1.45, 2.65, 5)
    for u in us:
        for v in np.linspace(0.1, 1.4, 5):
            Pc = Rc @ np.array([u, v, 0.]) + tc; q = np.array([PPX + F*Pc[0]/Pc[2], PPY + F*Pc[1]/Pc[2]])
            # ışını kestir: kalibre pozdan masa noktası
            R = np.array(T.R[:]).reshape(3, 3); t = np.array(T.t[:])
            d = R.T @ np.array([(q[0]-PPX)/F, (q[1]-PPY)/F, 1]); o = -R.T @ t; lam = -o[2]/d[2]
            e.append(1000*np.linalg.norm((o + lam*d - [u, v, 0])[:2]))
    return np.median(e), max(e)
fails = 0
def check(name, ok):
    global fails; print(('OK  ' if ok else 'HATA') + ' ' + name); fails += not ok

# 1) Geniş tarama: ağ direği yerleşimleri, iki yarı
ok = tot = 0; meds = []; codes = {}
for half in (0, 1):
    for h in [0.15, 0.25, 0.35]:
        for dy in [-0.10, -0.20, -0.30]:
            for tu in np.linspace(0.2, 1.0, 5):
                for tv in np.linspace(0.4, 1.1, 4):
                    Cp = np.array((1.40 if half == 0 else 1.34, dy, h)); tgt = (tu if half == 0 else L - tu, tv, 0)
                    Rc = look(Cp, tgt); pi, pt, li, lk, lc = taps(Rc, Cp)
                    r, T, rms, cam = solve(pi, pt, li, lk, lc, half); tot += 1; codes[r] = codes.get(r, 0) + 1
                    if r == 1:
                        med, mx = err_mm(T, Rc, Cp, half); meds.append(med)
                        ok += mx < 50 and np.linalg.norm(cam[:3] - Cp) < 0.05
print(f'     sonuç kodları: {codes}')
acc = codes.get(1, 0)
check(f'kabul edilen {acc} kalibrasyonun {ok} tanesi masa ve kamera için 5 cm içinde (ortanca {np.median(meds):.1f} mm): yanlış kabul yok', ok == acc)
check(f'{tot} yerleşimin {acc} tanesinde (%{100*acc//tot}) kalibrasyon tamamlanabiliyor', acc >= 0.9 * tot)

# 2) Yetersiz dokunuş
Cp = np.array((1.40, -0.2, 0.25)); Rc = look(Cp, (0.55, 0.76, 0)); pi, pt, li, lk, lc = taps(Rc, Cp)
r, *_ = solve(pi[:2], pt[:2], li[:4], lk[:2], lc[:2], 0)
check(f'yalnız 1 köşe + 2 çizgi dokunuşu: kod {r} (0 = yetersiz bekleniyor)', r == 0)

# 3) Belirsizlik: yalnız uç çizgisi ve uzak kenar (iki çizgi) çok dokunuşla
li2, lk2, lc2 = [], [], []
for kind, c, pts in [(0, 0.0, [(0, 0.2), (0, 0.6), (0, 1.0), (0, 1.4)]), (1, WD, [(0.2, WD), (0.6, WD), (1.0, WD)])]:
    for P in pts:
        Pc = Rc @ (np.array([P[0], P[1], 0.]) - Cp); li2 += [PPX + F*Pc[0]/Pc[2], PPY + F*Pc[1]/Pc[2]]; lk2.append(kind); lc2.append(c)
r, *_ = solve([], [], li2, lk2, lc2, 0)
check(f'yalnız 2 çizgi (7 dokunuş): kod {r} (kabul edilmemeli)', r != 1)

# 4) Yanlış etiket: uzak kenar dokunuşları "yakın kenar" diye işaretlenmiş
lc_bad = [0.0 if (k == 1 and c == WD) else c for k, c in zip(lk, lc)]
r, T, rms, cam = solve(pi, pt, li, lk, lc_bad, 0)
check(f'yanlış etiketli çizgi: kod {r}, rms {rms:.1f} px (kabul edilmemeli)', r != 1)

# 5) Yarı seçimi yanlış: oyuncu yarısına bakarken "rakip" seçilmiş
r, T, rms, cam = solve(pi, pt, li, lk, lc, 1)
check(f'yanlış yarı seçimi: kod {r} (kabul edilmemeli)', r != 1)

# 6) Kalibrasyon sonrası izdüşüm göz kontrolü (uç çizgisi köşesi)
r, T, rms, cam = solve(pi, pt, li, lk, lc, 0)
q = np.zeros(2); lib.sc_project(C.byref(T), F, PPX, PPY, np.array([0, WD, 0.]), q)
Pc = Rc @ (np.array([0, WD, 0.]) - Cp); qt = np.array([PPX + F*Pc[0]/Pc[2], PPY + F*Pc[1]/Pc[2]])
check(f'izdüşüm: uç-uzak köşe {np.linalg.norm(q-qt):.1f} px sapma', np.linalg.norm(q - qt) < 4)
uvh = np.zeros(3); Pball = Rc @ (np.array([0.5, 0.7, 0.02]) - Cp); lib.sc_to_table(C.byref(T), np.ascontiguousarray(Pball), uvh)
check(f'masa koordinatına dönüş (0.5,0.7,0.02) -> ({uvh[0]:.3f},{uvh[1]:.3f},{uvh[2]:.3f})', np.allclose(uvh, [0.5, 0.7, 0.02], atol=0.02))
print('SONUÇ:', 'hepsi geçti' if fails == 0 else f'{fails} hata')
