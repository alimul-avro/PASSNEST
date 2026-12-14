import 'dart:io';

import 'package:flutter/foundation.dart';

import 'csv_format_detector.dart';

/// Descriptor for a supported desktop/mobile browser and its official password
/// export workflow.
@immutable
class SupportedBrowserInfo {
  const SupportedBrowserInfo({
    required this.format,
    required this.name,
    required this.installed,
    required this.installHint,
    required this.exportSteps,
    required this.expectedFileNames,
    this.detectedExportFiles = const <String>[],
  });

  final ImportSourceFormat format;
  final String name;
  final bool installed;
  final String installHint;
  final List<String> exportSteps;
  final List<String> expectedFileNames;

  /// Optional CSV files found by filename pattern in the user's Downloads
  /// directory. PASSNEST never reads these files until the user explicitly
  /// selects one.
  final List<String> detectedExportFiles;
}

/// Detects installed supported browsers by checking standard installation paths
/// ONLY. Never touches, reads, copies, or decrypts browser profile databases
/// or OS credential stores.
class BrowserDetector {
  const BrowserDetector._();

  static Future<List<SupportedBrowserInfo>> detectInstalledBrowsers() async {
    final downloadsExports = _findDownloadExportCandidates();

    return <SupportedBrowserInfo>[
      _buildBrowser(
        format: ImportSourceFormat.chrome,
        name: 'Google Chrome',
        windowsPaths: _chromePaths(),
        installHint: Platform.isAndroid
            ? 'Export from Chrome on desktop or Android Chrome Password Manager'
            : 'chrome.exe',
        exportSteps: const <String>[
          'Open Google Chrome and go to Settings → Google Password Manager (or navigate to chrome://password-manager/settings).',
          'Under "Export passwords", click Download file.',
          'Authenticate with your Windows Hello / system password when prompted.',
          'Save the CSV file locally, then select it below in PASSNEST.',
          'Delete the plaintext CSV file immediately after verifying your imported entries.',
        ],
        expectedFileNames: const <String>[
          'chrome passwords.csv',
          'google chrome passwords.csv',
          'passwords.csv',
        ],
        downloadCandidates: downloadsExports,
      ),
      _buildBrowser(
        format: ImportSourceFormat.edge,
        name: 'Microsoft Edge',
        windowsPaths: _edgePaths(),
        installHint: Platform.isAndroid
            ? 'Export from Microsoft Edge settings on desktop'
            : 'msedge.exe',
        exportSteps: const <String>[
          'Open Microsoft Edge and navigate to edge://wallet/passwords (or Settings → Profiles → Passwords).',
          'Open the More actions (⋯) menu next to Saved passwords and choose Export passwords.',
          'Confirm with your Windows credentials and save the CSV file.',
          'Select the exported CSV file in PASSNEST to preview and import.',
          'Delete the unencrypted CSV file after import completes.',
        ],
        expectedFileNames: const <String>[
          'microsoft edge passwords.csv',
          'edge passwords.csv',
        ],
        downloadCandidates: downloadsExports,
      ),
      _buildBrowser(
        format: ImportSourceFormat.firefox,
        name: 'Mozilla Firefox',
        windowsPaths: _firefoxPaths(),
        installHint: Platform.isAndroid
            ? 'Export from Mozilla Firefox desktop (about:logins)'
            : 'firefox.exe',
        exportSteps: const <String>[
          'Open Mozilla Firefox and navigate to about:logins (or Menu → Passwords).',
          'Click the three-dot menu (⋯) in the upper right and select Export Logins…',
          'Confirm the warning and authenticate with your OS password.',
          'Save logins.csv, then select it in PASSNEST.',
          'Permanently delete logins.csv once your entries are verified in PASSNEST.',
        ],
        expectedFileNames: const <String>[
          'logins.csv',
          'firefox logins.csv',
          'firefox passwords.csv',
        ],
        downloadCandidates: downloadsExports,
      ),
      _buildBrowser(
        format: ImportSourceFormat.brave,
        name: 'Brave Browser',
        windowsPaths: _bravePaths(),
        installHint: Platform.isAndroid
            ? 'Export from Brave Password Manager settings'
            : 'brave.exe',
        exportSteps: const <String>[
          'Open Brave Browser and navigate to brave://password-manager/settings.',
          'Click Download file next to "Export passwords".',
          'Authenticate with your system password and save the CSV file.',
          'Select the exported CSV file in PASSNEST to preview and import.',
          'Delete the plaintext CSV file after import completes.',
        ],
        expectedFileNames: const <String>[
          'brave passwords.csv',
          'brave browser passwords.csv',
        ],
        downloadCandidates: downloadsExports,
      ),
      _buildBrowser(
        format: ImportSourceFormat.opera,
        name: 'Opera',
        windowsPaths: _operaPaths(),
        installHint: Platform.isAndroid
            ? 'Export from Opera desktop Password Manager'
            : 'opera.exe',
        exportSteps: const <String>[
          'Open Opera and navigate to opera://password-manager/settings (or Settings → Autofill and passwords).',
          'Click Download file under "Export passwords".',
          'Confirm with your system password and save the CSV file.',
          'Select the exported CSV file in PASSNEST.',
          'Delete the plaintext CSV file after verifying your entries.',
        ],
        expectedFileNames: const <String>[
          'opera passwords.csv',
        ],
        downloadCandidates: downloadsExports,
      ),
    ];
  }

