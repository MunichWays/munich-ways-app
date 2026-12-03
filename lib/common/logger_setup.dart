import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:munich_ways/common/diagnostic_log_file.dart';

/// Opt-in device logging for local release/profile test builds, set via
/// `--dart-define=DIAGNOSTIC_LOGGING=true` by
/// `tool/run_local_test_build.ps1 -DiagnosticLogging`. Store builds never pass
/// it and therefore keep logging nothing outside debug builds.
const diagnosticLogging = bool.fromEnvironment('DIAGNOSTIC_LOGGING');

var log = Logger(
  filter: createLogFilter(
      diagnosticLogging: diagnosticLogging, debugBuild: kDebugMode),
  printer: CustomPrinter(),
  output: createLogOutput(
      diagnosticLogging: diagnosticLogging, debugBuild: kDebugMode),
);

/// Diagnostic release/profile builds also write a file on the device, because
/// a long ride overflows the logcat buffer.
LogOutput createLogOutput(
    {required bool diagnosticLogging, required bool debugBuild}) {
  if (debugBuild || !diagnosticLogging) return ConsoleOutput();
  return MultiOutput([ConsoleOutput(), DiagnosticFileOutput()]);
}

/// Debug builds keep every level. Diagnostic release/profile builds keep info
/// and above only: navigation, rerouting and junction events fit a long ride
/// into the logcat buffer, and debug-level response bodies stay off the device.
LogFilter createLogFilter(
    {required bool diagnosticLogging, required bool debugBuild}) {
  if (debugBuild || !diagnosticLogging) return DevelopmentFilter();
  return ProductionFilter()..level = Level.info;
}

/// One Line Logprinter
///
/// Output looks like this:
/// 19:59:43.553[D]package:munich_ways/ui/map/map_screen_model.dart:32:9 <message>
class CustomPrinter extends PrettyPrinter {
  static final stackTraceRegex = RegExp(r'#[0-9]+[\s]+(.+) \(([^\s]+)\)');
  static final levelPrefixes = {
    Level.trace: '[T]',
    Level.debug: '[D]',
    Level.info: '[I]',
    Level.warning: '[W]',
    Level.error: '[E]',
    Level.fatal: '[F]',
  };

  CustomPrinter()
      : super(methodCount: 1, dateTimeFormat: DateTimeFormat.onlyTime);

  @override
  List<String> log(LogEvent event) {
    var messageStr = stringifyMessage(event.message);

    String? stackTraceStr;
    if (event.stackTrace == null) {
      if ((methodCount ?? 0) > 0) {
        stackTraceStr = formatStackTrace(StackTrace.current, methodCount ?? 0);
      }
    } else if ((errorMethodCount ?? 0) > 0) {
      stackTraceStr = formatStackTrace(event.stackTrace, errorMethodCount ?? 0);
    }

    var errorStr = event.error?.toString();

    String? timeStr;
    if (dateTimeFormat == DateTimeFormat.onlyTime) {
      timeStr = getTime(DateTime.now());
    }
    return [
      "$timeStr${levelPrefixes[event.level]}$stackTraceStr $messageStr${errorStr ?? ''}"
    ];
  }

  String? formatStackTrace(StackTrace? stackTrace, int? methodCount) {
    var lines = stackTrace.toString().split("\n");

    var formatted = <String>[];
    var count = 0;
    for (var line in lines) {
      var match = stackTraceRegex.matchAsPrefix(line);
      if (match != null) {
        if (match.group(2)!.startsWith('package:logger') ||
            match
                .group(2)!
                .startsWith('package:munich_ways/common/logger_setup.dart')) {
          continue;
        }
        var newLine = ("${match.group(2)}");
        formatted.add(newLine.replaceAll('<anonymous closure>', '()'));
        if (++count == methodCount) {
          break;
        }
      } else {
        formatted.add(line);
      }
    }

    if (formatted.isEmpty) {
      return null;
    } else {
      return formatted.join('\n');
    }
  }

  @override
  String getTime(DateTime time) {
    String _threeDigits(int n) {
      if (n >= 100) return "$n";
      if (n >= 10) return "0$n";
      return "00$n";
    }

    String _twoDigits(int n) {
      if (n >= 10) return "$n";
      return "0$n";
    }

    String h = _twoDigits(time.hour);
    String min = _twoDigits(time.minute);
    String sec = _twoDigits(time.second);
    String ms = _threeDigits(time.millisecond);
    return "$h:$min:$sec.$ms";
  }
}
