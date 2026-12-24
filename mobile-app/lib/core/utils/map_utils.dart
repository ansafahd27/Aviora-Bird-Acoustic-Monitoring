// Utilities for safely normalizing dynamic maps (e.g. from Firebase RTDB
// or JSON) into `Map<String, dynamic>`.

/// Recursively converts [value] into a `Map<String, dynamic>` if it is a [Map].
///
/// Returns an empty `Map<String, dynamic>` when [value] is `null` or not a [Map].
/// Nested [Map]s and [List]s containing [Map]s are also normalized recursively.
Map<String, dynamic> normalizeMap(dynamic value) {
  if (value is! Map) {
    return <String, dynamic>{};
  }
  return value.map<String, dynamic>(
    (key, val) => MapEntry(key.toString(), _normalizeValue(val)),
  );
}

/// Recursively converts [value] into a `Map<String, dynamic>`, or returns `null`
/// if [value] is `null` or not a [Map].
Map<String, dynamic>? normalizeMapOrNull(dynamic value) {
  if (value is! Map) {
    return null;
  }
  return normalizeMap(value);
}

dynamic _normalizeValue(dynamic value) {
  if (value is Map) {
    return normalizeMap(value);
  }
  if (value is List) {
    return value.map(_normalizeValue).toList();
  }
  return value;
}
