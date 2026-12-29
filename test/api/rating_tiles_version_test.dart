import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:munich_ways/api/rating_tiles_version.dart';

const _url = 'https://storage.googleapis.com/bucket/cycling-rating.pmtiles';

void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('tiles-version'));
  tearDown(() => directory.deleteSync(recursive: true));

  RatingTilesVersion version(Future<Response> Function(Request) handler) =>
      RatingTilesVersion(
        client: MockClient(handler),
        directoryProvider: () async => directory,
      );

  test('adds the ETag of the file to the URL, as a HEAD request', () async {
    final requests = <Request>[];
    final url = await version((request) async {
      requests.add(request);
      return Response('', 200, headers: {'etag': '"-CMWotPnZ4ZgDEAE="'});
    }).versionedUrl(_url);

    expect(requests.single.method, 'HEAD');
    expect(requests.single.url.toString(), _url);
    expect(url, '$_url?v=-CMWotPnZ4ZgDEAE%3D');
  });

  test('a new file gets a new URL', () async {
    var etag = '"one"';
    final tiles = version(
      (_) async => Response('', 200, headers: {'etag': etag}),
    );
    final first = await tiles.versionedUrl(_url);
    etag = '"two"';
    expect(await tiles.versionedUrl(_url), isNot(first));
  });

  test('offline it keeps the last known version', () async {
    await version(
      (_) async => Response('', 200, headers: {'etag': '"stored"'}),
    ).versionedUrl(_url);

    final offline = version((_) async => throw const SocketException('none'));
    expect(await offline.versionedUrl(_url), '$_url?v=stored');

    final failing = version((_) async => Response('', 503));
    expect(await failing.versionedUrl(_url), '$_url?v=stored');
  });

  test('without any known version the URL stays unchanged', () async {
    final offline = version((_) async => throw const SocketException('none'));
    expect(await offline.versionedUrl(_url), _url);
  });
}
