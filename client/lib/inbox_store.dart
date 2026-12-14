import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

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

enum CompletionApproach { parallel, sequential }

enum PlannerDateKind {
  due('Due'),
  deferred('Deferred');

  const PlannerDateKind(this.label);
  final String label;
}

class AppPreferences {
  const AppPreferences({
    this.locale,
    this.dueMinutes = 16 * 60 + 30,
    this.deferredMinutes = 6 * 60,
    this.textSize = 100,
    this.enterCreatesNext = false,
  });

  final String? locale;
  final int dueMinutes, deferredMinutes, textSize;
  final bool enterCreatesNext;

  factory AppPreferences.fromJson(Map row) => AppPreferences(
    locale: row['locale'],
    dueMinutes: row['due_minutes'],
    deferredMinutes: row['deferred_minutes'],
    textSize: row['text_size'],
    enterCreatesNext: row['enter_creates_next'],
  );

  Map<String, Object?> toJson() => {
    'locale': locale,
    'due_minutes': dueMinutes,
    'deferred_minutes': deferredMinutes,
    'text_size': textSize,
    'enter_creates_next': enterCreatesNext,
  };
}

class CompletionSettings {
  const CompletionSettings(this.approach, this.completeWithLast);
  const CompletionSettings.parallel()
    : this(CompletionApproach.parallel, false);
  final CompletionApproach approach;
  final bool completeWithLast;

  factory CompletionSettings.fromJson(Map row) => CompletionSettings(
    row['approach'] == 'Sequential'
        ? CompletionApproach.sequential
        : CompletionApproach.parallel,
    row['complete_with_last'] == true,
  );

  Map<String, Object> toJson() => {
    'approach': approach == CompletionApproach.sequential
        ? 'Sequential'
        : 'Parallel',
    'complete_with_last': completeWithLast,
  };

  @override
  bool operator ==(Object other) =>
      other is CompletionSettings &&
      approach == other.approach &&
      completeWithLast == other.completeWithLast;

  @override
  int get hashCode => Object.hash(approach, completeWithLast);
}

class InboxTask implements RepeatOwner {
  final String id;
  final String name;
  final String? notes;
  final int key;
  final int position;
  final String? due;
  final String? deferred;
  final DateTime? deferredUntil;
  final String timezone;
  final Map<String, dynamic>? repeat;
  final String? forecastGroup;
  final String? forecastLabel;
  final Set<int> tags;
  final String projectName;
  final int project;
  final int? parent;
  final bool active;
  final bool flagged;
  final bool hasActiveChildren;
  final String? reason;
  final String? blocker;
  final CompletionSettings completion;
  InboxTask.fromJson(Map row)
    : id = row['id'],
      name = row['name'],
      notes = row['notes'],
      key = row['key'],
      position = row['position'],
      due = row['due_local'],
      deferred = row['deferred_local'],
      deferredUntil = switch (row['deferred_until']) {
        final String value => DateTime.parse(value),
        _ => null,
      },
      timezone = row['timezone'],
      repeat = row['repeat'],
      forecastGroup = row['forecast_group'],
      forecastLabel = row['forecast_label'],
      tags = Set<int>.from(row['tags'] ?? []),
      projectName = row['project_name'] ?? '',
      project = row['project'] ?? 1,
      parent = row['parent'],
      active = row['active'],
      flagged = row['flagged'] ?? false,
      hasActiveChildren = row['has_active_children'],
      reason = row['reason'],
      blocker = row['blocker'],
      completion = CompletionSettings.fromJson(row);
}

class HistoryTask {
  final String id, name, project, status, modifiedLocal;
  final String? notes;
  final Set<int> tags;
  HistoryTask.fromJson(Map row)
    : id = row['id'],
      name = row['name'],
      notes = row['notes'],
      tags = Set<int>.from(row['tags'] ?? []),
      project = row['project'],
      status = row['status'],
      modifiedLocal = row['modified_local'];
}

class WorkspaceTag {
  const WorkspaceTag(this.id, this.name, this.parent);
  final int id;
  final String name;
  final int? parent;
}

abstract interface class RepeatOwner {
  String? get due;
  String? get deferred;
  String get timezone;
  Map<String, dynamic>? get repeat;
}

class Project implements RepeatOwner {
  final Map<String, dynamic>? repeat;
  String get timezone => zone;
  final int id;
  final String name;
  final String? notes;
  final CompletionSettings completion;
  final String? due, deferred;
  final String zone;
  const Project(
    this.id,
    this.name, {
    this.completion = const CompletionSettings.parallel(),
    this.due,
    this.deferred,
    this.zone = "UTC",
    this.repeat,
    this.notes,
  });
  static const inbox = Project(1, 'Inbox');
}

