import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/ui/info/rating_formula_sheet.dart';
import 'package:munich_ways/ui/map/cycling_rating_map_style.dart';

void main() {
  test('only the formula page and its sections stay in the sheet', () {
    expect(
        isRatingFormulaPageUrl('https://radlnavi.munichways.de/formel/'), true);
    expect(
        isRatingFormulaPageUrl('https://radlnavi.munichways.de/formel'), true);
    expect(
        isRatingFormulaPageUrl(
            'https://radlnavi.munichways.de/formel/#ausserhalb'),
        true);
    expect(
        isRatingFormulaPageUrl(
            'https://radlnavi.munichways.de/formel/en/#osm-bewertungs-level'),
        true);
    // RadlNavi itself and every other link open in the browser.
    expect(isRatingFormulaPageUrl('https://radlnavi.munichways.de/formel/de/'),
        false);
    expect(isRatingFormulaPageUrl('https://radlnavi.munichways.de/'), false);
    expect(
        isRatingFormulaPageUrl(
            'https://wiki.openstreetmap.org/wiki/DE:Key:class:bicycle'),
        false);
    expect(
        isRatingFormulaPageUrl('http://radlnavi.munichways.de/formel/'), false);
  });

  test('the page follows the app language', () {
    expect(ratingFormulaPageUrl(english: false),
        'https://radlnavi.munichways.de/formel/');
    expect(ratingFormulaPageUrl(english: true),
        'https://radlnavi.munichways.de/formel/en/');
  });

  test('the page script removes the links back to RadlNavi', () {
    expect(ratingFormulaPageScript, contains('a[href="/"]'));
    expect(ratingFormulaPageScript, contains("removeAttribute('target')"));
  });
}
