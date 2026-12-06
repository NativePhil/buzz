import 'dart:convert';

/// Kind of a tool-approval request posted into a channel.
const toolApprovalRequestKind = 46040;

/// Kind of the owner's signed approve or deny.
const toolApprovalResponseKind = 46041;

const _risks = {'low', 'medium', 'high'};

/// What the server asks the owner to allow.
class ToolApprovalRequest {
  const ToolApprovalRequest({
    required this.eventId,
    required this.channelId,
    required this.requestId,
    required this.tool,
    required this.title,
    required this.summary,
    required this.risk,
    required this.argumentDigest,
  });

  final String eventId;
  final String channelId;
  final String requestId;
  final String tool;
  final String title;
  final String summary;
  final String risk;
  final String argumentDigest;
}

/// JSON content and tags for a kind-46041 response.
class ToolApprovalResponse {
  const ToolApprovalResponse({required this.content, required this.tags});

  final String content;
  final List<List<String>> tags;
}

/// Read a request from a channel event. Kind 46040 is the stored form. A
/// kind-9 message with the same JSON and an `approval` tag is accepted so a
/// relay that has not picked up 46040 yet can still show the card.
ToolApprovalRequest? parseToolApprovalRequest({
  required String eventId,
  required int kind,
  required String content,
  required List<List<String>> tags,
}) {
  final tagged = _tag(tags, 'approval') == 'request';
  if (kind != toolApprovalRequestKind && !(kind == 9 && tagged)) return null;
  if (kind == toolApprovalRequestKind && !tagged && content.isEmpty) {
    return null;
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(content);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final requestId = _text(decoded['request_id']) ?? _tag(tags, 'request');
  final tool = _text(decoded['tool']) ?? _tag(tags, 'tool');
  final title = _text(decoded['title']);
  final summary = _text(decoded['summary']);
  final risk = (_text(decoded['risk']) ?? _tag(tags, 'risk'))?.toLowerCase();
  final digest = _text(decoded['argument_digest']) ?? _tag(tags, 'digest');
  final channelId = _tag(tags, 'h');
  if (requestId == null ||
      tool == null ||
      title == null ||
      summary == null ||
      risk == null ||
      !_risks.contains(risk) ||
      digest == null ||
      !_digest(digest) ||
      channelId == null) {
    return null;
  }
  if (decoded['v'] != null && decoded['v'] != 1) return null;
  return ToolApprovalRequest(
    eventId: eventId,
    channelId: channelId,
    requestId: requestId,
    tool: tool,
    title: title,
    summary: summary,
    risk: risk,
    argumentDigest: digest,
  );
}

/// The signed response the ToolExecutor should store next to the request.
ToolApprovalResponse buildToolApprovalResponse({
  required ToolApprovalRequest request,
  required String decision,
}) {
  if (decision != 'approve' && decision != 'deny') {
    throw ArgumentError.value(decision, 'decision', 'approve or deny');
  }
  final content = jsonEncode({
    'v': 1,
    'request_id': request.requestId,
    'decision': decision,
    'argument_digest': request.argumentDigest,
  });
  return ToolApprovalResponse(
    content: content,
    tags: [
      ['h', request.channelId],
      ['approval', 'response'],
      ['request', request.requestId],
      ['decision', decision],
      ['digest', request.argumentDigest],
      ['e', request.eventId],
    ],
  );
}

bool _digest(String value) {
  final hex = value.startsWith('sha256:') ? value.substring(7) : '';
  return hex.length == 64 && RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex);
}

String? _text(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String? _tag(List<List<String>> tags, String name) {
  for (final tag in tags) {
    if (tag.isNotEmpty && tag.first == name && tag.length > 1) {
      final value = tag[1].trim();
      if (value.isNotEmpty) return value;
    }
  }
  return null;
}
