import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'entry_capitalization.dart';

final _noteUrl = RegExp(
  r'''\b(?:message:(?://)?<[^<>\s]+>|(?:https?://|obsidian://|message:)[^\s<>"`]+)''',
  caseSensitive: false,
);
final _trailingPunctuation = RegExp(r'''[.,;:!?']+$''');
final _messageId = RegExp(r'^<[^<>\s@]+@[^<>\s@]+>$');
const _linksChannel = MethodChannel('theflow/web_links');
const _dropChannel = MethodChannel('theflow/note_drops');

Uri? _messageUrl(String text) {
  if (!text.toLowerCase().startsWith('message:')) return null;
  var id = text.substring('message:'.length);
  if (id.startsWith('//')) id = id.substring(2);
  try {
    id = Uri.decodeComponent(id);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
  if (!_messageId.hasMatch(id)) return null;
  // Use the opaque form so URI parsing preserves a case-sensitive Message-ID.
  return Uri(scheme: 'message', path: id);
}

String _linkEnd(String candidate) {
  var text = candidate.replaceFirst(_trailingPunctuation, '');
  for (final (opening, closing) in [('(', ')'), ('[', ']'), ('{', '}')]) {
    final open = opening.allMatches(text).length;
    var close = closing.allMatches(text).length;
    while (close > open && text.endsWith(closing)) {
      text = text.substring(0, text.length - 1);
      close--;
    }
  }
  return text;
}

Iterable<({String text, Uri? url})> _noteParts(String note) sync* {
  final trimmed = note.trim();
  var offset = 0;
  for (final match in _noteUrl.allMatches(note)) {
    final candidate = match[0]!;
    final text = candidate == trimmed ? candidate : _linkEnd(candidate);
    final url = text.toLowerCase().startsWith('message:')
        ? _messageUrl(text)
        : Uri.tryParse(text);
    if (url == null || (url.scheme != 'message' && url.host.isEmpty)) continue;
    // Only navigation links, never commands such as obsidian://new.
    if (url.scheme == 'obsidian' &&
        (url.authority != 'open' || url.path.isNotEmpty)) {
      continue;
    }
    if (match.start > offset) {
      yield (text: note.substring(offset, match.start), url: null);
    }
    yield (text: text, url: url);
    offset = match.start + text.length;
  }
  if (offset < note.length) yield (text: note.substring(offset), url: null);
}

Future<void> _openLink(BuildContext context, Uri url) async {
  try {
    if (await _linksChannel.invokeMethod<bool>('open', url.toString()) ==
        true) {
      return;
    }
  } on PlatformException {
    // Report a failed handoff below.
  } on MissingPluginException {
    // Report a failed handoff below.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Could not open this link.')));
  }
}

class NotePreview extends StatefulWidget {
  const NotePreview(this.note, {super.key});

  final String note;

  @override
  State<NotePreview> createState() => _NotePreviewState();
}

class _NotePreviewState extends State<NotePreview> {
  final _links = <Uri, TapGestureRecognizer>{};
  late List<({String text, Uri? url})> _parts;

  void _readNote() {
    _disposeLinks();
    _parts = _noteParts(widget.note).toList();
    for (final part in _parts) {
      if (part.url case final url?) {
        _links.putIfAbsent(
          url,
          () => TapGestureRecognizer()..onTap = () => _openLink(context, url),
        );
      }
    }
  }

  void _disposeLinks() {
    for (final recognizer in _links.values) {
      recognizer.dispose();
    }
    _links.clear();
  }

  @override
  void initState() {
    super.initState();
    _readNote();
  }

  @override
  void didUpdateWidget(NotePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.note != widget.note) _readNote();
  }

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (_links.isEmpty) {
      return Text(
        widget.note,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Text.rich(
      TextSpan(
        children: [
          for (final part in _parts)
            TextSpan(
              text: part.url?.scheme == 'message' ? 'Open email' : part.text,
              recognizer: _links[part.url],
              mouseCursor: part.url == null ? null : SystemMouseCursors.click,
              style: part.url == null
                  ? null
                  : TextStyle(
                      color: theme.colorScheme.primary,
                      decoration: TextDecoration.underline,
                    ),
            ),
        ],
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

class NoteEditor extends StatefulWidget {
  const NoteEditor({
    super.key,
    required this.note,
    required this.readOnly,
    required this.onChanged,
  });

  final String note;
  final bool readOnly;
  final ValueChanged<String> onChanged;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  static int _lastDropId = 0;
  static final _dropEditors = <_NoteEditorState>[];
  final _dropId = ++_lastDropId;
  final _field = GlobalKey();
  late final _controller = TextEditingController(text: widget.note);
  late final _supportsDrop = switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.iOS => true,
    _ => false,
  };
  Rect? _registeredBounds;

  @override
  void initState() {
    super.initState();
    if (_supportsDrop) {
      _dropEditors.lastOrNull?._clearDropArea();
      _dropEditors.add(this);
      _dropChannel.setMethodCallHandler(_handleDrop);
      WidgetsBinding.instance.addPostFrameCallback(_syncDropArea);
    }
  }

  @override
  void didUpdateWidget(NoteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.note != widget.note && _controller.text != widget.note) {
      _controller.text = widget.note;
    }
  }

  Rect? _dropBounds() {
    if (widget.readOnly || ModalRoute.of(context)?.isCurrent == false) {
      return null;
    }
    final box = _field.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;

    var bounds = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    // The editor can scroll out of the inspector while remaining mounted.
    RenderObject child = box;
    for (var parent = child.parent; parent != null; parent = parent.parent) {
      if (parent.describeApproximatePaintClip(child) case final clip?) {
        bounds = bounds.intersect(
          MatrixUtils.transformRect(parent.getTransformTo(null), clip),
        );
      }
      child = parent;
    }
    return bounds.isEmpty || !bounds.isFinite ? null : bounds;
  }

  void _syncDropArea(Duration _) {
    if (!mounted) return;
    if (_dropEditors.lastOrNull == this) {
      final bounds = _dropBounds();
      if (bounds != _registeredBounds) {
        _registeredBounds = bounds;
        _setDropArea(bounds);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback(_syncDropArea);
  }

  void _clearDropArea() {
    _registeredBounds = null;
    _setDropArea(null);
  }

  Future<void> _setDropArea(Rect? bounds) async {
    try {
      await _dropChannel.invokeMethod<void>('setDropArea', {
        'id': _dropId,
        'bounds': bounds == null
            ? null
            : [bounds.left, bounds.top, bounds.width, bounds.height],
      });
    } on MissingPluginException {
      // Flutter-only runs have no native drop destination.
    }
  }

  Future<void> _handleDrop(MethodCall call) async {
    if (call.method != 'emailDropped' || !mounted || _dropBounds() == null) {
      return;
    }
    final arguments = call.arguments;
    if (arguments is! Map || arguments['id'] != _dropId) return;
    final urls = arguments['urls'];
    if (urls is! List) return;

    final note = _controller.text;
    final existing = {for (final part in _noteParts(note)) ?part.url};
    final added = [
      for (final value in urls.whereType<String>())
        if (_messageUrl(value) case final url? when existing.add(url))
          url.toString(),
    ];
    if (added.isEmpty) return;
    final separator = note.isEmpty || note.endsWith('\n') ? '' : '\n';
    final text = '$note$separator${added.join('\n')}';
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onChanged(text);
  }

  @override
  void dispose() {
    if (_supportsDrop) {
      final wasActive = _dropEditors.lastOrNull == this;
      _dropEditors.remove(this);
      if (wasActive) {
        _clearDropArea();
        _dropChannel.setMethodCallHandler(_dropEditors.lastOrNull?._handleDrop);
      }
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final links = {for (final part in _noteParts(widget.note)) ?part.url};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: initialCapitalization,
          key: _field,
          controller: _controller,
          readOnly: widget.readOnly,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(
            labelText: 'Notes',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
          onChanged: widget.onChanged,
        ),
        for (final link in links)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Tooltip(
              message: 'Open ${link.toString()}',
              child: TextButton.icon(
                onPressed: () => _openLink(context, link),
                icon: Icon(
                  link.scheme == 'message'
                      ? Icons.mail_outline
                      : Icons.open_in_new,
                  size: 15,
                ),
                label: Text(
                  link.scheme == 'message' ? 'Open email' : link.toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
