import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:collection/collection.dart';

import 'dart:math' as math;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/material.dart' hide Action;
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/login_field.dart';
import 'package:modori/features/chat/presentation/native_blocks.dart';

const catalogId = 'https://modori.local/catalog/v1';
typedef SendAction = Future<void> Function(String action, Map<String, dynamic> values);

/// A saved screen is the initial state of one A2UI 1.0 surface. Only translate
/// the short binding syntax in properties, never the user's data or templates.
Map<String, Object?> surfaceMessage(Map doc) {
  Object? property(Object? x) {
    if (x is List) return x.map(property).toList();
    if (x is! Map) return x;
    if (x.length == 1 && x['path'] is String) return {'@path': x['path']};
    return <String, Object?>{for (final e in x.entries) e.key as String: property(e.value)};
  }

  final root = doc['root'] ?? 'root';
  final nodes = doc['components'] as List;
  if (nodes.isEmpty || nodes.length > 512 || !nodes.any((n) => n['id'] == root)) throw const FormatException();
  return {
    'version': '1.0',
    'createSurface': {
      'surfaceId': doc['id'],
      'catalogId': catalogId,
      'dataModel': doc['data'] ?? {},
      'components': [
        if (root != 'root')
          {
            'id': 'root',
            'component': 'Column',
            'children': [root],
          },
        for (final node in nodes) property(node),
      ],
    },
  };
}

/// Without [send] a surface only shows its content: no field can be filled in
/// and no button pressed.
class ModoriSurface extends StatefulWidget {
  const ModoriSurface(this.messages, {super.key, this.server = '', this.send});
  final List<Map<String, Object?>> messages;
  final String server;
  final SendAction? send;
  @override
  State<ModoriSurface> createState() => _ModoriSurfaceState();
}

class _ModoriSurfaceState extends State<ModoriSurface> {
  late final processor = MessageProcessor<ComponentImplementation>(catalogs: [_catalog(widget.server)]);
  bool valid = false;
  bool sending = false;
  @override
  void initState() {
    super.initState();
    processor.model.onAction.subscribe((a) async {
      final send = widget.send;
      if (!mounted || send == null || sending) return;
      setState(() => sending = true);
      try {
        await send(a.name, a.context);
      } catch (_) {
        if (mounted) showNotice(context, '처리하지 못했어요. 다시 시도해 주세요.');
      } finally {
        if (mounted) setState(() => sending = false);
      }
    });
    try {
      processor.processMessages(widget.messages);
      valid = processor.model.allSurfaces.length == 1;
    } catch (_) {
      valid = false;
    }
  }

  @override
  void didUpdateWidget(ModoriSurface old) {
    super.didUpdateWidget(old);
    if (identical(widget.messages, old.messages) || !valid) return;
    final create = widget.messages.first['createSurface'] as Map?;
    final prior = (old.messages.first['createSurface'] as Map?)?['dataModel'] as Map?;
    if (create == null || prior == null) return;
    final data = create['dataModel'] as Map;
    processor.processMessages([
      for (final key in {...prior.keys, ...data.keys})
        if (!const DeepCollectionEquality().equals(prior[key], data[key]))
          {
            'version': '1.0',
            'updateDataModel': {
              'surfaceId': create['surfaceId'],
              'path': '/${key.toString().replaceAll('~', '~0').replaceAll('/', '~1')}',
              'value': data[key],
            },
          },
    ]);
  }

  @override
  void dispose() {
    processor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!valid) return const Text('화면 구성을 읽지 못했어요.');
    return _ActionsEnabled(
      enabled: widget.send != null && !sending,
      busy: sending,
      child: Resize(
        child: Form(child: A2uiSurface(surface: processor.model.allSurfaces.single)),
      ),
    );
  }
}

class _ActionsEnabled extends InheritedWidget {
  const _ActionsEnabled({required this.enabled, required this.busy, required super.child});
  final bool enabled, busy;
  @override
  bool updateShouldNotify(_ActionsEnabled old) => old.enabled != enabled || old.busy != busy;
}

