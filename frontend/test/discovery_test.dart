import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/models.dart';
import 'package:oneventure/data/poi_categories.dart';

import 'fake_backend.dart';

void main() {
  setUp(() {
    AuthService.instance.signOut();
    ApiClient.debugInstance = ApiClient.forTest(
      httpClient: FakeOneVentureBackend(),
    );
  });

  group('PoiCategories', () {
    test('filter values are All plus every exact backend category', () {
      expect(PoiCategories.filterValues.first, 'All');
      expect(PoiCategories.filterValues.length, PoiCategories.all.length + 1);
      expect(PoiCategories.filterValues, contains('Church / Religious Site'));
      expect(PoiCategories.filterValues, contains('Hotel / Accommodation'));
    });

    test('apiCategoryFor maps the dropdown value for the backend', () {
      expect(PoiCategories.apiCategoryFor('All'), isNull);
      expect(PoiCategories.apiCategoryFor('Restaurant'), 'Restaurant');
      expect(PoiCategories.apiCategoryFor('Cafe'), 'Cafe');
      expect(PoiCategories.apiCategoryFor('Gas Station'), 'Gas Station');
    });

    test('food covers restaurants and cafes', () {
      expect(PoiCategories.isFood('Restaurant'), isTrue);
      expect(PoiCategories.isFood('Cafe'), isTrue);
      expect(PoiCategories.isFood('Park / Recreation'), isFalse);
    });
  });

  group('Destination review fields', () {
    test('parses the discovery payload the backend returns', () {
      final destination = Destination.fromJson({
        'id': 'destination-901',
        'destination_id': 901,
        'name': 'Heritage Cafe Vigan',
        'category': 'Cafe',
        'town': 'Vigan City',
        'latitude': 17.5751,
        'longitude': 120.3865,
        'website': 'https://example.com',
        'phone': '+63 917 000 0000',
        'verification_status': 'pending',
        'lgu_status': 'approved',
      });
      expect(destination.isPendingReview, isTrue);
      expect(destination.isAwaitingAdmin, isTrue);
      expect(destination.isRestaurant, isTrue); // cafes read as food
      expect(destination.website, 'https://example.com');
      expect(destination.serverId, 901);
    });
  });

  group('ApiClient discovery', () {
    test('discoverPlaces returns approved places with pagination fields',
        () async {
      final page = await ApiClient.instance.discoverPlaces(
        category: 'Tourist Destination',
        limit: 2,
      );
      expect(page.items, isNotEmpty);
      expect(page.hasMore, isTrue);
      expect(page.nextOffset, 2);
      final first = page.items.first as Map<String, dynamic>;
      expect(first['id'], startsWith('destination-'));
    });

    test('discoverPlaces forwards a bbox to the query string', () async {
      // The fake does not actually filter by bbox, but the request must carry
      // the parameters without erroring.
      final page = await ApiClient.instance.discoverPlaces(
        south: 17.5,
        west: 120.35,
        north: 17.7,
        east: 120.5,
      );
      expect(page.items, isNotEmpty);
    });
  });
}
