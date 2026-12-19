import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'hub.dart';
import 'protocol.dart';
import 'store.dart';

/// Ölçüm telefonunda HTTP + WebSocket sunucusu:
///  /        laptop/tablet tarayıcı ekranı (kurulum gerekmez)
///  /ws      WebSocket: ekran uygulamaları (Android, Windows, iOS) ve tarayıcı aynı protokolle bağlanır
///  /info    keşif: ekran uygulaması yerel ağı tararken telefonu bununla tanır (kod gerektirmez, veri vermez)
///  /export.csv?code=XXXX   vuruş geçmişi (kodla)
class WebServer {
  static final WebServer I = WebServer._();
  WebServer._();
  HttpServer? _server;
  int port = httpPort;
  int _n = 0;
  final List<String> addresses = [];

  Future<void> start() async {
    if (_server != null) return;
    for (final p in [httpPort, httpPort + 1, httpPort + 2]) {
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, p, shared: true);
        port = p;
        break;
      } catch (e) {
        debugPrint('port $p: $e');
      }
    }
    final s = _server;
    if (s == null) return;
    s.listen(_handle, onError: (Object e) => debugPrint('http: $e'));
    await refreshAddresses();
  }

  /// iOS arka plandan dönünce dinleyen soketi kapatmış olabilir: sunucuyu yeniden kur.
  Future<void> restart() async {
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
    await start();
  }

  Future<void> refreshAddresses() async {
    addresses.clear();
    try {
      for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in ni.addresses) {
          if (a.isLoopback || a.address.startsWith('169.254')) continue;
          // en0: Wi-Fi, bridge100: kişisel erişim noktası (hotspot)
          final kind = ni.name.startsWith('bridge') ? 'hotspot' : (ni.name.startsWith('en') ? 'Wi-Fi' : ni.name);
          addresses.add('${a.address}:$port ($kind)');
        }
      }
    } catch (e) {
      debugPrint('adres: $e');
    }
  }

  Future<void> _handle(HttpRequest r) async {
    try {
      final path = r.uri.path;
      if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(r)) {
        final ws = await WebSocketTransformer.upgrade(r);
        ws.pingInterval = const Duration(seconds: 5); // kopan bağlantı en geç ~10 sn'de fark edilir
        final id = 'ws:${++_n}';
        Hub.I.attach(id, 'ws', (t) {
          try {
            ws.add(t);
          } catch (_) {}
        });
        ws.listen((d) => Hub.I.receive(id, d is String ? d : utf8.decode(d as List<int>)),
            onDone: () => Hub.I.detach(id), onError: (Object _) => Hub.I.detach(id), cancelOnError: true);
        return;
      }
      r.response.headers.set('Cache-Control', 'no-store');
      if (path == '/info') {
        r.response.headers.contentType = ContentType.json;
        r.response.write(enc({'app': appTag, 'proto': protoVersion, 'name': Hub.I.phoneName, 'port': port}));
      } else if (path == '/export.csv') {
        if (r.uri.queryParameters['code'] != Settings.code) {
          r.response.statusCode = HttpStatus.forbidden;
          r.response.write('Kod yanlış');
        } else {
          r.response.headers.set('Content-Type', 'text/csv; charset=utf-8');
          r.response.headers.set('Content-Disposition', 'attachment; filename="spin_gecmis.csv"');
          r.response.add(utf8.encode('\uFEFF${Store.I.exportCsv()}')); // BOM: Excel Türkçe karakterleri doğru açsın
        }
      } else if (path == '/' || path == '/index.html') {
        r.response.headers.contentType = ContentType.html;
        r.response.write(webPage);
      } else {
        r.response.statusCode = HttpStatus.notFound;
      }
      await r.response.close();
    } catch (e) {
      debugPrint('http istek: $e');
      try {
        await r.response.close();
      } catch (_) {}
    }
  }
}

