import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/relay/relay.dart';
import '../../shared/theme/theme.dart';
import 'tool_approval.dart';
import 'tool_approval_provider.dart';

/// Title, summary, risk, and Approve / Deny for one tool call.
class ToolApprovalCard extends HookConsumerWidget {
  const ToolApprovalCard({super.key, required this.request});

  final ToolApprovalRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(toolApprovalDecisionProvider(request));
    final local = useState<String?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    final decision = local.value ?? remote;

    Future<void> choose(String next) async {
      if (busy.value || decision != null) return;
      busy.value = true;
      error.value = null;
      try {
        await ref.read(toolApprovalPublisherProvider)(request, next);
        local.value = next;
      } catch (_) {
        error.value = "Couldn't send that decision. Try again.";
      } finally {
        busy.value = false;
      }
    }

    return Semantics(
      container: true,
      label: 'Approval needed: ${request.title}',
      child: DecoratedBox(
        key: const Key('tool-approval-card'),
        decoration: BoxDecoration(
          color: context.colors.surfaceContainer,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: context.colors.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Grid.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(request.title, style: context.textTheme.titleSmall),
              const SizedBox(height: Grid.quarter),
              Text(request.summary, style: context.textTheme.bodyMedium),
              const SizedBox(height: Grid.half),
              Text(
                '${request.tool} · Risk: ${request.risk}',
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Grid.sm),
              if (decision != null)
                Text(
                  decision == 'approve' ? 'Approved' : 'Denied',
                  key: const Key('tool-approval-decision'),
                  style: context.textTheme.titleSmall,
                )
              else
                Row(
                  children: [
                    FilledButton(
                      key: const Key('tool-approval-approve'),
                      onPressed: busy.value ? null : () => choose('approve'),
                      child: const Text('Approve'),
                    ),
                    const SizedBox(width: Grid.half),
                    OutlinedButton(
                      key: const Key('tool-approval-deny'),
                      onPressed: busy.value ? null : () => choose('deny'),
                      child: const Text('Deny'),
                    ),
                  ],
                ),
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
          ),
        ),
      ),
    );
  }
}

/// Signs and publishes the response. Tests replace this.
final toolApprovalPublisherProvider =
    Provider<
      Future<void> Function(ToolApprovalRequest request, String decision)
    >((ref) {
      return (request, decision) async {
        final config = ref.read(relayConfigProvider);
        final relay = SignedEventRelay(
          session: ref.read(relaySessionProvider.notifier),
          nsec: config.nsec,
        );
        final response = buildToolApprovalResponse(
          request: request,
          decision: decision,
        );
        await relay.submit(
          kind: toolApprovalResponseKind,
          content: response.content,
          tags: response.tags,
        );
      };
    });
