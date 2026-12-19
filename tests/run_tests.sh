#!/usr/bin/env bash
# Çekirdek (C++) ve mantık modelleri testleri. Gerekenler: g++, python3, numpy.
set -euo pipefail
cd "$(dirname "$0")"
g++ -O2 -std=c++17 -shared -fPIC -o libspincore.so ../packages/spin_native/ios/Classes/spincore.cpp
echo "== Bağlantı ve kullanım senaryoları";   python3 test_protocol.py | tail -3
echo "== Performans hesapları";               python3 test_performance.py | tail -1
echo "== Masa kalibrasyonu (köşe + çizgi)";   python3 test_tablesolve.py | tail -1
echo "== Top kalibrasyonu ve sağlam tespit";  python3 test_ballcal.py | tail -1
