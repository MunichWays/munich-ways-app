import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/place.dart';

/// A destination handed over by another Android app as a `geo:` link (#337).
///
/// Either a finished [place] with coordinates or an address [query] that still
/// has to be looked up, optionally [near] a position. Both are missing when
/// the link names no usable destination.
class GeoLink {
  const GeoLink._({this.place, this.query, this.near});

  final Place? place;
  final String? query;
  final LatLng? near;

  bool get isEmpty => place == null && query == null;

  static const _maximumLength = 2048;
  static final _coordinates =
      RegExp(r'^\s*([+-]?\d+(?:\.\d+)?)\s*,\s*([+-]?\d+(?:\.\d+)?)');

  /// Null if [uri] is no `geo:` link.
  static GeoLink? parse(Uri uri) {
    if (uri.scheme != 'geo') return null;
    if (uri.toString().length > _maximumLength) return const GeoLink._();
    // Parameters such as ";u=35" or an altitude may follow the coordinates.
    final position = _position(_coordinates.firstMatch(uri.path));
    // "0,0" only means that the destination follows in "q".
    final near =
        position?.latitude == 0 && position?.longitude == 0 ? null : position;
    final query = _query(uri.query);
    if (query.isEmpty) {
      return GeoLink._(place: near == null ? null : Place(null, near));
    }

    final match = _coordinates.firstMatch(query);
    final rest = match == null ? '' : query.substring(match.end).trim();
    final label = RegExp(r'^\((.*)\)$').firstMatch(rest)?.group(1)?.trim();
    if (match != null && (rest.isEmpty || label != null)) {
      final target = _position(match);
      return GeoLink._(
          place: target == null
              ? null
              : Place(label == null || label.isEmpty ? null : label, target));
    }
    return GeoLink._(query: query, near: near);
  }

  static LatLng? _position(RegExpMatch? match) {
    if (match == null) return null;
    final latitude = double.parse(match[1]!);
    final longitude = double.parse(match[2]!);
    return latitude.abs() <= 90 && longitude.abs() <= 180
        ? LatLng(latitude, longitude)
        : null;
  }

  /// The value of "q" on one line. Some apps do not escape an ampersand
  /// ("Müller & Söhne"), so only a following parameter ends the value.
  static String _query(String parameters) {
    final raw = RegExp(r'(?:^|&)q=(.*?)(?=&[a-z]+=|$)', caseSensitive: false)
        .firstMatch(parameters)
        ?.group(1);
    if (raw == null) return '';
    String text;
    try {
      text = Uri.decodeQueryComponent(raw);
    } on FormatException {
      return '';
    } on ArgumentError {
      return '';
    }
    // Contacts separate street, city and country by line breaks.
    return text
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim().replaceAll(RegExp(r'\s+'), ' '))
        .where((line) => line.isNotEmpty)
        .join(', ');
  }
}