const _native = {
  'Heading': 'heading',
  'Text': 'text',
  'Table': 'table',
  'BarChart': 'bar_chart',
  'LineChart': 'line_chart',
  'Progress': 'progress',
  'Checklist': 'checklist',
  'KeyValue': 'key_value',
  'Divider': 'divider',
};
const _groups = {'Column', 'Row', 'List', 'Card', 'Tabs', 'ButtonGroup', 'Reveal'};
CatalogImplementation _catalog(String server) {
  final props = {
    for (final key in [
      'text',
      'label',
      'value',
      'title',
      'key',
      'labels',
      'values',
      'columns',
      'rows',
      'nodes',
      'edges',
      'align',
      'unit',
      'options',
      'items',
      'file',
      'alt',
      'files',
      'variant',
      'keyboard',
      'required',
    ])
      key: CommonSchemasV1.dynamicValue,
    'action': Schema.fromMap({r'$ref': r'common_types.json#/$defs/Action'}),
  };
  return CatalogImplementation(
    id: catalogId,
    protocolVersion: A2uiProtocolVersion.v1_0,
    components: [
      for (final name in {
        ..._native.keys,
        ..._groups,
        'Button',
        'TextField',
        'Select',
        'ChoicePicker',
        'Toggle',
        'Date',
        'PieChart',
        'Diagram',
        'Tag',
        'Badge',
        'Empty',
        'Image',
        'Gallery',
      })
        ComponentImplementation(
          name: name,
          schema: Schema.object(
            properties: {
              ...props,
              if (_groups.contains(name)) 'children': Schema.fromMap({r'$ref': r'common_types.json#/$defs/ChildList'}),
            },
          ),
          builder: (context, node, p, buildChild) {
            final theme = Theme.of(context), colors = context.palette;
            final label = p.string('label') ?? p.string('text') ?? '';
            final value = p.string('value') ?? '';
            final binding = p.writable('value');
            final act = p.action('action');
            final state = context.dependOnInheritedWidgetOfExactType<_ActionsEnabled>();
            final enabled = state?.enabled == true;
            final editable = enabled && binding != null;
            final variant = p.string('variant'), required = p.boolean('required') ?? false;
            Future<void> fire() async {
              if (!enabled || act == null) return;
              try {
                await act();
              } on A2uiDataError {
                if (context.mounted) showNotice(context, '입력 값을 확인해 주세요.');
              }
            }

            void write(Object? v, {bool submit = true}) {
              try {
                binding?.set(v);
                if (submit) fire();
              } on A2uiDataError {
                showNotice(context, '저장할 수 없는 항목이에요.');
              }
            }

            final children = p.children('children');
            List<Widget> buildAll() => [for (final child in children) buildChild(child)];
            final labels = p.list('labels').map((e) => '$e').toList();
            final values = p.list('values').whereType<num>().where((e) => e.isFinite).toList();
            final decoration = InputDecoration(
              labelText: label,
              filled: true,
              fillColor: colors.inputFill,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            );
            switch (name) {
              case 'Card':
              case 'Column':
                final column = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: buildAll(),
                );
                return name == 'Column' ? column : SoftCard(padding: const EdgeInsets.all(16), child: column);
              case 'List':
                return ListView.separated(
                  primary: false,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: children.length,
                  itemBuilder: (_, i) => buildChild(children[i]),
                  separatorBuilder: (_, _) => Divider(color: colors.line),
                );
              case 'Row':
                return LayoutBuilder(
                  builder: (_, size) => size.maxWidth < children.length * 122
                      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: buildAll())
                      : Row(spacing: 10, children: [for (final child in buildAll()) Expanded(child: child)]),
                );
              case 'ButtonGroup':
                return Wrap(spacing: 8, runSpacing: 6, children: buildAll());
              case 'Tabs':
                return _Tabs(labels: labels, children: buildAll());
              case 'Button':
                // The nearest form holds the fields this button sends.
                final press = enabled && act != null
                    ? () {
                        if (Form.maybeOf(context)?.validate() ?? true) fire();
                      }
                    : null;
                if (variant == 'choice') return OutlinedButton(onPressed: press, child: Text(label));
                return MetaData(
                  metaData: TapImpact.confirm,
                  child: FilledButton(
                    onPressed: press,
                    child: DialogActionLabel(label, busy: state?.busy == true),
                  ),
                );
              case 'Reveal':
                return _Reveal(label: label, enabled: enabled, children: buildAll());
              case 'ChoicePicker':
                return _ChoicePicker(
                  label: label,
                  options: [
                    for (final o in p.list('options').whereType<Map>())
                      if (o['value'] case final Object v) (label: '${o['label'] ?? v}', value: v),
                  ],
                  selected: switch (p.value('value')) {
                    final List list => list.nonNulls.toList(),
                    null || '' => const [],
                    final one => [one],
                  },
                  multiple: variant == 'multipleSelection',
                  required: required,
                  onChanged: editable ? (v) => write(v, submit: false) : null,
                );
              case 'Toggle':
                return SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(label),
                  value: p.boolean('value') ?? false,
                  onChanged: editable ? write : null,
                );
              case 'Select':
                final options = p.list('options').map((s) => '$s').toSet();
                return DropdownButtonFormField<String>(
                  key: ValueKey(value),
                  initialValue: options.contains(value) ? value : null,
                  isExpanded: true,
                  decoration: decoration,
                  items: [
                    for (final o in options)
                      DropdownMenuItem(
                        value: o,
                        child: Text(o, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: editable ? write : null,
                );
              case 'Date':
                return _DateField(
                  label: label,
                  value: value,
                  required: required,
                  onPressed: !editable
                      ? null
                      : () async {
                          final first = DateTime(1900), last = DateTime(2200);
                          final date = DateTime.tryParse(value) ?? DateTime.now();
                          final pick = await showDatePicker(
                            context: context,
                            initialDate: date.isBefore(first) || date.isAfter(last) ? DateTime.now() : date,
                            firstDate: first,
                            lastDate: last,
                          );
                          if (pick != null && context.mounted) write(pick.toIso8601String().split('T').first);
                        },
                );
              case 'TextField':
                return EntryField(
                  label: label,
                  initial: value,
                  enabled: editable,
                  // The hub says what is secret. The app never guesses it from a name.
                  obscured: variant == 'obscured',
                  latin: p.string('keyboard') == 'latin',
                  multiline: variant == 'longText',
                  required: required,
                  maxLength: 32000,
                  onChanged: (s) => write(s, submit: false),
                  onSubmitted: act == null ? null : write,
                );
              case 'Badge':
              case 'Tag':
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    decoration: ShapeDecoration(shape: const StadiumBorder(), color: name == 'Badge' ? colors.link : colors.selected),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(color: name == 'Badge' ? theme.colorScheme.onPrimary : colors.text),
                    ),
                  ),
                );
              case 'Empty':
                return _empty(label);
              case 'Image':
              case 'Gallery':
                final files = (name == 'Image' ? [p.value('file')] : p.list('files')).whereType<String>().where(
                  (s) => RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(s),
                );
                if (files.isEmpty || server.isEmpty) return _empty(p.string('alt') ?? '사진이 없어요');
                final images = [
                  for (final id in files)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image(
                        image: ResizeImage(
                          HubImage(fileUri(server, id).toString()),
                          width: 768,
                          height: 768,
                          policy: ResizeImagePolicy.fit,
                        ),
                        semanticLabel: p.string('alt'),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => _empty('사진을 불러오지 못했어요'),
                      ),
                    ),
                ];
                return AspectRatio(aspectRatio: 1.6, child: images.length == 1 ? images.first : PageView(children: images));
              case 'Table':
                final columns = p.list('columns').map((e) => '$e').toList();
                if (columns.isEmpty) return _empty(label);
                return catalogBlock(context, {
                  'type': 'table',
                  'columns': columns,
                  'align': p.list('align').whereType<String>().toList(),
                  'rows': [
                    for (final row in p.list('rows').whereType<List>()) [for (int i = 0; i < columns.length; i++) row.elementAtOrNull(i)],
                  ],
                });
              case 'Diagram':
                final nodes = p.list('nodes');
                if (nodes.isEmpty) return _empty(label);
                return catalogBlock(context, {
                  'type': 'diagram',
                  'nodes': nodes,
                  'edges': p.list('edges'),
                  'title': ?p.string('title'),
                });
              case 'PieChart':
              case 'BarChart':
              case 'LineChart':
                if (values.isEmpty || labels.length != values.length) return _empty(label);
                if (name == 'PieChart') return _Pie(labels, values, p.string('unit') ?? '');
                return catalogBlock(context, {
                  'type': _native[name],
                  'labels': labels,
                  'values': values,
                  'unit': p.string('unit') ?? '',
                  'title': p.string('title'),
                });
              case 'Checklist':
                return catalogBlock(context, {
                  'type': 'checklist',
                  'items': [
                    for (final item in p.list('items').whereType<Map>()) {'text': '${item['text'] ?? ''}', 'done': item['done'] == true},
                  ],
                });
              default:
                return catalogBlock(context, {
                  'type': _native[name],
                  'text': label,
                  'key': p.string('key') ?? label,
                  'label': label,
                  'value': name == 'Progress' ? (p.number('value') ?? 0).clamp(0, 100) : value,
                });
            }
          },
        ),
    ],
  );
}

