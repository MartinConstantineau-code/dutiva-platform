/// The names the figure answers to: the prototype's six calls take these.
library;

/// Her face. `calm` closes her eyes and lowers her head (the breathing
/// exercise's face): never use it while she speaks.
enum MiraExpression {
  neutral,
  smile,
  joy,
  empathy,
  thinking,
  calm,
  listening;

  /// The expression called [name] (as the server sends it), or null for a
  /// name she does not know, which changes nothing.
  static MiraExpression? tryParse(String? name) => _parse(values, name);
}

/// Her hands. `openR` and `openL` are screen right and left.
enum MiraGesture {
  rest,
  openR,
  openL,
  both,
  heart,
  chin,
  wave;

  static MiraGesture? tryParse(String? name) => _parse(values, name);
}

/// How she sits. Standing is a view ([MiraView.standing]), not a pose;
/// choosing a pose while she stands sits her down.
enum MiraPose {
  crossed,
  planted;

  static MiraPose? tryParse(String? name) => _parse(values, name);
}

/// How she is framed: head and shoulders, waist up, the whole figure in her
/// armchair, or standing.
enum MiraView {
  close,
  half,
  seated,
  standing;

  static MiraView? tryParse(String? name) => _parse(values, name);
}

T? _parse<T extends Enum>(List<T> values, String? name) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return null;
}
