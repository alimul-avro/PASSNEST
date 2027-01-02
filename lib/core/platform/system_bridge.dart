import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// A picture as lines of four-byte pixels: blue, green, red, unused.
typedef ScreenPicture = ({int width, int height, Uint8List pixels});

/// A window of another program.
typedef OtherWindow = ({int handle, String title});

/// One step of auto-type. See windows/runner/system_bridge.cpp.
typedef TypeStep = ({String text, int key, int modifiers, int pause});

/// The parts of Windows and Android that Flutter has no functions for.
class SystemBridge {
  SystemBridge._() {
    if (Platform.isWindows) {
      _channel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'systemLocked':
            onSystemLocked?.call();
          case 'lock':
            onLock?.call();
          case 'hidden':
            onHidden?.call();
          case 'autoType':
            final window = _window(call.arguments);
            if (window != null) {
              onAutoType?.call(window);
            }
        }
      });
    }
  }

  static final SystemBridge instance = SystemBridge._();
  static const MethodChannel _channel =
      MethodChannel('com.passnest.app/system');

  /// Windows was locked, or the PC goes to sleep.
  void Function()? onSystemLocked;

  /// Lock was chosen in the menu of the tray icon.
  void Function()? onLock;

  /// The window was closed, and PASSNEST goes on in the tray.
  void Function()? onHidden;

  /// Whether PASSNEST runs only in the tray now.
  Future<bool> isHidden() async =>
      Platform.isWindows && (await _call<bool>('isHidden') ?? false);

  /// The auto-type shortcut was pressed in another window.
  void Function(OtherWindow window)? onAutoType;

  static OtherWindow? _window(Object? raw) => raw is Map && raw['window'] is int
      ? (handle: raw['window'] as int, title: '${raw['title'] ?? ''}')
      : null;

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Hides the window from screenshots and screen sharing. Android always does.
  Future<void> setScreenProtection(bool on) async {
    if (Platform.isWindows) {
      await _call<bool>('setScreenProtection', on);
    }
  }

  /// Copies [text] so that the clipboard history of the system skips it.
  Future<bool> copySecret(String text) async =>
      await _call<bool>('copySecret', text) ?? false;

  /// Returns false when another program has the shortcut already.
  Future<bool> setHotkey(bool on) async =>
      !Platform.isWindows || (await _call<bool>('setHotkey', on) ?? false);

  Future<ScreenPicture?> captureScreen() async {
    final raw = await _call<Object?>('captureScreen');
    if (raw is! Map || raw['pixels'] is! Uint8List) {
      return null;
    }
    return (
      width: raw['width'] as int,
      height: raw['height'] as int,
      pixels: raw['pixels'] as Uint8List,
    );
  }

  /// A photo from the camera app of the phone, or null when cancelled.
  Future<Uint8List?> takePhoto() =>
      OutsideScreen.during(() => _call<Uint8List>('takePhoto'));

  /// The window that was in use before PASSNEST.
  Future<OtherWindow?> windowBelow() async =>
      _window(await _call<Object?>('windowBelow'));

  /// Brings [window] to the front and types into it.
  Future<bool> type(int window, List<TypeStep> steps) async =>
      await _call<bool>('type', <String, Object?>{
        'window': window,
        'steps': <Object?>[
          for (final step in steps)
            <String, Object?>{
              'text': step.text,
              'key': step.key,
              'modifiers': step.modifiers,
              'pause': step.pause,
            },
        ],
      }) ??
      false;
}

/// Counts screens of other apps that PASSNEST opened itself, such as the file
/// dialog or the camera. The vault doesn't lock because of them.
class OutsideScreen {
  const OutsideScreen._();

  static int _open = 0;
  static DateTime _since = DateTime(0);

  /// For three minutes at most, so that a forgotten dialog can't keep the
  /// vault open.
  static bool get isOpen =>
      _open > 0 &&
      DateTime.now().difference(_since) < const Duration(minutes: 3);

  static Future<T> during<T>(Future<T> Function() action) async {
    _open++;
    _since = DateTime.now();
    try {
      return await action();
    } finally {
      // The app comes back to the front a moment after the dialog closed.
      Future<void>.delayed(const Duration(seconds: 1), () => _open--);
    }
  }
}
