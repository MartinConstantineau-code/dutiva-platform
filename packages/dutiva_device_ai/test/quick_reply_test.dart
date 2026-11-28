import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:flutter_test/flutter_test.dart';

List<DeviceLine> _turn(String words, {int earlier = 0}) => [
  (role: 'system', content: 'You are the assistant.'),
  for (var i = 0; i < earlier; i++) ...[
    (role: 'user', content: 'question $i'),
    (role: 'assistant', content: 'answer $i'),
  ],
  (role: 'user', content: words),
];

void main() {
  test('a greeting, a thank-you or a goodbye alone gets words at once', () {
    expect(quickReply(_turn('Hi!'), 'en'), isNotNull);
    expect(quickReply(_turn('  thank you so much 🙏 '), 'en'), isNotNull);
    expect(quickReply(_turn('Merci beaucoup!'), 'fr'), isNotNull);
    expect(quickReply(_turn('À plus tard'), 'fr'), isNotNull);
    expect(quickReply(_turn('Good night.'), 'en'), isNotNull);
  });

  test('anything more goes to the model', () {
    for (final words in [
      'hi, can you check my vacation days?',
      'thanks, and one more thing',
      'ok',
      'yes',
      'I want to say goodbye',
      '',
    ]) {
      expect(quickReply(_turn(words), 'en'), isNull, reason: words);
    }
  });

  test('replies in the app’s language, and take turns', () {
    expect(quickReply(_turn('salut'), 'fr'), startsWith('Bonjour'));
    final first = quickReply(_turn('thanks'), 'en');
    final next = quickReply(_turn('thanks', earlier: 1), 'en');
    expect(first, isNot(next));
  });

  test('only the person’s words are looked at', () {
    final asked = <DeviceLine>[
      (role: 'system', content: 'You are the assistant.'),
      (role: 'assistant', content: 'hello'),
    ];
    expect(quickReply(asked, 'en'), isNull);
  });

  test('the device answers a greeting with no model at all', () async {
    final words = await const PlatformDeviceAi().reply(_turn('hello'), lang: 'en').join();
    expect(words, isNotEmpty);
  });
}
