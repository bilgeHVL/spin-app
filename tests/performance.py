# Sporcu performans değerlendirmesi: telefonun kayıtlı vuruş geçmişinden hesaplanır (Dart tarafı bunu birebir izler).
# Kurallar:
#  - Spin istatistiklerine yalnız güvenilir ölçümler girer; hız istatistiğine hızı ölçülen tüm vuruşlar.
#  - Servis ve diğer vuruşlar karışmaz: servis metrikleri yalnız servis modundan, vuruş metrikleri diğer modlardan.
#  - Dönem karşılaştırması aynı uzunlukta iki ardışık pencereyle yapılır (son N gün vs ondan önceki N gün).
#  - Az veriyle yanıltıcı sonuç gösterilmez: bir dönemde 10'dan az uygun vuruş varsa değer "yetersiz veri" olur.
import math
from datetime import datetime, timedelta

MIN_SHOTS = 10
DAY = timedelta(days=1)


def _mean(x):
    return sum(x) / len(x) if x else None


def _std(x):
    if len(x) < 2:
        return None
    m = _mean(x)
    return math.sqrt(sum((v - m) ** 2 for v in x) / (len(x) - 1))


def _pct(x, q):
    if not x:
        return None
    s = sorted(x); k = (len(s) - 1) * q; f = math.floor(k); c = math.ceil(k)
    return s[f] if f == c else s[f] + (s[c] - s[f]) * (k - f)


def window(shots, player, start, end, kind=None):
    rows = [s for s in shots if s['player'] == player and start <= s['time'] < end]
    if kind == 'serve':
        rows = [s for s in rows if s['mode'] == 'serve']
    elif kind == 'stroke':
        rows = [s for s in rows if s['mode'] != 'serve']
    return rows


def metrics(rows):
    spin = [s['rps'] for s in rows if s['reliable']]
    speed = [s['kmh'] for s in rows if s['kmh'] > 0]
    serves = [s for s in rows if s['mode'] == 'serve' and s['reliable'] and s.get('target')]
    enough = len(spin) >= MIN_SHOTS
    return {
        'shots': len(rows),
        'reliable': len(spin),
        'enough': enough,
        'avg_spin': _mean(spin) if enough else None,
        'p90_spin': _pct(spin, 0.9) if enough else None,      # "en iyi" için tek bir aşırı değer yerine üst %10
        'max_spin': max(spin) if spin else None,
        'avg_speed': _mean(speed) if len(speed) >= MIN_SHOTS else None,
        'spin_sd': _std(spin) if enough else None,             # tutarlılık: küçük = daha tutarlı
        'serve_hit': (sum(s['rps'] >= s['target'] for s in serves) / len(serves)) if len(serves) >= MIN_SHOTS else None,
    }


def compare(shots, player, now, days, kind=None):
    cur = metrics(window(shots, player, now - days * DAY, now, kind))
    prev = metrics(window(shots, player, now - 2 * days * DAY, now - days * DAY, kind))
    delta = {}
    for k in ('avg_spin', 'p90_spin', 'avg_speed', 'spin_sd', 'serve_hit'):
        a, b = cur[k], prev[k]
        delta[k] = None if a is None or b is None else a - b
    return cur, prev, delta


def weekly(shots, player, now, weeks, kind=None):
    """Haftalık eğilim: her hafta ortalama ve üst %10 spin (yetersiz haftada None, çizgi kesilir)."""
    out = []
    for w in range(weeks, 0, -1):
        m = metrics(window(shots, player, now - w * 7 * DAY, now - (w - 1) * 7 * DAY, kind))
        out.append((m['avg_spin'], m['p90_spin']))
    return out


def records(shots, player):
    rel = [s for s in shots if s['player'] == player and s['reliable']]
    best = max(rel, key=lambda s: s['rps'], default=None)
    fast = max((s for s in shots if s['player'] == player), key=lambda s: s['kmh'], default=None)
    return {'max_spin': best, 'max_speed': fast}
