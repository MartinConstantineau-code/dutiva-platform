import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a turn becomes a system instruction and one labelled prompt', () {
    final f = flatten([
      (role: 'system', content: 'Rules'),
      (role: 'user', content: 'How big is XEQT?'),
      (role: 'assistant', content: 'About a third.'),
      (role: 'user', content: 'And VFV?'),
    ]);
    expect(f.system, 'Rules');
    expect(
      f.prompt,
      startsWith('Conversation so far:\nHolder: How big is XEQT?\nTally: About a third.'),
    );
    expect(f.prompt, endsWith('And VFV?'));
    expect(flatten([(role: 'user', content: 'Hi')]).prompt, 'Hi');
  });

  test('Gemma comes from Hugging Face, at the pinned revision, unless the app names a mirror', () {
    const m = GemmaModel.gemma4E2B;
    expect(
      m.source(m.deviceFile).toString(),
      'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/2e12bfd869b2962984f97a1f2a26807316d534cc/gemma-4-E2B-it.litertlm',
    );
    expect(
      m.source(m.webFile, mirror: 'https://models.example.ca/gemma').toString(),
      'https://models.example.ca/gemma/gemma-4-E2B-it-web.litertlm',
    );
  });
}
