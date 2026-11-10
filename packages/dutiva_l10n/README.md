# dutiva_l10n

Every user-facing string in a Dutiva app is an `{ en, fr }` pair. This
package holds the `Msg` type, the supported locales (en-CA, fr-CA) and
the `context.t` / `context.tf` helpers.

```dart
static const codeSent = Msg(
  'If {email} has an invitation, a 6-digit code is on its way.',
  'Si {email} a une invitation, un code à 6 chiffres est en route.',
);

Text(context.tf(S.codeSent, {'email': email}));
```

EN and FR carry the same hedge strength, and French written in this repo
is marked `[FR self-authored]` until reviewed. See the wiki:
[Internationalization](../../docs/wiki/Internationalization.md).