  static SupportedBrowserInfo _buildBrowser({
    required ImportSourceFormat format,
    required String name,
    required List<String> windowsPaths,
    required String installHint,
    required List<String> exportSteps,
    required List<String> expectedFileNames,
    required List<File> downloadCandidates,
  }) {
    var installed = false;
    var foundPath = installHint;
    if (Platform.isWindows) {
      for (final path in windowsPaths) {
        if (path.isNotEmpty && File(path).existsSync()) {
          installed = true;
          foundPath = path;
          break;
        }
      }
    }

    final matchingExports = <String>[];
    for (final file in downloadCandidates) {
      final base = _basename(file.path).toLowerCase();
      if (expectedFileNames.any((pattern) =>
          base == pattern || base.contains(pattern.replaceAll('.csv', '')))) {
        matchingExports.add(file.path);
      }
    }

    return SupportedBrowserInfo(
      format: format,
      name: name,
      installed: installed,
      installHint: foundPath,
      exportSteps: exportSteps,
      expectedFileNames: expectedFileNames,
      detectedExportFiles: matchingExports,
    );
  }

  static List<File> _findDownloadExportCandidates() {
    if (!Platform.isWindows) {
      return const <File>[];
    }
    final userProfile = Platform.environment['USERPROFILE'];
    if (userProfile == null || userProfile.isEmpty) {
      return const <File>[];
    }
    final downloads = Directory('$userProfile\\Downloads');
    if (!downloads.existsSync()) {
      return const <File>[];
    }
    final candidates = <File>[];
    try {
      for (final entity in downloads.listSync(followLinks: false)) {
        if (entity is! File) {
          continue;
        }
        final base = _basename(entity.path).toLowerCase();
        if (!base.endsWith('.csv')) {
          continue;
        }
        if (base.contains('password') ||
            base.contains('login') ||
            base.contains('bitwarden') ||
            base.contains('lastpass') ||
            base.contains('keepass')) {
          candidates.add(entity);
        }
      }
    } catch (_) {
      // Directory unreadable — ignore silently and rely on manual file picker.
    }
    return candidates;
  }

  static String _basename(String path) {
    final idx = path.lastIndexOf(RegExp(r'[/\\]'));
    return idx < 0 ? path : path.substring(idx + 1);
  }

  static List<String> _chromePaths() {
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    return <String>[
      r'C:\Program Files\Google\Chrome\Application\chrome.exe',
      r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
      if (localAppData.isNotEmpty)
        '$localAppData\\Google\\Chrome\\Application\\chrome.exe',
    ];
  }

  static List<String> _edgePaths() {
    return const <String>[
      r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
      r'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
    ];
  }

  static List<String> _firefoxPaths() {
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    return <String>[
      r'C:\Program Files\Mozilla Firefox\firefox.exe',
      r'C:\Program Files (x86)\Mozilla Firefox\firefox.exe',
      if (localAppData.isNotEmpty)
        '$localAppData\\Mozilla Firefox\\firefox.exe',
    ];
  }

  static List<String> _bravePaths() {
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    return <String>[
      r'C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe',
      r'C:\Program Files (x86)\BraveSoftware\Brave-Browser\Application\brave.exe',
      if (localAppData.isNotEmpty)
        '$localAppData\\BraveSoftware\\Brave-Browser\\Application\\brave.exe',
    ];
  }

  static List<String> _operaPaths() {
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    return <String>[
      if (localAppData.isNotEmpty) '$localAppData\\Programs\\Opera\\opera.exe',
      if (localAppData.isNotEmpty)
        '$localAppData\\Programs\\Opera GX\\opera.exe',
      r'C:\Program Files\Opera\opera.exe',
    ];
  }
}
