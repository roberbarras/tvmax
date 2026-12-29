import 'dart:convert';
import 'dart:typed_data';

/// Reads the data a Next.js page carries for the browser to rebuild it.
///
/// It comes in pieces, as `self.__next_f.push([1,"..."])` scripts. Together
/// they are a list of rows, `id:json` each, or `id:T<bytes>,text` for the long
/// texts. That is where the site keeps, in full, what the cards only show in part.
class NextData {
  static const _push = 'self.__next_f.push(';

  /// Calls [visit] with every JSON object of the page, in page order and the
  /// outer ones before the ones inside them.
  static void visitObjects(String html, void Function(Map<String, dynamic> object) visit) {
    for (final row in _rows(utf8.encode(_payload(html)))) {
      _walk(row, visit);
    }
  }

  static String _payload(String html) {
    final payload = StringBuffer();
    for (var at = html.indexOf(_push); at >= 0; at = html.indexOf(_push, at + _push.length)) {
      final end = html.indexOf('</script>', at);
      if (end < 0) break;
      final close = html.lastIndexOf(')', end);
      if (close < at + _push.length) continue;
      try {
        if (jsonDecode(html.substring(at + _push.length, close)) case [_, final String piece]) payload.write(piece);
      } on FormatException {
        // Not a piece of the data after all.
      }
    }
    return payload.toString();
  }

  static Iterable<Object?> _rows(Uint8List data) sync* {
    const newLine = 0x0a, colon = 0x3a, comma = 0x2c, text = 0x54, bracket = 0x5b, brace = 0x7b;
    var at = 0;
    while (at < data.length) {
      var end = data.indexOf(newLine, at);
      if (end < 0) end = data.length;
      final start = data.indexOf(colon, at) + 1;
      if (start == 0 || start >= end) {
        at = end + 1;
        continue;
      }
      if (data[start] == text) {
        // Its length says where it ends: no new line comes after it.
        final separator = data.indexOf(comma, start);
        final length =
            separator < 0 ? null : int.tryParse(ascii.decode(data.sublist(start + 1, separator), allowInvalid: true), radix: 16);
        at = length == null ? end + 1 : separator + 1 + length;
        continue;
      }
      if (data[start] == bracket || data[start] == brace) {
        Object? row;
        try {
          row = jsonDecode(utf8.decode(Uint8List.sublistView(data, start, end)));
        } on FormatException {
          // Another kind of row.
        }
        yield row;
      }
      at = end + 1;
    }
  }

  static void _walk(Object? node, void Function(Map<String, dynamic> object) visit) {
    if (node is Map<String, dynamic>) {
      visit(node);
      for (final value in node.values) {
        _walk(value, visit);
      }
    } else if (node is List) {
      for (final value in node) {
        _walk(value, visit);
      }
    }
  }
}
