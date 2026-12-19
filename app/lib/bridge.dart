import 'dart:async';
import 'package:flutter/services.dart';

const _method = MethodChannel('spin/control');
const _events = EventChannel('spin/results');

/// Swift tarafıyla tek köprü; olayları (type alanına göre) dinleyenlere dağıtır.
class Bridge {
  static final Bridge I = Bridge._();
  final StreamController<Map> _ctl = StreamController<Map>.broadcast();
  StreamSubscription? _sub;

  Bridge._();

  /// Uygulama açılırken bir kez çağrılır (olay akışına en baştan abone olunur).
  void init() {
    _sub ??= _events.receiveBroadcastStream().listen((e) {
      if (e is Map) _ctl.add(Map<dynamic, dynamic>.from(e));
    }, onError: (Object e) => _ctl.add({'type': 'notice', 'code': 'bridge', 'message': 'Köprü hatası: $e'}));
  }

  Stream<Map> get stream => _ctl.stream;
  Stream<Map> on(String type) => _ctl.stream.where((m) => m['type'] == type);

  Future<T?> call<T>(String name, [dynamic args]) => _method.invokeMethod<T>(name, args);

  Future<void> speak(String text) async {
    try {
      await _method.invokeMethod('speak', text);
    } catch (_) {}
  }

  Future<void> keepAwake(bool on) async {
    try {
      await _method.invokeMethod('keepAwake', on);
    } catch (_) {}
  }

  Future<String> deviceName() async {
    try {
      return (await _method.invokeMethod<String>('deviceName')) ?? 'iPhone';
    } catch (_) {
      return 'iPhone';
    }
  }
}
