import 'dart:async';
import 'package:flutter/services.dart';

const _method = MethodChannel('spin/control');
const _events = EventChannel('spin/results');

/// Swift tarafıyla tek köprü; olayları birden çok sayfaya dağıtır.
class Bridge {
  static final Bridge I = Bridge._();
  final StreamController<Map> _ctl = StreamController<Map>.broadcast();
  bool started = false;

  Bridge._() {
    _events.receiveBroadcastStream().listen((e) {
      _ctl.add(Map<dynamic, dynamic>.from(e as Map));
    });
  }

  /// Olay akışına erken abone olmak için çağrılır.
  void init() {}

  Stream<Map> get stream => _ctl.stream;

  Future<dynamic> call(String name, [dynamic args]) => _method.invokeMethod(name, args);

  Future<void> start() async {
    if (started) return;
    await _method.invokeMethod('start');
    started = true;
  }

  Future<void> speak(String text) async {
    try {
      await _method.invokeMethod('speak', text);
    } catch (_) {}
  }
}
