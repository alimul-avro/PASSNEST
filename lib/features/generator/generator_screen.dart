import 'dart:async';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';
import '../../domain/generator/passphrase_generator.dart';
import '../../domain/generator/password_generator.dart';
import '../../domain/generator/password_strength.dart';

/// Password and passphrase generator.
///
/// Everything is generated locally with the platform CSPRNG. No value is ever
/// stored, transmitted, or written to a log.
class GeneratorScreen extends StatelessWidget {
  const GeneratorScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (!embedded) ...<Widget>[
          Text('Password generator',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Strong values, generated on this device and never sent anywhere.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
        const _GeneratorPanel(persistDefaults: true),
      ],
    );

    if (embedded) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: content,
      );
    }

    return SingleChildScrollView(
      padding: PageInsets.all(context),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: content,
        ),
      ),
    );
  }
}

/// Opens the generator as a dialog and returns the chosen value, or null.
Future<String?> showGeneratorDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      final colors = AppColors.of(dialogContext);
      return Dialog(
        backgroundColor: colors.surface,
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.allLg,
          side: BorderSide(color: colors.border, width: AppBorders.width),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text('Generate a value',
                          style: Theme.of(dialogContext).textTheme.titleLarge),
                    ),
                    PnIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _GeneratorPanel(
                  persistDefaults: false,
                  onUse: (value) => Navigator.of(dialogContext).pop(value),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _GeneratorPanel extends StatefulWidget {
  const _GeneratorPanel({required this.persistDefaults, this.onUse});

  final bool persistDefaults;
  final ValueChanged<String>? onUse;

  @override
  State<_GeneratorPanel> createState() => _GeneratorPanelState();
}

class _GeneratorPanelState extends State<_GeneratorPanel> {
  final PasswordGenerator _passwordGenerator = PasswordGenerator();
  final PassphraseGenerator _passphraseGenerator = PassphraseGenerator();
  late PasswordGeneratorOptions _passwordOptions;
  late PassphraseOptions _passphraseOptions;
  bool _passphraseMode = false;
  bool _initialised = false;
  String _result = '';
  List<String> _batch = const <String>[];
  String? _error;
  final TextEditingController _excludedController = TextEditingController();
  final TextEditingController _customController = TextEditingController();

  @override
  void dispose() {
    _excludedController.dispose();
    _customController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) {
      return;
    }
    _initialised = true;
    final settings = AppScope.of(context).settings.settings;
    _passwordOptions = PasswordGeneratorOptions(
      length: settings.generatorLength,
      useUppercase: settings.generatorUppercase,
      useLowercase: settings.generatorLowercase,
      useDigits: settings.generatorDigits,
      useSymbols: settings.generatorSymbols,
      avoidAmbiguous: settings.generatorAvoidAmbiguous,
      excludedCharacters: settings.generatorExcludedCharacters,
    );
    _passphraseOptions = PassphraseOptions(
      wordCount: settings.passphraseWords,
      separator: settings.passphraseSeparator,
      capitalize: settings.passphraseCapitalize,
      includeNumber: settings.passphraseIncludeNumber,
    );
    _excludedController.text = settings.generatorExcludedCharacters;
    _compute(notify: false);
  }

  void _compute({bool notify = true}) {
    void apply() {
      if (_passphraseMode) {
        final error = _passphraseOptions.validationMessage();
        if (error != null) {
          _error = error;
          _result = '';
          _batch = const <String>[];
          return;
        }
        _error = null;
        _result = _passphraseGenerator.generate(_passphraseOptions);
        _batch = const <String>[];
        return;
      }
      final error = _passwordOptions.validationMessage();
      if (error != null) {
        _error = error;
        _result = '';
        _batch = const <String>[];
        return;
      }
      _error = null;
      _result = _passwordGenerator.generate(_passwordOptions);
      _batch = _passwordGenerator.generateMany(_passwordOptions, 4);
    }

    if (notify) {
      setState(apply);
    } else {
      apply();
    }
  }

  void _persist() {
    if (!widget.persistDefaults) {
      return;
    }
    final controller = AppScope.of(context).settings;
    unawaited(controller.update(controller.settings.copyWith(
      generatorLength: _passwordOptions.length,
      generatorUppercase: _passwordOptions.useUppercase,
      generatorLowercase: _passwordOptions.useLowercase,
      generatorDigits: _passwordOptions.useDigits,
      generatorSymbols: _passwordOptions.useSymbols,
      generatorAvoidAmbiguous: _passwordOptions.avoidAmbiguous,
      generatorExcludedCharacters: _passwordOptions.excludedCharacters,
      passphraseWords: _passphraseOptions.wordCount,
      passphraseSeparator: _passphraseOptions.separator,
      passphraseCapitalize: _passphraseOptions.capitalize,
      passphraseIncludeNumber: _passphraseOptions.includeNumber,
    )));
  }

  void _updatePassword(PasswordGeneratorOptions next) {
    setState(() => _passwordOptions = next);
    _compute();
    _persist();
  }

  void _updatePassphrase(PassphraseOptions next) {
    setState(() => _passphraseOptions = next);
    _compute();
    _persist();
  }

  Future<void> _copy(String value, {String label = 'Value'}) async {
    if (value.isEmpty) {
      return;
    }
    final services = AppScope.of(context);
    await services.clipboard.copy(value: value, sensitive: true);
    if (!mounted) {
      return;
    }
    showPnToast(context, '$label copied', kind: PnToastKind.success);
  }

  PasswordStrengthResult get _strength {
    if (_result.isEmpty) {
      return PasswordStrength.evaluate('');
    }
    if (_passphraseMode) {
      return PasswordStrength.evaluatePassphrase(
        wordCount: _passphraseOptions.wordCount,
        wordListSize: _passphraseGenerator.wordListSize,
        includesNumber: _passphraseOptions.includeNumber,
      );
    }
    return PasswordStrength.evaluate(_result);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final strength = _strength;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PnSegmentedControl<bool>(
          value: _passphraseMode,
          items: const <({bool value, String label, IconData? icon})>[
            (value: false, label: 'Password', icon: Icons.password_rounded),
            (value: true, label: 'Passphrase', icon: Icons.short_text_rounded),
          ],
          onChanged: (value) {
            setState(() => _passphraseMode = value);
            _compute();
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        PnCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          background: colors.elevated,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    'GENERATED VALUE',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          letterSpacing: 0.7,
                          color: colors.textMuted,
                        ),
                  ),
                  const Spacer(),
                  PnIconButton(
                    icon: Icons.refresh_rounded,
                    tooltip: 'Generate another',
                    onPressed: () => _compute(),
                  ),
                  PnIconButton(
                    icon: Icons.copy_rounded,
                    tooltip: 'Copy generated value',
                    onPressed: _result.isEmpty ? null : () => _copy(_result),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              if (_error != null)
                PnNotice(
                  message: _error!,
                  tone: PnToastKind.warning,
                  icon: Icons.info_outline_rounded,
                )
              else
                SelectableText(
                  _result,
                  style: AppTypography.mono(
                    context,
                    size: _passphraseMode ? 19 : 20,
                    weight: FontWeight.w500,
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              PnStrengthMeter(
                score: strength.score,
                label: strength.level.label,
                entropyBits: strength.entropyBits,
                suggestion: strength.suggestions.isEmpty
                    ? null
                    : strength.suggestions.first,
              ),
              if (widget.onUse != null && _result.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                PnButton(
                  label: 'Use this value',
                  icon: Icons.check_rounded,
                  onPressed: () => widget.onUse!(_result),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        PnCard(
          child: _passphraseMode
              ? _buildPassphraseOptions(context)
              : _buildPasswordOptions(context),
        ),
        if (!_passphraseMode) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          PnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const PnSectionHeader(
                  title: 'More options',
                  subtitle:
                      'Independent alternatives generated with the same settings.',
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final value in _batch)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            value,
                            style: AppTypography.mono(context, size: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        PnIconButton(
                          icon: Icons.copy_rounded,
                          tooltip: 'Copy this alternative',
                          onPressed: () => _copy(value, label: 'Alternative'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Four extra alternatives are shown for convenience. Each is independently random.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        Row(
          children: <Widget>[
            Icon(Icons.lock_outline_rounded, size: 12, color: colors.textMuted),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                'Generated locally with a cryptographically secure random source. '
                'Character selection is unbiased, and every selected character type is guaranteed to appear.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textMuted, height: 1.45),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPasswordOptions(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PnSectionHeader(
          title: 'Password options',
          subtitle: 'Defaults are remembered for next time.',
        ),
        const SizedBox(height: AppSpacing.md),
        PnSliderRow(
          label: 'Length',
          value: _passwordOptions.length,
          min: PasswordGeneratorOptions.minLength,
          max: 64,
          suffix: 'chars',
          onChanged: (value) =>
              _updatePassword(_passwordOptions.copyWith(length: value)),
        ),
        PnCheckRow(
          title: 'Uppercase letters (A–Z)',
          value: _passwordOptions.useUppercase,
          onChanged: (value) =>
              _updatePassword(_passwordOptions.copyWith(useUppercase: value)),
        ),
        PnCheckRow(
          title: 'Lowercase letters (a–z)',
          value: _passwordOptions.useLowercase,
          onChanged: (value) =>
              _updatePassword(_passwordOptions.copyWith(useLowercase: value)),
        ),
        PnCheckRow(
          title: 'Numbers (0–9)',
          value: _passwordOptions.useDigits,
          onChanged: (value) =>
              _updatePassword(_passwordOptions.copyWith(useDigits: value)),
        ),
        PnCheckRow(
          title: 'Symbols (!@#\$%…)',
          value: _passwordOptions.useSymbols,
          onChanged: (value) =>
              _updatePassword(_passwordOptions.copyWith(useSymbols: value)),
        ),
        PnCheckRow(
          title: 'Avoid ambiguous characters',
          subtitle:
              'Excludes 0 O o I l 1 | so the value is easy to read aloud.',
          value: _passwordOptions.avoidAmbiguous,
          onChanged: (value) =>
              _updatePassword(_passwordOptions.copyWith(avoidAmbiguous: value)),
        ),
        const SizedBox(height: AppSpacing.md),
        PnTextField(
          controller: _excludedController,
          label: 'Excluded characters',
          hint: 'For sites that reject certain symbols',
          mono: true,
          onChanged: (value) => _updatePassword(
              _passwordOptions.copyWith(excludedCharacters: value)),
        ),
        const SizedBox(height: AppSpacing.md),
        PnTextField(
          controller: _customController,
          label: 'Custom character set (optional)',
          hint: 'Added to the allowed characters',
          mono: true,
          onChanged: (value) => _updatePassword(
              _passwordOptions.copyWith(customCharacters: value)),
        ),
        const SizedBox(height: AppSpacing.md),
        PnButton(
          label: 'Generate password',
          icon: Icons.auto_awesome_outlined,
          onPressed: _passwordOptions.isValid ? () => _compute() : null,
        ),
      ],
    );
  }

  Widget _buildPassphraseOptions(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PnSectionHeader(
          title: 'Passphrase options',
          subtitle: 'Words are chosen from a bundled list of common words.',
        ),
        const SizedBox(height: AppSpacing.md),
        PnSliderRow(
          label: 'Words',
          value: _passphraseOptions.wordCount,
          min: PassphraseOptions.minWords,
          max: PassphraseOptions.maxWords,
          onChanged: (value) =>
              _updatePassphrase(_passphraseOptions.copyWith(wordCount: value)),
        ),
        const PnLabel('Separator'),
        const SizedBox(height: AppSpacing.xs),
        PnSegmentedControl<String>(
          value: _passphraseOptions.separator,
          items: const <({String value, String label, IconData? icon})>[
            (value: '-', label: 'dash', icon: null),
            (value: ' ', label: 'space', icon: null),
            (value: '.', label: 'dot', icon: null),
            (value: '_', label: 'under', icon: null),
          ],
          onChanged: (value) =>
              _updatePassphrase(_passphraseOptions.copyWith(separator: value)),
        ),
        const SizedBox(height: AppSpacing.md),
        PnCheckRow(
          title: 'Capitalise each word',
          value: _passphraseOptions.capitalize,
          onChanged: (value) =>
              _updatePassphrase(_passphraseOptions.copyWith(capitalize: value)),
        ),
        PnCheckRow(
          title: 'Append a two-digit number',
          value: _passphraseOptions.includeNumber,
          onChanged: (value) => _updatePassphrase(
              _passphraseOptions.copyWith(includeNumber: value)),
        ),
        const SizedBox(height: AppSpacing.md),
        PnButton(
          label: 'Generate passphrase',
          icon: Icons.auto_awesome_outlined,
          onPressed: _passphraseOptions.validationMessage() == null
              ? () => _compute()
              : null,
        ),
      ],
    );
  }
}
