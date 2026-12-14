import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/models.dart';
import 'package:oneventure/data/place_service.dart';
import 'package:oneventure/core/map/oneventure_map.dart';
import 'package:oneventure/features/explore/destination_detail_screen.dart';
import 'package:oneventure/main.dart';

import 'fake_backend.dart';

/// Takes a submitted place through the LGU stage and the final Admin stage.
Future<void> approveSubmission(int id, String town) async {
  final auth = AuthService.instance;
  auth.signOut();
  await auth.signIn(
    email: AuthService.demoAdminEmail,
    password: AuthService.demoAdminPassword,
    delay: Duration.zero,
  );
  final made = await ApiClient.instance.createLguAdmin(
    name: 'LGU',
    email: 'lgu-$id@test.ph',
    municipality: town,
  );
  auth.signOut();
  await auth.signIn(
    email: 'lgu-$id@test.ph',
    password: made['temporary_password'] as String,
    delay: Duration.zero,
  );
  await ApiClient.instance.reviewLguSubmission(id, 'approved');
  auth.signOut();
  await auth.signIn(
    email: AuthService.demoAdminEmail,
    password: AuthService.demoAdminPassword,
    delay: Duration.zero,
  );
  await ApiClient.instance.reviewSubmission(id, 'approved');
  auth.signOut();
}