/// Tarayıcı ekranı: büyük rakamlar, sonuç şeridi, son vuruşlar, CSV, sesli okuma (varsayılan kapalı).
/// Yalnız gösterir; seans tablet ya da telefondan yönetilir.
const String webPage = r'''<!doctype html><html lang="tr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Spin Ölçer</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#0A0E13;color:#F2F5F8;font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
.wrap{padding:20px 28px;display:flex;flex-direction:column;gap:16px;min-height:100vh}
.top{display:flex;align-items:center;gap:14px;flex-wrap:wrap}.ttl{font-size:28px;font-weight:600}.mu{color:#93A1B5}
.btn{background:#121821;color:#F2F5F8;border:0;border-radius:12px;padding:10px 16px;font-size:14px;cursor:pointer;text-decoration:none}
.btn.p{background:#D4FF3A;color:#0A0E13;font-weight:600}.grid{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:16px}
.tile{background:#121821;border-radius:24px;padding:20px 24px}.v{font-size:min(9vw,120px);font-weight:700;line-height:.9}
.u{font-size:18px;color:#93A1B5}.ban{border-radius:18px;padding:14px 22px;font-size:30px;font-weight:700;display:none}
.tick{display:flex;gap:10px;overflow:hidden}.t{flex:1;min-width:110px;background:#121821;border-radius:14px;padding:10px 14px}
.warn{background:#1F1710;border:1px solid #FF8A3D;color:#FF8A3D;border-radius:14px;padding:10px 16px;display:none}
#login{display:flex;gap:10px;align-items:center}input{font-size:22px;width:120px;padding:8px;border-radius:10px;border:1px solid #263041;background:#1A2230;color:#F2F5F8;text-align:center}
@media(max-width:800px){.grid{grid-template-columns:repeat(2,minmax(0,1fr))}}
</style></head><body><div class="wrap">
<div class="top"><span class="ttl" id="mode">Spin Ölçer</span><span class="mu" id="sub">bağlanıyor…</span>
<span style="margin-left:auto;display:flex;gap:8px;flex-wrap:wrap"><a class="btn" id="csv" href="#">CSV indir</a>
<button class="btn" id="voice">Sesli: kapalı</button><button class="btn p" id="fs">Tam ekran</button></span></div>
<div id="login"><span>Ölçüm telefonundaki kod:</span><input id="code" maxlength="4" inputmode="numeric"><button class="btn p" id="go">Bağlan</button><span class="mu" id="err"></span></div>
<div class="warn" id="warn"></div>
<div class="grid">
<div class="tile"><div class="mu">Spin</div><div class="v" id="spin" style="color:#D4FF3A">—</div><div class="u" id="spinU">rps</div></div>
<div class="tile"><div class="mu">Hız</div><div class="v" id="spd">—</div><div class="u">km/s</div></div>
<div class="tile"><div class="mu">Spin etkisi</div><div class="v" id="eff">—</div><div class="u" id="effU">&nbsp;</div></div>
<div class="tile"><div class="mu">Güç</div><div class="v" id="pow">—</div><div class="u">puan</div></div></div>
<div class="ban" id="ban"></div><div class="tick" id="tick"></div></div>
<script>
let ws,code=localStorage.getItem('spinCode')||'',voice=false,shots=[],retry=0;
const $=id=>document.getElementById(id);
$('code').value=code;
function typeOf(s){const a=Math.abs(s.tp),b=Math.abs(s.sd),g=Math.abs(s.gy);if(a>=b&&a>=g)return s.tp>=0?'üst spin':'alt spin';return b>=g?'yan spin':'gyro'}
function show(s){const rps=s.tt/60,eff=s.sp>0?rps/(s.sp*2.21):0;$('spin').textContent=Math.round(rps);
$('spinU').textContent='rps · '+typeOf(s)+(s.ok?'':' · güvenilmez');$('spd').textContent=Math.round(s.sp);
$('eff').textContent=eff.toFixed(2);$('effU').textContent=eff>1.4?'spinli':(eff<0.4?'hızlı':'nötr');$('pow').textContent=Math.round(s.sp+rps/2.21);
const b=$('ban');if(s.fb){b.style.display='block';b.textContent=s.fb;b.style.background=s.hit===false?'#FF8A3D':(s.c?'#D4FF3A':'#263041');b.style.color=s.c||s.hit===false?'#0A0E13':'#F2F5F8'}
shots.unshift(s);shots=shots.slice(0,8);$('tick').innerHTML='';for(const x of shots){const d=document.createElement('div');d.className='t';
const r=Math.round(x.tt/60);d.innerHTML='<div class="mu" style="font-size:12px"></div><div style="font-size:30px;font-weight:700"></div><div class="mu" style="font-size:12px"></div>';
d.children[1].textContent=r+' rps';d.children[1].style.color=x.c?'#D4FF3A':'#F2F5F8';d.children[2].textContent=Math.round(x.sp)+' km/s';$('tick').appendChild(d)}
if(voice&&window.speechSynthesis){const u=new SpeechSynthesisUtterance('Hız '+Math.round(s.sp)+', spin '+Math.round(rps));u.lang='tr-TR';speechSynthesis.cancel();speechSynthesis.speak(u)}}
function state(m){const s=m.session;$('mode').textContent=s?s.title:'Seans yok';
$('sub').textContent=(m.phone||'')+(s?' · '+s.counted+(s.total?'/'+s.total:'')+' vuruş · puan '+s.points:' · tablet ya da telefondan mod seç');
const w=$('warn');if(!m.calib.valid){w.style.display='block';w.textContent='Telefon kalibrasyon bekliyor: ölçüm duraklatıldı.'}else w.style.display='none'}
function connect(){if(!code)return;ws=new WebSocket('ws://'+location.host+'/ws');
ws.onopen=()=>{retry=0};ws.onmessage=e=>{const m=JSON.parse(e.data);
if(m.t==='hello')ws.send(JSON.stringify({t:'auth',code:code,proto:1,name:'Tarayıcı'}));
else if(m.t==='auth_ok'){$('login').style.display='none';localStorage.setItem('spinCode',code);$('csv').href='/export.csv?code='+code}
else if(m.t==='auth_fail'){$('err').textContent=m.reason;$('login').style.display='flex';ws.onclose=null;ws.close()}
else if(m.t==='state')state(m);else if(m.t==='shot')show(m.shot);
else if(m.t==='session_end'){const b=$('ban');b.style.display='block';b.style.background='#3D7BFF';b.style.color='#F2F5F8';b.textContent=m.summary.mt+' bitti · puan '+m.summary.pt}
else if(m.t==='notice'){const w=$('warn');w.style.display='block';w.textContent=m.message;setTimeout(()=>{w.style.display='none'},8000)}};
ws.onclose=()=>{$('sub').textContent='bağlantı koptu, yeniden deneniyor…';setTimeout(connect,Math.min(10000,1000*(++retry)))}}
$('go').onclick=()=>{code=$('code').value.trim();$('err').textContent='';connect()};
$('voice').onclick=()=>{voice=!voice;$('voice').textContent='Sesli: '+(voice?'açık':'kapalı')};
$('fs').onclick=()=>{const d=document.documentElement;if(d.requestFullscreen)d.requestFullscreen()};
if(code)connect();
</script></body></html>''';
