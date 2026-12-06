import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/relay/relay.dart';
import 'tool_approval.dart';

/// Latest approve/deny for each request id in a channel.
class ToolApprovalDecisionsNotifier extends Notifier<Map<String, String>> {
  ToolApprovalDecisionsNotifier(this.channelId);

  final String channelId;

  @override
  Map<String, String> build() {
    ref.watch(relaySessionProvider);
    final session = ref.read(relaySessionProvider.notifier);
    var disposed = false;
    void Function()? stop;
    ref.onDispose(() {
      disposed = true;
      stop?.call();
    });
    final filter = NostrFilter(
      kinds: const [toolApprovalResponseKind],
      tags: {
        '#h': [channelId],
      },
      limit: 50,
    );
    session
        .fetchHistory(filter)
        .then((events) {
          if (disposed || !ref.mounted) return;
          _merge(events);
        })
        .catchError((Object error) {
          debugPrint('[ToolApproval] history failed for $channelId: $error');
        });
    final since = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 120;
    session
        .subscribe(
          NostrFilter(
            kinds: const [toolApprovalResponseKind],
            tags: {
              '#h': [channelId],
            },
            since: since,
          ),
          (event) {
            if (disposed || !ref.mounted) return;
            _merge([event]);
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
            '[ToolApproval] subscription failed for $channelId: $error',
          );
        });
    return const {};
  }

  void _merge(List<NostrEvent> events) {
    if (!ref.mounted) return;
    final next = Map<String, String>.of(state);
    var changed = false;
    for (final event in events) {
      final parsed = _decision(event);
      if (parsed == null || next.containsKey(parsed.$1)) continue;
      next[parsed.$1] = parsed.$2;
      changed = true;
    }
    if (changed) state = next;
  }
}

final toolApprovalDecisionsProvider = NotifierProvider.autoDispose
    .family<ToolApprovalDecisionsNotifier, Map<String, String>, String>(
      ToolApprovalDecisionsNotifier.new,
    );

/// The stored decision for one request, if the owner already answered.
final toolApprovalDecisionProvider = Provider.autoDispose
    .family<String?, ToolApprovalRequest>((ref, request) {
      final decisions = ref.watch(
        toolApprovalDecisionsProvider(request.channelId),
      );
      return decisions[request.requestId];
    });

(String, String)? _decision(NostrEvent event) {
  if (event.kind != toolApprovalResponseKind) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(event.content);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final requestId = decoded['request_id'];
  final decision = decoded['decision'];
  if (requestId is! String || requestId.isEmpty) return null;
  if (decision != 'approve' && decision != 'deny') return null;
  return (requestId, decision);
}
