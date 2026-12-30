import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/geo_link.dart';

GeoLink _parse(String link) => GeoLink.parse(Uri.parse(link))!;

void main() {
  const marienplatz = LatLng(48.137, 11.575);

  test('coordinates become a finished destination', () {
    for (final link in [
      'geo:48.137,11.575',
      'geo:48.137,11.575?z=15',
      'geo:48.137,11.575,519;u=35',
      'geo:0,0?q=48.137,11.575',
      'geo:0,0?z=15&q=48.137%2C%2011.575',
    ]) {
      final parsed = _parse(link);
      expect(parsed.place?.latLng, marienplatz, reason: link);
      expect(parsed.place?.displayName, isNull, reason: link);
      expect(parsed.query, isNull, reason: link);
    }
    expect(_parse('geo:-33.86,151.21').place?.latLng,
        const LatLng(-33.86, 151.21));
  });

  test('a label names the destination', () {
    for (final (link, label) in [
      ('geo:0,0?q=48.137,11.575(Marienplatz)', 'Marienplatz'),
      ('geo:0,0?q=48.137%2C11.575%28Caf%C3%A9+%28Alt%29%29', 'Café (Alt)'),
      ('geo:48.137,11.575?q=48.137,11.575()', null),
    ]) {
      expect(_parse(link).place?.latLng, marienplatz, reason: link);
      expect(_parse(link).place?.displayName, label, reason: link);
    }
  });

  test('an address is searched, never the coordinates 0,0', () {
    for (final (link, query) in [
      ('geo:0,0?q=Marienplatz 1, München', 'Marienplatz 1, München'),
      ('geo:0,0?q=Marienplatz%201%2C%20M%C3%BCnchen', 'Marienplatz 1, München'),
      (
        'geo:0,0?q=Schulstr.+5%0A80634+M%C3%BCnchen%0ADeutschland',
        'Schulstr. 5, 80634 München, Deutschland'
      ),
      ('geo:0,0?q=Müller & Söhne&z=15', 'Müller & Söhne'),
      ('geo:0,0?q=Stra%C3%9Fe%20des%2017.%20Juni', 'Straße des 17. Juni'),
      ('geo:0,0?q=1. Stock, Hauptstr. 5', '1. Stock, Hauptstr. 5'),
      ('geo:0,0?q=100% Bio', '100% Bio'),
    ]) {
      expect(_parse(link).place, isNull, reason: link);
      expect(_parse(link).query, query, reason: link);
      expect(_parse(link).near, isNull, reason: link);
    }
    expect(_parse('geo:48.137,11.575?q=Rathaus').near, marienplatz);
  });

  test('links without a usable destination are recognized', () {
    for (final link in [
      'geo:0,0',
      'geo:0,0?z=15',
      'geo:0,0?q=',
      'geo:0,0?q=%20%0A',
      'geo:0,0?q=M%FCnchen',
      'geo:148.1,11.5',
      'geo:0,0?q=48.1,211.5(Fehler)',
      'geo:abc',
      'geo:0,0?q=${'a' * 3000}',
    ]) {
      expect(_parse(link).isEmpty, isTrue, reason: link);
    }
    expect(
        GeoLink.parse(Uri.parse('https://radlnavi.munichways.de/r/x')), isNull);
  });
}
