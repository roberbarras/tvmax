/// Search as people type on a phone or a remote: ignores case and accents, and
/// finds every word of the query in any order.
class TextSearch {
  final List<String> _words;

  TextSearch(String query) : _words = _normalize(query).split(' ').where((w) => w.isNotEmpty).toList();

  bool matches(String text) {
    if (_words.isEmpty) return true;
    final normalized = _normalize(text);
    return _words.every(normalized.contains);
  }

  /// Whether [text] is just what was typed.
  bool isExactly(String text) => _words.isNotEmpty && _normalize(text) == _words.join(' ');

  static const _accents = {
    'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a',
    'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
    'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i',
    'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o',
    'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u',
    'ñ': 'n', 'ç': 'c', '·': '',
  };

  static final _accented = RegExp('[${_accents.keys.join()}]');

  static String _normalize(String text) =>
      text.toLowerCase().replaceAllMapped(_accented, (m) => _accents[m[0]]!).replaceAll(RegExp(r'\s+'), ' ').trim();
}
