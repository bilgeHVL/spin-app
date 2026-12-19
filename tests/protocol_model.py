# Ölçüm telefonu <-> ekran cihazları protokolünün çalıştırılabilir modeli.
# Telefon tek otoritedir: seans, puan, sporcu ve geçmiş yalnız telefonda üretilir; ekranlar gösterir ve komut gönderir.
# naive=True: ilk tasarımdaki saf davranış (kurallar kapalı) -> hangi senaryoların bozulduğunu göstermek için.
import itertools, uuid

MAX_RELIABLE_RPS = 65.0     # 240 fps'te güvenilir üst sınır (yaklaşık 100°/kare)
PROTO = 1


class Link:
    """Sıralı, güvenilir ama kopabilen kanal (MultipeerConnectivity / WebSocket gibi)."""
    def __init__(self, a, b):
        self.a, self.b, self.up = a, b, True
    def send(self, src, msg):
        if not self.up:
            return False
        (self.b if src is self.a else self.a).receive(self, msg)
        return True


class Phone:
    def __init__(self, naive=False, code='4827'):
        self.naive = naive
        self.code = code
        self.links = {}                   # link -> {'auth': bool}
        self.calib = {'table': False, 'ball': False, 'valid': False, 'half': 'player'}
        self.players = {'p1': 'Ahmet', 'p2': 'Elif'}
        self.player = 'p1'
        self.session = None
        self.rev = 0
        self.seq = 0                      # her kayıtlı vuruşa artan sıra numarası (geçmiş senkronu için)
        self.history = []                 # kalıcı kayıt: her vuruş geldiği anda yazılır
        self.sessions = []
        self.done_cmds = {}               # cmdId -> son cevap (yeniden gönderilen komut iki kez uygulanmasın)
        self.pending = 0                  # analizi süren vuruş sayısı
        self.events = []

    # ---- bağlantı
    def attach(self, link):
        self.links[link] = {'auth': self.naive}
        link.send(self, {'t': 'hello', 'proto': PROTO, 'name': "Ahmet'in iPhone'u", 'needCode': not self.naive})
        if self.naive:
            self._send(link, self._state())      # saf tasarım: kod sorulmadan veri akar

    def receive(self, link, m):
        info = self.links.get(link)
        if info is None:
            return
        if m['t'] == 'auth':
            if not self.naive and m.get('proto') != PROTO:
                self._send(link, {'t': 'auth_fail', 'reason': 'Sürüm uyumsuz: iki cihazı da güncelle'}); return
            if m.get('code') != self.code:
                self._send(link, {'t': 'auth_fail', 'reason': 'Kod yanlış'}); return
            info['auth'] = True
            self._send(link, self._state())      # geç katılan ekran tam durumu alır
            return
        if not info['auth']:
            self._send(link, {'t': 'auth_fail', 'reason': 'Önce kod gerekli'}); return
        if m['t'] == 'cmd':
            self._command(link, m)
        elif m['t'] == 'sync':
            since = m.get('since', 0)
            rows = [s for s in self.history if s['seq'] > since]
            for i in range(0, len(rows), 50):                 # sayfalı gönderim
                self._send(link, {'t': 'history', 'rows': rows[i:i + 50], 'more': i + 50 < len(rows)})
            if not rows:
                self._send(link, {'t': 'history', 'rows': [], 'more': False})

    def _send(self, link, m):
        link.send(self, m)

    def _broadcast(self, m):
        for l, info in list(self.links.items()):
            if info['auth']:
                l.send(self, m)

    def _state(self):
        s = self.session
        return {'t': 'state', 'rev': self.rev, 'calib': dict(self.calib), 'player': self.player,
                'players': dict(self.players),
                'session': None if s is None else {k: (list(v) if isinstance(v, list) else v) for k, v in s.items()}}

    def _bump(self):
        self.rev += 1
        self._broadcast(self._state())

    # ---- komutlar
    def _reply(self, link, m, ok, reason=''):
        r = {'t': 'ack', 'cmdId': m['cmdId'], 'ok': ok, 'reason': reason}
        if not self.naive:
            self.done_cmds[m['cmdId']] = r
        self._send(link, r)

    def _command(self, link, m):
        if not self.naive and m['cmdId'] in self.done_cmds:   # yeniden gönderim: aynı cevabı ver, tekrar uygulama
            self._send(link, self.done_cmds[m['cmdId']]); return
        c = m['c']
        if c == 'start':
            if not self.naive:
                if not (self.calib['table'] and self.calib['ball'] and self.calib['valid']):
                    return self._reply(link, m, False, 'Önce kalibrasyonu tamamla')
                if self.session is not None and self.session['state'] in ('running', 'paused'):
                    return self._reply(link, m, False, 'Zaten bir seans sürüyor')
                if m['mode'] == 'serve' and not (20 <= m.get('target', 0) <= MAX_RELIABLE_RPS):
                    return self._reply(link, m, False, f'Hedef 20–{MAX_RELIABLE_RPS:.0f} rps olmalı')
            self.session = {'id': str(uuid.uuid4())[:8], 'mode': m['mode'], 'target': m.get('target'),
                            'player': self.player, 'state': 'running', 'shots': [], 'points': 0,
                            'total': 10 if m['mode'] in ('skill', 'spinhunt', 'variation', 'accuracy') else 0,
                            'targetCell': 0}
            self._reply(link, m, True); self._bump()
        elif c == 'stop':
            s = self.session
            if s is None or s['state'] == 'ended':
                return self._reply(link, m, False, 'Sürmekte olan seans yok')
            if not self.naive and m.get('sessionId') != s['id']:
                return self._reply(link, m, False, 'Bu seans çoktan bitmiş')
            self._reply(link, m, True)
            s['state'] = 'ending'
            if self.naive or self.pending == 0:
                self._finish()
        elif c == 'player':
            if not self.naive and self.session is not None and self.session['state'] in ('running', 'paused', 'ending'):
                return self._reply(link, m, False, 'Seans sürerken sporcu değişmez')
            if m['id'] not in self.players:
                return self._reply(link, m, False, 'Sporcu yok')
            self.player = m['id']; self._reply(link, m, True); self._bump()
        else:
            self._reply(link, m, False, 'Bilinmeyen komut')

    # ---- ölçüm olayları (kamera tarafı)
    def shot_started(self):
        self.pending += 1

    def shot_done(self, rps, kmh, reliable=True, landing_half=None):
        self.pending -= 1
        s = self.session
        shot = {'id': str(uuid.uuid4())[:8], 'rps': rps, 'kmh': kmh, 'reliable': reliable and rps <= MAX_RELIABLE_RPS,
                'player': self.player, 'landing_half': landing_half}
        if not self.naive and not self.calib['valid']:
            self.events.append('shot_dropped_invalid_calib'); return
        if s is not None and s['state'] in ('running', 'ending'):
            shot['session'] = s['id']
            counts = self.naive or shot['reliable']
            if counts:
                s['shots'].append(shot['id'])
                s['points'] += self._score(s, shot)
        self.seq += 1; shot['seq'] = self.seq
        self.history.append(shot)                        # kalıcı: seans bitmeden de kayıtlı
        self._broadcast({'t': 'shot', 'rev': self.rev, 'shot': shot, 'sessionId': s['id'] if s else None,
                         'points': s['points'] if s else 0, 'counted': bool(s) and (self.naive or shot['reliable'])})
        if s is not None:
            if s['state'] == 'ending' and self.pending == 0:
                self._finish()
            elif s['state'] == 'running' and s['total'] and len(s['shots']) >= s['total']:
                s['state'] = 'ending'; self._finish()

    def _score(self, s, shot):
        if s['mode'] == 'serve':
            return 1 if shot['rps'] >= s['target'] else 0
        if s['mode'] == 'spinhunt':
            return round(shot['rps'])
        if s['mode'] == 'accuracy':
            return 1 if shot['landing_half'] == self.calib['half'] else 0
        return 0

    def _finish(self):
        s = self.session
        s['state'] = 'ended'
        rec = {'id': s['id'], 'player': s['player'], 'mode': s['mode'], 'points': s['points'], 'shots': len(s['shots'])}
        self.sessions.append(rec)
        self.rev += 1
        self._broadcast({'t': 'session_end', 'rev': self.rev, 'summary': rec})
        self._broadcast(self._state())

    def camera_moved(self):
        if self.naive:
            return                            # ilk tasarımda kamera kayması algılanmıyordu
        self.calib['valid'] = False
        if self.session is not None and self.session['state'] == 'running':
            self.session['state'] = 'paused'
        self._bump()

    def recalibrated(self):
        self.calib.update(table=True, ball=True, valid=True)
        if self.session is not None and self.session['state'] == 'paused':
            self.session['state'] = 'running'
        self._bump()

    def accuracy_cells(self):
        """İsabet oyunu hedef hücreleri: yalnız kameranın gördüğü yarı (3x2 = 6 hücre)."""
        if self.naive:
            return [(c, r) for c in range(3) for r in range(2)]          # tüm masa: görünmeyen yarı dahil
        u0 = 0.0 if self.calib['half'] == 'player' else 1.37
        return [(round(u0 + c * 1.37 / 3, 3), r) for c in range(3) for r in range(2)]


