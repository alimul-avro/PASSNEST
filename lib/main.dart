import 'package:flutter/material.dart';

import 'app.dart';
import 'application/app_services.dart';
import 'core/errors/app_exception.dart';
import 'core/platform/background.dart';
import 'design/theme/app_colors.dart';
import 'design/theme/app_theme.dart';
import 'design/brand/passnest_logo.dart';

/// Entry point. Boots the service graph, then hands control to the vault gate.
///
/// There are no analytics, telemetry or remote configuration anywhere in the
/// application. Updates and local sync start only after the person allows them.
///
/// Android starts it with `--background` after a restart of the phone, when
/// only local sync is needed. Then the screens wait for a window.
Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final window =
      arguments.contains('--background') ? firstWindow() : Future<void>.value();
  try {
    final services = await AppServices.bootstrap();
    await window;
    runApp(PassNestApp(services: services));
  } catch (error) {
    runApp(BootFailureApp(message: safeErrorMessage(error)));
  }
}

/// Minimal fallback shown if local storage cannot be opened. It never exposes
/// internal error details or any secret material.
class BootFailureApp extends StatelessWidget {
  const BootFailureApp({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: Builder(
        builder: (context) {
          final colors = AppColors.of(context);
          return Scaffold(
            backgroundColor: colors.background,
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const PassNestLogo(markSize: 34),
                      const SizedBox(height: 28),
                      Text(
                        'PASSNEST could not start',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        message,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: colors.textSecondary),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Your vault was not modified. Check that the disk has free space and that this user account can write to its application data folder, then restart the app.',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
