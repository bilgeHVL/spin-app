# Top kalibrasyonu ve sağlam tespit testleri
import ctypes as C, numpy as np
lib = C.CDLL(__import__('os').path.join(__import__('os').path.dirname(__file__), 'libspincore.so'))
class Ball(C.Structure): _fields_ = [('cx', C.c_double), ('cy', C.c_double), ('r', C.c_double)]
class Table(C.Structure): _fields_ = [('R', C.c_double*9), ('t', C.c_double*3), ('s', C.c_double)]
dp = np.ctypeslib.ndpointer(np.float64, flags='C'); up8 = np.ctypeslib.ndpointer(np.uint8, flags='C')
lib.sc_table_from_points.argtypes = [dp, dp, C.c_int, C.c_double, C.c_double, C.c_double, C.POINTER(Table), C.POINTER(C.c_double)]
lib.sc_ball_expected_r.argtypes = [C.POINTER(Table), C.c_double, C.c_double, C.c_double, C.c_double, C.c_double, C.POINTER(C.c_double)]
lib.sc_detect_ex.argtypes = [up8, up8, C.c_int, C.c_int, C.c_int, C.c_double, C.c_double, C.c_double, C.POINTER(Ball)]
lib.sc_detect.argtypes = [up8, up8, C.c_int, C.c_int, C.c_int, C.POINTER(Ball)]
lib.sc_ball_stats.argtypes = [up8, C.c_int, C.c_int, C.POINTER(Ball), C.POINTER(C.c_double), C.POINTER(C.c_double), C.POINTER(C.c_double)]
lib.sc_table_up.argtypes = [C.POINTER(Table), dp]
F, PPX, PPY, W, H = 1400., 960., 540., 1920, 1080   # iPhone 14 Pro Max 1080p240 ≈ 69° yatay görüş
L, WD = 2.74, 1.525
LAND = [(0,0),(1.37,0),(L,0),(L,WD),(1.37,WD),(0,WD),(0,WD/2),(L,WD/2)]
fails = 0
def check(name, ok):
    global fails; print(('OK  ' if ok else 'HATA') + ' ' + name); fails += (not ok)

# Kamera: ağ direği yanı, masanın 0.3 m dışında, 0.35 m yukarıda, masaya doğru eğik
def look_at(Cp, target):
    fwd = np.asarray(target, float) - Cp; fwd /= np.linalg.norm(fwd)
    x = np.cross(fwd, [0, 0, 1.0]); x /= np.linalg.norm(x)      # sağ
    y = np.cross(fwd, x)                                           # aşağı
    return np.stack([x, y, fwd])
# Kamera ağ direğinde (masa dışı, ağ yüksekliği civarı), oyuncu tarafına (A ucu) bakıyor
for Cpos, tgt in [((1.42, -0.12, 0.22), (0.55, 0.76, 0.0)), ((1.45, -0.20, 0.30), (0.5, 0.8, 0.0)), ((1.37, 1.65, 0.25), (0.6, 0.7, 0.0))]:
    Cp = np.array(Cpos); Rct = look_at(Cp, tgt)
    tc = lambda P: Rct @ (np.asarray(P, float) - Cp)
    pr = lambda Pc: (PPX + F*Pc[0]/Pc[2], PPY + F*Pc[1]/Pc[2])
    T = Table()
    for i in range(3):
        for j in range(3): T.R[3*i+j] = Rct[i, j]
    tt = -Rct @ Cp
    for i in range(3): T.t[i] = tt[i]
    T.s = 1.0
    # yukarı yön: masa normali kamera koordinatında = Rct @ (0,0,1)
    up = np.zeros(3); lib.sc_table_up(C.byref(T), up)
    check(f'  yukarı yön hatası {np.degrees(np.arccos(np.clip(up @ (Rct @ [0,0,1]), -1, 1))):.3f}°', up @ (Rct @ [0,0,1]) > 0.9999)
    for u, v in [(0.4, 0.4), (1.0, 1.2), (0.3, 0.9)]:
        Pc = tc((u, v, 0.02)); px, py = pr(Pc); rt = F*0.02/Pc[2]
        re = C.c_double(); ok = lib.sc_ball_expected_r(C.byref(T), F, PPX, PPY, px, py, C.byref(re))
        check(f'  beklenen yarıçap ({u},{v}): {re.value:.2f} px, gerçek {rt:.2f}', ok == 1 and abs(re.value - rt) < 0.01 * rt)

# Sağlam tespit: top + kol + raket
bg = np.full((H, W), 120, np.uint8); fr = bg.copy()
yy, xx = np.mgrid[0:H, 0:W]
def disk(cx, cy, r): return (xx - cx)**2 + (yy - cy)**2 <= r*r
ball = disk(500.3, 400.7, 16)
fr[ball & (((xx//6) + (yy//6)) % 2 == 0)] = 20; fr[ball & (((xx//6) + (yy//6)) % 2 == 1)] = 235
fr[700:760, 900:1300] = 60                     # kol (uzun dikdörtgen)
fr[disk(1500, 300, 95)] = 200                  # raket yüzü (büyük daire)
b = Ball(); ok = lib.sc_detect(fr, bg, W, H, 20, C.byref(b))
print(f'     eski tespit: ({b.cx:.1f},{b.cy:.1f}) r={b.r:.1f}  (en büyük leke)')
b = Ball(); ok = lib.sc_detect_ex(fr, bg, W, H, 20, 6.0, 60.0, 16.0, C.byref(b))
check(f'yeni tespit topu seçti: ({b.cx:.1f},{b.cy:.1f}) r={b.r:.2f}', ok == 1 and abs(b.cx-500.8) < 1.5 and abs(b.cy-401.2) < 1.5 and abs(b.r-16) < 1.0)
fr2 = bg.copy(); fr2[700:760, 900:1300] = 60
check('yalnız kol varken top bulunmadı', lib.sc_detect_ex(fr2, bg, W, H, 20, 6.0, 60.0, 16.0, C.byref(b)) == 0)
fr3 = bg.copy(); fr3[(xx - 600)**2/26**2 + (yy - 500)**2/14**2 <= 1] = 230      # hareket bulanıklığı: elips
check('bulanık (elips) top bulundu', lib.sc_detect_ex(fr3, bg, W, H, 20, 6.0, 60.0, 16.0, C.byref(b)) == 1)
p10, p90, sat = C.c_double(), C.c_double(), C.c_double()
bb = Ball(500.8, 401.2, 16); lib.sc_ball_stats(fr, W, H, C.byref(bb), C.byref(p10), C.byref(p90), C.byref(sat))
check(f'desen kontrastı p10={p10.value:.0f} p90={p90.value:.0f} doygun={sat.value:.2f}', p90.value - p10.value > 150 and sat.value < 0.01)
print('SONUÇ:', 'hepsi geçti' if fails == 0 else f'{fails} hata')
