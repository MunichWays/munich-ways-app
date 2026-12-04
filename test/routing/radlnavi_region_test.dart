import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/routing/oberbayern_coverage.dart';
import 'package:munich_ways/routing/radlnavi_region.dart';

void main() {
  const munich = LatLng(48.137, 11.575);
  const nuremberg = LatLng(49.452, 11.077);
  const berlin = LatLng(52.52, 13.405);

  // Bavaria, simplified as a rectangle.
  String bavaria({List<List<double>>? hole}) => jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'properties': {},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [8.9, 47.2],
                  [13.9, 47.2],
                  [13.9, 50.6],
                  [8.9, 50.6],
                  [8.9, 47.2],
                ],
                if (hole != null) hole,
              ],
            },
          },
        ],
      });

  late Directory directory;
  late String bundled;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('radlnavi_region');
    bundled = await File(OberbayernCoverage.assetPath).readAsString();
  });

  tearDown(() => directory.delete(recursive: true));

  RadlNaviRegion region(Client client) => RadlNaviRegion(
        url: 'https://radlnavi.example/region.json',
        directoryProvider: () async => directory,
        loadBundled: () async => bundled,
        client: client,
      );

  File stored() => File('${directory.path}/${RadlNaviRegion.fileName}');

  test('without a stored region the bundled Upper Bavaria applies', () async {
    final offline =
        region(MockClient((_) async => throw const SocketException('offline')));

    expect(await offline.contains(munich), isTrue);
    expect(await offline.contains(nuremberg), isFalse);
    await offline.refreshed;
    expect(await offline.contains(nuremberg), isFalse);
    expect(stored().existsSync(), isFalse);
  });

  test('a published Bavaria region is used, announced and stored', () async {
    final body = bavaria();
    final online = region(MockClient((_) async => Response(body, 200)));
    final updates = <Map<String, dynamic>>[];
    online.updates.listen(updates.add);

    // Routing never waits for the download.
    expect(await online.contains(nuremberg), isFalse);
    await online.refreshed;

    expect(await online.contains(nuremberg), isTrue);
    expect(await online.contains(berlin), isFalse);
    expect(updates, hasLength(1));
    expect(await online.featureCollection, jsonDecode(body));
    expect(stored().readAsStringSync(), body);
  });

  test('the stored region applies when region.json is unreachable later',
      () async {
    stored().writeAsStringSync(bavaria());
    final offline = region(MockClient((_) async => Response('', 503)));
    final updates = <Map<String, dynamic>>[];
    offline.updates.listen(updates.add);

    expect(await offline.contains(nuremberg), isTrue);
    await offline.refreshed;
    expect(await offline.contains(nuremberg), isTrue);
    expect(updates, isEmpty);
  });

  test('an unchanged region is not announced again', () async {
    final body = bavaria();
    stored().writeAsStringSync(body);
    final online = region(MockClient((_) async => Response(body, 200)));
    final updates = <Map<String, dynamic>>[];
    online.updates.listen(updates.add);

    await online.refreshed;
    expect(updates, isEmpty);
  });

  for (final (name, body) in [
    ('malformed JSON', '{'),
    ('no polygon', jsonEncode({'type': 'FeatureCollection', 'features': []})),
    (
      'a region without Munich',
      bavaria(hole: [
        [11.0, 47.8],
        [12.0, 47.8],
        [12.0, 48.5],
        [11.0, 48.5],
        [11.0, 47.8],
      ])
    ),
  ]) {
    test('$name is ignored and the previous region stays', () async {
      final broken = region(MockClient((_) async => Response(body, 200)));

      await broken.refreshed;
      expect(await broken.contains(munich), isTrue);
      expect(await broken.contains(nuremberg), isFalse);
      expect(stored().existsSync(), isFalse);
    });
  }

  test('an invalid stored region falls back to the bundled one', () async {
    stored().writeAsStringSync('not json');
    final offline =
        region(MockClient((_) async => throw const SocketException('offline')));

    expect(await offline.contains(munich), isTrue);
    expect(await offline.contains(nuremberg), isFalse);
  });

  test('a MultiPolygon region counts every part', () async {
    final body = jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'geometry': {
            'type': 'MultiPolygon',
            'coordinates': [
              [
                [
                  [11.0, 47.9],
                  [12.0, 47.9],
                  [12.0, 48.4],
                  [11.0, 48.4],
                  [11.0, 47.9],
                ],
              ],
              [
                [
                  [10.8, 49.3],
                  [11.3, 49.3],
                  [11.3, 49.6],
                  [10.8, 49.6],
                  [10.8, 49.3],
                ],
              ],
            ],
          },
        },
      ],
    });
    final online = region(MockClient((_) async => Response(body, 200)));

    await online.refreshed;
    expect(await online.contains(munich), isTrue);
    expect(await online.contains(nuremberg), isTrue);
    expect(await online.contains(berlin), isFalse);
  });
}