class Display:
    """Tablet uygulaması ya da laptop tarayıcısı: yalnızca telefondan gelen durumu gösterir."""
    _ids = itertools.count(1)

    def __init__(self, name, code='4827', naive=False):
        self.name, self.code, self.naive = name, code, naive
        self.link = None
        self.state = None
        self.rev = -1
        self.shots = {}             # canlı seans vuruşları: id -> vuruş
        self.history = {}           # yerel geçmiş kopyası: id -> vuruş (birleştirme id ile, idempotent)
        self.last_seq = 0
        self.acks = {}
        self.errors = []
        self.summaries = []
        self.outbox = []            # bağlantı yokken bekleyen komutlar

    def connect(self, phone):
        self.link = Link(phone, self)
        phone.attach(self.link)

    def receive(self, link, m):
        t = m['t']
        if t == 'hello':
            if m.get('needCode'):
                link.send(self, {'t': 'auth', 'code': self.code, 'proto': PROTO})
            for c in self.outbox:                    # kopukken basılan komutlar aynı cmdId ile yeniden gönderilir
                link.send(self, c)
            self.outbox = []
        elif t == 'auth_fail':
            self.errors.append(m['reason'])
        elif t == 'state':
            if self.naive or m['rev'] >= self.rev:
                self.state, self.rev = m, m['rev']
                sess = m['session']
                if sess is None:
                    self.shots = {}
                else:
                    self.shots = {k: v for k, v in self.shots.items() if v.get('session') == sess['id']}
        elif t == 'shot':
            sh = m['shot']
            self.shots[sh['id']] = sh
            self.history[sh['id']] = sh
            if sh['seq'] == self.last_seq + 1:      # yalnız kesintisizse ilerlet; boşluk varsa senkron kapatır
                self.last_seq = sh['seq']
            if self.state and self.state.get('session') and m['sessionId'] == self.state['session']['id']:
                self.state['session']['points'] = m['points']
        elif t == 'session_end':
            self.summaries.append(m['summary'])
        elif t == 'ack':
            self.acks[m['cmdId']] = m
        elif t == 'history':
            for r in m['rows']:
                self.history[r['id']] = r
            seqs = sorted(r['seq'] for r in self.history.values())
            n = self.last_seq                        # 1..n kesintisiz alınan en büyük sıra
            for q in seqs:
                if q == n + 1: n = q
                elif q > n + 1: break
            self.last_seq = n

    def cmd(self, c, **kw):
        m = {'t': 'cmd', 'cmdId': f'{self.name}-{next(Display._ids)}', 'c': c, **kw}
        if self.link is None or not self.link.up:
            self.outbox.append(m)
        else:
            self.link.send(self, m)
        return m['cmdId']

    def sync(self):
        self.link.send(self, {'t': 'sync', 'since': self.last_seq})

    def current_session(self):
        return self.state and self.state.get('session')
