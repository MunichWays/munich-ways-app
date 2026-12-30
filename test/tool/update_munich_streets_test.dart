import 'package:flutter_test/flutter_test.dart';

import '../../tool/update_munich_streets.dart';

void main() {
  test('reads unique street names from the address dataset', () {
    expect(
        parseStreets('\uFEFFSTRASSE,STRANAM,HSZ,STADTBEZIRK\r\n'
            '1,Aachener Str.,1,4\r\n1,Aachener Str.,2,4\r\n2,Äußere Str.,1,9\r\n'),
        {'Aachener Str.', 'Äußere Str.'});
    expect(() => parseStreets('<html>'), throwsFormatException);
  });

  test('inserts new streets alphabetically and keeps the existing order', () {
    final update = mergeStreets(
      ['Adamstr.', 'Zornedinger Str.', 'Bergstr.', 'Tunnel'],
      {'Bergstr.', 'Adamstr.', 'Zornedinger Str.', 'Ährenweg', 'Zwergstr.'},
    );
    expect(update.added, ['Ährenweg', 'Zwergstr.']);
    expect(update.removed, ['Tunnel']);
    expect(update.streets,
        ['Adamstr.', 'Ährenweg', 'Zornedinger Str.', 'Bergstr.', 'Zwergstr.']);
  });
}
