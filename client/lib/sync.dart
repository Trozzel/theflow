import 'dart:convert';
import 'dart:io';

import 'inbox_store.dart';

class SyncAuthenticationException extends StateError {
  SyncAuthenticationException()
    : super('The sync server rejected the access token.');
}

Uri syncServer(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException('Enter the sync server’s HTTPS address.');
  }
  final segments = uri.pathSegments.toList();
  while (segments.isNotEmpty && segments.last.isEmpty) {
    segments.removeLast();
  }
  return uri.replace(pathSegments: segments);
}

/// Exchanges the existing ordered Rust journal with a self-hosted server.
class JournalSync {
  JournalSync(this.store, {HttpClient Function()? createClient})
    : _createClient = createClient ?? HttpClient.new;

  final InboxStore store;
  final HttpClient Function() _createClient;
  static const _timeout = Duration(seconds: 30);

  Future<SyncStatus> run(Uri server, String token) async {
    if (token.isEmpty || token.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException('Enter the server access token.');
    }
    // The validated base URL identifies the server that owns the local cursor.
    server = syncServer(server.toString());
    final address = server.toString();
    var status = await store.syncStatus();
    var bound = status.serverUrl != null;
    if (bound && status.serverUrl != address) {
      throw StateError('This database is already using another sync server.');
    }
    final actions = server.replace(
      pathSegments: [...server.pathSegments, 'v1', 'actions'],
    );
    final client = _createClient()..connectionTimeout = _timeout;
    try {
      var rejected = false;
      while (true) {
        final pull = actions.replace(
          queryParameters: {'after': status.cursor.toString()},
        );
        final (_, payload) = await _exchange(client, pull, token);
        final entries = (jsonDecode(payload) as List).cast<Map>();
        if (!bound) {
          await store.bindSyncServer(address);
          bound = true;
        }
        if (rejected && entries.isEmpty) {
          throw StateError(
            'The server could not apply a local change. The change is still on this device.',
          );
        }
        for (final entry in entries) {
          await store.acceptSyncEntry(entry);
        }
        status = await store.syncStatus();
        if (entries.length == 100) continue;
        final pending = await store.pendingSyncActions();
        if (pending.isEmpty) return status;
        rejected = false;
        for (final action in pending) {
          final (code, _) = await _exchange(
            client,
            actions,
            token,
            action: action,
          );
          if (code == HttpStatus.conflict) {
            // Pull the newer revisions and let SQLite retain any conflicting edit.
            rejected = true;
            break;
          }
        }
        // Pull the server's acknowledgements before reporting the transfer done.
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<(int, String)> _exchange(
    HttpClient client,
    Uri url,
    String token, {
    Map? action,
  }) async {
    final request = await client
        .openUrl(action == null ? 'GET' : 'POST', url)
        .timeout(_timeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    if (action != null) {
      final body = utf8.encode(jsonEncode(action));
      request.headers.contentType = ContentType.json;
      request.contentLength = body.length;
      request.add(body);
    }
    final response = await request.close().timeout(_timeout);
    final code = response.statusCode;
    if (code != HttpStatus.ok &&
        !(action != null && code == HttpStatus.conflict)) {
      if (code == HttpStatus.unauthorized || code == HttpStatus.forbidden) {
        throw SyncAuthenticationException();
      }
      throw StateError(switch (code) {
        >= 300 && < 400 =>
          'The sync server redirected the request. Enter its final HTTPS address.',
        _ => 'The sync server returned HTTP $code.',
      });
    }
    return (code, await utf8.decoder.bind(response).join().timeout(_timeout));
  }
}
