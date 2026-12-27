import 'package:app/mood.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mood follows memory use', () {
    expect(moodFor(0), Mood.calm);
    expect(moodFor(0.79), Mood.calm);
    expect(moodFor(0.8), Mood.sweaty);
    expect(moodFor(0.89), Mood.sweaty);
    expect(moodFor(0.9), Mood.panicked);
    expect(moodFor(1), Mood.panicked);
  });
}
