# dutiva_wellness

Dutiva Wellness, the Flutter app: iOS, Android (also the Googlebook OS and
Chromebook build) and Linux. Its own account and encrypted vault over the
Rust core, never Invest's (ADR-0002). Today it covers sign-in, Today, and
what Mira knows: her proposals, "Still true?", kept memories, Forget and
Teach Mira.

```bash
flutter run --dart-define=DUTIVA_PREVIEW=true      # sample memories, no server
flutter run --dart-define=SUPABASE_URL=https://<wellness project>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon key>
flutter test
```

Screens talk to the core only through `CorePort` (`lib/core_port.dart`);
tests drive the whole app over `test/fake_core.dart`. See the wiki:
[Wellness app](../../docs/wiki/Wellness-App.md).
