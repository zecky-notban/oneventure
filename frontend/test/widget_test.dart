import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oneventure/core/app_nav.dart';
import 'package:oneventure/core/widgets/app_chip.dart';
import 'package:oneventure/core/map/oneventure_map.dart';
import 'package:oneventure/core/utils/trip_estimator.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/models.dart';
import 'package:oneventure/data/route_service.dart';

import 'fake_fixtures.dart';

import 'fake_backend.dart';

import 'package:oneventure/features/auth/profile_screen.dart';
import 'package:oneventure/features/auth/signup_screen.dart';
import 'package:oneventure/features/admin/admin_shell.dart';
import 'package:oneventure/features/explore/explore_screen.dart';
import 'package:oneventure/features/home/home_screen.dart';
import 'package:oneventure/features/track/track_screen.dart';
import 'package:oneventure/main.dart';

void main() {
  group('TripEstimator', () {
    test('distance is a sensible great-circle figure inside the district', () {
      final calle = fakeSeedDestinations.firstWhere(
        (d) => d.id == 'calle-crisologo',
      );
      final bantay = fakeSeedDestinations.firstWhere(
        (d) => d.id == 'bantay-bell-tower',
      );
      final km = TripEstimator.distanceKm(calle, bantay);
      expect(km, greaterThan(1));
      expect(km, lessThan(3));
    });

    test('fuel and expense follow distance, efficiency, and price', () {
      final stops = [
        fakeSeedDestinations.firstWhere((d) => d.id == 'calle-crisologo'),
        fakeSeedDestinations.firstWhere((d) => d.id == 'bantay-bell-tower'),
        fakeSeedDestinations.firstWhere((d) => d.id == 'magsingal-museum'),
      ];
      final sedan = fakeSeedVehicles.firstWhere((v) => v.id == 'sedan');
      final gasoline = fakeSeedFuelPrices.firstWhere(
        (p) => p.fuelType.name == 'gasoline',
      );

      final estimate = TripEstimator.estimate(
        stops: stops,
        vehicle: sedan,
        fuelPrice: gasoline,
      );

      expect(estimate.stops, hasLength(3));
      expect(estimate.distanceKm, greaterThan(0));
      expect(
        estimate.litres,
        closeTo(estimate.distanceKm / sedan.ratedKmPerLitre, 1e-9),
      );
      expect(
        estimate.expense,
        closeTo(estimate.litres * gasoline.pricePerLitre, 1e-9),
      );
      expect(estimate.travelTimeMin, greaterThan(0));
    });

    test('estimate sums every leg from the start through all stops', () {
      final calle = fakeSeedDestinations.firstWhere(
        (d) => d.id == 'calle-crisologo',
      );
      final magsingal = fakeSeedDestinations.firstWhere(
        (d) => d.id == 'magsingal-museum',
      );
      final sedan = fakeSeedVehicles.firstWhere((v) => v.id == 'sedan');
      final gasoline = fakeSeedFuelPrices.firstWhere(
        (p) => p.fuelType.name == 'gasoline',
      );
      final start = Destination(
        id: 'start-location',
        name: 'Start',
        category: 'Starting location',
        town: '',
        latitude: 17.5000,
        longitude: 120.3870,
      );

      // start→A plus A→B, then B→C when there are more stops: the fuel figure
      // covers the whole itinerary, never a single hop.
      final estimate = TripEstimator.estimate(
        stops: [calle, magsingal],
        vehicle: sedan,
        fuelPrice: gasoline,
        start: start,
      );
      final expected =
          TripEstimator.distanceKm(start, calle) +
          TripEstimator.distanceKm(calle, magsingal);
      expect(estimate.distanceKm, closeTo(expected, 1e-9));
      expect(estimate.litres, closeTo(expected / sedan.ratedKmPerLitre, 1e-9));
    });

    test('formatters produce the documented strings', () {
      expect(TripEstimator.peso(1907.2), '₱1,907');
      expect(TripEstimator.peso(0), '₱0');
      expect(TripEstimator.litres(3), '3.00 L');
      expect(TripEstimator.distance(12.34), '12.3 km');
      expect(TripEstimator.duration(45), '45 min');
      expect(TripEstimator.duration(90), '1 h 30 min');
    });
  });

  setUp(() {
    // Global singletons; reset so widget tests are order-safe.
    AppNav.instance.go(0);
    AuthService.instance.signOut();
    // Fresh in-memory backend per test: no trips or accounts leak between
    // tests through background syncs.
    ApiClient.debugInstance = ApiClient.forTest(
      httpClient: FakeOneVentureBackend(),
    );
    // MapLibre is a platform view and cannot be built in a widget test. Swap
    // the native surface for a painted placeholder so every test that reaches a
    // map still exercises the surrounding screen instead of throwing on dispose.
    OneVentureMap.debugSurfaceBuilder = (context) => const ColoredBox(
      color: Color(0xFFFDF1F5),
      child: Center(
        child: Text('map', style: TextStyle(color: Color(0xFF5E6D68))),
      ),
    );
    // Track now asks for the planned route even before a GPS fix exists. Keep
    // that request off the real OSRM demo server in tests.
    RouteService.debugInstance = RouteService(
      client: MockClient((_) async => http.Response('', 404)),
    );
  });

  tearDown(() {
    OneVentureMap.debugSurfaceBuilder = null;
    RouteService.debugInstance = null;
  });

  /// Drives frames until AuthGate's async session-restore + cache-load has
  /// swapped the splash for the real UI.
  Future<void> pumpUntilReady(WidgetTester tester) async {
    for (var i = 0; i < 20 && !AuthService.instance.sessionReady; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // One more frame so AppStore.initialize's notifyListeners lands.
    await tester.pump(const Duration(milliseconds: 16));
  }

  /// Drives frames until [finder] matches — the app is fully online now, so
  /// lists fill from the backend after the screen opens.
  Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    // UI tests exercise the signed-in traveler app.
    await AuthService.instance.signIn(
      email: AuthService.demoEmail,
      password: AuthService.demoPassword,
      delay: Duration.zero,
    );
    await tester.pumpWidget(const OneVentureApp());
    await pumpUntilReady(tester);
  }

  Future<void> pumpAdmin(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await AuthService.instance.signIn(
      email: AuthService.demoAdminEmail,
      password: AuthService.demoAdminPassword,
      delay: Duration.zero,
    );
    await tester.pumpWidget(const OneVentureApp());
    await pumpUntilReady(tester);
  }

  /// Pumps the app signed out: the login wall is the entry screen now.
  Future<void> pumpGuest(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    // Signing in is mandatory, so the signed-out state must not depend on
    // whatever a previous test in this file left behind.
    AuthService.instance.signOut();
    await tester.pumpWidget(const OneVentureApp());
    await pumpUntilReady(tester);
  }

  /// Alias for [pumpGuest]: the wall itself is the login screen.
  Future<void> pumpAuth(WidgetTester tester) async {
    await pumpGuest(tester);
  }

  group('oneVenture traveler UI', () {
    testWidgets('home dashboard shows the hero, status and sections', (
      tester,
    ) async {
      await pumpApp(tester);

      // Matches on the user name rather than the full salutation: the greeting
      // is derived from the clock, so "GOOD MORNING"/"GOOD EVENING" varies.
      expect(find.textContaining('JUAN'), findsOneWidget);
      expect(find.text('Plan Trip'), findsOneWidget);
      // Trips live in the planner now; the old server-trip card is gone.
      expect(find.text('CURRENT TRIP'), findsNothing);
      expect(find.text('Recommended for you'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Destinations to explore'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Destinations to explore'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Where to eat'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Where to eat'), findsOneWidget);
    });

    testWidgets('bottom nav switches to Explore', (tester) async {
      await pumpApp(tester);

      await tester.tap(find.text('Explore').last);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ExploreScreen), findsOneWidget);
      expect(find.text('Discover'), findsOneWidget);
      // The category filter is the shared dropdown: 'All' is the selected
      // value, and its options are only built once opened.
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Category filter'), findsOneWidget);

      await tester.tap(find.text('All'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Restaurants'),
        findsNothing,
      ); // shorthand chips are gone
      // Categories unique to the dropdown (the seed list only carries
      // Tourist Destination / Restaurant badges, which would double-match).
      expect(find.text('Church / Religious Site'), findsOneWidget);
      expect(find.text('Gas Station'), findsOneWidget);
    });

    testWidgets('See all jumps from Home to the Explore tab', (tester) async {
      await pumpApp(tester);

      await tester.scrollUntilVisible(
        find.text('See all'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // scrollUntilVisible stops as soon as the target enters the scrollable,
      // which is still under the floating nav bar. Nudge it clear before tapping.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -160));
      await tester.pump();
      await tester.tap(find.text('See all').first);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ExploreScreen), findsOneWidget);
      expect(find.text('Discover'), findsOneWidget);
    });

    testWidgets('unvisited tabs are not built, and stay built once opened', (
      tester,
    ) async {
      await pumpApp(tester);

      // `skipOffstage: false` throughout: IndexedStack keeps non-selected tabs
      // in the tree but marks them offstage, so the default finder cannot tell
      // "retained" from "never built" — which is the distinction under test.
      Finder live(Type t) => find.byType(t, skipOffstage: false);

      expect(live(HomeScreen), findsOneWidget);
      expect(live(ExploreScreen), findsNothing);
      expect(live(TrackScreen), findsNothing);

      await tester.tap(find.text('Explore').last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(live(ExploreScreen), findsOneWidget);

      await tester.tap(find.text('Home').last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(live(ExploreScreen), findsOneWidget);

      await tester.tap(find.text('Explore').last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(live(ExploreScreen), findsOneWidget);
    });

    testWidgets('Track tab opens with a destination selector', (tester) async {
      await pumpApp(tester);

      await tester.tap(find.text('Track').last);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(TrackScreen), findsOneWidget);
      expect(find.text('Trip Tracking'), findsOneWidget);
      // Destination/vehicle selection now lives in the planner, not here.
      expect(find.text('Destination'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Fuel to arrive'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Fuel to arrive'), findsOneWidget);
      // Track follows the planner now, but a session is still started here (or
      // run as a demo) instead of auto-recording on tab open.
      expect(find.text('Start trip'), findsOneWidget);
      expect(find.text('Simulate'), findsOneWidget);
      expect(find.text('Stop tracking'), findsNothing);
      expect(find.text('Estimate from here'), findsNothing);
    });

    testWidgets('Track shows a quiet fuel strip for stations near the route', (
      tester,
    ) async {
      await pumpApp(tester);

      await tester.tap(find.text('Track').last);
      await tester.pump(const Duration(milliseconds: 300));

      // The demo plan drives Vigan → Bantay → Magsingal, and the seeded
      // highway stations sit within its corridor. The strip is a normal card
      // in the scroll — never a dialog.
      await tester.scrollUntilVisible(
        find.text('Fuel along the route'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Next · Shell Bantay'), findsOneWidget);
      expect(find.textContaining('62.30'), findsOneWidget);
      // Comparison against the following station's pump price: Shell is
      // ₱0.20/L pricier than Seaoil Magsingal further along the route.
      expect(find.textContaining('pricier than Seaoil Magsingal'), findsOneWidget);
    });

    testWidgets('Track can run a simulated trip without moving', (
      tester,
    ) async {
      await pumpApp(tester);

      await tester.tap(find.text('Track').last);
      await tester.pump(const Duration(milliseconds: 300));

      await tester.ensureVisible(find.text('Simulate'));
      await tester.pump();
      await tester.tap(find.text('Simulate'));
      await tester.pump();
      // The demo starts recording and the header says so.
      for (
        var i = 0;
        i < 40 && find.text('Simulated').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      // The header badge may be scrolled off; the session card is always in
      // view and carries the demo state.
      expect(find.textContaining('Simulating to'), findsOneWidget);
      expect(find.text('Demo'), findsOneWidget);

      // Stop the session/demo so the timer does not outlive the test.
      final stopSimulation = find.text('Stop simulation');
      await tester.ensureVisible(
        stopSimulation.evaluate().isNotEmpty
            ? stopSimulation
            : find.text('Stop'),
      );
      await tester.pump();
      await tester.tap(
        stopSimulation.evaluate().isNotEmpty
            ? stopSimulation
            : find.text('Stop'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('profile screen opens from the home avatar', (tester) async {
      await pumpApp(tester);

      await tester.tap(find.byTooltip('Manage profile'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Account details'), findsOneWidget);
      expect(find.text('Change password'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('Log out'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ProfileScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Log out'), findsOneWidget);
    });

    testWidgets('destination detail shows rating and hours, and can be rated', (
      tester,
    ) async {
      await pumpApp(tester);

      await tester.tap(find.text('Explore').last);
      await tester.pump(const Duration(milliseconds: 300));
      await pumpUntilFound(tester, find.text('Calle Crisologo'));

      await tester.tap(find.text('Calle Crisologo').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Opening hours'), findsOneWidget);
      expect(find.text('Rate this place'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Rate this place'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.bySemanticsLabel('4 stars'));
      await tester.pump();

      expect(find.textContaining('You: 4'), findsOneWidget);
      final calleId = AppStore.instance.destinations
          .firstWhere((d) => d.name == 'Calle Crisologo')
          .id;
      expect(AppStore.instance.myRatingFor(calleId), 4);

      // Shared store: leave it unrated for the guest rating test.
      AppStore.instance.clearRating(calleId);
    });
  });

  group('Admin', () {
    testWidgets('admin account lands on the separate admin shell', (
      tester,
    ) async {
      await pumpAdmin(tester);

      expect(find.byType(AdminShell), findsOneWidget);
      expect(find.text('Admin Overview'), findsOneWidget);
      expect(find.text('ADMIN'), findsOneWidget);
    });

    testWidgets('admin creates an LGU admin and gets a temporary password', (
      tester,
    ) async {
      await pumpAdmin(tester);

      await tester.tap(find.text('Add LGU admin'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('lgu-admin-name')),
        'Vigan City LGU',
      );
      await tester.enterText(
        find.byKey(const Key('lgu-admin-email')),
        'newlgu@test.ph',
      );
      await tester.enterText(
        find.byKey(const Key('lgu-admin-town')),
        'Vigan City',
      );
      await tester.tap(find.byKey(const Key('lgu-admin-create')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('LGU admin created'), findsOneWidget);
      expect(find.text('TempPass123'), findsOneWidget);
      expect(find.textContaining('newlgu@test.ph'), findsWidgets);
      // The reworked dashboard: place counts, review queue, and accounts.
      // The stat card and the bottom-nav tab both read "Places".
      expect(find.text('Places'), findsNWidgets(2));
      expect(find.text('Pending review'), findsOneWidget);
      expect(find.text('Tourist accounts'), findsOneWidget);
      expect(find.text('LGU admins'), findsOneWidget);
    });

    testWidgets('admin can open the vehicle manager and its form', (
      tester,
    ) async {
      await pumpAdmin(tester);

      await tester.tap(find.text('Vehicles').last);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Vehicle Data'), findsOneWidget);
      // The catalog is large (300+ models), so assert on the first visible
      // rows rather than a model far down the list.
      expect(find.textContaining('ASTON MARTIN'), findsWidgets);

      await tester.tap(find.byTooltip('Add vehicle'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('New vehicle'), findsOneWidget);
      expect(find.text('Add vehicle'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('New vehicle'), findsNothing);
    });

    testWidgets('vehicle search filters the catalog', (tester) async {
      await pumpAdmin(tester);

      await tester.tap(find.text('Vehicles').last);
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'zzzz');
      await tester.pump();
      expect(find.text('No vehicles found'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'ASTON');
      await tester.pump();
      expect(find.textContaining('ASTON MARTIN'), findsWidgets);
      expect(find.text('No vehicles found'), findsNothing);
    });

    testWidgets('vehicle body-type chips narrow the catalog', (tester) async {
      await pumpAdmin(tester);

      await tester.tap(find.text('Vehicles').last);
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'ASTON');
      await tester.pump();
      expect(find.textContaining('ASTON MARTIN'), findsWidgets);

      // A sedan-only model cannot survive the Motorcycle filter.
      await tester.tap(find.widgetWithText(AppFilterChip, 'Motorcycle'));
      await tester.pump();
      expect(find.text('No vehicles found'), findsOneWidget);

      await tester.tap(find.widgetWithText(AppFilterChip, 'All'));
      await tester.pump();
      expect(find.textContaining('ASTON MARTIN'), findsWidgets);
    });

    testWidgets('admin can open the destinations manager and its form', (
      tester,
    ) async {
      await pumpAdmin(tester);

      await tester.tap(find.text('Places').last);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('places available'), findsOneWidget);

      await tester.tap(find.byTooltip('Add destination'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('New destination'), findsOneWidget);
      expect(find.text('Add destination'), findsOneWidget);

      // The form gained the map-pin location field, website/phone, and
      // fuel-price fields, so Cancel sits below the fold until the sheet is
      // scrolled.
      await tester.dragFrom(const Offset(195, 400), const Offset(0, -700));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('New destination'), findsNothing);
    });
  });

  group('Auth', () {
    test('signUp creates an account and signs in', () async {
      final auth = AuthService.instance;
      await auth.signUp(
        name: 'Maria Santos',
        email: 'maria@test.ph',
        password: 'secret1',
        delay: Duration.zero,
      );
      expect(auth.signedIn, isTrue);
      expect(auth.current?.name, 'Maria Santos');
      expect(auth.current?.role.name, 'traveler');

      await expectLater(
        auth.signUp(
          name: 'Impostor',
          email: 'MARIA@test.ph',
          password: 'x',
          delay: Duration.zero,
        ),
        throwsA(isA<AuthException>()),
      );
    });

    test('signIn validates credentials and roles', () async {
      final auth = AuthService.instance;
      await expectLater(
        auth.signIn(
          email: 'juan@smartour.ph',
          password: 'wrong',
          delay: Duration.zero,
        ),
        throwsA(isA<AuthException>()),
      );
      await auth.signIn(
        email: 'juan@smartour.ph',
        password: 'bagnet123',
        delay: Duration.zero,
      );
      expect(auth.signedIn, isTrue);
      expect(auth.isAdmin, isFalse);

      await auth.signIn(
        email: AuthService.demoAdminEmail,
        password: AuthService.demoAdminPassword,
        delay: Duration.zero,
      );
      expect(auth.isAdmin, isTrue);
    });

    test('leaving mid-login does not sign you in afterwards', () async {
      final auth = AuthService.instance;
      final pending = auth.signIn(
        email: AuthService.demoEmail,
        password: AuthService.demoPassword,
        delay: const Duration(milliseconds: 60),
      );
      // Simulates the Traveler closing the auth screen before the delay ends.
      auth.cancelPendingAuth();
      await expectLater(pending, throwsA(isA<AuthException>()));
      expect(auth.signedIn, isFalse);
    });

    testWidgets('app opens on the login screen when signed out', (tester) async {
      await pumpGuest(tester);

      // Signing in is mandatory: no traveler surface exists behind the wall.
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Login'), findsOneWidget);
      expect(find.text('Sign Up'), findsOneWidget);
      expect(find.textContaining('TRAVELER'), findsNothing);
      expect(find.text('Plan Trip'), findsNothing);
    });

    testWidgets('signing in lands on the Home dashboard', (tester) async {
      await pumpAuth(tester);

      // The login screen no longer shows demo credentials.
      expect(find.textContaining('juan@smartour.ph'), findsNothing);
      expect(find.textContaining('admin@smartour.ph'), findsNothing);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address').first,
        'juan@smartour.ph',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password').first,
        'bagnet123',
      );
      await tester.tap(find.text('Login'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump(const Duration(milliseconds: 400));

      // The gate swapped the wall for the traveler shell.
      expect(find.text('Welcome back'), findsNothing);
      expect(find.textContaining('JUAN'), findsOneWidget);
      expect(find.text('Plan Trip'), findsOneWidget);
      expect(AuthService.instance.signedIn, isTrue);
    });

    testWidgets('wrong password shows the error message', (tester) async {
      await pumpAuth(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address').first,
        'juan@smartour.ph',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password').first,
        'nope',
      );
      await tester.tap(find.text('Login'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));

      expect(find.text('Invalid email or password.'), findsOneWidget);
      expect(find.textContaining('JUAN'), findsNothing);
    });

    testWidgets('Sign Up link opens the registration screen', (tester) async {
      await pumpAuth(tester);

      await tester.tap(find.text('Sign Up'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Create your account'), findsOneWidget);
      expect(find.text('Place owner'), findsOneWidget);
      // LGU Admin accounts are made by the oneVenture Admin, not at sign-up.
      expect(find.text('LGU admin'), findsNothing);
    });

    testWidgets('signup asks for the emailed code before creating the account',
        (tester) async {
      tester.view.physicalSize = const Size(1170, 3400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await pumpAuth(tester);

      await tester.tap(find.text('Sign Up'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Scope to the sign-up route: the login wall stays in the tree behind
      // it, so an unscoped field finder would type into the wrong form.
      Finder signupField(String text) => find.descendant(
            of: find.byType(SignUpScreen),
            matching: find.widgetWithText(TextFormField, text),
          );
      await tester.enterText(signupField('Full name').first, 'OTP Traveler');
      await tester.enterText(
        signupField('Email address').first,
        'otp-ui@test.ph',
      );
      await tester.enterText(signupField('Password').first, 'secret1');
      await tester.enterText(
        signupField('Confirm password').first,
        'secret1',
      );
      await tester.tap(find.text('Create Account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));

      // No account exists until the code is verified.
      expect(find.text('Verify your email'), findsOneWidget);
      expect(AuthService.instance.signedIn, isFalse);

      await tester.enterText(find.byKey(const Key('otp-code')), '123456');
      await tester.tap(find.byKey(const Key('otp-verify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump(const Duration(milliseconds: 500));

      expect(AuthService.instance.signedIn, isTrue);
      expect(AuthService.instance.current?.email, 'otp-ui@test.ph');
    });

    testWidgets('forgot password sends a code and sets a new password',
        (tester) async {
      await pumpAuth(tester);

      await tester.tap(find.byKey(const Key('forgot-password-link')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.enterText(
        find.byKey(const Key('forgot-email')),
        'juan@smartour.ph',
      );
      await tester.tap(find.byKey(const Key('forgot-send')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      await tester.enterText(find.byKey(const Key('forgot-code')), '123456');
      await tester.enterText(
        find.byKey(const Key('forgot-password')),
        'newpass1',
      );
      await tester.enterText(
        find.byKey(const Key('forgot-confirm')),
        'newpass1',
      );
      await tester.tap(find.byKey(const Key('forgot-reset')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Back on the login wall; the new password really signs in.
      expect(find.text('Welcome back'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address').first,
        'juan@smartour.ph',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password').first,
        'newpass1',
      );
      await tester.tap(find.text('Login'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump(const Duration(milliseconds: 400));
      expect(AuthService.instance.signedIn, isTrue);
    });

    testWidgets('rating a place applies to the server average', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final calleId = AppStore.instance.destinations
          .firstWhere((d) => d.name == 'Calle Crisologo')
          .id;
      AppStore.instance.clearRating(calleId);
      await pumpApp(tester);

      await tester.tap(find.text('Explore').last);
      await tester.pump(const Duration(milliseconds: 300));
      await pumpUntilFound(tester, find.text('Calle Crisologo'));
      await tester.tap(find.text('Calle Crisologo').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final star = find.bySemanticsLabel('4 stars');
      await tester.ensureVisible(star);
      await tester.pump();
      await tester.tap(star);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Signed in, so the rating applies straight away — no login prompt.
      expect(find.text('Log in required'), findsNothing);
      expect(AppStore.instance.myRatingFor(calleId), 4);

      // Tidy the shared store for later tests.
      AppStore.instance.clearRating(calleId);
      semantics.dispose();
    });

    testWidgets('Navigate here opens tracking with a way back', (tester) async {
      await pumpApp(tester);

      await tester.tap(find.text('Explore').last);
      await tester.pump(const Duration(milliseconds: 300));
      await pumpUntilFound(tester, find.text('Calle Crisologo'));
      await tester.tap(find.text('Calle Crisologo').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.ensureVisible(find.text('Navigate here'));
      await tester.pump();
      await tester.tap(find.text('Navigate here'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Tracking opens focused on the chosen place, with a way back.
      expect(find.text('Heading to Calle Crisologo'), findsOneWidget);
      expect(find.byTooltip('Back to place'), findsOneWidget);

      await tester.tap(find.byTooltip('Back to place'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      // Back on the destination detail, not stuck on tracking.
      expect(find.text('Navigate here'), findsOneWidget);
      expect(find.text('Heading to Calle Crisologo'), findsNothing);
    });

    testWidgets('changing the profile email needs the emailed code', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Manage profile'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address'),
        'juan.new@smartour.ph',
      );
      await tester.ensureVisible(find.text('Save profile'));
      await tester.tap(find.text('Save profile'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // The old address stays until the new one proves it can get mail.
      expect(find.text('Verify your new email'), findsOneWidget);
      expect(AuthService.instance.current?.email, 'juan@smartour.ph');

      await tester.enterText(find.byKey(const Key('otp-code')), '123456');
      await tester.tap(find.byKey(const Key('otp-verify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(AuthService.instance.current?.email, 'juan.new@smartour.ph');
    });

    testWidgets(
      'profile opens from the avatar and logging out returns to the login wall',
      (tester) async {
        await pumpApp(tester);

        await tester.tap(find.byTooltip('Manage profile'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Account details'), findsOneWidget);

        final logOut = find.text('Log out');
        final profileList = find.descendant(
          of: find.byType(ProfileScreen),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          logOut,
          250,
          scrollable: profileList.first,
        );
        await tester.tap(logOut);
        // One frame for the sign-out notification, one for the post-frame pop,
        // then let the route's exit animation finish.
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));

        // Signing out lands on the mandatory login wall.
        expect(find.text('Account details'), findsNothing);
        expect(find.text('Welcome back'), findsOneWidget);
        expect(find.textContaining('TRAVELER'), findsNothing);
        expect(AuthService.instance.signedIn, isFalse);
      },
    );
  });
}
