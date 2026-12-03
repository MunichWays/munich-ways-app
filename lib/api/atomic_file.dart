import 'dart:io';

/// Replaces [file] with [contents] so readers see either the old or the new
/// file, never a truncated one, even if the app is killed while writing.
///
/// Callers must serialize writes to the same [file]; they share one
/// temporary file.
Future<void> writeFileAtomically(File file, String contents) async {
  final temporary = File('${file.path}.tmp');
  await temporary.create(recursive: true);
  await temporary.writeAsString(contents, flush: true);
  await temporary.rename(file.path);
}

/// Runs file writes one after another; a failed write does not block later
/// ones.
class SerialFileWrites {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() write) {
    final operation = _tail.then((_) => write());
    _tail = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }
}
