/// Addresses and titles for every app's pages (the desktop audit,
/// 2026-11-30): in a browser a page has its own address (`/app/people/…`),
/// which can be bookmarked, sent, opened in a new tab and reloaded, and the
/// tab's title says where the person is; Back and Forward move between
/// pages as they do on any site.
///
/// The apps keep their shape: one stack of pages per destination
/// (AGENTS.md rule 8). A page gets an address by being pushed with
/// [placeRoute] or [openPlace]; a page pushed without one (a form, a
/// sheet) keeps the address of the page under it. The app's shell mixes in
/// [PlacesShell], which reports the top page of the current destination to
/// [Places] and takes the person to an address the browser asks for. The
/// app's `MaterialApp.router` runs on [PlacesDelegate] and [PlacesParser].
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';

import 'src/page_title_stub.dart' if (dart.library.js_interop) 'src/page_title_web.dart';

/// A page's name in the tab's title and the browser's history, in the
/// person's language.
class PlaceLabel {
  const PlaceLabel(this.of);
  final String Function(BuildContext context) of;
}

/// A page with an address: [path] in the address bar, [label] in the title.
/// An [instant] page appears without moving: the next item of a list shown
/// beside it (two panes).
Route<T> placeRoute<T>({
  required String path,
  required PlaceLabel label,
  required WidgetBuilder builder,
  bool instant = false,
}) {
  final settings = RouteSettings(name: path, arguments: label);
  if (!instant) return MaterialPageRoute<T>(settings: settings, builder: builder);
  return PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (context, _, _) => builder(context),
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
  );
}

/// Opens a page with an address on the current destination's stack; with
/// [replace], in place of the page on top (the next item of a list beside
/// it).
Future<T?> openPlace<T>(
  BuildContext context, {
  required String path,
  required PlaceLabel label,
  required WidgetBuilder builder,
  bool instant = false,
  bool replace = false,
}) {
  final route = placeRoute<T>(path: path, label: label, builder: builder, instant: instant);
  final stack = Navigator.of(context);
  return replace ? stack.pushReplacement<T, Object?>(route) : stack.push(route);
}

/// Where the person is: the address and the tab's title. One per app.
class Places extends ChangeNotifier {
  Places({Uri? start, this.fallbackTitle = ''}) : _uri = start ?? Uri(path: '/'), _pending = start;

  Uri _uri;
  String _title = '';

  /// The title before the shell is up (signing in): the app's name.
  String fallbackTitle;

  ValueChanged<Uri>? _onGo;
  Uri? _pending;

  Uri get uri => _uri;
  String get title => _title.isEmpty ? fallbackTitle : _title;

  /// The shell says where the person is now.
  void report(Uri uri, String title) {
    if (title != _title) {
      _title = title;
      _describe();
    }
    if (uri != _uri) {
      _uri = uri;
      notifyListeners();
    }
  }

  /// The browser tab's title; the bar's colour is left to the app.
  void _describe() => setPageTitle(title);

  /// The browser asks for [uri] (a link, Back, Forward, a reload): the shell
  /// takes the person there, or, before it is up, once it is.
  void go(Uri uri) {
    _uri = uri;
    final onGo = _onGo;
    if (onGo == null) {
      _pending = uri;
    } else {
      onGo(uri);
    }
  }

  /// The shell is up and takes the person to addresses from now on.
  void attach(ValueChanged<Uri> onGo) {
    _onGo = onGo;
    final pending = _pending;
    _pending = null;
    if (pending != null) onGo(pending);
  }

  /// The shell is gone (signed out): the title is the app's name again.
  void detach(ValueChanged<Uri> onGo) {
    if (_onGo != onGo) return;
    _onGo = null;
    _title = '';
    _describe();
  }
}

/// The browser's address as a [Uri], and back.
class PlacesParser extends RouteInformationParser<Uri> {
  const PlacesParser();

  @override
  Future<Uri> parseRouteInformation(RouteInformation routeInformation) =>
      SynchronousFuture(routeInformation.uri);