class ProjectReview {
  ProjectReview.fromJson(Map<String, dynamic> row)
    : projectId = row['project'],
      name = row['name'],
      days = row['days'],
      last = row['last'],
      next = row['next'],
      due = row['due'];

  final int projectId, days;
  final String name, next;
  final String? last;
  final bool due;
}

class SidebarEntry {
  SidebarEntry.fromJson(Map row)
    : id = row['id'],
      parent = row['parent'],
      folder = row['folder'],
      name = row['name'],
      path = row['path'],
      position = row['position'],
      project = row['project'] == null
          ? null
          : Project(
              row['project'],
              row['name'],
              completion: CompletionSettings.fromJson(row),
              due: row['due_local'],
              deferred: row['deferred_local'],
              zone: row['zone'] ?? 'UTC',
              repeat: row['repeat'],
              notes: row['notes'],
            );

  final int id;
  final int? parent;
  final int? folder;
  final String name;
  final String path;
  final int position;
  final Project? project;
}

class SidebarDestination {
  const SidebarDestination.inside(this.folder) : anchor = null, after = false;
  const SidebarDestination.relative(this.anchor, {required this.after})
    : folder = null;

  final int? folder;
  final int? anchor;
  final bool after;

  Map<String, Object?> toJson() => anchor == null
      ? {'kind': 'inside', 'folder': folder}
      : {'kind': 'relative', 'anchor': anchor, 'after': after};
}

class SyncStatus {
  SyncStatus.fromJson(Map row)
    : cursor = row['cursor'] as int,
      serverUrl = row['server_url'] as String?,
      pending = row['pending'] as int,
      conflicts = row['conflicts'] as int,
      automatic = row['automatic'] as bool,
      lastSuccess = row['last_success'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              (row['last_success'] as int) * 1000,
            );

  final int cursor, pending, conflicts;
  final String? serverUrl;
  final bool automatic;
  final DateTime? lastSuccess;
}

class InboxStore {
  static const watchInbox = MethodChannel('theflow/watch_inbox');
  final String path;
  const InboxStore(this.path);

  Future<Object?> _call(Map<String, Object?> command) =>
      Isolate.run(() => _dispatch(path, command));

  Future<bool> receiveWatchCaptures() async {
    final List<Map<Object?, Object?>>? captures;
    try {
      captures = await watchInbox.invokeListMethod<Map<Object?, Object?>>(
        'pending',
      );
    } on MissingPluginException {
      return false;
    }
    if (captures == null || captures.isEmpty) return false;
    for (final capture in captures) {
      final id = capture['id'] as String;
      await _call({
        'operation': 'watch_edit',
        'id': id,
        'edit': {'kind': 'capture', 'name': capture['name'] as String},
      });
      await watchInbox.invokeMethod<void>('acknowledge', id);
    }
    return true;
  }

  Future<SyncStatus> syncStatus() async =>
      SyncStatus.fromJson(await _call({'operation': 'sync_status'}) as Map);

  Future<void> setAutomaticSync(bool automatic) async {
    await _call({'operation': 'set_automatic_sync', 'automatic': automatic});
  }

  Future<void> recordSyncSuccess() async {
    await _call({'operation': 'record_sync_success'});
  }

  Future<void> bindSyncServer(String url) async {
    await _call({'operation': 'bind_sync_server', 'server_url': url});
  }

  Future<List<Map>> pendingSyncActions() async =>
      (await _call({'operation': 'pending_actions'}) as List).cast<Map>();

  Future<void> acceptSyncEntry(Map entry) async {
    await _call({'operation': 'accept_entry', 'entry': entry});
  }

  Future<List<Map>> syncConflicts() async =>
      (await _call({'operation': 'conflicts'}) as List).cast<Map>();

  Future<void> resolveSyncConflict(
    String id, {
    required bool applyLocal,
  }) async {
    await _call({
      'operation': 'resolve_conflict',
      'id': id,
      'apply_local': applyLocal,
    });
  }

  Future<List<Map>> upcomingReminders(
    bool due,
    int minutes,
    bool deferred,
  ) async =>
      (await _call({
                'operation': 'upcoming_reminders',
                'due': due,
                'minutes': minutes,
                'deferred': deferred,
              })
              as List)
          .cast<Map>();

  Future<List<InboxTask>> list([int project = 1]) async {
    final zone = await _deviceZone();
    final rows =
        await _call({
              'operation': 'project_tasks',
              'project': project,
              'zone': zone,
            })
            as List;
    return [for (final row in rows) InboxTask.fromJson(row)];
  }

  Future<List<InboxTask>> planning(
    String view, {
    int week = 0,
    bool agenda = false,
    String query = "",
  }) async {
    final rows =
        await _call({
              'operation': view,
              'week': week,
              if (view == 'forecast' && agenda) 'agenda': true,
              if (view == 'search') 'query': query,
              'zone': await _deviceZone(),
            })
            as List;
    return [for (final row in rows) InboxTask.fromJson(row)];
  }

