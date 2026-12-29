# dutiva_carry

Carrying one memory between Dutiva apps, as
[ADR-0002](../../docs/archive/adr/0002-identity-and-cross-domain-memory.md)
decides: the member sends a memory's words through the operating
system's share sheet, and the receiving app shows what arrived and keeps
it only if they say so. No account, server, container or identifier is
shared between the apps.

```dart
// Sending (the core says which memories may go: `carry_text`).
await carry(await book.carryText(memory.id));

// Receiving: start once, then show what waits.
await CarryInbox.instance.start();
CarryInbox.instance.addListener(() {
  final text = CarryInbox.instance.claim();
  // Show it in full; keep it only through the core's `keep_carried`.
});
```

- **Sending** works wherever `share_plus` has a share sheet.
- **Receiving** is Android for now. Each app declares itself a share
  target in its own manifest (an `ACTION_SEND` `text/plain` filter on a
  `singleTask` activity); the package declares none, so depending on it
  never makes an app a receiver. iOS needs a share extension.

Each app draws its own send and receive screens in its own look, with
the shared words in `package:dutiva_l10n` (`CarryText`).
