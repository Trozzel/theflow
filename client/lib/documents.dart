import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_store.dart';

const _channel = MethodChannel('theflow/documents');
bool get documentsSupported => Platform.isMacOS || Platform.isIOS;

// Separate from the synced journal. UUIDs survive task moves and Undo.
class TaskDocuments {
  TaskDocuments(InboxStore store) : root = Directory('${store.path}.documents');

  final Directory root;
  static final _uuid = RegExp(
    r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$',
  );
  static final _supported = RegExp(r'\.(pdf|docx?)$', caseSensitive: false);

  Directory _folder(String id) {
    if (!_uuid.hasMatch(id)) throw ArgumentError('Invalid task ID');
    return Directory('${root.path}/$id');
  }

  Future<File> attach(String id, File source) async {
    final name = source.uri.pathSegments.last;
    if (!_supported.hasMatch(name) ||
        await FileSystemEntity.type(source.path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw StateError('Choose a PDF, DOC, or DOCX file.');
    }
    final folder = await _folder(id).create(recursive: true);
    // Each copy has a distinct location even when two names are identical.
    final slot = await folder.createTemp('copy-');
    try {
      final pending = await source.copy('${slot.path}/.import');
      return await pending.rename('${slot.path}/$name');
    } catch (_) {
      await slot.delete(recursive: true);
      rethrow;
    }
  }

  Future<List<File>> list(String? id) async {
    final folder = id == null ? root : _folder(id);
    if (!await folder.exists()) return [];
    final files = <File>[];
    await for (final item in folder.list(recursive: true, followLinks: false)) {
      if (item is File && _supported.hasMatch(item.path)) files.add(item);
    }
    files.sort(
      (a, b) => a.uri.pathSegments.last.toLowerCase().compareTo(
        b.uri.pathSegments.last.toLowerCase(),
      ),
    );
    return files;
  }
}

Future<void> showDocuments(
  BuildContext context,
  InboxStore store, {
  String? taskId,
}) => showDialog<void>(
  context: context,
  builder: (dialog) => AlertDialog(
    title: Text(taskId == null ? 'Local documents' : 'Attachments'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: DocumentList(store: store, taskId: taskId),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialog),
        child: const Text('Close'),
      ),
    ],
  ),
);

class DocumentList extends StatefulWidget {
  const DocumentList({
    super.key,
    required this.store,
    this.taskId,
    this.allowAdd = false,
  });
  final InboxStore store;
  final String? taskId;
  final bool allowAdd;

  @override
  State<DocumentList> createState() => _DocumentListState();
}

class _DocumentListState extends State<DocumentList> {
  static final changes = ValueNotifier(0);
  late final documents = TaskDocuments(widget.store);
  late final String? taskId = widget.taskId;
  List<File> files = [];
  String? error;
  bool working = false;

  @override
  void initState() {
    super.initState();
    changes.addListener(update);
    update();
  }

  @override
  void dispose() {
    changes.removeListener(update);
    super.dispose();
  }

  Future<void> update([Future<void> Function()? change]) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await change?.call();
      if (!mounted) return;
      int revision;
      do {
        revision = changes.value;
        files = await documents.list(taskId);
      } while (mounted && changes.value != revision);
    } on StateError catch (e) {
      error = e.message;
    } on FileSystemException {
      error =
          'Could not access the document. Check file access and free space.';
    } on PlatformException catch (e) {
      error = e.message ?? 'Could not open the document.';
    } on MissingPluginException {
      error = 'Document support requires an updated app build.';
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> add() async {
    final path = await _channel.invokeMethod<String>('pick');
    if (path != null) {
      await documents.attach(taskId!, File(path));
      changes.value++;
    }
  }

  Future<void> remove(File file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove attachment?'),
        content: Text(
          'Delete the copy of “${file.uri.pathSegments.last}” on this device? This cannot be undone. The original file stays where it is.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await file.delete();
      await file.parent.delete();
      changes.value++;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.allowAdd)
        TextButton.icon(
          icon: const Icon(Icons.attach_file, size: 18),
          onPressed: working ? null : () => update(add),
          label: const Text('Attach document'),
        ),
      Text(
        widget.taskId == null
            ? 'Copies on this device, including files from deleted tasks. These files do not sync.'
            : 'PDF, DOC, DOCX · This device only',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      if (files.isEmpty && !working && !widget.allowAdd)
        const Text('No documents'),
      for (final file in files)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            file.path.toLowerCase().endsWith('.pdf')
                ? Icons.picture_as_pdf_outlined
                : Icons.description_outlined,
          ),
          title: Text(
            file.uri.pathSegments.last,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: working
              ? null
              : () => update(() async {
                  if (await _channel.invokeMethod<bool>('preview', file.path) !=
                      true) {
                    throw StateError(
                      'Preview is unavailable for this document.',
                    );
                  }
                }),
          trailing: IconButton(
            tooltip: 'Remove attachment',
            onPressed: working ? null : () => update(() => remove(file)),
            icon: const Icon(Icons.close, size: 18),
          ),
        ),
      if (error case final message?)
        Text(
          message,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
}
