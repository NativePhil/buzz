import 'package:flutter/material.dart';

import '../../shared/theme/theme.dart';
import '../../shared/widgets/bouncing_dots_indicator.dart';
import 'assistant_stream.dart';
import 'openui_view.dart';

/// The in-progress bot reply: thinking, then tokens, then a program once it
/// parses. The stored message replaces this bubble when it arrives.
class StreamingReplyBubble extends StatelessWidget {
  const StreamingReplyBubble({
    super.key,
    required this.view,
    required this.onReply,
  });

  final AssistantStreamView view;
  final Future<void> Function(String text) onReply;

  @override
  Widget build(BuildContext context) {
    if (!view.visible) return const SizedBox.shrink();
    final program = view.program;
    return Padding(
      key: const Key('assistant-stream'),
      padding: const EdgeInsets.only(
        left: messageAvatarSize + messageAvatarContentGap,
        right: Grid.sm,
        bottom: Grid.half,
      ),
      child: program != null
          ? OpenUiView(root: program, onReply: onReply)
          : view.thinking
          ? _Thinking(key: const Key('assistant-thinking'))
          : Text(view.text, style: context.textTheme.bodyMedium),
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BouncingDotsIndicator(
          color: context.colors.onSurfaceVariant,
          semanticLabel: 'Omni is thinking',
        ),
        const SizedBox(width: Grid.half),
        ExcludeSemantics(
          child: Text(
            'Thinking',
            style: context.textTheme.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
