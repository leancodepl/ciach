/// The index of the first non-whitespace character at or after [from], if
/// any.
int? nextNonWhitespace(String content, int from) {
  for (var i = from; i < content.length; i++) {
    if (!_isWhitespace(content[i])) {
      return i;
    }
  }
  return null;
}

/// The index of the last non-whitespace character before [before], if any.
int? previousNonWhitespace(String content, int before) {
  for (var i = before - 1; i >= 0; i--) {
    if (!_isWhitespace(content[i])) {
      return i;
    }
  }
  return null;
}

bool _isWhitespace(String ch) => switch (ch) {
  ' ' || '\t' || '\n' || '\r' => true,
  _ => false,
};
