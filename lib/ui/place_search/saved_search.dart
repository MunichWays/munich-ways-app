import 'package:munich_ways/api/munich_street_corrector.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/saved_route.dart';

/// Finds saved destinations ([Place]) and routes ([SavedRoute]) by name,
/// locally and without network access (#336). Keeps the order of [items].
///
/// Case, accents and umlaut spelling are ignored and parts of a name suffice.
/// Only without such a match, names that sound or look alike are offered:
/// speech recognition often spells them differently (Marina/Marena, Jan/Yann).
List<Object> searchSaved(Iterable<Object> items, String query) {
  final queryWords = _words(query);
  if (queryWords.isEmpty) return const [];
  final matches = [
    for (final item in items)
      if (_names(item).any((name) => _contains(name, queryWords))) item,
  ];
  // House numbers must not match approximately.
  if (matches.isNotEmpty || queryWords.join().contains(RegExp(r'\d'))) {
    return matches;
  }
  return [
    for (final item in items)
      if (_isGivenName(item) &&
          _soundsLike(_words(_displayName(item)), queryWords))
        item,
  ];
}

String _displayName(Object item) => switch (item) {
      Place place => place.displayName ?? '',
      SavedRoute route => route.name,
      _ => '',
    };

/// Whether the name was chosen rather than being an address, whose common
/// parts (Bergstraße/Burgstraße) would resemble many other streets. A saved
/// route is named after its destination's address by default.
bool _isGivenName(Object item) =>
    item is Place && item.address != null ||
    !_displayName(item).contains(RegExp(r'[,\d]'));

Iterable<List<String>> _names(Object item) sync* {
  final name = _displayName(item);
  // Of an address only the street or place counts: otherwise "München" would
  // match nearly every saved destination.
  yield _words(
      item is Place && item.address != null ? name : name.split(',').first);
  if (item is Place) yield* item.alternativeNames.map(_words);
}

bool _contains(List<String> name, List<String> query) {
  final joined = query.join();
  return (joined.length >= 3 && name.join().contains(joined)) ||
      query.every((part) => name.any((word) => word.startsWith(part)));
}

bool _soundsLike(List<String> name, List<String> query) {
  final spoken = query.map(_sound).join();
  final sounds = name.map(_sound).toList();
  return {...sounds, sounds.join()}.any((candidate) {
    if (candidate.length < 3) return false;
    if (candidate == spoken) return true;
    final shorter =
        candidate.length < spoken.length ? candidate.length : spoken.length;
    final longer = candidate.length + spoken.length - shorter;
    final tolerance = shorter >= 9
        ? 2
        : shorter >= 5
            ? 1
            : 0;
    return longer - shorter <= tolerance &&
        MunichStreetCorrector.damerauLevenshtein(candidate, spoken) <=
            tolerance;
  });
}

const _accents = {
  'a': 'àáâãäåāăą',
  'ae': 'æ',
  'c': 'çćč',
  'd': 'ďđð',
  'e': 'èéêëēėęě',
  'g': 'ğģ',
  'i': 'ìíîïīįı',
  'l': 'ĺľł',
  'n': 'ñńň',
  'o': 'òóôõöøōő',
  'oe': 'œ',
  'r': 'ŕř',
  's': 'śşšș',
  'ss': 'ß',
  't': 'ţťțþ',
  'u': 'ùúûüūůű',
  'y': 'ýÿ',
  'z': 'źżž',
};

final _baseLetters = {
  for (final entry in _accents.entries)
    for (final accented in entry.value.split('')) accented: entry.key,
};

/// Lower-case words with base letters; "ue" equals "ü" equals "u".
List<String> _words(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[\u0300-\u036f]'), '')
    .split('')
    .map((character) => _baseLetters[character] ?? character)
    .join()
    .replaceAllMapped(RegExp('([aou])e'), (match) => match[1]!)
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((word) => word.isNotEmpty)
    .toList(growable: false);

/// Rough German pronunciation, so that usual spelling variants are equal.
String _sound(String word) => word
    .replaceAll('sch', 'sh')
    .replaceAll('ph', 'f')
    .replaceAll('th', 't')
    .replaceAll('dt', 't')
    .replaceAll('ck', 'k')
    .replaceAll('tz', 'z')
    .replaceAll('x', 'ks')
    .replaceAll('v', 'f')
    .replaceAll(RegExp('(?<![ae])ie'), 'i')
    .replaceAll(RegExp('^ch(?=[rl])|c(?!h)'), 'k')
    .replaceAll(RegExp('^y(?=[aeiou])'), 'j')
    .replaceAll('y', 'i')
    .replaceAll('ei', 'ai')
    .replaceAll(RegExp(r'(?<=[aeiou])h(?![aeiou])'), '')
    .replaceAll(RegExp(r'd$'), 't')
    .replaceAllMapped(RegExp(r'(.)\1+'), (match) => match[1]!);
