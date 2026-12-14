import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/clipboard_service.dart';
import 'package:passnest/design/theme/theme_controller.dart';

import '../helpers/test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestHarness harness;
  late SettingsController settings;
  late ClipboardService clipboard;
  String? systemClipboard;

  setUp(() async {
    systemClipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.setData':
          final arguments = call.arguments as Map<Object?, Object?>;
          systemClipboard = arguments['text'] as String?;
          return null;
        case 'Clipboard.getData':
          if (systemClipboard == null) {
            return null;
          }
          return <String, Object?>{'text': systemClipboard};
        case 'Clipboard.hasStrings':
          return <String, Object?>{
            'value': (systemClipboard ?? '').isNotEmpty,
          };
        default:
          return null;
      }
    });

    harness = await TestHarness.create();
    settings = SettingsController(harness.preferences);
    clipboard = ClipboardService(settings: settings);
  });

  tearDown(() async {
    clipboard.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await harness.dispose();
  });

  test('copies a value to the system clipboard', () async {
    await clipboard.copy(value: 'copied-value', sensitive: true);
    expect(systemClipboard, 'copied-value');
    expect(clipboard.hasPendingClear, isTrue);
  });

  test('a non-sensitive copy schedules no clear', () async {
    await clipboard.copy(value: 'https://example.com', sensitive: false);
    expect(systemClipboard, 'https://example.com');
    expect(clipboard.hasPendingClear, isFalse);
  });

  test('clears the clipboard when it still holds our value', () async {
    await clipboard.copy(value: 'secret-to-clear', sensitive: true);
    expect(await clipboard.clearIfPending(), isTrue);
    expect(systemClipboard, '');
    expect(clipboard.hasPendingClear, isFalse);
  });

  test('does not destroy unrelated clipboard content', () async {
    await clipboard.copy(value: 'our-secret', sensitive: true);
    systemClipboard = 'content the user copied elsewhere';
    expect(await clipboard.clearIfPending(), isFalse);
    expect(systemClipboard, 'content the user copied elsewhere');
  });

  test('clearing with nothing pending is a no-op', () async {
    expect(await clipboard.clearIfPending(), isFalse);
    await clipboard.clearNow();
    expect(clipboard.hasPendingClear, isFalse);
  });

  test('a zero timeout keeps the clipboard value', () async {
    await settings.setClipboardClearSeconds(0);
    await clipboard.copy(value: 'kept-value', sensitive: true);
    expect(clipboard.hasPendingClear, isFalse);
    expect(systemClipboard, 'kept-value');
  });

  test('copies individual code lines independently', () async {
    await clipboard.copy(value: 'AAAA-BBBB', sensitive: true);
    expect(systemClipboard, 'AAAA-BBBB');
    await clipboard.copy(value: 'CCCC-DDDD', sensitive: true);
    expect(systemClipboard, 'CCCC-DDDD');
  });
}
