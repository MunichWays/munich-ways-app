import 'dart:io';

import 'package:munich_ways/common/logger_setup.dart';
import 'package:package_info_plus/package_info_plus.dart';

const localTestBuild = String.fromEnvironment('LOCAL_TEST_BUILD');

Future<String> loadAppVersionLabel() async {
  final info = await PackageInfo.fromPlatform();
  return formatAppVersionLabel(
    version: info.version,
    buildNumber: info.buildNumber,
    platform: Platform.isIOS ? 'iOS' : 'Android',
    testBuild: localTestBuild,
    diagnosticLogging: diagnosticLogging,
  );
}

String formatAppVersionLabel({
  required String version,
  required String buildNumber,
  required String platform,
  String testBuild = '',
  bool diagnosticLogging = false,
}) {
  final testBuildLabel = testBuild.isEmpty ? '' : ' · Testbuild $testBuild';
  final loggingLabel = diagnosticLogging ? ' · Logs' : '';
  return 'Version $version+$buildNumber · $platform$testBuildLabel$loggingLabel';
}