void main() {
  // The native map cannot be built under the test binding (no platform
  // channel), so the detail screen test stubs it like widget_test.dart does.
  setUp(() {
    OneVentureMap.debugSurfaceBuilder = (context) => const SizedBox.expand();
  });
  tearDown(() => OneVentureMap.debugSurfaceBuilder = null);

  /// Pins the location through the map picker. The harness's mocked geolocator
  /// answers with a fixed Vigan fix, so "My location" is deterministic.
  Future<void> pinLocationOnMap(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('location-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('location-use-current')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('location-confirm')));
    await tester.pumpAndSettle();
  }
  setUp(() {
    AuthService.instance.signOut();
    ApiClient.debugInstance = ApiClient.forTest(
      httpClient: FakeOneVentureBackend(),
    );
    PlaceStore.instance.resetForTest();
  });

  tearDown(() {
    PlaceStore.instance.resetForTest();
  });

  test('Destination parses menu and rates payloads', () {
    final diner = Destination.fromJson({
      'id': 'destination-30',
      'destination_id': 30,
      'name': 'Parsed Diner',
      'category': 'Restaurant',
      'latitude': 17.57,
      'longitude': 120.38,
      'avg_meal_cost_php': 165.0,
      'menu': [
        {
          'menu_item_id': 1,
          'name': 'Bagnet',
          'description': 'Crispy',
          'price_php': 250,
          'category': 'Main',
          'sort_order': 1,
        },
      ],
      'rates': <Map<String, dynamic>>[],
    });
    expect(diner.isRestaurant, isTrue);
    expect(diner.isTransient, isFalse);
    expect(diner.menu, hasLength(1));
    expect(diner.menu.single.name, 'Bagnet');
    expect(diner.menu.single.pricePhp, 250);
    expect(diner.rates, isEmpty);

    final stay = Destination.fromJson({
      'id': 'destination-31',
      'destination_id': 31,
      'name': 'Parsed Stay',
      'category': 'Transient / Lodging',
      'latitude': 17.58,
      'longitude': 120.39,
      'lodging_cost_per_night_php': 700.0,
      'rates': [
        {
          'place_rate_id': 2,
          'label': 'For two',
          'capacity': 2,
          'price_per_night_php': 1100,
          'price_per_person_php': 550,
          'sort_order': 1,
        },
      ],
    });
    expect(stay.isTransient, isTrue);
    expect(stay.rates.single.label, 'For two');
    expect(stay.rates.single.capacity, 2);
    expect(stay.rates.single.pricePerPersonPhp, 550);

    // Round-trips through toJson so the owner form can send rows back.
    final encoded = stay.toJson();
    expect((encoded['rates'] as List).single['label'], 'For two');
  });

  test('UserRole maps the backend Place Owner role', () {
    expect(UserRole.fromServer('Place Owner'), UserRole.placeOwner);
    expect(UserRole.placeOwner.label, 'Place Owner');
    expect(UserRole.placeOwner.serverValue, 'Place Owner');
  });

  test('place owner publishes a restaurant menu and transient rates',
      () async {
    final auth = AuthService.instance;
    await auth.signUp(
      name: 'Place Co',
      email: 'owner@test.ph',
      password: 'secret1',
      accountType: UserRole.placeOwner,
      delay: Duration.zero,
    );
    expect(auth.isPlaceOwner, isTrue);
    expect(auth.isLguAdmin, isFalse);

    final store = PlaceStore.instance;
    await store.loadMine();
    expect(store.places, isEmpty);

    final diner = await store.create({
      'name': 'Store Test Kitchen',
      'category': 'Restaurant',
      'latitude': 17.57,
      'longitude': 120.38,
      'town': 'Vigan City',
    });
    final savedMenu = await store.setMenu(diner.serverId!, [
      const MenuItem(
        name: 'Bagnet',
        pricePhp: 250,
        category: 'Main',
        sortOrder: 1,
      ),
      const MenuItem(
        name: 'Iced Tea',
        pricePhp: 90,
        category: 'Drink',
        sortOrder: 2,
      ),
    ]);
    expect(savedMenu.menu, hasLength(2));
    expect(savedMenu.avgMealCostPhp, closeTo(170, 1e-9));

    final stay = await store.create({
      'name': 'Store Test Transient',
      'category': 'Transient / Lodging',
      'latitude': 17.58,
      'longitude': 120.39,
      'town': 'Bantay',
    });
    final savedRates = await store.setRates(stay.serverId!, [
      const PlaceRate(
        label: 'Solo',
        capacity: 1,
        pricePerNightPhp: 700,
        pricePerPersonPhp: 700,
        sortOrder: 1,
      ),
      const PlaceRate(
        label: 'For two',
        capacity: 2,
        pricePerNightPhp: 1100,
        pricePerPersonPhp: 550,
        sortOrder: 2,
      ),
    ]);
    expect(savedRates.rates, hasLength(2));
    // The cheapest room is the nightly estimate the trip budget uses.
    expect(savedRates.lodgingCostPerNightPhp, closeTo(700, 1e-9));

    await store.loadMine();
    expect(store.places, hasLength(2));

    // Two reviews are needed before the traveler catalogue lists the places.
    await approveSubmission(diner.serverId!, 'Vigan City');
    await approveSubmission(stay.serverId!, 'Bantay');

    // The traveler catalogue sees the same menu and rates.
    final public = await ApiClient.instance.getDestinations();
    final rows = public.cast<Map<String, dynamic>>();
    final dinerRow =
        rows.singleWhere((row) => row['name'] == 'Store Test Kitchen');
    expect((dinerRow['menu'] as List), hasLength(2));
    final stayRow =
        rows.singleWhere((row) => row['name'] == 'Store Test Transient');
    expect((stayRow['rates'] as List), hasLength(2));

    // Back on the owner account for the remaining owner writes.
    await auth.signIn(
      email: 'owner@test.ph',
      password: 'secret1',
      delay: Duration.zero,
    );

    // Deleting removes it from the owner's list.
    await store.delete(diner.serverId!);
    await store.loadMine();
    expect(store.places, hasLength(1));

    // A traveler account cannot reach the same surface.
    auth.signOut();
    await auth.signIn(
      email: AuthService.demoEmail,
      password: AuthService.demoPassword,
      delay: Duration.zero,
    );
    await expectLater(
      ApiClient.instance.getMyPlaces(),
      throwsA(isA<ApiException>()),
    );
  });

  test('claim transfers a place only after LGU acceptance and Admin approval',
      () async {
    final auth = AuthService.instance;
    await auth.signUp(
      name: 'Claimer Co',
      email: 'claimer@test.ph',
      password: 'secret1',
      accountType: UserRole.placeOwner,
      delay: Duration.zero,
    );
    final store = PlaceStore.instance;
    await store.loadClaims();
    await store.loadClaimable();

    // Seeded restaurants have no owner, so they are claimable.
    final target = store.claimable.firstWhere(
      (place) => place.category == 'Restaurant',
    );
    await store.requestClaim(target.serverId!, message: 'I run this place.');
    expect(store.claims.single.isPending, isTrue);
    expect(
      store.claimable.any((place) => place.serverId == target.serverId),
      isFalse,
    );
    // A second open claim for the same place is refused.
    await expectLater(
      ApiClient.instance.requestPlaceClaim(target.serverId!),
      throwsA(isA<ApiException>()),
    );

    // Before approval the requester still does not own the place.
    await store.loadMine();
    expect(
      store.places.any((place) => place.serverId == target.serverId),
      isFalse,
    );

    final claim = store.claims.single;

    // The super admin neither sees nor decides a claim before the LGU does.
    auth.signOut();
    await auth.signIn(
      email: AuthService.demoAdminEmail,
      password: AuthService.demoAdminPassword,
      delay: Duration.zero,
    );
    final adminQueue = await ApiClient.instance.getPlaceClaims();
    expect(
      adminQueue
          .cast<Map<String, dynamic>>()
          .any((row) => row['request_id'] == claim.requestId),
      isFalse,
    );
    await expectLater(
      ApiClient.instance.reviewPlaceClaim(claim.requestId, 'approved'),
      throwsA(isA<ApiException>()),
    );

    // A municipal LGU Admin accepts the proof; ownership still does not move.
    final made = await ApiClient.instance.createLguAdmin(
      name: 'LGU Vigan',
      email: 'lgu-claim@test.ph',
      municipality: target.town,
    );
    auth.signOut();
    await auth.signIn(
      email: 'lgu-claim@test.ph',
      password: made['temporary_password'] as String,
      delay: Duration.zero,
    );
    final lguQueue = await ApiClient.instance.getPlaceClaims();
    final lguClaim = lguQueue
        .cast<Map<String, dynamic>>()
        .firstWhere((row) => row['request_id'] == claim.requestId);
    expect(lguClaim['lgu_status'], 'pending');
    final accepted = await ApiClient.instance.reviewPlaceClaim(
      claim.requestId,
      'approved',
    );
    expect(accepted['lgu_status'], 'approved');
    expect(accepted['status'], 'pending');

    await store.loadMine();
    expect(
      store.places.any((place) => place.serverId == target.serverId),
      isFalse,
    );

    // Now it reaches the super admin, whose approval transfers the place.
    auth.signOut();
    await auth.signIn(
      email: AuthService.demoAdminEmail,
      password: AuthService.demoAdminPassword,
      delay: Duration.zero,
    );
    final claims = await ApiClient.instance.getPlaceClaims();
    final pending = claims
        .cast<Map<String, dynamic>>()
        .firstWhere((row) => row['request_id'] == claim.requestId);
    expect(pending['place_name'], target.name);
    expect(pending['requester_email'], 'claimer@test.ph');

    final reviewed = await ApiClient.instance.reviewPlaceClaim(
      claim.requestId,
      'approved',
    );
    expect(reviewed['status'], 'approved');

    final overview = await ApiClient.instance.getAdminOverview();
    expect(overview['claims']['pending'], 0);
    expect(overview['users']['place_owners'], 1);

    // Back as the Place Owner: the place is on their account now.
    auth.signOut();
    await auth.signIn(
      email: 'claimer@test.ph',
      password: 'secret1',
      delay: Duration.zero,
    );
    await store.loadMine();
    expect(
      store.places.any((place) => place.serverId == target.serverId),
      isTrue,
    );
    await store.loadClaimable();
    expect(
      store.claimable.any((place) => place.serverId == target.serverId),
      isFalse,
    );
    await store.loadClaims();
    expect(store.claims.single.isApproved, isTrue);
  });

  testWidgets('place owner adds a restaurant and publishes its menu',
      (tester) async {
    // Tall viewport so the whole form — details with the map-pin location
    // field, two menu rows, and save — is laid out without scrolling.
    tester.view.physicalSize = const Size(1170, 6200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await AuthService.instance.signUp(
      name: 'Place Co',
      email: 'owner-ui@test.ph',
      password: 'secret1',
      accountType: UserRole.placeOwner,
      delay: Duration.zero,
    );
    await tester.pumpWidget(const OneVentureApp());

    for (var i = 0; i < 60 && find.text('My places').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    for (
      var i = 0;
      i < 60 && find.text('No places yet').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(find.text('PLACE'), findsOneWidget);
    // Page header plus the bottom-nav tab label.
    expect(find.text('My places'), findsNWidgets(2));
    expect(find.text('No places yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('place-add-first')));
    await tester.pumpAndSettle();

    // The default category is Restaurant, so the menu editor is showing.
    expect(find.text('Menu'), findsOneWidget);
    expect(find.text('Room & rates'), findsNothing);

    // A new place has no pin: saving is blocked until one is dropped.
    await tester.tap(find.byKey(const Key('place-save')));
    await tester.pumpAndSettle();
    expect(find.text('Pin the location on the map.'), findsOneWidget);

    await pinLocationOnMap(tester);

    await tester.enterText(
      find.byKey(const Key('place-name')),
      'Menu Test Diner',
    );
    await tester.enterText(find.byKey(const Key('place-town')), 'Vigan City');
    await tester.enterText(
      find.byKey(const Key('place-menu-name-0')),
      'Bagnet',
    );
    await tester.enterText(
      find.byKey(const Key('place-menu-price-0')),
      '250',
    );
    await tester.tap(find.byKey(const Key('place-add-menu-item')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('place-menu-name-1')),
      'Iced Tea',
    );
    await tester.enterText(
      find.byKey(const Key('place-menu-price-1')),
      '90',
    );
    await tester.tap(find.byKey(const Key('place-save')));
    await tester.pumpAndSettle();

    expect(find.text('Menu Test Diner'), findsOneWidget);
    expect(find.textContaining('2 menu items'), findsOneWidget);

    final mine = await ApiClient.instance.getMyPlaces();
    expect(mine, hasLength(1));
    final row = mine.single as Map<String, dynamic>;
    expect(row['category'], 'Restaurant');
    expect(row['owner_user_id'], isNotNull);
    expect((row['menu'] as List), hasLength(2));
    expect(
      (row['avg_meal_cost_php'] as num).toDouble(),
      closeTo(170, 1e-9),
    );
  });

  testWidgets('place owner switches category to transient and adds rates',
      (tester) async {
    tester.view.physicalSize = const Size(1170, 5000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await AuthService.instance.signUp(
      name: 'Stay Co',
      email: 'stay-ui@test.ph',
      password: 'secret1',
      accountType: UserRole.placeOwner,
      delay: Duration.zero,
    );
    await tester.pumpWidget(const OneVentureApp());

    for (var i = 0; i < 60 && find.text('No places yet').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    await tester.tap(find.byKey(const Key('place-add-first')));
    await tester.pumpAndSettle();

    await pinLocationOnMap(tester);
    await tester.enterText(
      find.byKey(const Key('place-name')),
      'Rate Test Transient',
    );
    await tester.enterText(find.byKey(const Key('place-town')), 'Vigan City');
    await tester.tap(find.byKey(const Key('place-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transient / Lodging').last);
    await tester.pumpAndSettle();

    // The menu editor is replaced by the rates editor, which starts with one
    // prefilled "Solo" row.
    expect(find.text('Menu'), findsNothing);
    expect(find.text('Room & rates'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('place-rate-night-0')),
      '700',
    );
    await tester.enterText(
      find.byKey(const Key('place-rate-person-0')),
      '700',
    );
    await tester.tap(find.byKey(const Key('place-save')));
    await tester.pumpAndSettle();

    expect(find.text('Rate Test Transient'), findsOneWidget);
    expect(find.textContaining('1 rate option'), findsOneWidget);

    final mine = await ApiClient.instance.getMyPlaces();
    final row = mine.single as Map<String, dynamic>;
    expect(row['category'], 'Transient / Lodging');
    expect((row['rates'] as List), hasLength(1));
    expect((row['rates'] as List).single['label'], 'Solo');
    expect(
      (row['lodging_cost_per_night_php'] as num).toDouble(),
      closeTo(700, 1e-9),
    );
  });

  testWidgets('traveler detail shows the published menu and rates',
      (tester) async {
    await AuthService.instance.signUp(
      name: 'Detail Co',
      email: 'detail@test.ph',
      password: 'secret1',
      accountType: UserRole.placeOwner,
      delay: Duration.zero,
    );
    final store = PlaceStore.instance;
    final diner = await store.create({
      'name': 'Detail Diner',
      'category': 'Restaurant',
      'latitude': 17.57,
      'longitude': 120.38,
      'town': 'Vigan City',
    });
    await store.setMenu(diner.serverId!, [
      const MenuItem(
        name: 'Bagnet',
        description: 'Crispy pork',
        pricePhp: 250,
        category: 'Main',
        sortOrder: 1,
      ),
    ]);
    final stay = await store.create({
      'name': 'Detail Transient',
      'category': 'Transient / Lodging',
      'latitude': 17.58,
      'longitude': 120.39,
      'town': 'Bantay',
    });
    await store.setRates(stay.serverId!, [
      const PlaceRate(
        label: 'For two',
        capacity: 2,
        pricePerNightPhp: 1100,
        pricePerPersonPhp: 550,
        sortOrder: 1,
      ),
    ]);
    await approveSubmission(diner.serverId!, 'Vigan City');
    await approveSubmission(stay.serverId!, 'Bantay');

    // Travelers browse the same catalogue.
    AuthService.instance.signOut();
    await AuthService.instance.signIn(
      email: AuthService.demoEmail,
      password: AuthService.demoPassword,
      delay: Duration.zero,
    );
    await AppStore.instance.syncWithServer();
    final dinerId = AppStore.instance.destinations
        .firstWhere((d) => d.name == 'Detail Diner')
        .id;

    await tester.pumpWidget(
      MaterialApp(home: DestinationDetailScreen(destinationId: dinerId)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Menu'), findsOneWidget);
    expect(find.text('Bagnet'), findsOneWidget);
    expect(find.text('Crispy pork'), findsOneWidget);
    expect(find.textContaining('₱250.00'), findsOneWidget);
    expect(find.text('Room & rates'), findsNothing);
  });

  testWidgets('admin reviews place claims from the Claims tab', (tester) async {
    // A Place Owner first asks for a seeded, unowned restaurant.
    await AuthService.instance.signUp(
      name: 'Claimer Co',
      email: 'adminclaim@test.ph',
      password: 'secret1',
      accountType: UserRole.placeOwner,
      delay: Duration.zero,
    );
    final store = PlaceStore.instance;
    await store.loadClaims();
    await store.loadClaimable();
    final target = store.claimable.firstWhere(
      (place) => place.category == 'Restaurant',
    );
    await store.requestClaim(target.serverId!, message: 'I run this place.');
    final requestId = PlaceStore.instance.claims.single.requestId;

    // The municipal LGU accepts the proof before the claim reaches the Admin.
    AuthService.instance.signOut();
    await AuthService.instance.signIn(
      email: AuthService.demoAdminEmail,
      password: AuthService.demoAdminPassword,
      delay: Duration.zero,
    );
    final made = await ApiClient.instance.createLguAdmin(
      name: 'LGU Vigan',
      email: 'lgu-claims-ui@test.ph',
      municipality: target.town,
    );
    AuthService.instance.signOut();
    await AuthService.instance.signIn(
      email: 'lgu-claims-ui@test.ph',
      password: made['temporary_password'] as String,
      delay: Duration.zero,
    );
    await ApiClient.instance.reviewPlaceClaim(requestId, 'approved');

    AuthService.instance.signOut();
    await AuthService.instance.signIn(
      email: AuthService.demoAdminEmail,
      password: AuthService.demoAdminPassword,
      delay: Duration.zero,
    );
    await tester.pumpWidget(const OneVentureApp());
    for (
      var i = 0;
      i < 60 && find.text('Admin Overview').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 25));
    }

    await tester.tap(find.text('Claims').last);
    await tester.pump(const Duration(milliseconds: 300));
    for (
      var i = 0;
      i < 60 && find.text(target.name).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(find.text('Place claims'), findsOneWidget);
    expect(find.text('I run this place.'), findsOneWidget);
    expect(find.text('Claimer Co'), findsOneWidget);

    await tester.tap(find.text('Approve'));
    await tester.pump(const Duration(milliseconds: 300));
    for (
      var i = 0;
      i < 60 && find.text('Nothing to review').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(find.text('Nothing to review'), findsOneWidget);

    // The transfer is real: the place now belongs to the requester.
    final claims = await ApiClient.instance.getPlaceClaims();
    final reviewed = claims
        .cast<Map<String, dynamic>>()
        .firstWhere((claim) => claim['place_name'] == target.name);
    expect(reviewed['status'], 'approved');
    expect(reviewed['owner_user_id'], reviewed['requester_user_id']);
  });
}
