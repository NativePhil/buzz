import 'dart:convert';

import 'package:crypto/crypto.dart';

/// OpenUI Lang for the private Omni library `omni@1.0.0`.
///
/// The grammar matches `crates/omni-genui` in NativePhil/omni-relay: statements,
/// calls, arrays, objects, literals, references, `@ToAssistant`, and `@OpenUrl`.
/// A program that does not parse, names an unknown root, or fails its digest
/// check is rejected so the caller can show the text fallback.
///
/// `Chart` and `BarChart` are a client extension (title, labels, values). The
/// phase-1 server library does not emit them yet.

const omniOpenUiLibrary = 'omni@1.0.0';

const _components = <String, List<String>>{
  'Stack': ['children', 'direction'],
  'Card': ['title', 'body', 'actions'],
  'Table': ['title', 'columns', 'rows'],
  'Steps': ['title', 'steps'],
  'Citation': ['sources'],
  'MemoryCard': ['memory', 'title', 'body'],
  'RiveAnimation': ['asset', 'stateMachine', 'values', 'label'],
  'Chart': ['title', 'labels', 'values'],
  'BarChart': ['title', 'labels', 'values'],
};

const _required = <String, List<String>>{
  'Stack': ['children'],
  'Card': ['title', 'body'],
  'Table': ['title', 'columns', 'rows'],
  'Steps': ['title', 'steps'],
  'Citation': ['sources'],
  'MemoryCard': ['memory', 'title', 'body'],
  'RiveAnimation': ['asset', 'stateMachine', 'label'],
  'Chart': ['title', 'labels', 'values'],
  'BarChart': ['title', 'labels', 'values'],
};

/// A resolved component. Props hold strings, numbers, bools, lists, maps,
/// nested [OpenUiNode]s, or an [OpenUiAction].
class OpenUiNode {
  const OpenUiNode(this.name, this.props);

  final String name;
  final Map<String, Object?> props;
}

/// A button the user can press. [value] is the reply text or an https URL.
class OpenUiAction {
  const OpenUiAction(this.name, this.value);

  final String name;
  final String value;

  bool get isReply => name == 'ToAssistant';
  bool get isLink => name == 'OpenUrl' && value.startsWith('https://');
}

/// SHA-256 of the canonical program, `sha256:` plus lowercase hex.
String openUiDigest(String program) {
  final hash = sha256.convert(utf8.encode(canonicalOpenUi(program)));
  return 'sha256:$hash';
}

/// Trim, drop a leading BOM, and normalise newlines. Matches omni-genui.
String canonicalOpenUi(String program) {
  var text = program;
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
}

/// True when [text] is shaped like an OpenUI statement rather than prose.
bool looksLikeOpenUiProgram(String text) {
  return RegExp(r'(^|\n)\s*[A-Za-z_][A-Za-z0-9_]*\s*=\s*[A-Z@]').hasMatch(text);
}

/// Parse [program] into a root [OpenUiNode], or null when it should fall back
/// to text. [digest] when present must match [openUiDigest].
OpenUiNode? parseOpenUiProgram(String program, {String? digest}) {
  if (digest != null && digest.isNotEmpty && digest != openUiDigest(program)) {
    return null;
  }
  try {
    final statements = _parse(_extractFence(canonicalOpenUi(program)));
    if (statements.isEmpty) return null;
    final root = _eval(statements['root'], statements, 0, <String>{});
    if (root is! OpenUiNode || root.name != 'Stack') return null;
    final children = root.props['children'];
    if (children is! List || children.isEmpty) return null;
    return root;
  } on _OpenUiReject {
    return null;
  }
}

String _extractFence(String text) {
  if (!text.contains('```')) return text;
  final out = <String>[];
  final buf = <String>[];
  var inside = false;
  for (final line in text.split('\n')) {
    final trimmed = line.trimLeft();
    if (!inside && trimmed.startsWith('```')) {
      inside = true;
      buf.clear();
      continue;
    }
    if (inside && trimmed.startsWith('```')) {
      inside = false;
      if (buf.isNotEmpty) out.add(buf.join('\n'));
      continue;
    }
    if (inside) buf.add(line);
  }
  if (inside && buf.isNotEmpty) out.add(buf.join('\n'));
  return out.isEmpty ? text : out.join('\n');
}

