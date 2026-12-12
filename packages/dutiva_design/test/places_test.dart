import 'package:dutiva_design/places.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class PlaceHarness extends StatelessWidget {
  const PlaceHarness({super.key, required this.places, this.locale = const Locale('en')});
  final Places places;
  final Locale locale;

  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('en'), Locale('fr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: PlaceShell(places: places),
  );
}

class PlaceShell extends StatefulWidget {
  const PlaceShell({super.key, required this.places});
  final Places places;

  @override
  State<PlaceShell> createState() => PlaceShellState();
}

class PlaceShellState extends State<PlaceShell> with PlacesShell {
  int current = 0;

  @override
  Places get places => widget.places;
  @override
  List<String> get destinationPaths => const ['/', '/settings'];
  @override
  List<PlaceLabel> get destinationLabels => [
    PlaceLabel((c) => Localizations.localeOf(c).languageCode == 'fr' ? 'Accueil' : 'Home'),
    PlaceLabel((c) => Localizations.localeOf(c).languageCode == 'fr' ? 'Réglages' : 'Settings'),
  ];
  @override
  int get currentDestination => current;
  @override
  void showDestination(int index) {
    setState(() => current = index);
    placesChanged();
  }

  @override
  String appName(BuildContext context) => 'Harness';

  @override
  PlaceTarget? resolvePlace(Uri uri) {
    if (uri.path != '/record' && uri.path != '/other') return null;
    return PlaceTarget(0, [
      placeRoute<void>(
        path: uri.toString(),
        label: PlaceLabel((_) => uri.path == '/record' ? 'Record' : 'Other'),
        builder: (_) => Text(uri.path == '/record' ? 'record page' : 'other page'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final home = Builder(
      builder: (context) => TextButton(
        onPressed: () => openPlace<void>(
          context,
          path: '/record?tab=a',
          label: PlaceLabel((_) => 'Record'),
          builder: (_) => const Text('record page'),
        ),
        child: const Text('open record'),
      ),
    );
    return Scaffold(
      body: IndexedStack(
        index: current,
        children: [placeNavigator(0, home), placeNavigator(1, const Text('settings'))],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: current,
        onDestinationSelected: showDestination,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}

void main() {
  testWidgets('a query belongs to its route and is never copied to another', (tester) async {
    final places = Places();
    await tester.pumpWidget(PlaceHarness(places: places));
    await tester.pumpAndSettle();
    expect(places.uri, Uri(path: '/'));

    await tester.tap(find.text('open record'));
    await tester.pumpAndSettle();
    expect(places.uri, Uri.parse('/record?tab=a'));
    expect(places.title, 'Record · Harness');

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(places.uri, Uri(path: '/settings'));

    // Back to the record already in its stack: path and query both match.
    places.go(Uri.parse('/record?tab=a'));
    await tester.pumpAndSettle();
    expect(places.uri, Uri.parse('/record?tab=a'));

    // Resolving another route never inherits the last route's query.
    places.go(Uri.parse('/other'));
    await tester.pumpAndSettle();
    expect(places.uri, Uri.parse('/other'));

    // A bare root with a query is not the root route: query is route state,
    // so it does not switch destinations as a metadata-only address would.
    places.go(Uri.parse('/?x=1'));
    await tester.pumpAndSettle();
    expect(places.uri, Uri.parse('/other'));
  });

  testWidgets('a cold browser address waits for the shell and opens its stack', (tester) async {
    final places = Places(start: Uri.parse('/record?tab=a'));
    await tester.pumpWidget(PlaceHarness(places: places));
    await tester.pumpAndSettle();
    expect(find.text('record page'), findsOneWidget);
    expect(places.uri, Uri.parse('/record?tab=a'));
    expect(places.title, 'Record · Harness');
  });

  testWidgets('an unknown address stays put, and each destination keeps its stack', (tester) async {
    final places = Places();
    await tester.pumpWidget(PlaceHarness(places: places));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open record'));
    await tester.pumpAndSettle();
    expect(places.uri, Uri.parse('/record?tab=a'));

    places.go(Uri.parse('/missing'));
    await tester.pumpAndSettle();
    expect(
      places.uri,
      Uri.parse('/record?tab=a'),
      reason: 'an unknown address is rewritten to where the shell stays',
    );
    expect(find.text('record page'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('record page'), findsNothing);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('record page'), findsOneWidget);
    expect(places.uri, Uri.parse('/record?tab=a'));
  });

  testWidgets('a locale change rewrites the localized place title', (tester) async {
    final places = Places();
    await tester.pumpWidget(PlaceHarness(places: places));
    await tester.pumpAndSettle();
    expect(places.title, 'Home · Harness');
    await tester.pumpWidget(PlaceHarness(places: places, locale: const Locale('fr')));
    await tester.pumpAndSettle();
    expect(places.title, 'Accueil · Harness');
  });
}
