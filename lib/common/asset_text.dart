import 'dart:convert';

import 'package:flutter/services.dart';

/// Loads a text asset and decodes it in the calling isolate.
///
/// `AssetBundle.loadString` silently uses `compute()` for assets larger than
/// 50 KB. That isolate path can stall indefinitely on affected Android
/// devices, which would leave the map without a style or a search spinning.
Future<String> loadTextAsset(String key, {AssetBundle? bundle}) async {
  final data = await (bundle ?? rootBundle).load(key);
  return utf8
      .decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
}
