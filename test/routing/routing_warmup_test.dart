import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/routing/routing_warmup.dart';

// munichways-radlnavi #55: wake the sleeping Cloud Run services before the
// first route, but never periodically.
void main() {
  late DateTime now;
  late List<String> sent;
  late RoutingWarmup warmup;

  setUp(() {
    now = DateTime(2026, 12, 4, 9);
    sent = [];
    warmup = RoutingWarmup(sent.add, now: () => now);
  });

  test('the app start warms up exactly once with the chosen route type', () {
    warmup.start('discovery');
    warmup.start('discovery');
    expect(sent, ['discovery']);
  });

  test('nothing is sent while every route goes to BRouter', () {
    warmup.start(null);
    expect(sent, isEmpty);
    warmup.variantChanged('standard');
    expect(sent, ['standard']);
  });

  test('a return after more than 10 minutes in the background warms up again',
      () {
    warmup.start('standard');
    warmup.background();
    now = now.add(const Duration(minutes: 9));
    warmup.resumed('standard');
    expect(sent, ['standard'], reason: 'short pause');

    warmup.background();
    now = now.add(const Duration(minutes: 5));
    // Screen on and off again within the pause: still the same absence.
    warmup.background();
    now = now.add(const Duration(minutes: 6));
    warmup.resumed('direct');
    expect(sent, ['standard', 'direct']);

    // Resumed without having been away: nothing.
    now = now.add(const Duration(hours: 1));
    warmup.resumed('direct');
    expect(sent, hasLength(2));
  });

  test('a new route type warms up once, an unchanged one not', () {
    warmup.variantChanged('direct');
    expect(sent, isEmpty, reason: 'before the start');
    warmup.start('standard');
    warmup.variantChanged('standard');
    warmup.variantChanged('direct');
    warmup.variantChanged('direct');
    warmup.variantChanged(null);
    warmup.variantChanged('direct');
    expect(sent, ['standard', 'direct', 'direct']);
  });

  test('nothing is sent before the app start, also not on a return', () {
    warmup.background();
    now = now.add(const Duration(minutes: 30));
    warmup.resumed('standard');
    expect(sent, isEmpty);
  });
}
