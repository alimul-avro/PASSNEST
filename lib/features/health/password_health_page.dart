import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/errors/app_exception.dart';
import '../../core/services/app_updater.dart';
import '../../core/services/breach_check.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/theme/app_colors.dart';
import '../../domain/models/vault_record.dart';
import '../../domain/vault/vault_health.dart';
import '../vault/record_visuals.dart';

/// Shows which passwords to change first.
class PasswordHealthPage extends StatefulWidget {
  const PasswordHealthPage({
    super.key,
    required this.onOpenRecord,
    this.embedded = false,
  });

  final ValueChanged<VaultRecord> onOpenRecord;
  final bool embedded;

  @override
  State<PasswordHealthPage> createState() => _PasswordHealthPageState();
}

class _PasswordHealthPageState extends State<PasswordHealthPage> {
  Set<String>? _leaked;
  String? _progress;
  HealthProblem? _only;

  Future<void> _check() async {
    final records = AppScope.of(context).vault.records;
    if (!AppUpdater.instance.online) {
      showPnToast(context, 'Turn on Internet access in Settings for this check',
          kind: PnToastKind.warning);
      return;
    }
    final confirmed = await showPnConfirmDialog(
      context,
      title: 'Check for data breaches?',
      message: 'PASSNEST asks haveibeenpwned.com. It sends the first five '
          'characters of a hash of each password, never a password, a user '
          'name or a website.',
      confirmLabel: 'Check',
    );
    if (!confirmed || !mounted) {
      return;
    }
    setState(() => _progress = 'Checking…');
    try {
      final leaked = await BreachCheck().check(
        <String, String>{
          for (final record in records)
            if (VaultHealth.passwordOf(record) case final String password)
              record.id: password,
        },
        online: AppUpdater.instance.online,
        onStep: (done, all) {
          if (mounted) {
            setState(() => _progress = 'Checked $done of $all');
          }
        },
      );
      if (mounted) {
        setState(() => _leaked = leaked);
        showPnToast(
            context,
            leaked.isEmpty
                ? 'No password is in a known breach'
                : '${leaked.length} found in known breaches',
            kind: leaked.isEmpty ? PnToastKind.success : PnToastKind.warning);
      }
    } catch (error) {
      if (mounted) {
        showPnToast(context, safeErrorMessage(error), kind: PnToastKind.error);
      }
    } finally {
      if (mounted) {
        setState(() => _progress = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vault = AppScope.of(context).vault;
    final colors = context.colors;
    final content = AnimatedBuilder(
      animation: vault,
      builder: (context, _) {
        final health =
            VaultHealth.of(vault.records, leaked: _leaked ?? const <String>{});
        final shown = health.problems.entries
            .where((e) => _only == null || e.value.contains(_only))
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (!widget.embedded) ...<Widget>[
              Text('Password health',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: AppSpacing.lg),
            ],
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: <Widget>[
                for (final problem in HealthProblem.values)
                  if (problem != HealthProblem.leaked || _leaked != null)
                    FilterChip(
                      label:
                          Text('${problem.label} · ${health.count(problem)}'),
                      selected: _only == problem,
                      onSelected: (on) =>
                          setState(() => _only = on ? problem : null),
                    ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            PnCard(
              child: PnSectionHeader(
                title: 'Data breaches',
                subtitle: _progress ??
                    'Checks online, and only when you press the button. Your '
                        'passwords are never sent.',
                trailing: PnButton(
                  label: 'Check now',
                  compact: true,
                  variant: PnButtonVariant.secondary,
                  loading: _progress != null,
                  onPressed: _progress == null ? _check : null,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (shown.isEmpty)
              const PnEmptyState(
                icon: Icons.verified_user_outlined,
                title: 'Nothing to fix here',
                message: 'No password in this list needs a change.',
              ),
            for (final MapEntry(key: record, value: problems)
                in shown) ...<Widget>[
              PnCard(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg, vertical: AppSpacing.md),
                onTap: () => widget.onOpenRecord(record),
                child: Row(
                  children: <Widget>[
                    RecordTypeBadge(type: record.type, size: 34),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(record.title.isEmpty ? 'Untitled' : record.title,
                              style: Theme.of(context).textTheme.titleSmall),
                          Text(
                            problems.map((p) => p.label).join(' · '),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                    color:
                                        problems.contains(HealthProblem.leaked)
                                            ? colors.danger
                                            : colors.warning),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: colors.textMuted),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ],
        );
      },
    );
    if (widget.embedded) {
      return content;
    }
    return ListView(
      padding: PageInsets.all(context),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: content,
          ),
        ),
      ],
    );
  }
}