  Future<List<HistoryTask>> history() async {
    final rows =
        await _call({'operation': 'history', 'zone': await _deviceZone()})
            as List;
    return [for (final row in rows) HistoryTask.fromJson(row)];
  }

  Future<List<WorkspaceTag>> listTags() async {
    final rows = await _call({'operation': 'list_tags'}) as List;
    return [
      for (final row in rows)
        WorkspaceTag(row['id'], row['name'], row['parent']),
    ];
  }

  Future<Map<int, String>> tags() async => {
    for (final tag in await listTags()) tag.id: tag.name,
  };

  Future<void> saveTag(int? tag, String name, {int? parent}) async {
    await _call({
      'operation': tag == null ? 'create_tag' : 'rename_tag',
      'tag': tag,
      'parent': parent,
      'name': name,
    });
  }

  Future<void> addTaskTag(String task, String name) async {
    await _call({'operation': 'add_task_tag', 'id': task, 'name': name});
  }

  Future<String> appearance() async =>
      await _call({'operation': 'appearance'}) as String;
  Future<void> setAppearance(String value) async {
    await _call({'operation': 'set_appearance', 'value': value});
  }

  Future<AppPreferences> preferences() async =>
      AppPreferences.fromJson(await _call({'operation': 'preferences'}) as Map);

  Future<void> setPreferences(AppPreferences value) async {
    await _call({
      'operation': 'set_preferences',
      'preferences': value.toJson(),
    });
  }

  Future<String> normalizeDate(
    PlannerDateKind field,
    String input, {
    String? zone,
  }) async =>
      await _call({
            'operation': 'normalize_date',
            'field': field.name,
            'input': input,
            'zone': zone ?? await _deviceZone(),
          })
          as String;

  Future<void> quickEntry(
    String name,
    int project,
    String due,
    String deferred,
    Set<int> tags, {
    Set<String> newTags = const {},
    String notes = '',
  }) async {
    await _call({
      'operation': 'quick_entry',
      'name': name,
      'project': project,
      'due': change(null, due.trim()),
      'deferred': change(null, deferred.trim()),
      'tags': tags.toList(),
      'new_tags': newTags.toList(),
      'notes': notes,
      'zone': await _deviceZone(),
    });
  }

  Future<void> reorderTag(int tag, int anchor, bool after) async {
    await _call({
      'operation': 'reorder_tag',
      'tag': tag,
      'anchor': anchor,
      'after': after,
    });
  }

  Future<void> organizeTag(int tag, {int? parent, bool delete = false}) async {
    await _call({
      'operation': delete ? 'delete_tag' : 'move_tag',
      'tag': tag,
      'parent': parent,
    });
  }

  Future<List<ProjectReview>> reviews() async =>
      (await _call({'operation': 'reviews', 'zone': await _deviceZone()})
              as List)
          .cast<Map<String, dynamic>>()
          .map(ProjectReview.fromJson)
          .toList();
  Future<void> review(int id, int days, {required bool mark}) async {
    await _call({
      'operation': 'review_project',
      'project': id,
      'days': days,
      'mark': mark,
      'zone': await _deviceZone(),
    });
  }

  Future<void> setFlag(InboxTask task, bool flagged) async {
    await _call({
      'operation': 'set_task_flag',
      'id': task.id,
      'flagged': flagged,
    });
  }

  Future<void> capture(String name, [int project = 1, int? parent]) async {
    await _call({
      'operation': 'capture',
      'name': name,
      'project': project,
      'parent': parent,
    });
  }

  Future<List<Project>> projects() async {
    final rows = await _call({'operation': 'projects'}) as List;
    return [
      Project.inbox,
      for (final row in rows)
        Project(
          row['id'],
          row['name'],
          completion: CompletionSettings.fromJson(row),
          notes: row['notes'],
        ),
    ];
  }

  Future<List<SidebarEntry>> sidebar() async {
    final rows =
        await _call({'operation': 'sidebar', 'zone': await _deviceZone()})
            as List;
    return [for (final row in rows) SidebarEntry.fromJson(row)];
  }

  Future<Project> createProject(String name, [int? parent]) async => Project(
    await _call({'operation': 'create_project', 'name': name, 'parent': parent})
        as int,
    name,
  );

  Future<void> deleteSidebarEntry(SidebarEntry entry) async {
    if (entry.folder case final int folder) {
      await _call({'operation': 'delete_folder', 'folder': folder});
    } else {
      await _call({
        'operation': 'delete_project',
        'project': entry.project!.id,
      });
    }
  }

  Future<void> createFolder(String name, int? parent) async {
    await _call({'operation': 'create_folder', 'name': name, 'parent': parent});
  }

