import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/api_exception.dart';
import 'package:munich_ways/api/radlnavi_api.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/routing/routing_provider.dart';

void main() {
  test(
      'route params and successful response, route should send out correct request and parse response to route',
      () async {
    //Given
    RadlNaviApi api = RadlNaviApi(client: MockClient((req) async {
      //Then
      expect(req.url.scheme, "https");
      expect(req.url.host, "api.radlnavi.munichways.de");
      expect(req.url.path,
          "/route/v1/bike/11.578090968904041,48.142439149231784;11.588108539581299,48.14585899848997");
      expect(req.url.query,
          "alternatives=false&steps=true&annotations=nodes%2Cdistance&variant=standard&geometries=geojson&overview=full&continue_straight=default&junction_guidance=true");
      expect(req.headers['Accept'], "application/json");
      expect(req.headers['User-Agent'], "com.munichways.app/flutter");

      return Response(
          '{"code":"Ok","routes":[{"comfort":{"index":78,"coverage":82,"sufficientCoverage":true,"distribution":{"black":2,"red":7,"yellow":18,"green":68,"unrated":5}},"geometry":{"type":"LineString","coordinates":[[11.57812642,48.14242731],[11.58234567,48.14456789],[11.58815123,48.14586654]]},"legs":[{"steps":[],"distance":1119,"duration":319.4,"summary":"","weight":344.5}],"distance":1119,"duration":319.4,"weight_name":"cyclability","weight":344.5}]}',
          200,
          headers: {"content-type": "application/json; charset=UTF-8"});
    }));

    //When
    LatLng from = LatLng(48.142439149231784, 11.578090968904041);
    LatLng to = LatLng(48.14585899848997, 11.588108539581299);
    CycleRoute actualRoute = await api.route([from, to]);

    //Then
    expect(actualRoute.points.length, 3);
    expect(actualRoute.points.first.latitude, 48.14242731);
    expect(actualRoute.points.first.longitude, 11.57812642);
    expect(actualRoute.duration, 319.4);
    expect(actualRoute.distance, 1119);
    expect(actualRoute.comfort?.index, 78);
    expect(actualRoute.comfort?.coverage, 82);
    expect(actualRoute.comfort?.sufficientCoverage, isTrue);
    expect(actualRoute.comfort?.distribution.green, 68);
    expect(actualRoute.comfort?.distribution.unrated, 5);
  });

  group('start heading of a recalculation (radlnavi #51)', () {
    const start = LatLng(48.1437, 11.5362);
    const stop = LatLng(48.1440, 11.5400);
    const destination = LatLng(48.1440, 11.5450);
    const body =
        '{"code":"Ok","routes":[{"geometry":{"type":"LineString","coordinates":[[11.5362,48.1437],[11.545,48.144]]},"legs":[{"steps":[]}],"distance":700,"duration":150}]}';

    test('is sent as bearings of the start only', () async {
      final bearings = <String?>[];
      final api = RadlNaviApi(client: MockClient((request) async {
        bearings.add(request.url.queryParameters['bearings']);
        return Response(body, 200,
            headers: {'content-type': 'application/json; charset=UTF-8'});
      }));
      final heading = RouteStartHeading.fromBearing(270)!;
      await api.route(const [start, destination], startHeading: heading);
      await api.route(const [start, stop, destination], startHeading: heading);
      await api.route(const [start, destination]);
      expect(bearings, ['270,45;', '270,45;;', null]);
    });

    test('reaches the Direct and Discovery endpoints', () async {
      final requests = <Uri>[];
      final api = RadlNaviApi(client: MockClient((request) async {
        requests.add(request.url);
        return Response(body, 200, headers: {
          'content-type': 'application/json; charset=UTF-8',
          if (request.url.host == 'api.radlnavi.munichways.de') ...{
            'x-direct-api-url': 'https://direct.example',
            'x-discovery-api-url': 'https://discovery.example',
          },
        });
      }));
      final heading = RouteStartHeading.fromBearing(90)!;
      await api.route(const [start, destination]);
      await api.routeDirect(const [start, destination], startHeading: heading);
      await api
          .routeDiscovery(const [start, destination], startHeading: heading);
      expect(requests.map((uri) => uri.host), [
        'api.radlnavi.munichways.de',
        'direct.example',
        'discovery.example',
      ]);
      expect(requests.skip(1).map((uri) => uri.queryParameters['bearings']),
          ['90,45;', '90,45;']);
    });
  });

  test('parses OSRM turn-by-turn maneuvers', () async {
    final api = RadlNaviApi(client: MockClient((_) async {
      return Response(
        '{"code":"Ok","routes":[{"geometry":"_p~iF~ps|U_ulLnnqC_mqNvxq`@","legs":[{"steps":[{"distance":80,"duration":20,"name":"Testweg","maneuver":{"location":[11.57,48.14],"type":"turn","modifier":"right"}},{"distance":20,"duration":5,"name":"","maneuver":{"location":[11.571,48.141],"type":"arrive"}}]}],"distance":100,"duration":25}]}',
        200,
        headers: {"content-type": "application/json; charset=UTF-8"},
      );
    }));

    final route = await api.route(const [
      LatLng(48.14, 11.57),
      LatLng(48.141, 11.571),
    ]);

    expect(route.maneuvers, hasLength(2));
    expect(route.maneuvers.first.type, 'turn');
    expect(route.maneuvers.first.modifier, 'right');
    expect(route.maneuvers.first.roadName, 'Testweg');
    expect(route.maneuvers.last.type, 'arrive');
    expect(route.comfort, isNull);
  });

  test('ignores malformed optional comfort metadata', () async {
    final api = RadlNaviApi(client: MockClient((_) async {
      return Response(
        '{"code":"Ok","routes":[{"comfort":{"index":78,"coverage":"unknown","sufficientCoverage":true,"distribution":{}},"geometry":{"type":"LineString","coordinates":[[11.57,48.14],[11.571,48.141]]},"legs":[{"steps":[]}],"distance":100,"duration":25}]}',
        200,
        headers: {"content-type": "application/json; charset=UTF-8"},
      );
    }));

    final route = await api.route(const [
      LatLng(48.14, 11.57),
      LatLng(48.141, 11.571),
    ]);

    expect(route.distance, 100);
    expect(route.comfort, isNull);
  });

  test('separates a final walking section from the cycling route', () async {
    final api = RadlNaviApi(client: MockClient((_) async {
      return Response(
        '{"code":"Ok","routes":[{"geometry":{"type":"LineString","coordinates":[[11.5700,48.1400],[11.5710,48.1410],[11.5715,48.1415]]},"legs":[{"steps":[{"mode":"cycling","name":"Straße","maneuver":{"location":[11.5700,48.1400],"type":"depart"}},{"mode":"walking","name":"Gehweg","maneuver":{"location":[11.5710,48.1410],"type":"turn"}},{"mode":"walking","name":"","maneuver":{"location":[11.5715,48.1415],"type":"arrive"}}]}],"distance":200,"duration":60}]}',
        200,
        headers: {'content-type': 'application/json; charset=UTF-8'},
      );
    }));

    final route = await api.route(const [
      LatLng(48.1400, 11.5700),
      LatLng(48.1416, 11.5716),
    ]);

    expect(route.points, const [
      LatLng(48.1400, 11.5700),
      LatLng(48.1410, 11.5710),
    ]);
    expect(route.destinationConnector, const [
      LatLng(48.1410, 11.5710),
      LatLng(48.1415, 11.5715),
      LatLng(48.1416, 11.5716),
    ]);
    expect(route.maneuvers, hasLength(1));
    expect(route.maneuvers.single.type, 'depart');
    // Missing step metrics use a geometric share, leaving planning unchanged.
    expect(route.distance, 200);
    expect(route.duration, 60);
    expect(route.navigationDistance, closeTo(200 * 2 / 3, 0.01));
    expect(route.navigationDuration, closeTo(60 * 2 / 3, 0.01));
  });

  test('keeps all maneuvers of a round trip with shared walking access',
      () async {
    // Start and destination share the same pushed access. Its final walking
    // step begins exactly at the first outbound turn.
    const access = [11.5700, 48.1400], turn = [11.5710, 48.1400];
    const north = [11.5710, 48.1420], west = [11.5700, 48.1420];
    Map<String, dynamic> step(String mode, String type, List<double> at) => {
          'mode': mode,
          'maneuver': {'type': type, 'modifier': 'right', 'location': at},
        };
    final api = RadlNaviApi(
        client: MockClient((_) async => Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {
                  'geometry': {
                    'type': 'LineString',
                    'coordinates': [access, turn, north, west, turn, access],
                  },
                  'distance': 700,
                  'duration': 180,
                  'legs': [
                    {
                      'steps': [
                        step('pushing bike', 'depart', access),
                        step('cycling', 'turn', turn),
                        step('cycling', 'turn', north),
                        step('cycling', 'turn', west),
                        step('pushing bike', 'turn', turn),
                        step('pushing bike', 'arrive', access),
                      ]
                    }
                  ]
                }
              ]
            }),
            200,
            headers: {'content-type': 'application/json; charset=UTF-8'})));

    final route = await api
        .route(const [LatLng(48.1400, 11.5700), LatLng(48.1400, 11.5700)]);

    expect(route.maneuvers.map((maneuver) => maneuver.location), const [
      LatLng(48.1400, 11.5700),
      LatLng(48.1400, 11.5710),
      LatLng(48.1420, 11.5710),
      LatLng(48.1420, 11.5700),
    ]);
    expect(route.points.last, const LatLng(48.1400, 11.5710));
    expect(route.destinationConnector.first, const LatLng(48.1400, 11.5710));
  });

  for (final mode in ['walking', 'pushing bike']) {
    test(
        'navigation excludes all final $mode step metrics, not intermediate pushing',
        () async {
      final api = RadlNaviApi(
          client: MockClient((_) async => Response(
              jsonEncode({
                'code': 'Ok',
                'routes': [
                  {
                    'geometry': {
                      'type': 'LineString',
                      'coordinates': [
                        [11.57, 48.14],
                        [11.57, 48.142],
                        [11.57, 48.144],
                        [11.57, 48.145],
                        [11.57, 48.146]
                      ]
                    },
                    'distance': 1200,
                    'duration': 900,
                    'legs': [
                      {
                        'steps': [
                          {
                            'mode': 'pushing bike',
                            'distance': 100,
                            'duration': 80,
                            'maneuver': {
                              'type': 'depart',
                              'location': [11.57, 48.14]
                            }
                          },
                          {
                            'mode': 'cycling',
                            'distance': 900,
                            'duration': 520,
                            'maneuver': {
                              'type': 'turn',
                              'location': [11.57, 48.142]
                            }
                          },
                          {
                            'mode': mode,
                            'distance': 120,
                            'duration': 200,
                            'maneuver': {
                              'type': 'turn',
                              'location': [11.57, 48.144]
                            }
                          },
                          {
                            'mode': mode,
                            'distance': 80,
                            'duration': 100,
                            'maneuver': {
                              'type': 'turn',
                              'location': [11.57, 48.145]
                            }
                          },
                          {
                            'mode': mode,
                            'distance': 0,
                            'duration': 0,
                            'maneuver': {
                              'type': 'arrive',
                              'location': [11.57, 48.146]
                            }
                          }
                        ]
                      }
                    ]
                  }
                ]
              }),
              200,
              headers: {'content-type': 'application/json; charset=UTF-8'})));
      final route =
          await api.route(const [LatLng(48.14, 11.57), LatLng(48.146, 11.57)]);
      expect(route.points.last, const LatLng(48.144, 11.57));
      expect(route.navigationDistance, 1000);
      expect(route.navigationDuration, 600);
      expect(route.distance, 1200);
      expect(route.duration, 900);
    });
  }

  test('response with error message, route should throw ApiException',
      () async {
    //Given
    RadlNaviApi api = RadlNaviApi(client: MockClient((req) async {
      //Then
      return Response(
          '{"message":"Number of coordinates needs to be at least two.","code":"InvalidOptions"}',
          400,
          headers: {"content-type": "application/json; charset=UTF-8"});
    }));

    //When / Then
    LatLng from = LatLng(48.142439149231784, 11.578090968904041);
    LatLng to = LatLng(48.14585899848997, 11.588108539581299);
    expect(() => api.route([from, to]), throwsA(TypeMatcher<ApiException>()));
  });

  group('warmup (munichways-radlnavi #55)', () {
    test('asks the API base for the route type, without coordinates', () async {
      final requests = <Request>[];
      final api = RadlNaviApi(
          baseUrl: 'https://example.test/radlnavi/',
          client: MockClient((request) async {
            requests.add(request);
            return Response('{"variant":"discovery"}', 202);
          }));
      await api.warmUp('discovery');
      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
      expect(requests.single.url.toString(),
          'https://example.test/radlnavi/warmup?variant=discovery');
      expect(requests.single.body, isEmpty);
    });

    test('an older backend (404) or a network error is ignored', () async {
      for (final client in [
        MockClient((_) async => Response('Not Found', 404)),
        MockClient((_) async => throw ClientException('offline')),
      ]) {
        await expectLater(
            RadlNaviApi(client: client).warmUp('standard'), completes);
      }
    });

    testWidgets('waits for a slow warm-up, then gives up', (tester) async {
      // From backend 2.9.0 the answer comes after the warm-up, 10-30 s for a
      // cold service; an early cancel can stall it on the server.
      expect(RadlNaviApi.warmUpTimeout,
          greaterThanOrEqualTo(const Duration(seconds: 60)));
      var done = false;
      unawaited(
          RadlNaviApi(client: MockClient((_) => Completer<Response>().future))
              .warmUp('standard')
              .then((_) => done = true));
      await tester.pump(RadlNaviApi.warmUpTimeout - const Duration(seconds: 1));
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(done, isTrue);
    });
  });
}
