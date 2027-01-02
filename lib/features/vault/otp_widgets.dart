import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/platform/system_bridge.dart';
import '../../core/utils/qr_codes.dart';
import '../../data/file_gateway.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_qr_code.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';
import '../../domain/models/vault_record.dart';
import '../../domain/otp/otp_setup.dart';

/// The one-time code of an item, with the time that is left for it.
class OtpCodeView extends StatefulWidget {
  const OtpCodeView({
    super.key,
    required this.record,
    required this.setup,
    required this.onCopy,
  });

  final VaultRecord record;
  final OtpSetup setup;
  final ValueChanged<String> onCopy;

  @override
  State<OtpCodeView> createState() => _OtpCodeViewState();
}

class _OtpCodeViewState extends State<OtpCodeView> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.setup.type != OtpType.hotp) {
      _timer =
          Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _next() async {
    final vault = AppScope.of(context).vault;
    widget.onCopy(widget.setup.codeAt(DateTime.now()));
    try {
      await vault.updateRecord(withOtp(widget.record,
          widget.setup.next().toUri(account: widget.record.subtitle)));
    } catch (error) {
      if (mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final setup = widget.setup;
    final now = DateTime.now();
    final code = setup.codeAt(now);
    final half = (code.length / 2).ceil();
    final left = setup.secondsLeft(now);
    final counter = setup.type == OtpType.hotp;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: AppRadii.allSm,
        border: Border.all(color: colors.border, width: AppBorders.width),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('ONE-TIME CODE',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 0.7, color: colors.textMuted)),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  counter
                      ? 'Counter ${setup.counter}'
                      : '${code.substring(0, half)} ${code.substring(half)}',
                  style: AppTypography.mono(context,
                      size: 22,
                      color: !counter && left <= 5
                          ? colors.danger
                          : colors.textPrimary),
                ),
              ],
            ),
          ),
          if (!counter)
            Semantics(
              label: '$left seconds left',
              child: SizedBox(
                width: 28,
                height: 28,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    CircularProgressIndicator(
                        value: left / setup.period, strokeWidth: 2.5),
                    Text('$left', style: AppTypography.mono(context, size: 10)),
                  ],
                ),
              ),
            ),
          const SizedBox(width: AppSpacing.sm),
          PnIconButton(
            icon: Icons.qr_code_rounded,
            tooltip: 'Show as QR code',
            onPressed: () => showQrCode(
              context,
              title: widget.record.title,
              text: setup.toUri(
                  issuer: widget.record.title, account: widget.record.subtitle),
              note: 'Scan this with another authenticator app. Anyone who sees '
                  'it can make these codes.',
            ),
          ),
          PnIconButton(
            icon: Icons.copy_rounded,
            tooltip: counter ? 'Copy the next code' : 'Copy the code',
            onPressed: counter
                ? _next
                : () => widget.onCopy(setup.codeAt(DateTime.now())),
          ),
        ],
      ),
    );
  }
}

/// [record] with [uri] as its one-time code, or without one.
VaultRecord withOtp(VaultRecord record, String? uri) => record.copyWith(
      fields: <dynamic>[
        for (final field in record.fields)
          if (field.key != OtpSetup.fieldKey) field,
        if (uri != null && uri.isNotEmpty) OtpSetup.toField(uri),
      ].cast(),
      updatedAt: record.updatedAt,
    );

/// Sets up a one-time code in the form of an item.
class OtpSetupRow extends StatelessWidget {
  const OtpSetupRow({super.key, required this.value, required this.onChanged});

  /// The otpauth address, or empty.
  final String value;
  final ValueChanged<String> onChanged;

  Future<void> _take(BuildContext context, Future<String?> Function() read,
      String nothing) async {
    try {
      final text = await read();
      if (text == null) {
        return;
      }
      final setup = OtpSetup.parse(text);
      if (setup == null) {
        throw ValidationException(nothing);
      }
      onChanged(setup.toUri());
    } catch (error) {
      if (context.mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    }
  }

  static const String _noCode = 'No code for two-step sign-in was found there.';

  Future<String?> _screen() async {
    final picture = await SystemBridge.instance.captureScreen();
    return picture == null ? '' : await QrCodes.readScreen(picture) ?? '';
  }

  Future<String?> _photo() async {
    final photo = await SystemBridge.instance.takePhoto();
    return photo == null ? null : await QrCodes.readImage(photo) ?? '';
  }

  Future<String?> _picture() async {
    final file = await const FileGateway().pick(
      title: 'Choose a picture of the code',
      extensions: const <String>['png', 'jpg', 'jpeg', 'webp', 'bmp'],
    );
    return file == null ? null : await QrCodes.readImage(file.bytes) ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final setup = OtpSetup.parse(value);
    if (setup != null) {
      return Row(
        children: <Widget>[
          Icon(Icons.verified_user_outlined,
              size: 18, color: context.colors.success),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              <String>[
                'Set up',
                if (setup.issuer.isNotEmpty) setup.issuer,
                if (setup.account.isNotEmpty && setup.account != 'none')
                  setup.account,
                '${setup.digits} characters',
              ].join(' · '),
            ),
          ),
          TextButton(
            onPressed: () => onChanged(''),
            child: const Text('Remove'),
          ),
        ],
      );
    }
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: <Widget>[
        if (Platform.isWindows)
          PnButton(
            label: 'Scan from screen',
            icon: Icons.screenshot_monitor_rounded,
            variant: PnButtonVariant.secondary,
            compact: true,
            onPressed: () => _take(context, _screen,
                'No code for two-step sign-in is visible on the screen.'),
          )
        else
          PnButton(
            label: 'Scan with camera',
            icon: Icons.qr_code_scanner_rounded,
            variant: PnButtonVariant.secondary,
            compact: true,
            onPressed: () => _take(context, _photo, _noCode),
          ),
        PnButton(
          label: 'Open picture',
          icon: Icons.image_outlined,
          variant: PnButtonVariant.secondary,
          compact: true,
          onPressed: () => _take(context, _picture, _noCode),
        ),
        PnButton(
          label: 'Enter key',
          icon: Icons.keyboard_rounded,
          variant: PnButtonVariant.secondary,
          compact: true,
          onPressed: () => _take(
            context,
            () => showPnTextPrompt(
              context,
              title: 'Set up one-time codes',
              message:
                  'Enter the key that the website shows, or paste an otpauth:// '
                  'address.',
              label: 'Key',
              confirmLabel: 'Use',
            ),
            'That is not a valid key.',
          ),
        ),
      ],
    );
  }
}
