import 'dart:convert';

/// The JSON-LD objects embedded in a page: every `<script type="application/ld+json">`
/// decoded and flattened (a script can hold a list). Scripts that don't decode are
/// skipped: search engines tolerate them, so must we.
List<Map<String, dynamic>> jsonLdObjects(String html) {
  final objects = <Map<String, dynamic>>[];
  final scripts = RegExp(r'<script type="application/ld\+json"[^>]*>(.*?)</script>', dotAll: true);
  for (final script in scripts.allMatches(html)) {
    try {
      final decoded = jsonDecode(script.group(1)!);
      for (final item in decoded is List ? decoded : [decoded]) {
        if (item is Map<String, dynamic>) objects.add(item);
      }
    } catch (_) {
      // Not JSON after all.
    }
  }
  return objects;
}

/// Whether a JSON-LD object declares [type] among its `@type` values, which
/// schema.org allows to be a list.
bool jsonLdIsType(Map<String, dynamic> object, String type) {
  final types = object['@type'];
  return types == type || (types is List && types.contains(type));
}