  Future<void> renameFolder(int folder, String name) async {
    await _call({'operation': 'rename_folder', 'folder': folder, 'name': name});
  }

  Future<void> moveSidebar(int item, SidebarDestination destination) async {
    await _call({
      'operation': 'move_sidebar',
      'item': item,
      'destination': destination.toJson(),
    });
  }

  Future<void> move(
    InboxTask task,
    int project, [
    int? position,
    int? parent,
  ]) async {
    await _call({
      'operation': 'move_task',
      'task': task.key,
      'project': project,
      'position': position,
      'parent': parent,
    });
  }

  Future<void> moveOut(InboxTask task) async {
    await _call({'operation': 'outdent_task', 'task': task.key});
  }

  Future<void> setProjectCompletion(
    Project project,
    CompletionSettings settings,
  ) async {
    await _call({
      'operation': 'set_project_completion',
      'project': project.id,
      'settings': settings.toJson(),
    });
  }

  Future<bool> canRedo() async =>
      await _call({'operation': 'can_redo'}) as bool;
  Future<bool> redo() async =>
      (await _call({'operation': 'redo'}) as Map)['redone'] as bool;

  Future<bool> canUndo() async =>
      await _call({'operation': 'can_undo'}) as bool;

  Future<bool> undo() async {
    final result = await _call({'operation': 'undo'}) as Map;
    return result['undone'] as bool;
  }

  static Future<String?> _deviceZone() async {
    const channel = MethodChannel('theflow/device_timezone');
    try {
      return await channel.invokeMethod<String>('current');
    } on MissingPluginException {
      return null;
    }
  }

  Map<String, String> change(String? original, String value) {
    if ((original ?? '') == value) return {'kind': 'keep'};
    if (value.isEmpty) return {'kind': 'clear'};
    return {'kind': 'set', 'local': value};
  }

  Future<void> renameTask(
    String id,
    String name, {
    Set<int> tags = const {},
    Set<String> newTags = const {},
  }) async {
    await _call({
      'operation': 'rename_task',
      'id': id,
      'name': name,
      'add_tags': tags.toList(),
      'new_tags': newTags.toList(),
    });
  }

  Future<void> deleteTask(String id) async {
    await _call({'operation': 'delete_task', 'id': id});
  }

  Future<void> dropTask(String id) async {
    await _call({
      'operation': 'drop_task',
      'id': id,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> completeProject(int project) async {
    await _call({
      'operation': 'complete_project',
      'project': project,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> editProject(
    Project project,
    String name,
    String due,
    String deferred,
    CompletionSettings settings, {
    Map<String, Object?> repeat = const {'kind': 'keep'},
    String? notes,
  }) async {
    await _call({
      'operation': 'edit_project',
      'repeat': repeat,
      'project': project.id,
      'name': name,
      if (notes != null) 'notes': notes,
      'due': change(project.due, due.trim()),
      'deferred': change(project.deferred, deferred.trim()),
      'zone': project.zone,
      'settings': settings.toJson(),
    });
  }

  Map<String, Object?> _scheduleEdit(
    RepeatOwner task,
    String due,
    String deferred,
    Map<String, Object?> repeat,
  ) {
    return {
      if (task is InboxTask) 'id': task.id,
      if (task is Project) 'project': task.id,
      'zone': task.timezone,
      'due': change(task.due, due.trim()),
      'deferred': change(task.deferred, deferred.trim()),
      'repeat': repeat,
    };
  }

  Future<void> edit(
    InboxTask task,
    String name,
    String due,
    String deferred, {
    Map<String, Object?> repeat = const {'kind': 'keep'},
    Set<int>? tags,
    Set<int> addTags = const {},
    Set<String> newTags = const {},
    CompletionSettings? completion,
    String? notes,
  }) async {
    await _call({
      'operation': 'edit_task',
      'name': name,
      if (notes != null) 'notes': notes,
      'tags': tags?.toList(),
      'add_tags': addTags.toList(),
      'new_tags': newTags.toList(),
      'completion': completion?.toJson(),
      ..._scheduleEdit(task, due, deferred, repeat),
    });
  }

  Future<Map<String, dynamic>?> preview(
    RepeatOwner task,
    String due,
    String deferred,
    Map<String, Object?> repeat, {
    DateTime? at,
  }) async {
    final result =
        await _call({
              'operation': task is Project
                  ? 'preview_project'
                  : 'preview_repeat',
              'at': (at ?? DateTime.now()).toUtc().toIso8601String(),
              ..._scheduleEdit(task, due, deferred, repeat),
            })
            as Map;
    return result['next'] as Map<String, dynamic>?;
  }

  Future<void> complete(String id) async {
    await _call({
      'operation': 'complete',
      'outline': true,
      'id': id,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }
}
