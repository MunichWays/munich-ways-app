import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/saved_routes_store.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/saved_route.dart';

void main() {
  test('one damaged entry neither hides other routes nor blocks saving',
      () async {
    final directory = await Directory.systemTemp.createTemp('saved_routes');
    addTearDown(() => directory.delete(recursive: true));
    final store = SavedRoutesStore(directory: directory);
    SavedRoute route(String name) => SavedRoute(
        name: name,
        start: Place('Start', const LatLng(48.14, 11.56)),
        stops: const [],
        destination: Place('Ziel', const LatLng(48.15, 11.57)));
    await store.add(route('Arbeit'));

    final file = File('${directory.path}/savedRoutes.json');
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    (json['routes'] as List).insert(0, {'name': 42});
    file.writeAsStringSync(jsonEncode(json));

    expect((await store.load()).map((saved) => saved.name), ['Arbeit']);
    await store.add(route('Schwimmbad'));
    expect((await store.load()).map((saved) => saved.name),
        containsAll(['Arbeit', 'Schwimmbad']));
  });
}
