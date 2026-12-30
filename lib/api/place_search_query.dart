/// Conservative spelling variants; never remove address numbers or locations.
class PlaceSearchQuery {
  static String normalize(String query) => query
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(
        RegExp(r'([a-zäöüß])([A-ZÄÖÜ])'),
        (match) => '${match[1]} ${match[2]}',
      )
      .replaceAllMapped(
        RegExp(r'(\S\s+)e\s*\.?\s*v\.?(?![a-zäöüß])', caseSensitive: false),
        (match) => '${match[1]}e.V.',
      );

  /// One optional retry for a two-word name such as Zürich Horn.
  /// Numbers, punctuation and longer addresses must not be concatenated.
  static String? compoundAlternative(String query) {
    final match =
        RegExp(r'^([a-zäöüß]{3,}) ([a-zäöüß]{3,})$', caseSensitive: false)
            .firstMatch(query);
    return match == null ? null : '${match[1]}${match[2]!.toLowerCase()}';
  }

  /// Whether [query] is the complete address of a search result: street and
  /// house number plus the postcode, or without one the city. A business at
  /// that address has another name in [displayName] and does not count.
  static bool isAddressOf(
      String displayName, Map<String, String> address, String query) {
    String key(String text) => nameKey(text
        .toLowerCase()
        .replaceAllMapped(RegExp(r'str(?:\.|(?=\s|$))'), (_) => 'strasse'));
    final road = address['road'] ?? '';
    final houseNumber = address['house_number'] ?? '';
    if (road.isEmpty || houseNumber.isEmpty) return false;
    final street = key('$road $houseNumber');
    if (key(displayName.split(',').first) != street) return false;

    final postcode = RegExp(r'\b\d{5}\b').firstMatch(query)?.group(0);
    final parts = query
        .replaceFirstMapped(RegExp(r'\s(\d{5})\b'), (match) => ', ${match[1]}')
        .split(',');
    if (!parts.any((part) => key(part) == street)) return false;
    if (postcode != null) return address['postcode'] == postcode;
    final city = key(address['city'] ?? '');
    return city.isNotEmpty && parts.any((part) => key(part) == city);
  }

  /// Only for comparing names, never used as an address sent to a provider.
  static String nameKey(String name) => name
      .toLowerCase()
      .replaceAll('ä', 'ae')
      .replaceAll('ö', 'oe')
      .replaceAll('ü', 'ue')
      .replaceAll('ß', 'ss')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
}
