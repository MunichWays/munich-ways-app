import 'dart:async';
import 'dart:io';

import 'package:http/http.dart';
import 'package:munich_ways/api/atomic_file.dart';
import 'package:munich_ways/common/logger_setup.dart';
import 'package:path_provider/path_provider.dart';

var ratingTilesVersion = RatingTilesVersion();

/// Adds the version of the RadlNavi rating tiles to their URL.
///
/// The weekly build replaces `cycling-rating.pmtiles` at the same URL.
/// MapLibre Native keeps the header of the old file from its ambient cache
/// for good and then reads the new file with it: the whole source fails
/// ("Error decompressing PMTiles metadata", maplibre-native #4786). A URL
/// per file version never meets that stale header.
///
/// The version is the ETag of the file, from a HEAD request. Offline, or
/// when the request fails, the last known version is used, so the cached
/// tiles still show.
class RatingTilesVersion {
  RatingTilesVersion({
    Client? client,
    Future<Directory> Function()? directoryProvider,
    this.timeout = const Duration(seconds: 3),
  })  : _client = client ?? Client(),
        _directoryProvider =
            directoryProvider ?? getApplicationSupportDirectory;

  static const _fileName = 'rating_tiles_version.txt';

  final Client _client;
  final Future<Directory> Function() _directoryProvider;
  final Duration timeout;
  final _writes = SerialFileWrites();

  /// [url] with the current file version, or unchanged if none is known.
  Future<String> versionedUrl(String url) async {
    final version = await _currentVersion(url);
    if (version == null || version.isEmpty) return url;
    final uri = Uri.parse(url);
    return uri.replace(
      queryParameters: {...uri.queryParameters, 'v': version},
    ).toString();
  }

  Future<String?> _currentVersion(String url) async {
    final stored = await _read();
    try {
      final response = await _client.head(Uri.parse(url)).timeout(timeout);
      final etag = response.headers['etag'];
      if (response.statusCode == 200 && etag != null && etag.isNotEmpty) {
        final version = etag.replaceAll('"', '');
        if (version != stored) await _write(version);
        return version;
      }
    } catch (error) {
      log.d('Rating tiles version check failed', error: error);
    }
    return stored;
  }

  Future<String?> _read() async {
    try {
      final file = await _file();
      if (!file.existsSync()) return null;
      final version = (await file.readAsString()).trim();
      return version.isEmpty ? null : version;
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(String version) => _writes.run(() async {
        try {
          await writeFileAtomically(await _file(), version);
        } catch (error) {
          log.d('Saving the rating tiles version failed', error: error);
        }
      });

  Future<File> _file() async =>
      File('${(await _directoryProvider()).path}/$_fileName');
}
