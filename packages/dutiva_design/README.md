# dutiva_design

The Dutiva design system for Flutter: semantic colour tokens, the two
designed themes (dark is the signature, light a designed peer), the
spacing scale and the layout breakpoint.

```dart
MaterialApp(
  theme: dutivaTheme(DutivaTokens.light, Brightness.light),
  darkTheme: dutivaTheme(DutivaTokens.dark, Brightness.dark),
);

final t = DutivaTokens.of(context);
Text('…', style: TextStyle(color: t.text2));
```

Read colours by meaning, never as literals, and never branch on the
theme. The full token table and rules are in the wiki:
[Design system](../../docs/wiki/Design-System.md).
