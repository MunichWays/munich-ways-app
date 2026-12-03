import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:munich_ways/common/diagnostic_log_file.dart';

OutputEvent _line(String text) =>
    OutputEvent(LogEvent(Level.info, text), [text]);

void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('diag_log'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('lines logged before the directory is ready are kept in order',
      () async {
    final output = DiagnosticFileOutput(
        directory: () async => directory,
        now: () => DateTime(2026, 11, 29, 13, 5, 9));
    output.output(_line('Route start: navigation fix'));
    await output.init();
    output.output(_line('Navigation instruction'));
    await output.destroy();

    final file = File('${directory.path}/munichways-20261129-130509.log');
    expect(file.readAsLinesSync(),
        ['Route start: navigation fix', 'Navigation instruction']);
  });

  test('only the newest files of earlier starts are kept', () async {
    for (var day = 1; day <= 7; day++) {
      File('${directory.path}/munichways-202611${day.toString().padLeft(2, '0')}-080000.log')
          .writeAsStringSync('old');
    }
    final output = DiagnosticFileOutput(
        directory: () async => directory, now: () => DateTime(2026, 11, 29, 8));
    await output.init();
    await output.destroy();

    final names = directory
        .listSync()
        .map((entry) => entry.uri.pathSegments.last)
        .toList()
      ..sort();
    expect(names, [
      'munichways-20261104-080000.log',
      'munichways-20261105-080000.log',
      'munichways-20261106-080000.log',
      'munichways-20261107-080000.log',
      'munichways-20261129-080000.log',
    ]);
  });

  test('an unavailable directory disables the file silently', () async {
    final output = DiagnosticFileOutput(
        directory: () async => throw const FileSystemException('none'));
    output.output(_line('kept in memory only'));
    await output.init();
    output.output(_line('ignored'));
    await output.destroy();
  });
}
