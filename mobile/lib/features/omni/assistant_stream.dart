import '../../shared/relay/relay.dart';
import 'openui_program.dart';
import 'tool_approval.dart';

/// How long a just-sent message shows a thinking bubble before giving up.
const assistantReplyWaitSeconds = 90;

/// What the live reply bubble should draw.
class AssistantStreamView {
  const AssistantStreamView({
    required this.visible,
    required this.thinking,
    required this.text,
    this.program,
  });

  static const hidden = AssistantStreamView(
    visible: false,
    thinking: false,
    text: '',
  );

  final bool visible;
  final bool thinking;
  final String text;
  final OpenUiNode? program;
}

/// Join chunk frames in `seq` order. A gap holds every later chunk.
String contiguousStreamText(Map<int, String> chunks) {
  if (chunks.isEmpty || !chunks.containsKey(0)) return '';
  final buffer = StringBuffer();
  var seq = 0;
  while (chunks.containsKey(seq)) {
    buffer.write(chunks[seq]);
    seq++;
  }
  return buffer.toString();
}

/// Decide the bubble from the frames for the viewer's newest message.
///
/// A later message from anyone else replaces the bubble: the stored kind-9
/// reply is the authoritative text. Frames are the in-progress reply.
AssistantStreamView reduceAssistantStream({
  required Map<String, Map<int, String>> frames,
  required List<NostrEvent> messages,
  required String? myPubkey,
  required bool channelHasBot,
  required int nowSeconds,
}) {
  final me = myPubkey?.toLowerCase();
  if (me == null || me.isEmpty) return AssistantStreamView.hidden;
  NostrEvent? own;
  for (final event in messages) {
    if (!_isReplyAnchor(event.kind)) continue;
    if (event.pubkey.toLowerCase() != me) continue;
    if (own == null || event.createdAt >= own.createdAt) own = event;
  }
  if (own == null) return AssistantStreamView.hidden;
  for (final event in messages) {
    if (!_countsAsAnswer(event.kind)) continue;
    if (event.pubkey.toLowerCase() == me) continue;
    if (event.createdAt > own.createdAt) return AssistantStreamView.hidden;
  }
  final buffer = contiguousStreamText(frames[own.id] ?? const {});
  if (buffer.isEmpty) {
    final waiting =
        channelHasBot &&
        nowSeconds >= own.createdAt &&
        nowSeconds - own.createdAt < assistantReplyWaitSeconds;
    if (!waiting) return AssistantStreamView.hidden;
    return const AssistantStreamView(visible: true, thinking: true, text: '');
  }
  if (looksLikeOpenUiProgram(buffer)) {
    final program = parseOpenUiProgram(buffer);
    if (program == null) {
      return const AssistantStreamView(visible: true, thinking: true, text: '');
    }
    return AssistantStreamView(
      visible: true,
      thinking: false,
      text: '',
      program: program,
    );
  }
  return AssistantStreamView(visible: true, thinking: false, text: buffer);
}

bool _isReplyAnchor(int kind) =>
    kind == EventKind.streamMessage || kind == EventKind.streamMessageV2;

bool _countsAsAnswer(int kind) =>
    _isReplyAnchor(kind) || kind == toolApprovalRequestKind;
