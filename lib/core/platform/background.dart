import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keeps PASSNEST running without a window, for local sync: in the tray on
/// Windows, and with a quiet notification on Android.
class Background {
  Background._() {
    if (Platform.isAndroid) {
      _phone.setMethodCallHandler((call) async {
        if (call.method == 'network') {
          onNetwork?.call();
        }
      });
    }
  }

  static final Background instance = Background._();
  static const MethodChannel _phone = MethodChannel('com.passnest.app/keep');
  static const MethodChannel _windows =
      MethodChannel('com.passnest.app/system');

  /// The phone joined a network.
  void Function()? onNetwork;

  String? _kept;
  String? _asked;

  static Future<bool> _call(MethodChannel channel, String method,
      [Object? arguments]) async {
    try {
      return await channel.invokeMethod<bool>(method, arguments) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Keeps running and shows [text], or stops doing so when it is null.
  Future<void> keep(String? text) async {
    if (text == _kept) {
      return;
    }
    _kept = text;
    if (Platform.isAndroid) {
      await _call(_phone, 'keep', text);
    } else if (Platform.isWindows) {
      await _call(_windows, 'setTray', text ?? '');
    }
  }

  /// Tells the owner of the phone that a PC waits for it.
  Future<void> ask(String? text) async {
    if (text != _asked && Platform.isAndroid) {
      _asked = text;
      await _call(_phone, 'ask', text);
    }
  }

  /// Whether Android lets the app work while the phone sleeps.
  Future<bool> unrestricted() async =>
      !Platform.isAndroid || await _call(_phone, 'unrestricted');
  Future<void> allowBackground() => _call(_phone, 'allowBackground');

  Future<bool> startsWithWindows() => _call(_windows, 'startsWithWindows');
  Future<bool> setStartWithWindows(bool on) =>
      _call(_windows, 'setStartWithWindows', on);
}

/// Completes when the app gets a window, after a start without one.
Future<void> firstWindow() {
  final observer = _WindowObserver();
  WidgetsBinding.instance.addObserver(observer);
  return observer.shown.future
      .whenComplete(() => WidgetsBinding.instance.removeObserver(observer));
}

class _WindowObserver with WidgetsBindingObserver {
  final Completer<void> shown = Completer<void>();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.detached && !shown.isCompleted) {
      shown.complete();
    }
  }
}
