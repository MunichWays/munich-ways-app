import 'dart:async';

import 'package:munich_ways/api/rating_tiles_version.dart';

/// Runs before every test file: the map style must not wait for a real HEAD
/// request of the rating tiles, which never completes in fake test time.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  ratingTilesVersion = _UnversionedRatingTiles();
  await testMain();
}

class _UnversionedRatingTiles extends RatingTilesVersion {
  @override
  Future<String> versionedUrl(String url) async => url;
}
