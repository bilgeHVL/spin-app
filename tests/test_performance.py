import random
from datetime import datetime, timedelta
from performance import metrics, compare, weekly, records, window, MIN_SHOTS
now = datetime(2026, 12, 18, 20, 0)
rng = random.Random(4)
def shot(p, days_ago, rps, kmh=45, mode='open', reliable=True, target=None):
    return {'player': p, 'time': now - timedelta(days=days_ago, minutes=rng.random()), 'rps': rps, 'kmh': kmh,
            'mode': mode, 'reliable': reliable, 'target': target}
fails = 0
def check(name, ok):
    global fails; print(('OK  ' if ok else 'HATA') + ' ' + name); fails += not ok

# 1) Gelişen sporcu: önceki 30 gün ~50 rps, son 30 gün ~56 rps
S = [shot('p1', 31 + rng.random() * 28, rng.gauss(50, 4)) for _ in range(60)] + \
    [shot('p1', rng.random() * 29, rng.gauss(56, 4)) for _ in range(60)]
cur, prev, d = compare(S, 'p1', now, 30)
check(f'gelişme görünüyor: {prev["avg_spin"]:.1f} -> {cur["avg_spin"]:.1f} rps (fark {d["avg_spin"]:+.1f})', 4 < d['avg_spin'] < 8)

# 2) Güvenilmez ölçümler ortalamayı şişirmemeli
S2 = [shot('p2', 1, 50) for _ in range(20)] + [shot('p2', 1, 95, reliable=False) for _ in range(10)]
m = metrics(window(S2, 'p2', now - timedelta(days=7), now))
check(f'güvenilmez 95 rps vuruşlar hariç: ortalama {m["avg_spin"]:.0f}, en yüksek {m["max_spin"]:.0f}', m['avg_spin'] == 50 and m['max_spin'] == 50)

# 3) Az veri: 4 vuruşla ortalama/karşılaştırma gösterilmez
S3 = [shot('p3', 1, 60) for _ in range(4)]
m = metrics(S3)
check('4 vuruşta "yetersiz veri"', m['avg_spin'] is None and not m['enough'] and m['max_spin'] == 60)
cur, prev, d = compare(S3, 'p3', now, 30)
check('önceki dönem boşken fark hesaplanmaz', d['avg_spin'] is None)

# 4) Servis ve vuruşlar karışmaz
S4 = [shot('p4', 2, 40, mode='serve', target=45) for _ in range(12)] + [shot('p4', 2, 70, mode='open') for _ in range(12)]
srv = metrics(window(S4, 'p4', now - timedelta(days=7), now, 'serve'))
stk = metrics(window(S4, 'p4', now - timedelta(days=7), now, 'stroke'))
check(f'servis ortalaması {srv["avg_spin"]:.0f}, vuruş ortalaması {stk["avg_spin"]:.0f}', srv['avg_spin'] == 40 and stk['avg_spin'] == 70)
check(f'servis hedef oranı %{100*srv["serve_hit"]:.0f} (hedef 45, hepsi 40)', srv['serve_hit'] == 0)

# 5) Sporcular karışmaz
check('başka sporcunun vuruşu sayılmaz', metrics(window(S + S2, 'p2', now - timedelta(days=7), now))['avg_spin'] == 50)

# 6) Tek aşırı değer "en iyi" göstergeyi bozmaz (üst %10)
S6 = [shot('p6', 1, 50) for _ in range(29)] + [shot('p6', 1, 64)]
m = metrics(S6)
check(f'en yüksek {m["max_spin"]:.0f}, üst %10 {m["p90_spin"]:.1f}', m['max_spin'] == 64 and m['p90_spin'] < 52)

# 7) Haftalık eğilim: boş haftada değer yok (çizgi uydurulmaz)
S7 = [shot('p7', 1 + rng.random() * 5, 55) for _ in range(15)] + [shot('p7', 15 + rng.random() * 5, 50) for _ in range(15)]
wk = weekly(S7, 'p7', now, 4)
check(f'haftalar: {[None if a is None else round(a) for a, _ in wk]}', wk[0][0] is None and wk[1][0] == 50 and wk[2][0] is None and wk[3][0] == 55)

# 8) Dönem sınırı: tam 30 gün önceki vuruş bir kez sayılır
edge = [{'player': 'p8', 'time': now - timedelta(days=30), 'rps': 50, 'kmh': 40, 'mode': 'open', 'reliable': True, 'target': None}]
a = len(window(edge, 'p8', now - timedelta(days=30), now)); b = len(window(edge, 'p8', now - timedelta(days=60), now - timedelta(days=30)))
check(f'sınırdaki vuruş tek pencerede (şimdiki {a}, önceki {b})', a + b == 1)

# 9) Rekor: güvenilmez ölçüm rekor olamaz
r = records(S2, 'p2')
check(f'spin rekoru {r["max_spin"]["rps"]:.0f} rps (95 güvenilmez olduğundan rekor değil)', r['max_spin']['rps'] == 50)
print('SONUÇ:', 'hepsi geçti' if fails == 0 else f'{fails} hata')
