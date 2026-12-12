import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'sync_controller.dart';

class SyncDialog extends StatefulWidget {
  const SyncDialog({super.key, required this.controller});

  final SyncController controller;

  @override
  State<SyncDialog> createState() => _SyncDialogState();
}

class _SyncDialogState extends State<SyncDialog> {
  final _address = TextEditingController();
  final _token = TextEditingController();
  bool _working = true;
  String? _error, _message;
  SyncController get controller => widget.controller;
  bool get working => _working || controller.working;

  @override
  void initState() {
    super.initState();
    _perform(() async {
      await controller.initialize();
      await controller.reloadStatus();
      if (mounted) _address.text = controller.status?.serverUrl ?? '';
    });
  }

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _perform(
    Future<void> Function() action, {
    String? success,
  }) async {
    setState(() {
      _working = true;
      _error = null;
      _message = null;
    });
    try {
      await action();
      if (mounted) setState(() => _message = success);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = switch (error) {
          FormatException(:final message) => message,
          StateError(:final message) => message,
          _ => 'Could not update sync settings.',
        },
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _sync() async {
    await _perform(
      () => controller.syncNow(address: _address.text, token: _token.text),
    );
    if (mounted && _error == null && controller.error == null) {
      _token.clear();
      setState(() => _message = 'Synced with the server.');
    }
  }

  Future<void> _resolve(String id, {required bool applyLocal}) async {
    await controller.store.resolveSyncConflict(id, applyLocal: applyLocal);
    if (applyLocal) controller.localEdit();
    await controller.reloadStatus();
  }

  Widget _conflict(Map action) {
    final id = action['id'] as String;
    final changes = (action['changes'] as List).cast<Map>();
    final names = {
      for (final change in changes)
        if (change['value']?['fields']?['name'] case final String name) name,
    };
    return ExpansionTile(
      key: ValueKey(id),
      tilePadding: EdgeInsets.zero,
      title: Text(names.isEmpty ? 'Conflicting edit' : names.join(', ')),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      children: [
        SelectableText(const JsonEncoder.withIndent('  ').convert(changes)),
        Wrap(
          children: [
            TextButton(
              onPressed: working
                  ? null
                  : () => _perform(() => _resolve(id, applyLocal: false)),
              child: const Text('Keep synced changes'),
            ),
            TextButton(
              onPressed: working
                  ? null
                  : () => _perform(
                      () => _resolve(id, applyLocal: true),
                      success: 'Local edit reapplied.',
                    ),
              child: const Text('Apply local edit'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _dialog(context),
  );

  Widget _dialog(BuildContext context) {
    final status = controller.status;
    final automatic = status?.automatic ?? false;
    final localizations = MaterialLocalizations.of(context);
    final lastSync = status?.lastSuccess;
    final date = lastSync == null
        ? 'Never'
        : '${localizations.formatShortDate(lastSync)} '
              '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(lastSync), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
    return PopScope(
      canPop: !working,
      child: AlertDialog(
        title: const Text('Sync'),
        scrollable: true,
        content: SizedBox(
          width: 390,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              TextField(
                controller: _address,
                readOnly: working || status?.serverUrl != null,
                decoration: const InputDecoration(
                  labelText: 'HTTPS server address',
                ),
                keyboardType: TextInputType.url,
                autocorrect: false,
              ),
              TextField(
                controller: _token,
                readOnly: working,
                decoration: InputDecoration(
                  labelText: 'Access token',
                  helperText: controller.tokenSaved
                      ? 'Saved in this device’s Keychain.'
                      : controller.hasToken
                      ? 'Available for this session.'
                      : null,
                ),
                enableSuggestions: false,
                autocorrect: false,
                obscureText: true,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Automatic sync'),
                subtitle: const Text(
                  'Sync on open, after edits, and while active.',
                ),
                value: automatic,
                onChanged:
                    working ||
                        status == null ||
                        (!automatic && !controller.hasToken)
                    ? null
                    : (value) => _perform(() => controller.setAutomatic(value)),
              ),
              if (working) const LinearProgressIndicator(),
              if (_message case final message?) Text(message),
              if ((_error ?? controller.error) case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (controller.keychainError case final message?) Text(message),
              Text('Last successful sync: $date'),
              if (status != null)
                Text(switch (status.pending) {
                  0 => 'No local changes to send',
                  1 => '1 local change to send',
                  final pending => '$pending local changes to send',
                }),
              if (controller.conflicts.isNotEmpty)
                const Text(
                  'Review local edits that conflict with synced changes.',
                ),
              for (final action in controller.conflicts) _conflict(action),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: working ? null : () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: working ? null : _sync,
            child: const Text('Sync now'),
          ),
        ],
      ),
    );
  }
}
