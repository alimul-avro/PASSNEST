import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../core/platform/system_bridge.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/components/pn_foundation.dart';
import '../../design/components/pn_inputs.dart';
import '../../domain/models/record_type.dart';
import '../../domain/models/vault_record.dart';
import '../../domain/vault/vault_query.dart';
import '../vault/record_visuals.dart';

/// Lets the person choose what to type into the waiting window.
Future<void> showAutoTypeDialog(BuildContext context) async {
  final autoType = AppScope.of(context).autoType;
  final window = autoType.pending;
  if (window == null) {
    return;
  }
  final record = await showDialog<VaultRecord>(
    context: context,
    builder: (_) => _AutoTypeDialog(window: window),
  );
  autoType.cancel();
  if (record != null && context.mounted) {
    await typeRecord(context, window, record);
  }
}

Future<void> typeRecord(
    BuildContext context, OtherWindow window, VaultRecord record) async {
  final done = await AppScope.of(context).autoType.type(window, record);
  if (!done && context.mounted) {
    showPnToast(context, 'That window can\'t be reached any more',
        kind: PnToastKind.error);
  }
}

/// Types [record] into the window that was in use before PASSNEST, after the
/// person checked which one that is.
Future<void> typeIntoLastWindow(
    BuildContext context, VaultRecord record) async {
  final window = await SystemBridge.instance.windowBelow();
  if (!context.mounted) {
    return;
  }
  if (window == null) {
    showPnToast(context, 'Open the window to type into first',
        kind: PnToastKind.warning);
    return;
  }
  final confirmed = await showPnConfirmDialog(
    context,
    title: 'Type into this window?',
    message: '${window.title}\n\nClick the user name field there first.',
    confirmLabel: 'Type',
  );
  if (confirmed && context.mounted) {
    await typeRecord(context, window, record);
  }
}

class _AutoTypeDialog extends StatefulWidget {
  const _AutoTypeDialog({required this.window});

  final OtherWindow window;

  @override
  State<_AutoTypeDialog> createState() => _AutoTypeDialogState();
}

class _AutoTypeDialogState extends State<_AutoTypeDialog> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final text = _search.text.trim();
    final records = text.isEmpty
        ? services.autoType.matches(widget.window)
        : services.vault.applyQuery(VaultQuery(
            search: text, types: const <RecordType>{RecordType.login}));
    return AlertDialog(
      title: const Text('Auto-type'),
      content: SizedBox(
        width: 460,
        height: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Into: ${widget.window.title}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: AppSpacing.md),
            PnTextField(
              controller: _search,
              hint: 'Search all logins',
              autofocus: true,
              prefixIcon: Icons.search_rounded,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (records.isNotEmpty) {
                  Navigator.of(context).pop(records.first);
                }
              },
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: records.isEmpty
                  ? const PnEmptyState(
                      icon: Icons.search_off_rounded,
                      title: 'No login fits this window',
                      message: 'Search for the one to use.',
                    )
                  : ListView(
                      children: <Widget>[
                        for (final record in records)
                          ListTile(
                            leading:
                                RecordTypeBadge(type: record.type, size: 32),
                            title: Text(record.title),
                            subtitle: Text(record.subtitle),
                            onTap: () => Navigator.of(context).pop(record),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