Map<String, _Expr> _parse(String text) {
  final tokens = _lex(text);
  final parser = _Parser(tokens);
  final statements = <String, _Expr>{};
  parser.skipNewlines();
  while (!parser.eof) {
    final name = parser.ident();
    if (name == null) {
      parser.bump();
      continue;
    }
    if (!parser.eat(_Tok.eq)) continue;
    final expr = parser.expr(0);
    statements[name] = expr;
    parser.skipNewlines();
  }
  if (statements.isEmpty) throw const _OpenUiReject();
  return statements;
}

Object? _eval(
  _Expr? expr,
  Map<String, _Expr> env,
  int depth,
  Set<String> stack,
) {
  if (expr == null || depth > 64) throw const _OpenUiReject();
  switch (expr) {
    case _Null():
      return null;
    case _Bool(:final value):
      return value;
    case _Num(:final value):
      return value;
    case _Str(:final value):
      return value;
    case _Arr(:final items):
      final out = <Object?>[];
      for (final item in items) {
        final value = _eval(item, env, depth + 1, stack);
        if (value is _Drop) continue;
        out.add(value);
      }
      return out;
    case _Obj(:final fields):
      final out = <String, Object?>{};
      for (final field in fields) {
        out[field.$1] = _eval(field.$2, env, depth + 1, stack);
      }
      return out;
    case _Ref(:final name):
      if (stack.contains(name) || !env.containsKey(name)) {
        throw const _OpenUiReject();
      }
      return _eval(env[name], env, depth + 1, {...stack, name});
    case _Call(:final action, :final name, :final args):
      if (action) return _action(name, args, env, depth, stack);
      return _component(name, args, env, depth, stack);
  }
}

OpenUiAction _action(
  String name,
  List<_Expr> args,
  Map<String, _Expr> env,
  int depth,
  Set<String> stack,
) {
  if (name != 'ToAssistant' && name != 'OpenUrl') throw const _OpenUiReject();
  final value = args.isEmpty ? '' : _eval(args.first, env, depth + 1, stack);
  if (value is! String) throw const _OpenUiReject();
  return OpenUiAction(name, value);
}

Object? _component(
  String name,
  List<_Expr> args,
  Map<String, _Expr> env,
  int depth,
  Set<String> stack,
) {
  final slots = _components[name];
  if (slots == null) {
    if (depth == 0) throw const _OpenUiReject();
    return const _Drop();
  }
  final props = <String, Object?>{};
  for (var i = 0; i < args.length && i < slots.length; i++) {
    if (args[i] is _Null) continue;
    final value = _eval(args[i], env, depth + 1, stack);
    if (value is _Drop) continue;
    props[slots[i]] = value;
  }
  for (final key in _required[name]!) {
    if (!props.containsKey(key) || props[key] == null) {
      throw const _OpenUiReject();
    }
  }
  _checkShape(name, props);
  final rendered = name == 'BarChart' ? 'Chart' : name;
  return OpenUiNode(rendered, props);
}

void _checkShape(String name, Map<String, Object?> props) {
  switch (name) {
    case 'Stack':
      final children = props['children'];
      if (children is! List || children.any((child) => child is! OpenUiNode)) {
        throw const _OpenUiReject();
      }
      final direction = props['direction'];
      if (direction != null && direction != 'column' && direction != 'row') {
        throw const _OpenUiReject();
      }
    case 'Card':
      if (props['title'] is! String || props['body'] is! String) {
        throw const _OpenUiReject();
      }
      final action = props['actions'];
      if (action != null && action is! OpenUiAction) {
        throw const _OpenUiReject();
      }
    case 'Table':
      if (props['title'] is! String || !_stringList(props['columns'])) {
        throw const _OpenUiReject();
      }
      final rows = props['rows'];
      if (rows is! List ||
          rows.any(
            (row) =>
                row is! List ||
                row.any((cell) => cell is! String && cell is! num),
          )) {
        throw const _OpenUiReject();
      }
    case 'Steps':
      if (props['title'] is! String || !_stringList(props['steps'])) {
        throw const _OpenUiReject();
      }
    case 'Citation':
      final sources = props['sources'];
      if (sources is! List ||
          sources.any((source) {
            if (source is! Map) return true;
            return source['label'] is! String || source['memory'] is! String;
          })) {
        throw const _OpenUiReject();
      }
    case 'MemoryCard':
      if (props['memory'] is! String ||
          props['title'] is! String ||
          props['body'] is! String) {
        throw const _OpenUiReject();
      }
    case 'RiveAnimation':
      if (props['asset'] is! String ||
          props['stateMachine'] is! String ||
          props['label'] is! String) {
        throw const _OpenUiReject();
      }
      final values = props['values'];
      if (values != null && values is! Map) throw const _OpenUiReject();
    case 'Chart':
    case 'BarChart':
      if (props['title'] is! String || !_stringList(props['labels'])) {
        throw const _OpenUiReject();
      }
      final values = props['values'];
      if (values is! List || values.any((value) => value is! num)) {
        throw const _OpenUiReject();
      }
  }
}

