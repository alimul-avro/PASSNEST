import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/theme/app_colors.dart';

/// A browser on this PC that can use the extension.
class InstalledBrowser {
  const InstalledBrowser(this.name, this.path, this.page);

  final String name;
  final String path;

  /// Its page for extensions.
  final String page;

  bool get isFirefox => name == 'Firefox';

  static const List<(String, String, String)> _known =
      <(String, String, String)>[
    ('Edge', r'Microsoft\Edge\Application\msedge.exe', 'edge://extensions'),
    ('Chrome', r'Google\Chrome\Application\chrome.exe', 'chrome://extensions'),
    (
      'Brave',
      r'BraveSoftware\Brave-Browser\Application\brave.exe',
      'brave://extensions'
    ),
    (
      'Firefox',
      r'Mozilla Firefox\firefox.exe',
      'about:debugging#/runtime/this-firefox'
    ),
  ];

  static List<InstalledBrowser> find() => <InstalledBrowser>[
        for (final (name, file, page) in _known)
          for (final path in <String>{
            for (final folder in <String>[
              'ProgramFiles',
              'ProgramFiles(x86)',
              'LOCALAPPDATA'
            ])
              if (Platform.environment[folder] != null)
                '${Platform.environment[folder]}\\$file'
          }.where((path) => File(path).existsSync()).take(1))
            InstalledBrowser(name, path, page),
      ];
}

/// Where the extension is, next to the program.
Directory get extensionFolder => Directory(
    '${File(Platform.resolvedExecutable).parent.path}\\browser_extension');

/// Prepares everything for [browser], opens it, and leads through the steps
/// that browsers let only the person do.
Future<void> installExtension(
    BuildContext context, InstalledBrowser browser) async {
  final bridge = AppScope.of(context).autofill.windows;
  final result = await bridge.registerNativeMessagingHosts();
  if (!context.mounted) {
    return;
  }
  if (!result.ok) {
    showPnToast(context,
        result.error ?? 'PASSNEST could not connect itself to ${browser.name}.',
        kind: PnToastKind.error);
    return;
  }
  await Clipboard.setData(ClipboardData(text: browser.page));
  try {
    await Process.start(browser.path, <String>[browser.page],
        mode: ProcessStartMode.detached);
  } on ProcessException {
    // The steps work without it.
  }
  if (context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (_) => _InstallDialog(browser: browser),
    );
  }
}

class _InstallDialog extends StatefulWidget {
  const _InstallDialog({required this.browser});

  final InstalledBrowser browser;

  @override
  State<_InstallDialog> createState() => _InstallDialogState();
}

class _InstallDialogState extends State<_InstallDialog> {
  final DateTime _since = DateTime.now();

  Widget _step(int number, String text, {String? copy}) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 24,
              child: Text('$number',
                  style: Theme.of(context).textTheme.titleSmall),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(text),
                  if (copy != null)
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: SelectableText(copy,
                              style: Theme.of(context).textTheme.bodySmall),
                        ),
                        PnIconButton(
                          icon: Icons.copy_rounded,
                          tooltip: 'Copy',
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: copy));
                            if (mounted) {
                              showPnToast(context, 'Copied');
                            }
                          },
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final browser = widget.browser;
    final bridge = AppScope.of(context).autofill.windows;
    final folder = extensionFolder.path;
    return AlertDialog(
      title: Text('Add PASSNEST to ${browser.name}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('PASSNEST prepared everything and opened ${browser.name}. '
                  'Until the extension is in its store, ${browser.name} asks '
                  'you to do the rest by hand.'),
              const SizedBox(height: AppSpacing.lg),
              _step(
                  1,
                  'Open this page in ${browser.name}. The address is copied, '
                  'so paste it into the address bar if the page is not open.',
                  copy: browser.page),
              if (browser.isFirefox) ...<Widget>[
                _step(
                    2,
                    'Choose "Load Temporary Add-on", and pick the file '
                    'passnest-extension-firefox.zip from the release page of '
                    'PASSNEST.'),
                _step(
                    3,
                    'Firefox forgets such an add-on when it closes, until '
                    'PASSNEST is in the store of Firefox.'),
              ] else ...<Widget>[
                _step(2, 'Turn on "Developer mode" on that page.'),
                _step(3, 'Choose "Load unpacked", and pick this folder:',
                    copy: folder),
                _step(4, 'Pin PASSNEST to the toolbar with the puzzle icon.'),
              ],
              ValueListenableBuilder<DateTime?>(
                valueListenable: bridge.lastContact,
                builder: (context, at, _) {
                  final connected = at != null && at.isAfter(_since);
                  return Row(
                    children: <Widget>[
                      Icon(
                        connected
                            ? Icons.check_circle_outline_rounded
                            : Icons.hourglass_empty_rounded,
                        color: connected
                            ? context.colors.success
                            : context.colors.textMuted,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(connected
                            ? 'Connected. The extension works.'
                            : 'Click the PASSNEST icon in ${browser.name} '
                                'when you are done. This line then says that '
                                'it is connected.'),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
