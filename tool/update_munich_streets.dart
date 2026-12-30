// Updates assets/search/munich_streets.txt, the Munich street directory used
// to correct typos in the address search (munich_street_corrector.dart), from
// the official address dataset of the City of Munich (updated weekly):
//   dart run tool/update_munich_streets.dart           show changes
//   dart run tool/update_munich_streets.dart --write   also update the list
// Existing lines keep their order; new streets are inserted alphabetically.
// A renamed street shows up as one new and one removed name.
// RadlNavi has the same tool (frontend/update_munich_streets.mjs); both lists
// should be identical.
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

const _source =
    'https://karten.muenchen.de/resources/gsm/__docs/adressen_aktuell.txt';
const _minimumStreets = 5000;

Future<void> main(List<String> arguments) async {
  final unknown = arguments.where((argument) => argument != '--write');
  if (unknown.isNotEmpty) {
    stderr.writeln('Unknown argument: ${unknown.join(' ')}');
    exitCode = 64;
    return;
  }
  try {
    final response =
        await http.get(Uri.parse(_source)).timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      throw FormatException('$_source: HTTP ${response.statusCode}');
    }
    final official = parseStreets(utf8.decode(response.bodyBytes));
    if (official.length < _minimumStreets) {
      throw FormatException(
          'Only ${official.length} streets, dataset looks incomplete');
    }

    final list = File.fromUri(
        Platform.script.resolve('../assets/search/munich_streets.txt'));
    final content = list.readAsStringSync();
    final current = _lines(content);
    final update = mergeStreets(current, official);
    stdout
      ..writeln('${official.length} streets (list: ${current.length})')
      ..writeln('New (${update.added.length}): ${update.added.join(' | ')}')
      ..writeln(
          'Removed (${update.removed.length}): ${update.removed.join(' | ')}');
    if (update.added.isEmpty && update.removed.isEmpty) {
      stdout.writeln('The list is up to date.');
    } else if (arguments.contains('--write')) {
      final lineBreak = content.contains('\r\n') ? '\r\n' : '\n';
      list.writeAsStringSync(
          update.streets.map((street) => '$street$lineBreak').join());
      stdout.writeln('Written: ${update.streets.length} streets. '
          'Please update the date in assets/search/README.md.');
    } else {
      stdout.writeln('Nothing written. Use --write to update the list.');
    }
  } on Exception catch (error) {
    stderr.writeln('Street list not updated: $error');
    exitCode = 1;
  }
}

List<String> _lines(String content) => const LineSplitter()
    .convert(content)
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

/// The unique `STRANAM` values of the address dataset.
Set<String> parseStreets(String csv) {
  final lines = _lines(csv.replaceFirst('\uFEFF', ''));
  final column = lines.isEmpty ? -1 : lines.first.split(',').indexOf('STRANAM');
  if (column < 0) throw const FormatException('Column STRANAM missing');
  // Street names contain no commas, so a simple split is enough.
  return {
    for (final line in lines.skip(1))
      if (line.split(',') case final cells
          when cells.length > column && cells[column].trim().isNotEmpty)
        cells[column].trim()
  };
}

({List<String> streets, List<String> added, List<String> removed}) mergeStreets(
    List<String> current, Set<String> official) {
  int compare(String a, String b) => _sortKey(a).compareTo(_sortKey(b));
  final added = official.difference(current.toSet()).toList()..sort(compare);
  final removed =
      current.where((street) => !official.contains(street)).toList();
  final streets = current.where(official.contains).toList();
  for (final street in added) {
    final index = streets.indexWhere((other) => compare(other, street) > 0);
    streets.insert(index < 0 ? streets.length : index, street);
  }
  return (streets: streets, added: added, removed: removed);
}

/// German dictionary order: umlauts sort like their base letters.
String _sortKey(String street) => street
    .toLowerCase()
    .replaceAll('ä', 'a')
    .replaceAll('ö', 'o')
    .replaceAll('ü', 'u')
    .replaceAll('ß', 'ss')
    .replaceAll('é', 'e');
