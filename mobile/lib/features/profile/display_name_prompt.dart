import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/hosted/hosted_environment.dart';
import '../../shared/hosted/hosted_flow.dart';
import '../../shared/hosted/hosted_flow_provider.dart';
import '../../shared/theme/theme.dart';
import 'profile_provider.dart';

/// Whether the signed-in person still has no display name.
///
/// A failed profile read is not treated as "no name": the prompt waits until
/// the read succeeds. The hosted profile sheet, when it is already open, owns
/// that step.
bool shouldPromptForDisplayName({
  required bool hydrated,
  required String? displayName,
  required bool hostedProfileSheetOpen,
}) {
  if (!hydrated || hostedProfileSheetOpen) return false;
  return displayName == null || displayName.trim().isEmpty;
}

/// First-run sheet that asks for a name before the timeline shows an npub.
class DisplayNamePrompt extends HookConsumerWidget {
  const DisplayNamePrompt({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final hostedOpen =
        HostedEnvironment.enabled &&
        ref.watch(hostedFlowProvider).stage == HostedFlowStage.profile;
    final show = shouldPromptForDisplayName(
      hydrated: profile.hasValue,
      displayName: profile.asData?.value?.displayName,
      hostedProfileSheetOpen: hostedOpen,
    );
    if (!show) return const SizedBox.shrink();
    return DisplayNamePromptForm(
      onSave: (name) =>
          ref.read(profileProvider.notifier).updateDisplayName(name),
    );
  }
}

/// The name field and save button. [onSave] publishes the kind-0 profile.
class DisplayNamePromptForm extends HookWidget {
  const DisplayNamePromptForm({super.key, required this.onSave});

  final Future<void> Function(String name) onSave;

  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController();
    final typed = useState('');
    final busy = useState(false);
    final error = useState<String?>(null);
    final trimmed = typed.value.trim();
    final canSave = trimmed.isNotEmpty && trimmed.length <= 100 && !busy.value;

    Future<void> save() async {
      if (!canSave) return;
      busy.value = true;
      error.value = null;
      try {
        await onSave(trimmed);
      } catch (_) {
        error.value = "Couldn't save your name. Try again.";
      } finally {
        busy.value = false;
      }
    }

    return Material(
      color: context.colors.scrim.withValues(alpha: 0.45),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              margin: const EdgeInsets.all(Grid.gutter),
              child: Padding(
                padding: const EdgeInsets.all(Grid.gutter),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'What should people call you?',
                      style: context.textTheme.titleMedium,
                    ),
                    const SizedBox(height: Grid.half),
                    Text(
                      'Your messages show a shortened key until you set a name.',
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: Grid.sm),
                    TextField(
                      key: const Key('display-name-field'),
                      controller: name,
                      autofocus: true,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Name'),
                      onChanged: (value) => typed.value = value,
                      onSubmitted: (_) => save(),
                    ),
                    if (error.value != null) ...[
                      const SizedBox(height: Grid.half),
                      Text(
                        error.value!,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: context.colors.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: Grid.sm),
                    Semantics(
                      button: true,
                      label: 'Save display name',
                      child: FilledButton(
                        key: const Key('display-name-save'),
                        onPressed: canSave ? save : null,
                        child: const Text('Continue'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
