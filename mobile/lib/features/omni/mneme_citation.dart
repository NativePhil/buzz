/// The bridge appends this trailer when a reply cited Mneme ids.
final _mnemeTrailer = RegExp(r'\n+— recalled from Mneme:\s*([^\n]*)$');

/// Body text with the Mneme trailer removed, plus the cited ids.
class MnemeCitation {
  const MnemeCitation(this.body, this.ids);

  final String body;
  final List<String> ids;

  /// A label is only for someone else's reply that actually cited memory.
  bool get showLabel => ids.isNotEmpty;
}

/// Hide the Mneme line on the viewer's own messages, and whenever the trailer
/// names no memory id. A `mneme` tag with no ids does not count.
MnemeCitation readMnemeCitation(String content, {required bool ownMessage}) {
  if (ownMessage) return MnemeCitation(content, const []);
  final match = _mnemeTrailer.firstMatch(content);
  if (match == null) return MnemeCitation(content, const []);
  final ids = _ids(match.group(1) ?? '');
  final body = content
      .replaceRange(match.start, content.length, '')
      .trimRight();
  return MnemeCitation(body, ids);
}

List<String> _ids(String raw) {
  final ids = <String>[];
  for (final part in raw.split(',')) {
    final id = part.trim();
    if (id.isEmpty || id == '-' || id == 'none') continue;
    ids.add(id);
  }
  return ids;
}
