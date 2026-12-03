import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:munich_ways/common/logger_setup.dart';

LogEvent _event(Level level) => LogEvent(level, 'message');

void main() {
  test('store builds keep the development-only filter', () {
    // DevelopmentFilter drops every event once asserts are disabled.
    expect(createLogFilter(diagnosticLogging: false, debugBuild: false),
        isA<DevelopmentFilter>());
    expect(diagnosticLogging, isFalse);
  });

  test('debug builds keep every level, with or without the switch', () {
    for (final diagnostic in [false, true]) {
      final filter =
          createLogFilter(diagnosticLogging: diagnostic, debugBuild: true);
      expect(filter, isA<DevelopmentFilter>());
      expect(filter.shouldLog(_event(Level.debug)), isTrue);
    }
  });

  test('diagnostic release builds log info and above only', () {
    final filter = createLogFilter(diagnosticLogging: true, debugBuild: false);
    expect(filter, isA<ProductionFilter>());
    expect(filter.shouldLog(_event(Level.debug)), isFalse);
    expect(filter.shouldLog(_event(Level.info)), isTrue);
    expect(filter.shouldLog(_event(Level.warning)), isTrue);
    expect(filter.shouldLog(_event(Level.error)), isTrue);
  });

  test('only diagnostic release builds add the device log file', () {
    expect(createLogOutput(diagnosticLogging: false, debugBuild: false),
        isA<ConsoleOutput>());
    expect(createLogOutput(diagnosticLogging: true, debugBuild: true),
        isA<ConsoleOutput>());
    expect(createLogOutput(diagnosticLogging: true, debugBuild: false),
        isA<MultiOutput>());
  });
}
