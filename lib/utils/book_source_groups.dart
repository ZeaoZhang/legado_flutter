/// Group membership is a token match. Keep the original spelling for display
/// and leave the imported source string untouched.
String sourceGroupKey(String name) => name.trim().toLowerCase();

bool sameSourceGroup(String? a, String? b) =>
    a == null || b == null ? a == b : sourceGroupKey(a) == sourceGroupKey(b);

final _separator = RegExp('[,，]');

Iterable<String> sourceGroupNames(String? raw) => (raw ?? '')
    .split(_separator)
    .map((name) => name.trim())
    .where((name) => name.isNotEmpty);

bool belongsToSourceGroup(String? raw, String group) {
  final key = sourceGroupKey(group);
  return sourceGroupNames(raw).any((name) => sourceGroupKey(name) == key);
}

/// A source can be in several groups. Count each URL once per group, and
/// reuse the sets when the user toggles a checkbox.
class BookSourceGroups {
  final _names = <String, String>{};
  final _urls = <String, Set<String>>{};

  void add(String? raw, String url) {
    for (final name in sourceGroupNames(raw)) {
      final key = sourceGroupKey(name);
      _names.putIfAbsent(key, () => name);
      (_urls[key] ??= {}).add(url);
    }
  }

  List<String> get names => _names.values.toList();
  Set<String> urls(String name) => _urls[sourceGroupKey(name)] ?? const {};
}
