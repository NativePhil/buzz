import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shared/theme/theme.dart';
import 'openui_program.dart';
import 'rive_slot.dart';

/// Renders a parsed Omni OpenUI program with native widgets.
///
/// [onReply] sends the button's text as the user's next message. A program
/// that failed to parse never reaches this widget.
class OpenUiView extends HookWidget {
  const OpenUiView({super.key, required this.root, required this.onReply});

  final OpenUiNode root;
  final Future<void> Function(String text) onReply;

  @override
  Widget build(BuildContext context) {
    final error = useState<String?>(null);
    final busy = useState(false);

    Future<void> reply(String text) async {
      if (busy.value) return;
      busy.value = true;
      error.value = null;
      try {
        await onReply(text);
      } catch (_) {
        error.value = "Couldn't send that reply.";
      } finally {
        busy.value = false;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NodeView(node: root, onReply: reply, busy: busy.value),
        if (error.value != null)
          Padding(
            padding: const EdgeInsets.only(top: Grid.half),
            child: Text(
              error.value!,
              style: context.textTheme.bodySmall?.copyWith(
                color: context.colors.error,
              ),
            ),
          ),
      ],
    );
  }
}

class _NodeView extends StatelessWidget {
  const _NodeView({
    required this.node,
    required this.onReply,
    required this.busy,
  });

  final OpenUiNode node;
  final Future<void> Function(String text) onReply;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return switch (node.name) {
      'Stack' => _StackView(node: node, onReply: onReply, busy: busy),
      'Card' => _CardView(node: node, onReply: onReply, busy: busy),
      'Table' => _TableView(node: node),
      'Steps' => _StepsView(node: node),
      'Citation' => _CitationView(node: node),
      'MemoryCard' => _MemoryCardView(node: node),
      'RiveAnimation' => _RiveView(node: node),
      'Chart' => _ChartView(node: node),
      _ => const SizedBox.shrink(),
    };
  }
}

class _StackView extends StatelessWidget {
  const _StackView({
    required this.node,
    required this.onReply,
    required this.busy,
  });

  final OpenUiNode node;
  final Future<void> Function(String text) onReply;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final children = (node.props['children']! as List).cast<OpenUiNode>();
    final row = node.props['direction'] == 'row';
    final tiles = [
      for (final child in children)
        _NodeView(node: child, onReply: onReply, busy: busy),
    ];
    if (row) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(width: Grid.half),
            Flexible(child: tiles[i]),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(height: Grid.half),
          tiles[i],
        ],
      ],
    );
  }
}

class _CardView extends StatelessWidget {
  const _CardView({
    required this.node,
    required this.onReply,
    required this.busy,
  });

  final OpenUiNode node;
  final Future<void> Function(String text) onReply;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final action = node.props['actions'];
    return _Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            node.props['title']! as String,
            style: context.textTheme.titleSmall,
          ),
          const SizedBox(height: Grid.quarter),
          Text(
            node.props['body']! as String,
            style: context.textTheme.bodyMedium,
          ),
          if (action is OpenUiAction)
            Padding(
              padding: const EdgeInsets.only(top: Grid.half),
              child: _ActionButton(
                action: action,
                onReply: onReply,
                busy: busy,
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.action,
    required this.onReply,
    required this.busy,
  });

  final OpenUiAction action;
  final Future<void> Function(String text) onReply;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    if (action.isReply) {
      final label = action.value.isEmpty ? 'Reply' : action.value;
      return FilledButton(
        onPressed: busy ? null : () => onReply(action.value),
        child: Text(label, overflow: TextOverflow.ellipsis),
      );
    }
    if (!action.isLink) return const SizedBox.shrink();
    return OutlinedButton(
      onPressed: busy
          ? null
          : () {
              final uri = Uri.tryParse(action.value);
              if (uri == null) return;
              launchUrl(uri, mode: LaunchMode.externalApplication);
            },
      child: const Text('Open link'),
    );
  }
}

class _TableView extends StatelessWidget {
  const _TableView({required this.node});
  final OpenUiNode node;

