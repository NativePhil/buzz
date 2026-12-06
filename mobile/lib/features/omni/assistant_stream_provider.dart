import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/relay/relay.dart';
import '../channels/channel_management_provider.dart';
import '../channels/channel_messages_provider.dart';
import 'assistant_stream.dart';

/// Ephemeral kind-29009 frames for one channel, keyed by the user event id
/// they answer, then by sequence.
class GenuiFramesNotifier extends Notifier<Map<String, Map<int, String>>> {
  GenuiFramesNotifier(this.channelId);

  final String channelId;

  @override
  Map<String, Map<int, String>> build() {
    ref.watch(relaySessionProvider);
    final session = ref.read(relaySessionProvider.notifier);
    var disposed = false;
    void Function()? stop;
    ref.onDispose(() {
      disposed = true;
      stop?.call();
    });
    final since = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    session
        .subscribe(
          NostrFilter(
            kinds: const [EventKind.genuiFrame],
            tags: {
              '#h': [channelId],
            },
            since: since,
          ),
          (event) {
            if (disposed || !ref.mounted) return;
            final frame = _frame(event);
            if (frame == null) return;
            final next = {
              for (final entry in state.entries)
                entry.key: Map<int, String>.of(entry.value),
            };
            final seqs = next[frame.$1] ?? <int, String>{};
            seqs[frame.$2] = frame.$3;
            next[frame.$1] = seqs;
            state = next;
          },
        )
        .then((unsubscribe) {
          if (disposed) {
            unsubscribe();
            return;
          }
          stop = unsubscribe;
        })
        .catchError((Object error) {
          debugPrint(
            '[GenuiFrames] subscription failed for $channelId: $error',
          );
        });
    return const {};
  }
}

final genuiFramesProvider = NotifierProvider.autoDispose
    .family<GenuiFramesNotifier, Map<String, Map<int, String>>, String>(
      GenuiFramesNotifier.new,
    );

/// The live reply bubble for [channelId].
final assistantStreamProvider = Provider.autoDispose
    .family<AssistantStreamView, String>((ref, channelId) {
      final frames = ref.watch(genuiFramesProvider(channelId));
      final messages =
          ref.watch(channelMessagesProvider(channelId)).asData?.value ??
          const <NostrEvent>[];
      final members =
          ref.watch(channelMembersProvider(channelId)).asData?.value ??
          const <ChannelMember>[];
      return reduceAssistantStream(
        frames: frames,
        messages: messages,
        myPubkey: ref.watch(myPubkeyProvider),
        channelHasBot: members.any((member) => member.isBot),
        nowSeconds: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
    });

(String, int, String)? _frame(NostrEvent event) {
  final Object? decoded;
  try {
    decoded = jsonDecode(event.content);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final refId = decoded['ref'];
  final seq = decoded['seq'];
  final chunk = decoded['chunk'];
  if (refId is! String || refId.isEmpty || chunk is! String) return null;
  final number = seq is int
      ? seq
      : seq is num
      ? seq.toInt()
      : null;
  if (number == null || number < 0) return null;
  return (refId, number, chunk);
}