Widget _empty(String label) => Padding(
  padding: const EdgeInsets.all(22),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [const Icon(Icons.inbox_outlined), const SizedBox(height: 8), Text(label.isEmpty ? '표시할 내용이 없어요' : label)],
  ),
);

class _Reveal extends StatefulWidget {
  const _Reveal({required this.label, required this.enabled, required this.children});
  final String label;
  final bool enabled;
  final List<Widget> children;
  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> {
  final node = FocusNode(canRequestFocus: false, skipTraversal: true);
  bool open = false;

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  void show() {
    Resize.next(context);
    setState(() => open = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) node.traversalDescendants.firstOrNull?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!open) return TextButton(onPressed: widget.enabled ? show : null, child: Text(widget.label));
    return Focus(
      focusNode: node,
      // Its own form, so an empty answer here never blocks the buttons beside it.
      child: Form(
        child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Motion.of(context, Motion.standard),
            builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
            child: SoftCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: widget.children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Option = ({String label, Object value});

class _ChoicePicker extends StatelessWidget {
  const _ChoicePicker({
    required this.label,
    required this.options,
    required this.selected,
    required this.multiple,
    required this.required,
    required this.onChanged,
  });
  final String label;
  final List<_Option> options;
  final List<Object> selected;
  final bool multiple, required;
  final ValueChanged<Object>? onChanged;

  @override
  Widget build(BuildContext context) => FormField<List<Object>>(
    initialValue: selected,
    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
    validator: (v) => required && (v ?? const []).isEmpty ? '골라 주세요' : null,
    builder: (field) {
      void toggle(Object value) {
        final next = [if (multiple) ...selected.where((v) => v != value), if (!selected.contains(value)) value];
        field.didChange(next);
        onChanged!(multiple ? next : next.firstOrNull ?? '');
      }

      return LabeledInput(
        label: label.isEmpty ? null : label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in options)
                  FilterChip(
                    label: Text(o.label),
                    // One step above the card it lies on, which is all that shows in dark mode.
                    color: WidgetStateProperty.resolveWith(
                      (st) => st.contains(WidgetState.selected) ? context.palette.selected : context.palette.circle,
                    ),
                    selected: selected.contains(o.value),
                    onSelected: onChanged == null ? null : (_) => toggle(o.value),
                  ),
              ],
            ),
            if (field.errorText case final error?) _FieldError(error),
          ],
        ),
      );
    },
  );
}

