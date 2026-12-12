import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/sync.dart';
import 'package:theflow/sync_controller.dart';

class _Store extends InboxStore {
  _Store() : super('unused');

  bool automatic = false;
  int pending = 0;
  int cursor = 0;
  int successes = 0;
  String? server;

  @override
  Future<SyncStatus> syncStatus() async => SyncStatus.fromJson({
    'cursor': cursor,
    'server_url': server,
    'pending': pending,
    'conflicts': 0,
    'automatic': automatic,
    'last_success': successes == 0 ? null : successes,
  });

  @override
  Future<void> setAutomaticSync(bool value) async => automatic = value;

  @override
  Future<void> recordSyncSuccess() async => successes++;
}

class _Journal extends JournalSync {
  _Journal(this.database) : super(database);

  final _Store database;
  int attempts = 0;
  bool offline = false;

  @override
  Future<SyncStatus> run(Uri server, String token) async {
    attempts++;
    if (token != 'good-token') throw SyncAuthenticationException();
    if (offline) throw const SocketException('Offline');
    database.server = server.toString();
    database.cursor += database.pending;
    database.pending = 0;
    return database.syncStatus();
  }
}

void main() {
  testWidgets('automatic sync restores credentials and retries a queued edit', (
    tester,
  ) async {
    const channel = MethodChannel('theflow/sync_keychain');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final tokens = <String, String>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'read':
          return tokens[call.arguments];
        case 'write':
          final arguments = (call.arguments as Map).cast<String, String>();
          tokens[arguments['server']!] = arguments['token']!;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final store = _Store();
    final journal = _Journal(store);
    var changed = 0;
    var canSync = true;
    SyncController open() => SyncController(
      store,
      journal: journal,
      canSync: () => canSync,
      onChanges: () => changed++,
    )..setActive(true);

    var controller = open();
    await controller.initialize();
    const address = 'https://example.test';
    await controller.syncNow(address: address, token: 'bad-token');
    expect(tokens, isEmpty);
    expect(controller.status!.lastSuccess, isNull);
    await controller.syncNow(address: address, token: 'good-token');
    expect(tokens, {address: 'good-token'});
    expect(controller.status!.lastSuccess, isNotNull);
    await tester.pump(const Duration(minutes: 1));
    expect(journal.attempts, 2);

    await controller.setAutomatic(true);
    controller.dispose();
    controller = open();
    addTearDown(controller.dispose);
    await controller.initialize();
    await tester.pump(Duration.zero);
    expect(controller.tokenSaved, isTrue);
    expect(journal.attempts, 3);

    canSync = false;
    journal.offline = true;
    store.pending = 1;
    controller.localEdit();
    await tester.pump(const Duration(seconds: 2));
    expect(journal.attempts, 3);
    canSync = true;
    await tester.pump(const Duration(seconds: 2));
    expect(journal.attempts, 4);
    expect(controller.status!.pending, 1);
    expect(store.successes, 2);
    expect(controller.error, contains('Could not reach'));

    journal.offline = false;
    await tester.pump(const Duration(seconds: 30));
    expect(journal.attempts, 5);
    expect(controller.status!.pending, 0);
    expect(controller.error, isNull);
    expect(changed, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(journal.attempts, 6);
    controller.setActive(false);
    await tester.pump(const Duration(minutes: 2));
    expect(journal.attempts, 6);
    controller.setActive(true);
    await tester.pump(Duration.zero);
    expect(journal.attempts, 7);
    await controller.setAutomatic(false);
  });
}
