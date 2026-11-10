# dutiva_invest

Dutiva Invest, the Flutter app: iOS, Android (also the Googlebook OS and
Chromebook build) and Linux. Today it covers the Portfolio cash ledger:
sign-in, accounts, totals, recording cash, cancelling, and sync, over the
Rust core.

```bash
flutter run --dart-define=DUTIVA_PREVIEW=true      # sample accounts, no server
flutter run --dart-define=SUPABASE_URL=https://<project>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon key>
flutter test
```

Screens talk to the core only through `CorePort` (`lib/core_port.dart`);
tests drive the whole app over `test/fake_core.dart`. See the wiki:
[Invest app](../../docs/wiki/Invest-App.md).