bool _stringList(Object? value) =>
    value is List && value.every((item) => item is String);

class _Drop {
  const _Drop();
}

class _OpenUiReject implements Exception {
  const _OpenUiReject();
}

sealed class _Expr {
  const _Expr();
}

class _Null extends _Expr {
  const _Null();
}

class _Bool extends _Expr {
  const _Bool(this.value);
  final bool value;
}

class _Num extends _Expr {
  const _Num(this.value);
  final num value;
}

class _Str extends _Expr {
  const _Str(this.value);
  final String value;
}

class _Arr extends _Expr {
  const _Arr(this.items);
  final List<_Expr> items;
}

class _Obj extends _Expr {
  const _Obj(this.fields);
  final List<(String, _Expr)> fields;
}

class _Ref extends _Expr {
  const _Ref(this.name);
  final String name;
}

class _Call extends _Expr {
  const _Call(this.action, this.name, this.args);
  final bool action;
  final String name;
  final List<_Expr> args;
}

enum _Tok {
  newline,
  eq,
  lParen,
  rParen,
  lBrack,
  rBrack,
  lBrace,
  rBrace,
  colon,
  comma,
  at,
  null_,
  true_,
  false_,
}

class _Ident {
  const _Ident(this.name);
  final String name;
}

class _StringTok {
  const _StringTok(this.value);
  final String value;
}

class _NumberTok {
  const _NumberTok(this.value);
  final num value;
}

class _Parser {
  _Parser(this.tokens);
  final List<Object> tokens;
  int i = 0;

  bool get eof => i >= tokens.length;
  Object? get _peek => eof ? null : tokens[i];

  Object? bump() => eof ? null : tokens[i++];

  bool eat(_Tok tok) {
    if (_peek == tok) {
      i++;
      return true;
    }
    return false;
  }

  void skipNewlines() {
    while (_peek == _Tok.newline) {
      i++;
    }
  }

  void _skipGap(int depth) {
    if (depth > 0) skipNewlines();
  }

  String? ident() {
    final tok = _peek;
    if (tok is! _Ident) return null;
    i++;
    return tok.name;
  }

  _Expr expr(int depth) {
    if (depth > 64) throw const _OpenUiReject();
    _skipGap(depth);
    return _primary(depth);
  }

  _Expr _primary(int depth) {
    _skipGap(depth);
    final tok = _peek;
    if (tok is _StringTok) {
      i++;
      return _Str(tok.value);
    }
    if (tok is _NumberTok) {
      i++;
      return _Num(tok.value);
    }
    if (tok == _Tok.true_) {
      i++;
      return const _Bool(true);
    }
    if (tok == _Tok.false_) {
      i++;
      return const _Bool(false);
    }
    if (tok == _Tok.null_) {
      i++;
      return const _Null();
    }
    if (tok == _Tok.lBrack) {
      i++;
      return _Arr(_list(depth + 1, _Tok.rBrack));
    }
    if (tok == _Tok.lBrace) {
      i++;
      return _Obj(_object(depth + 1));
    }
    if (tok == _Tok.at) {
      i++;
      final name = ident();
      if (name == null || !eat(_Tok.lParen)) throw const _OpenUiReject();
      return _Call(true, name, _list(depth + 1, _Tok.rParen));
    }
    if (tok is _Ident) {
      i++;
      if (eat(_Tok.lParen)) {
        if (tok.name.isEmpty ||
            tok.name.codeUnitAt(0) < 65 ||
            tok.name.codeUnitAt(0) > 90) {
          throw const _OpenUiReject();
        }
        return _Call(false, tok.name, _list(depth + 1, _Tok.rParen));
      }
      return _Ref(tok.name);
    }
    throw const _OpenUiReject();
  }

  List<_Expr> _list(int depth, _Tok end) {
    final items = <_Expr>[];
    while (true) {
      _skipGap(depth);
      if (eat(end)) return items;
      if (eof) throw const _OpenUiReject();
      if (eat(_Tok.comma)) continue;
      items.add(expr(depth));
      _skipGap(depth);
      eat(_Tok.comma);
    }
  }