class _DateField extends StatelessWidget {
  const _DateField({required this.label, required this.value, required this.required, required this.onPressed});
  final String label, value;
  final bool required;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FormField<String>(
    validator: (_) => required && value.isEmpty ? '골라 주세요' : null,
    builder: (field) => LabeledInput(
      label: label,
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onPressed,
          child: InputDecorator(
            decoration: InputDecoration(
              suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
              errorText: value.isEmpty ? field.errorText : null,
            ),
            child: Text(value.isEmpty ? '날짜 고르기' : value, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ),
      ),
    ),
  );
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.palette.danger));
}

class _Tabs extends StatefulWidget {
  const _Tabs({required this.labels, required this.children});
  final List<String> labels;
  final List<Widget> children;
  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  int selected = 0;
  @override
  Widget build(BuildContext context) {
    final children = widget.children;
    if (children.isEmpty) return _empty('');
    final index = math.min(selected, children.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (int i = 0; i < children.length; i++)
              ChoiceChip(
                label: Text(widget.labels.elementAtOrNull(i) ?? '${i + 1}'),
                selected: index == i,
                onSelected: (_) => setState(() => selected = i),
              ),
          ],
        ),
        children[index],
      ],
    );
  }
}

class _Pie extends StatelessWidget {
  const _Pie(this.labels, this.values, this.unit);
  final List<String> labels;
  final List<num> values;
  final String unit;
  @override
  Widget build(BuildContext context) {
    final colors = [context.palette.link, context.palette.done, context.palette.needsInput, context.palette.progress];
    final total = values.fold<double>(0, (s, v) => s + math.max(0, v));
    if (total <= 0) return _empty('');
    return Column(
      spacing: 12,
      children: [
        SizedBox.square(dimension: 128, child: CustomPaint(painter: _PiePainter([for (final v in values) math.max(0, v) / total], colors))),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (final (i, label) in labels.indexed)
              Text('● $label  ${values[i]}$unit', style: TextStyle(color: colors[i % colors.length])),
          ],
        ),
      ],
    );
  }
}

class _PiePainter extends CustomPainter {
  _PiePainter(this.parts, this.colors);
  final List<double> parts;
  final List<Color> colors;
  @override
  void paint(Canvas canvas, Size size) {
    double angle = -math.pi / 2;
    final box = (Offset.zero & size).deflate(11);
    for (final (i, value) in parts.indexed) {
      final arc = value * math.pi * 2;
      canvas.drawArc(
        box,
        angle,
        arc,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 21
          ..color = colors[i % colors.length],
      );
      angle += arc;
    }
  }

  @override
  bool shouldRepaint(_PiePainter old) => old.parts != parts || old.colors != colors;
}
