import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

const _nativeAsset = 'package:theflow/inbox_store.dart';

@Native<Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)>(
  symbol: 'tf_request',
  assetId: _nativeAsset,
)
external Pointer<Utf8> _request(Pointer<Utf8> path, Pointer<Utf8> request);

@Native<Void Function(Pointer<Utf8>)>(symbol: 'tf_free', assetId: _nativeAsset)
external void _freeReply(Pointer<Utf8> reply);

Object? _dispatch(String path, Map<String, Object?> command) {
  return using((arena) {
    final reply = _request(
      path.toNativeUtf8(allocator: arena),
      jsonEncode(command).toNativeUtf8(allocator: arena),
    );
    if (reply == nullptr) throw StateError('Empty database response');
    try {
      final envelope = jsonDecode(reply.toDartString()) as Map<String, dynamic>;
      if (envelope['error'] case final String message) {
        throw StateError(message);
      }
      return envelope['result'];
    } finally {
      _freeReply(reply);
    }
  });
}

class InboxTask {
  final String id;
  final String name;
  final int key;
  final int position;
  const InboxTask(this.id, this.name, this.key, this.position);
}

class Project {
  final int id;
  final String name;
  const Project(this.id, this.name);
  static const inbox = Project(1, 'Inbox');
}

class InboxStore {
  final String path;
  const InboxStore(this.path);

  Future<Object?> _call(Map<String, Object?> command) =>
      Isolate.run(() => _dispatch(path, command));

  Future<List<InboxTask>> list([int project = 1]) async {
    final rows =
        await _call({'operation': 'project_tasks', 'project': project}) as List;
    return [
      for (final row in rows)
        InboxTask(row['id'], row['name'], row['key'], row['position']),
    ];
  }

  Future<void> capture(String name, [int project = 1]) async {
    await _call({'operation': 'capture', 'name': name, 'project': project});
  }

  Future<List<Project>> projects() async {
    final rows = await _call({'operation': 'projects'}) as List;
    return [
      Project.inbox,
      for (final row in rows) Project(row['id'], row['name']),
    ];
  }

  Future<Project> createProject(String name) async => Project(
    await _call({'operation': 'create_project', 'name': name}) as int,
    name,
  );

  Future<void> move(InboxTask task, int project, [int? position]) async {
    await _call({
      'operation': 'move_task',
      'task': task.key,
      'project': project,
      'position': position,
    });
  }

  Future<void> complete(String id) async {
    await _call({
      'operation': 'complete',
      'id': id,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }
}
