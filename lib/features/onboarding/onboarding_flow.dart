import 'package:flutter/material.dart';

import 'welcome_screen.dart';

/// First-run entry point. The welcome screen pushes the setup and restore
/// flows, so this widget only establishes the flow root.
class OnboardingFlow extends StatelessWidget {
  const OnboardingFlow({super.key});

  @override
  Widget build(BuildContext context) {
    return const WelcomeScreen();
  }
}
