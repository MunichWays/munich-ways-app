import 'dart:io';

import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

/// Appends diagnostic log lines to one file per app start.
///
/// Samsung devices fill the 16 MB logcat ring buffer within about 15 minutes,
/// so a road test lost all app lines before they could be collected. The file
/// lives in app-specific external storage on Android
/// (`Android/data/<app>/files/diagnostics`), where `adb pull` can read it from
/// a release build. Only diagnostic test builds use this output.
class DiagnosticFileOutput extends LogOutput {
  DiagnosticFileOutput({
    Future<Directory> Function()? directory,
    DateTime Function()? now,
  })  : _directory = directory ?? diagnosticLogDirectory,
        _now = now ?? DateTime.now;

  static const keptFiles = 5;
  static const maximumBytes = 20 * 1024 * 1024;
  static const _maximumPendingLines = 2000;

  final Future<Directory> Function() _directory;
  final DateTime Function() _now;
  final _pending = <String>[];
  RandomAccessFile? _file;
  bool _closed = false;
  int _written = 0;

  @override
  Future<void> init() async {
    try {
      final directory = await _directory();
      await directory.create(recursive: true);
      _deleteOldFiles(directory);
      final file = File('${directory.path}/munichways-${_stamp(_now())}.log');
      _file = file.openSync(mode: FileMode.append);
      final pending = List.of(_pending);
      _pending.clear();
      pending.forEach(_write);
    } catch (_) {
      // Diagnostics must never affect the app. Console output continues.
      _closed = true;
      _pending.clear();
    }
  }

  @override
  void output(OutputEvent event) {
    if (_closed) return;
    for (final line in event.lines) {
      if (_file == null) {
        if (_pending.length < _maximumPendingLines) _pending.add(line);
      } else {
        _write(line);
      }
    }
  }

  void _write(String line) {
    final file = _file;
    if (file == null || _closed) return;
    try {
      if (_written >= maximumBytes) {
        file.writeStringSync('[diagnostic log limit reached]\n');
        _close();
        return;
      }
      final text = '$line\n';
      // Written synchronously: the OS keeps the data even if Android kills
      // the app process right afterwards.
      file.writeStringSync(text);
      _written += text.length;
    } catch (_) {
      _close();
    }
  }

  void _close() {
    _closed = true;
    try {
      _file?.closeSync();
    } catch (_) {}
    _file = null;
  }

  void _deleteOldFiles(Directory directory) {
    final files = directory
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.log'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    // Keep room for the file of this start.
    for (final file in files.skip(keptFiles - 1)) {
      try {
        file.deleteSync();
      } catch (_) {}
    }
  }

  @override
  Future<void> destroy() async => _close();

  static String _stamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}${two(time.month)}${two(time.day)}-'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}';
  }
}

Future<Directory> diagnosticLogDirectory() async {
  final base = Platform.isAndroid
      ? await getExternalStorageDirectory() ??
          await getApplicationSupportDirectory()
      : await getApplicationDocumentsDirectory();
  return Directory('${base.path}/diagnostics');
}
