# Bağlantı ve kullanım senaryoları. Her senaryo önce saf tasarımla (naive), sonra kurallı modelle çalışır.
from protocol_model import Phone, Display, MAX_RELIABLE_RPS

def ready(naive):
    p = Phone(naive=naive)
    p.recalibrated()
    return p

def drop(d):
    d.link.up = False

def S01_normal_akis(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='serve', target=60)
    sid = t.current_session()['id']
    for r in (55, 62, 64):
        p.shot_started(); p.shot_done(r, 50)
    t.cmd('stop', sessionId=sid)
    assert t.summaries and t.summaries[-1]['points'] == 2, 'seans sonu puanı yanlış'
    assert len(p.history) == 3

def S02_gec_katilan_ekran(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='open')
    for r in (40, 45):
        p.shot_started(); p.shot_done(r, 50)
    lap = Display('laptop', naive=naive); lap.connect(p)
    s = lap.current_session()
    assert s is not None and len(s['shots']) == 2, 'geç bağlanan laptop seansı / vuruşları görmüyor'

def S03_kopma_ve_geri_gelme(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='open')
    drop(t)
    for r in (40, 45, 50):
        p.shot_started(); p.shot_done(r, 50)        # tablet kopukken ölçüm sürer
    t.connect(p)
    assert len(t.current_session()['shots']) == 3, 'kopukken atılan vuruşlar tablette kayıp'
    t.sync()
    assert len(t.history) == 3 and len(set(t.history)) == 3, 'geçmişte eksik ya da çift kayıt'

def S04_iki_ekran_ayni_anda_baslatir(naive):
    p = ready(naive); t = Display('tablet', naive=naive); lap = Display('laptop', naive=naive)
    t.connect(p); lap.connect(p)
    a = t.cmd('start', mode='serve', target=60)
    b = lap.cmd('start', mode='spinhunt')
    ok = [t.acks[a]['ok'], lap.acks[b]['ok']]
    assert ok == [True, False], f'iki seans üst üste açıldı: {ok}'
    assert p.session['mode'] == 'serve'

def S05_bayat_durdurma(naive):
    p = ready(naive); t = Display('tablet', naive=naive); lap = Display('laptop', naive=naive)
    t.connect(p); lap.connect(p)
    t.cmd('start', mode='open'); old = t.current_session()['id']
    t.cmd('stop', sessionId=old)
    t.cmd('start', mode='serve', target=50)          # yeni seans
    c = lap.cmd('stop', sessionId=old)               # laptop eski ekrandan "bitir"e basıyor
    assert p.session['state'] == 'running', 'eski seansın "bitir" düğmesi yeni seansı kapattı'

