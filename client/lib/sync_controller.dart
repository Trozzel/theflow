import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'inbox_store.dart';
import 'sync.dart';

/// Owns both manual and scheduled sync for one open database.
class SyncController extends ChangeNotifier {
  SyncController(
    this.store, {
    required this.canSync,
    required this.onChanges,
    JournalSync? journal,
  }) : _journal = journal ?? JournalSync(store);

  static const _keychain = MethodChannel('theflow/sync_keychain');
  static const _editDelay = Duration(seconds: 2);
  static const _pollInterval = Duration(minutes: 1);
  static const _retryInterval = Duration(seconds: 30);

  final InboxStore store;
  final JournalSync _journal;
  final bool Function() canSync;
  final VoidCallback onChanges;
  SyncStatus? status;
  List<Map> conflicts = [];
  bool working = false;
  String? error;
  String? keychainError;
  bool tokenSaved = false;
  bool get hasToken => _token.isNotEmpty;

  String _token = '';
  bool _active = false;
  bool _disposed = false;
  bool _authenticationFailed = false;
  bool _edited = false;
  Timer? _timer;
  Future<void>? _initialization;

  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    try {
      await _readStatus();
      if (status?.serverUrl case final String server) {
        try {
          _token = await _keychain.invokeMethod<String>('read', server) ?? '';
          tokenSaved = hasToken;
        } on MissingPluginException {
          // Manual sync remains available without a native credential store.
        } on PlatformException {
          keychainError = 'Could not read the access token from Keychain.';
        }
      }
    } catch (failure) {
      error = _describe(failure);
    }
    _notify();
    _schedule(Duration.zero);
  }

  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    _schedule(Duration.zero);
  }

  void localEdit() {
    if (status?.automatic != true) return;
    _edited = true;
    if (!working) _schedule(_editDelay);
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    if (_disposed ||
        !_active ||
        status?.automatic != true ||
        !hasToken ||
        _authenticationFailed) {
      return;
    }
    _timer = Timer(delay, () {
      if (working || !canSync()) {
        _schedule(_editDelay);
      } else {
        unawaited(syncNow());
      }
    });
  }

  Future<void> reloadStatus() async {
    await _readStatus();
    _notify();
  }

  Future<void> _readStatus() async {
    final current = await store.syncStatus();
    conflicts = current.conflicts == 0 ? [] : await store.syncConflicts();
    status = current;
  }

  Future<void> setAutomatic(bool automatic) async {
    await store.setAutomaticSync(automatic);
    await reloadStatus();
    _edited = false;
    _schedule(Duration.zero);
  }

  Future<void> syncNow({String? address, String token = ''}) async {
    await initialize();
    if (_disposed || working) return;
    _timer?.cancel();
    _edited = false;
    error = null;
    working = true;
    _notify();
    final previousCursor = status?.cursor ?? 0;
    try {
      final server = syncServer(address ?? status?.serverUrl ?? '');
      final enteredToken = token.trim();
      final secret = enteredToken.isEmpty ? _token : enteredToken;
      await _journal.run(server, secret);
      _authenticationFailed = false;
      if (enteredToken.isNotEmpty && (secret != _token || !tokenSaved)) {
        await _saveToken(server, secret);
      }
      await store.recordSyncSuccess();
    } catch (failure) {
      if (failure is SyncAuthenticationException) _authenticationFailed = true;
      error = _describe(failure);
    } finally {
      try {
        await _readStatus();
      } catch (failure) {
        error ??= _describe(failure);
      }
      working = false;
      _notify();
      if (!_disposed && (status?.cursor ?? 0) != previousCursor) onChanges();
      _schedule(
        error != null
            ? _retryInterval
            : _edited
            ? _editDelay
            : _pollInterval,
      );
    }
  }

  Future<void> _saveToken(Uri server, String token) async {
    _token = token;
    tokenSaved = false;
    keychainError = null;
    try {
      await _keychain.invokeMethod<void>('write', {
        'server': server.toString(),
        'token': token,
      });
      tokenSaved = true;
    } on MissingPluginException {
      keychainError = 'The access token is available for this session.';
    } on PlatformException {
      keychainError = 'Could not save the access token to Keychain.';
    }
  }

  String _describe(Object failure) => switch (failure) {
    FormatException(:final message) => message,
    StateError(:final message) => message,
    HandshakeException() =>
      'The server’s HTTPS certificate could not be verified.',
    SocketException() => 'Could not reach the sync server.',
    TimeoutException() => 'The sync server took too long to respond.',
    _ => 'Sync failed. Check the server connection and try again.',
  };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
