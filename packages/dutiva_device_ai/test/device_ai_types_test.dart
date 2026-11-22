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

  test('Gemma comes from Hugging Face unless the app names a mirror', () {
    const m = GemmaModel.gemma4E2B;
    expect(
      m.source(m.deviceFile).toString(),
      'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm',
    );
    expect(
      m.source(m.webFile, mirror: 'https://models.example.ca/gemma').toString(),
      'https://models.example.ca/gemma/gemma-4-E2B-it-gpu.litertlm',
    );
  });

  test("Gemma's chat format wraps one user turn and opens the model's", () {
    expect(
      gemmaPrompt('Rules', 'Hi'),
      '<start_of_turn>user\nRules\n\nHi<end_of_turn>\n<start_of_turn>model\n',
    );
  });
}
