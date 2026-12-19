#!/usr/bin/env bash
# Flutter proje iskeletini oluşturur, uygulama kodunu kopyalar, platform izinlerini ekler ve kodu denetler.
# Kullanım: bash ci/prepare.sh ios|android|windows
set -euo pipefail
PLAT="${1:?platform gerekli: ios | android | windows}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
rm -rf build_app
flutter --version
flutter create --platforms="$PLAT" --org com.spinapp --project-name spin_app build_app
cp app/pubspec.yaml build_app/pubspec.yaml
rm -rf build_app/lib build_app/test
cp -R app/lib build_app/lib
cp -R packages build_app/packages
cd build_app

case "$PLAT" in
  ios)
    PL=ios/Runner/Info.plist
    PB=/usr/libexec/PlistBuddy
    add() { $PB -c "Delete :$1" "$PL" >/dev/null 2>&1 || true; $PB -c "Add :$1 $2 $3" "$PL"; }
    add CFBundleDisplayName string "Spin Ölçer"
    add NSCameraUsageDescription string "Topun hızını ve spinini ölçmek için kamera gerekli."
    add NSLocalNetworkUsageDescription string "Sonuçları tablet ve laptopla paylaşmak için yerel ağ gerekli."
    add NSBluetoothAlwaysUsageDescription string "Ağ yokken yakındaki iPad ya da iPhone ile bağlanmak için."
    $PB -c "Delete :NSBonjourServices" "$PL" >/dev/null 2>&1 || true
    $PB -c "Add :NSBonjourServices array" "$PL"
    $PB -c "Add :NSBonjourServices:0 string _spin-olcer._tcp" "$PL"
    $PB -c "Add :NSBonjourServices:1 string _spin-olcer._udp" "$PL"
    add UIFileSharingEnabled bool true
    add LSSupportsOpeningDocumentsInPlace bool true
    add UIRequiresFullScreen bool true
    $PB -c "Delete :NSAppTransportSecurity" "$PL" >/dev/null 2>&1 || true
    $PB -c "Add :NSAppTransportSecurity dict" "$PL"
    $PB -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$PL"
    ;;
  android)
    python3 - <<'PY'
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p, encoding='utf-8').read()
if 'android.permission.INTERNET' not in s:
    s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>\n    <application', 1)
if 'usesCleartextTraffic' not in s:   # telefonla yerel ağda ws:// (şifresiz) bağlantı
    s = s.replace('<application', '<application android:usesCleartextTraffic="true"', 1)
if 'TTS_SERVICE' not in s:            # sesli okuma (flutter_tts, Android 11+)
    s = s.replace('</manifest>', '    <queries>\n        <intent>\n            <action android:name="android.intent.action.TTS_SERVICE"/>\n        </intent>\n    </queries>\n</manifest>', 1)
s = s.replace('android:label="spin_app"', 'android:label="Spin Ölçer"')
open(p, 'w', encoding='utf-8').write(s)
print('AndroidManifest güncellendi')
PY
    ;;
  windows)
    ;;
  *)
    echo "bilinmeyen platform: $PLAT"; exit 2 ;;
esac

flutter pub get
# Derlemeden önce denetim: hata varsa burada, dosya ve satır numarasıyla durur (uyarılar durdurmaz).
flutter analyze --no-fatal-infos --no-fatal-warnings lib