  List<(String, _Expr)> _object(int depth) {
    final fields = <(String, _Expr)>[];
    while (true) {
      _skipGap(depth);
      if (eat(_Tok.rBrace)) return fields;
      if (eof) throw const _OpenUiReject();
      if (eat(_Tok.comma)) continue;
      final keyTok = bump();
      final key = switch (keyTok) {
        _Ident(:final name) => name,
        _StringTok(:final value) => value,
        _ => throw const _OpenUiReject(),
      };
      _skipGap(depth);
      if (!eat(_Tok.colon)) throw const _OpenUiReject();
      fields.add((key, expr(depth)));
      _skipGap(depth);
      eat(_Tok.comma);
    }
  }
}

List<Object> _lex(String text) {
  final out = <Object>[];
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (ch == ' ' || ch == '\t') {
      i++;
      continue;
    }
    if (ch == '\n') {
      out.add(_Tok.newline);
      i++;
      continue;
    }
    if ((ch == '/' && i + 1 < text.length && text[i + 1] == '/') || ch == '#') {
      while (i < text.length && text[i] != '\n') {
        i++;
      }
      continue;
    }
    if (ch == '"' || ch == "'") {
      final lit = _stringLit(text, i);
      out.add(_StringTok(lit.$1));
      i = lit.$2;
      continue;
    }
    if (_isDigit(ch) ||
        (ch == '-' && i + 1 < text.length && _isDigit(text[i + 1]))) {
      final lit = _numberLit(text, i);
      out.add(_NumberTok(lit.$1));
      i = lit.$2;
      continue;
    }
    if (ch == '@') {
      out.add(_Tok.at);
      i++;
      continue;
    }
    if (_isIdentStart(ch)) {
      final start = i;
      i++;
      while (i < text.length && _isIdentPart(text[i])) {
        i++;
      }
      final word = text.substring(start, i);
      out.add(switch (word) {
        'null' => _Tok.null_,
        'true' => _Tok.true_,
        'false' => _Tok.false_,
        _ => _Ident(word),
      });
      continue;
    }
    final tok = switch (ch) {
      '=' => _Tok.eq,
      '(' => _Tok.lParen,
      ')' => _Tok.rParen,
      '[' => _Tok.lBrack,
      ']' => _Tok.rBrack,
      '{' => _Tok.lBrace,
      '}' => _Tok.rBrace,
      ':' => _Tok.colon,
      ',' => _Tok.comma,
      _ => null,
    };
    i++;
    if (tok != null) out.add(tok);
  }
  return out;
}

(String, int) _stringLit(String text, int start) {
  final quote = text[start];
  var i = start + 1;
  final out = StringBuffer();
  while (i < text.length) {
    final ch = text[i];
    if (ch == quote) return (out.toString(), i + 1);
    if (ch == r'\') {
      i++;
      if (i >= text.length) throw const _OpenUiReject();
      final esc = text[i];
      if (esc == 'u' && quote == '"') {
        if (i + 4 >= text.length) throw const _OpenUiReject();
        final hex = text.substring(i + 1, i + 5);
        final code = int.tryParse(hex, radix: 16);
        if (code == null) throw const _OpenUiReject();
        out.writeCharCode(code);
        i += 5;
        continue;
      }
      out.write(switch (esc) {
        'n' => '\n',
        't' => '\t',
        'r' => '\r',
        _ => esc,
      });
      i++;
      continue;
    }
    out.write(ch);
    i++;
  }
  throw const _OpenUiReject();
}

(num, int) _numberLit(String text, int start) {
  var i = start;
  if (text[i] == '-') i++;
  final digits = i;
  while (i < text.length && _isDigit(text[i])) {
    i++;
  }
  if (i == digits) throw const _OpenUiReject();
  if (i < text.length &&
      text[i] == '.' &&
      i + 1 < text.length &&
      _isDigit(text[i + 1])) {
    i++;
    while (i < text.length && _isDigit(text[i])) {
      i++;
    }
  }
  final word = text.substring(start, i);
  final value = num.tryParse(word);
  if (value == null) throw const _OpenUiReject();
  return (value, i);
}

bool _isDigit(String ch) {
  if (ch.isEmpty) return false;
  final unit = ch.codeUnitAt(0);
  return unit >= 48 && unit <= 57;
}

bool _isIdentStart(String ch) {
  if (ch.isEmpty) return false;
  final unit = ch.codeUnitAt(0);
  return ch == '_' || (unit >= 65 && unit <= 90) || (unit >= 97 && unit <= 122);
}

bool _isIdentPart(String ch) => _isIdentStart(ch) || _isDigit(ch);