def S06_yeniden_gonderilen_komut(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    drop(t)
    t.cmd('start', mode='open')                      # kopukken basıldı -> kuyruğa
    t.connect(p)                                     # bağlanınca gönderilir
    first = p.session['id']
    m = t.outbox                                     # boş olmalı
    # ack kaybolmuş gibi: aynı komutu bir daha gönder
    cid = list(t.acks)[-1]
    t.link.send(t, {'t': 'cmd', 'cmdId': cid, 'c': 'start', 'mode': 'open'})
    assert p.session['id'] == first, 'aynı komut iki kez uygulandı (seans sıfırlandı)'

def S07_yanlis_kod(naive):
    p = ready(naive); x = Display('yabancı', code='1111', naive=naive); x.connect(p)
    assert x.state is None, 'kodu bilmeyen cihaz veri görüyor'
    x.cmd('start', mode='open')
    assert p.session is None, 'kodu bilmeyen cihaz seans başlattı'

def S08_kalibrasyonsuz_baslatma(naive):
    p = Phone(naive=naive); t = Display('tablet', naive=naive); t.connect(p)
    c = t.cmd('start', mode='open')
    assert not t.acks[c]['ok'] and p.session is None, 'kalibrasyon olmadan seans açıldı'

def S09_kamera_oynadi(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='spinhunt')
    p.shot_started(); p.shot_done(50, 40)
    p.camera_moved()
    p.shot_started(); p.shot_done(60, 40)            # bozuk kalibrasyonla ölçülen vuruş
    assert len(p.session['shots']) == 1, 'kamera oynadıktan sonraki vuruş puanlandı'
    assert t.current_session()['state'] == 'paused', 'tablet duraklamayı görmüyor'
    p.recalibrated()
    assert t.current_session()['state'] == 'running'

def S10_seans_icinde_sporcu_degisimi(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='open')
    p.shot_started(); p.shot_done(40, 40)
    t.cmd('player', id='p2')
    p.shot_started(); p.shot_done(42, 40)
    players = {s['player'] for s in p.history}
    assert players == {'p1'}, 'bir seansın vuruşları iki sporcuya bölündü'

def S11_bitir_basildiginda_analiz_suruyor(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='serve', target=60); sid = t.current_session()['id']
    p.shot_started()                                 # son servis analizde
    t.cmd('stop', sessionId=sid)
    p.shot_done(63, 50)
    assert t.summaries[-1]['shots'] == 1, 'son servis seans özetine girmedi'

def S12_guvenilmez_vurus_sayilmaz(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='spinhunt')
    for i in range(10):
        p.shot_started(); p.shot_done(80 if i == 0 else 50, 40)   # ilk vuruş 80 rps: 240 fps sınırının üstü
    s = p.session
    assert s['state'] == 'running' and len(s['shots']) == 9, 'güvenilmez ölçüm 10 vuruşluk oyunda hak yedi / puanlandı'

def S13_isabet_hedefi_gorunen_yarida(naive):
    p = ready(naive)
    cells = p.accuracy_cells()
    assert all(u < 1.37 for u, _ in cells), 'isabet hedefi kameranın görmediği yarıya düşebiliyor'

def S14_hedef_spin_sinirda(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    c = t.cmd('start', mode='serve', target=90)
    assert not t.acks[c]['ok'], f'ölçülemeyecek hedef ({90} > {MAX_RELIABLE_RPS:.0f} rps) kabul edildi'

def S15_gecmis_senkronu_yarida_kesilir(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='open')
    for r in range(120):
        p.shot_started(); p.shot_done(30 + r % 30, 40)
    t2 = Display('yeni-tablet', naive=naive); t2.connect(p)
    t2.sync()
    t2.sync()                                        # ikinci senkron: hiçbir şey çiftlenmemeli
    assert len(t2.history) == 120, f'geçmiş {len(t2.history)} kayıt'

def S16_uygulama_coker_veri_kalir(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='open')
    for r in (40, 41):
        p.shot_started(); p.shot_done(r, 40)
    assert len(p.history) == 2, 'seans bitmeden vuruşlar kalıcı değil'

def S17_surum_uyumsuz(naive):
    import protocol_model as pm
    p = ready(naive); t = Display('tablet', naive=naive)
    old = pm.PROTO
    try:
        t.connect(p)
        t.link.send(t, {'t': 'auth', 'code': '4827', 'proto': 99})
        assert t.errors and 'Sürüm' in t.errors[-1], 'farklı sürüm sessizce bağlandı'
    finally:
        pm.PROTO = old

def S18_kopma_sonrasi_canli_vurus_once_gelir(naive):
    p = ready(naive); t = Display('tablet', naive=naive); t.connect(p)
    t.cmd('start', mode='open'); t.sync()
    drop(t)
    for r in (40, 45, 50):
        p.shot_started(); p.shot_done(r, 50)
    t.connect(p)
    p.shot_started(); p.shot_done(55, 50)           # senkron istenmeden önce canlı vuruş geliyor
    t.sync()
    assert len(t.history) == 4, f'geçmişte {len(t.history)} vuruş var, 4 olmalı (kopukken atılanlar kayboldu)'

TESTS = [v for k, v in sorted(globals().items()) if k.startswith('S') and callable(v)]

def run(naive):
    res = {}
    for f in TESTS:
        try:
            f(naive); res[f.__name__] = None
        except AssertionError as e:
            res[f.__name__] = str(e) or 'başarısız'
        except Exception as e:
            res[f.__name__] = f'{type(e).__name__}: {e}'
    return res

if __name__ == '__main__':
    a, b = run(True), run(False)
    print(f'{"senaryo":42s} {"ilk tasarım":14s} kurallı model')
    for k in a:
        print(f'{k:42s} {"geçti" if a[k] is None else "HATA":14s} {"geçti" if b[k] is None else "HATA: " + b[k]}')
        if a[k] is not None:
            print(f'{"":42s}   ↳ {a[k]}')
    print(f'\nilk tasarım: {sum(v is None for v in a.values())}/{len(a)} · kurallı model: {sum(v is None for v in b.values())}/{len(b)}')