  @override
  Widget build(BuildContext context) {
    final columns = (node.props['columns']! as List).cast<String>();
    final rows = (node.props['rows']! as List).cast<List<dynamic>>();
    final style = context.textTheme.bodySmall;
    return _Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            node.props['title']! as String,
            style: context.textTheme.titleSmall,
          ),
          const SizedBox(height: Grid.half),
          Table(
            children: [
              TableRow(
                children: [
                  for (final column in columns)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Grid.quarter),
                      child: Text(
                        column,
                        style: style?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
              for (final row in rows)
                TableRow(
                  children: [
                    for (var i = 0; i < columns.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: Grid.quarter,
                        ),
                        child: Text(
                          i < row.length ? '${row[i]}' : '',
                          style: style,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepsView extends StatelessWidget {
  const _StepsView({required this.node});
  final OpenUiNode node;

  @override
  Widget build(BuildContext context) {
    final steps = (node.props['steps']! as List).cast<String>();
    return _Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            node.props['title']! as String,
            style: context.textTheme.titleSmall,
          ),
          const SizedBox(height: Grid.half),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Grid.quarter),
              child: Text(
                '${i + 1}. ${steps[i]}',
                style: context.textTheme.bodyMedium,
              ),
            ),
        ],
      ),
    );
  }
}

class _CitationView extends StatelessWidget {
  const _CitationView({required this.node});
  final OpenUiNode node;

  @override
  Widget build(BuildContext context) {
    final sources = (node.props['sources']! as List).cast<Map>();
    return Semantics(
      container: true,
      label: 'Sources',
      child: Wrap(
        spacing: Grid.half,
        runSpacing: Grid.quarter,
        children: [
          for (final source in sources)
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text('${source['label']} · ${source['memory']}'),
            ),
        ],
      ),
    );
  }
}

class _MemoryCardView extends StatelessWidget {
  const _MemoryCardView({required this.node});
  final OpenUiNode node;

  @override
  Widget build(BuildContext context) {
    return _Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            node.props['title']! as String,
            style: context.textTheme.titleSmall,
          ),
          const SizedBox(height: Grid.quarter),
          Text(
            node.props['body']! as String,
            style: context.textTheme.bodyMedium,
          ),
          const SizedBox(height: Grid.quarter),
          Text(
            'Memory ${node.props['memory']}',
            style: context.textTheme.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _RiveView extends StatelessWidget {
  const _RiveView({required this.node});
  final OpenUiNode node;

  @override
  Widget build(BuildContext context) {
    final values = node.props['values'];
    final request = OmniRiveRequest(
      asset: node.props['asset']! as String,
      stateMachine: node.props['stateMachine']! as String,
      label: node.props['label']! as String,
      values: values is Map ? values.cast<String, Object?>() : const {},
    );
    final custom = OmniRiveHost.build;
    if (custom != null) return custom(context, request);
    return Semantics(
      label: request.label,
      child: Text(request.label, style: context.textTheme.bodyMedium),
    );
  }
}

class _ChartView extends StatelessWidget {
  const _ChartView({required this.node});
  final OpenUiNode node;

  @override
  Widget build(BuildContext context) {
    final labels = (node.props['labels']! as List).cast<String>();
    final values = (node.props['values']! as List).cast<num>();
    final peak = values.fold<num>(0, (max, value) => value > max ? value : max);
    return _Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            node.props['title']! as String,
            style: context.textTheme.titleSmall,
          ),
          const SizedBox(height: Grid.half),
          for (var i = 0; i < labels.length; i++)
            _Bar(
              label: labels[i],
              value: i < values.length ? values[i] : 0,
              fraction: peak == 0
                  ? 0
                  : ((i < values.length ? values[i] : 0) / peak)
                        .clamp(0, 1)
                        .toDouble(),
            ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.value,
    required this.fraction,
  });

  final String label;
  final num value;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label $value',
      child: Padding(
        padding: const EdgeInsets.only(bottom: Grid.half),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$label  $value', style: context.textTheme.bodySmall),
            const SizedBox(height: Grid.quarter),
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.sm),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: Grid.half,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(Grid.sm), child: child),
    );
  }
}
