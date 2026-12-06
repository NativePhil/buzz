import 'package:flutter/widgets.dart';

/// Data a future Rive runtime needs. The phase-1 asset is a placeholder, so
/// the default slot draws [label] and does not load a file.
class OmniRiveRequest {
  const OmniRiveRequest({
    required this.asset,
    required this.stateMachine,
    required this.label,
    this.values = const {},
  });

  final String asset;
  final String stateMachine;
  final String label;
  final Map<String, Object?> values;
}

/// Extension point for a later Rive runtime.
///
/// Assign [build] to replace the text fallback. Leave it null until a real
/// `.riv` is bundled. The host never executes model-authored code.
abstract final class OmniRiveHost {
  static Widget Function(BuildContext context, OmniRiveRequest request)? build;
}
