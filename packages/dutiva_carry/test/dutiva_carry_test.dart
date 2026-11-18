import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ca.dutiva/carry');

  test('what arrives waits until taken, once', () async {
    final shared = ['Retire at 60'];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'take' && shared.isNotEmpty ? shared.removeAt(0) : null,
    );
    final inbox = CarryInbox.instance;
    var told = 0;
    inbox.addListener(() => told++);
    await inbox.start();
    expect(inbox.waiting, 'Retire at 60');
    expect(told, 1);
    expect(inbox.claim(), 'Retire at 60');
    expect(inbox.claim(), isNull);
    // A newer arrival replaces one not yet taken.
    inbox
      ..arrive('First')
      ..arrive('Second');
    expect(inbox.claim(), 'Second');
  });

  test('a web share target: the text once, the address cleared, nothing else', () {
    var cleared = 0;
    void clear() => cleared++;
    expect(
      sharedIntoPage(Uri.parse('https://x/?text=Sunday%20calls%20help'), clear: clear),
      'Sunday calls help',
    );
    expect(cleared, 1);
    // A shared page's address when there are no words.
    expect(
      sharedIntoPage(Uri.parse('https://x/?url=https%3A%2F%2Fa.b'), clear: clear),
      'https://a.b',
    );
    // An empty share is cleared and brings nothing.
    expect(sharedIntoPage(Uri.parse('https://x/?text=%20'), clear: clear), isNull);
    expect(cleared, 3);
    // An ordinary visit is left alone.
    expect(sharedIntoPage(Uri.parse('https://x/'), clear: clear), isNull);
    expect(cleared, 3);
  });
}
