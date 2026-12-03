// Field test 30.11.2026: prompts were cut off by the next one, e.g. the
// pause notice replaced "Bitte wenden" immediately.
import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/ui/map/navigation_speech_queue.dart';

final _start = DateTime(2026, 11, 30, 14);
DateTime _at(int seconds) => _start.add(Duration(seconds: seconds));

void main() {
  const guidance = NavigationSpeechKind.guidance;
  const status = NavigationSpeechKind.status;

  test('a status message waits for turn guidance, then follows it', () {
    final queue = NavigationSpeechQueue();
    expect(queue.request(guidance, 'Bitte wenden.', _at(0)), isTrue);
    expect(queue.request(status, 'Route verlassen.', _at(1)), isFalse);
    expect(queue.pendingStatus, 'Route verlassen.');
    expect(queue.finished(), 'Route verlassen.');
    expect(queue.finished(), isNull);
  });

  test('newer turn guidance replaces older guidance and status', () {
    final queue = NavigationSpeechQueue();
    expect(queue.request(status, 'Route verlassen.', _at(0)), isTrue);
    expect(queue.request(guidance, 'Hier rechts.', _at(1)), isTrue);
    expect(queue.request(guidance, 'Hier links.', _at(2)), isTrue);
  });

  test('only the latest waiting status message is kept', () {
    final queue = NavigationSpeechQueue();
    queue.request(guidance, 'Hier rechts.', _at(0));
    queue.request(status, 'Route verlassen.', _at(1));
    queue.request(status, 'Kein GPS-Signal.', _at(2));
    expect(queue.finished(), 'Kein GPS-Signal.');
  });

  test('a status message after completed guidance is spoken at once', () {
    final queue = NavigationSpeechQueue();
    queue.request(guidance, 'Hier rechts.', _at(0));
    queue.finished();
    expect(queue.request(status, 'Route verlassen.', _at(1)), isTrue);
  });

  test('a missing completion report blocks status messages only briefly', () {
    final queue = NavigationSpeechQueue();
    queue.request(guidance, 'Hier rechts.', _at(0));
    expect(queue.request(status, 'Route verlassen.', _at(7)), isFalse);
    expect(queue.request(status, 'Route verlassen.', _at(9)), isTrue);
  });

  test('a route change drops waiting messages', () {
    final queue = NavigationSpeechQueue();
    queue.request(guidance, 'Hier rechts.', _at(0));
    queue.request(status, 'Route verlassen.', _at(1));
    queue.clear();
    expect(queue.finished(), isNull);
    expect(queue.request(status, 'Kein GPS-Signal.', _at(2)), isTrue);
  });
}