  @override
  RouteInformation restoreRouteInformation(Uri configuration) =>
      RouteInformation(uri: configuration);
}

/// The app under one page, its address [Places]'s. The app's own screens
/// (signing in, the shell) are [builder]'s, unchanged.
class PlacesDelegate extends RouterDelegate<Uri>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Uri> {
  PlacesDelegate({required this.places, required this.builder}) {
    places.addListener(notifyListeners);
  }

  final Places places;
  final WidgetBuilder builder;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  Uri? get currentConfiguration => places.uri;

  @override
  Future<void> setNewRoutePath(Uri configuration) {
    places.go(configuration);
    return SynchronousFuture(null);
  }

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    pages: [
      MaterialPage<void>(
        key: const ValueKey('app'),
        child: Builder(builder: builder),
      ),
    ],
    onDidRemovePage: (_) {},
  );

  @override
  void dispose() {
    places.removeListener(notifyListeners);
    super.dispose();
  }
}

/// Addresses without the `#`, under the app's base (`/app/people/…`); the
/// first page is `/app`, as the site drops trailing slashes. Call once in
/// `main`, before `runApp`; it does nothing outside a browser.
void useAppPathUrls() {
  if (kIsWeb) setUrlStrategy(_AppPathStrategy());
}

class _AppPathStrategy extends PathUrlStrategy {
  @override
  String prepareExternalUrl(String internalUrl) {
    final url = super.prepareExternalUrl(internalUrl);
    return url.length > 1 && url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }
}

/// Where an address lives when no stack holds it: the destination, and the
/// pages to open on it, first to last (each with its address).
class PlaceTarget {
  const PlaceTarget(this.destination, [this.pages = const []]);
  final int destination;
  final List<Route<dynamic>> pages;
}

/// Watches one destination's stack.
class _StackWatch extends NavigatorObserver {
  _StackWatch(this.changed);
  final VoidCallback changed;
  final routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.add(route);
    changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.remove(route);
    changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.remove(route);
    changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : routes.indexOf(oldRoute);
    if (newRoute != null) {
      if (i < 0) {
        routes.add(newRoute);
      } else {
        routes[i] = newRoute;
      }
    } else if (i >= 0) {
      routes.removeAt(i);
    }
    changed();
  }
}

/// A shell whose destinations have addresses: each destination's stack of
/// pages ([placeNavigator]), the address and title of the page on top, and
/// the way to an address the browser asks for.
mixin PlacesShell<T extends StatefulWidget> on State<T> {
  /// The app's one [Places].
  Places get places;

  /// Each destination's address, in the rail's order: `/` first.
  List<String> get destinationPaths;

  /// Each destination's name.
  List<PlaceLabel> get destinationLabels;

  /// The destination shown now.
  int get currentDestination;

  /// Shows destination [index] (the rail's tap).
  void showDestination(int index);

  /// The app's name, last in every title.
  String appName(BuildContext context);

  /// Where an address no stack holds lives: a person, a case, a template.
  /// The whole [Uri] arrives here, query included; a query is route state,
  /// not metadata this shell copies onto another page. Null for an address
  /// the app does not know (the person stays put).
  PlaceTarget? resolvePlace(Uri uri) => null;

  /// Destination [index] is one this person reaches (a narrower grant can
  /// take one away); an address on one they don't leaves them put.
  bool reaches(int index) => true;

  late final List<GlobalKey<NavigatorState>> placeKeys = List.generate(
    destinationPaths.length,
    (_) => GlobalKey<NavigatorState>(),
  );
  late final List<_StackWatch> _watches = List.generate(
    destinationPaths.length,
    (_) => _StackWatch(placesChanged),
  );
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    // After the first frame, when every destination's stack is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) places.attach(goToPlace);
    });
    placesChanged();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Place labels are localized; depending on the locale here makes a
    // language change rewrite the tab title even though no navigation happened.
    Localizations.localeOf(context);
    placesChanged();
  }

  @override
  void dispose() {
    places.detach(goToPlace);
    super.dispose();
  }

  /// Destination [index]'s own stack, [first] its first page.
  Widget placeNavigator(int index, Widget first) => Navigator(
    key: placeKeys[index],
    observers: [_watches[index]],
    onGenerateRoute: (_) => placeRoute<void>(
      path: destinationPaths[index],
      label: destinationLabels[index],
      builder: (_) => first,
    ),
  );

  /// The current destination's stack.
  NavigatorState? get currentStack => placeKeys[currentDestination].currentState;

  /// Something moved: report where the person is, after this frame.
  void placesChanged() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        if (mounted) _report();
      })
      // Nothing may be drawing: ask for the frame the report waits on.
      ..ensureVisualUpdate();
  }

  void _report() {
    final routes = _watches[currentDestination].routes;
    final named = [
      for (final r in routes.reversed)
        if (r.settings.name != null && r is PageRoute) r,
    ];
    final path = named.isEmpty ? destinationPaths[currentDestination] : named.first.settings.name!;
    // The page, then (for a record under a place: `/people/…`) the place
    // it is under, then the app: "Ada Lovelace · People · Dutiva HR".
    final words = <String>[];
    final depth = Uri.parse(path).pathSegments.length;
    for (final r in named.take(depth >= 2 ? 2 : 1)) {
      if (r.settings.arguments case final PlaceLabel label) {
        final w = label.of(context);
        if (w.isNotEmpty && !words.contains(w)) words.add(w);
      }
    }
    if (words.isEmpty) words.add(destinationLabels[currentDestination].of(context));
    words.add(appName(context));
    // A query is part of the route's address, not browser metadata: a route
    // that owns state in its query carries it in its route name, and an old
    // entry's query is never copied onto a different route.
    places.report(Uri.parse(path), words.join(' · '));
  }

  /// Gives the keyboard to the top page of the current destination, so its
  /// keys (Page Down, Home) move that page and not one out of sight.
  void focusCurrentPage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final routes = _watches[currentDestination].routes;
      for (final r in routes.reversed) {
        if (r is ModalRoute && r.isCurrent) {
          final page = r.subtreeContext;
          if (page != null && page.mounted) FocusScope.of(page).requestFocus();
          return;
        }
      }
    });
  }

  /// Takes the person to [uri]: a page a stack already holds (Back), a
  /// destination, or the pages [resolvePlace] opens (a link, Forward).
  void goToPlace(Uri uri) => _goTo(uri, retried: false);

  bool _samePlace(String? routeName, Uri target) {
    if (routeName == null) return false;
    final route = Uri.parse(routeName);
    return route.path == target.path && route.query == target.query;
  }

  void _goTo(Uri uri, {required bool retried}) {
    final path = uri.path.isEmpty ? '/' : uri.path;
    final order = [
      currentDestination,
      for (var i = 0; i < destinationPaths.length; i++)
        if (i != currentDestination && reaches(i)) i,
    ];
    for (final i in order) {
      if (_watches[i].routes.any((r) => _samePlace(r.settings.name, uri))) {
        if (i != currentDestination) showDestination(i);
        placeKeys[i].currentState?.popUntil((r) => _samePlace(r.settings.name, uri));
        placesChanged();
        return;
      }
    }
    final root = uri.query.isEmpty ? destinationPaths.indexOf(path) : -1;
    final target = root >= 0 ? PlaceTarget(root) : resolvePlace(uri);
    if (target == null || !reaches(target.destination)) {
      placesChanged();
      return;
    }
    if (target.destination != currentDestination) showDestination(target.destination);
    final stack = placeKeys[target.destination].currentState;
    if (stack == null) {
      // The stack is not built yet (the first frame): once it is, once.
      if (retried) {
        placesChanged();
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goTo(uri, retried: true);
      });
      return;
    }
    stack.popUntil((r) => r.isFirst);
    for (final page in target.pages) {
      stack.push(page);
    }
    placesChanged();
  }
}
