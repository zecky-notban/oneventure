import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oneventure/core/map/district_bounds.dart';
import 'package:oneventure/core/map/oneventure_map.dart';
import 'package:oneventure/data/oneventure_api.dart';

/// The curated-places layer: the piece the team owns.
///
/// The map itself comes from tiles and is nobody's editorial decision. This
/// layer is — which places appear, what each is called on the map, and the zoom
/// window it appears in — so it is worth testing on its own terms.

const _seedJson = '''
[
  {"id":"vigan","name":"Vigan","label":"Vigan","latitude":17.5754,"longitude":120.3875,
   "kind":"town","town":"Vigan","note":null,"min_zoom":9.0,"max_zoom":18.0,
   "color":"#00C9DB","visible":true},
  {"id":"crisologo","name":"Calle Crisologo","label":"Calle Crisologo",
   "latitude":17.5747,"longitude":120.3869,"kind":"heritage","town":"Vigan",
   "note":"Cobbles.","min_zoom":15.0,"max_zoom":18.0,"color":"#F5A524","visible":true}
]
''';

OneVentureApi apiReturning(http.Response response) => OneVentureApi(
      baseUrl: 'http://unit.test',
      client: MockClient((_) async => response),
    );

void main() {
  group('MapPlace.fromJson', () {
    test('reads every editorial field', () {
      final place = MapPlace.fromJson(jsonDecode(_seedJson)[0] as Map<String, dynamic>);
      expect(place.id, 'vigan');
      expect(place.name, 'Vigan');
      expect(place.label, 'Vigan');
      expect(place.latitude, closeTo(17.5754, 1e-9));
      expect(place.longitude, closeTo(120.3875, 1e-9));
      expect(place.kind, 'town');
      expect(place.isTown, isTrue);
      expect(place.minZoom, 9.0);
      expect(place.maxZoom, 18.0);
      expect(place.color, const Color(0xFF00C9DB));
    });

    test('label falls back to the name when the server omits it', () {
      final place = MapPlace.fromJson({
        'id': 'x',
        'name': 'Bantay',
        'latitude': 17.5811,
        'longitude': 120.3895,
      });
      expect(place.label, 'Bantay');
      expect(place.kind, 'custom');
      expect(place.isTown, isFalse);
      expect(place.color, const Color(0xFFC42A61));
    });

    test('label is independent of name', () {
      // The whole point of the layer: the map can say something different from
      // what the rest of the app calls the place.
      final place = MapPlace.fromJson({
        'id': 'x',
        'name': 'Bantay Bell Tower',
        'label': 'Bantay Bell Tower',
        'latitude': 17.5891,
        'longitude': 120.3897,
      });
      expect(place.label, place.name);
    });

    test('parses six- and eight-digit hex colours', () {
      Color colourOf(String hex) => MapPlace.fromJson({
            'id': 'x',
            'name': 'x',
            'latitude': 17.5,
            'longitude': 120.4,
            'color': hex,
          }).color;
      expect(colourOf('#00C9DB'), const Color(0xFF00C9DB));
      // Eight digits are #RRGGBBAA, so this is the same cyan at 50% alpha.
      expect(colourOf('#8000C9DB'), const Color.fromARGB(0x80, 0x00, 0xC9, 0xDB));
      // ...and leading-zero alpha is a genuinely transparent colour, which the
      // server is allowed to send and the map must not turn into solid cyan.
      expect(colourOf('#00C9DB80'), const Color.fromARGB(0x00, 0xC9, 0xDB, 0x80));
      expect(colourOf('nonsense'), const Color(0xFFC42A61),
          reason: 'a bad colour must not crash the map');
      expect(colourOf('#GGGGGG'), const Color(0xFFC42A61));
    });

    test('equality covers the fields that change rendering', () {
      final a = MapPlace.fromJson(jsonDecode(_seedJson)[0] as Map<String, dynamic>);
      final b = MapPlace.fromJson(jsonDecode(_seedJson)[0] as Map<String, dynamic>);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      final relabelled = MapPlace.fromJson({
        ...(jsonDecode(_seedJson)[0] as Map<String, dynamic>),
        'label': 'Historic Vigan',
      });
      expect(a, isNot(relabelled),
          reason: 'a changed label must re-render the annotation');
    });
  });

  group('OneVentureApi.places', () {
    test('parses the curated list', () async {
      final api = apiReturning(http.Response(_seedJson, 200));
      final places = await api.places();
      expect(places, hasLength(2));
      expect(places.first.isTown, isTrue);
      expect(places.last.isTown, isFalse);
      expect(places.last.minZoom, 15.0);
    });

    test('returns an empty list rather than throwing when the backend is down', () async {
      // A map with no curated labels is still a working map of the district.
      // An error screen where a map should be is strictly worse.
      expect(await apiReturning(http.Response('boom', 500)).places(), isEmpty);
      expect(
        await OneVentureApi(
          baseUrl: 'http://unit.test',
          client: MockClient((_) async => http.Response('down', 200)),
        ).places(),
        isEmpty,
      );
      expect(
        await OneVentureApi(
          baseUrl: 'http://unit.test',
          client: MockClient((_) => throw http.ClientException('refused')),
        ).places(),
        isEmpty,
      );
    });
  });

  group('DistrictBounds', () {
    test('the seeded places are all inside the lock', () {
      const seeded = {
        'Vigan': [17.5754, 120.3875],
        'Bantay': [17.5811, 120.3895],
        'Caoayan': [17.5468, 120.3827],
        'San Vicente': [17.5940, 120.3741],
        'San Ildefonso': [17.6250, 120.3931],
        'Santo Domingo': [17.6390, 120.4098],
        'Magsingal': [17.6849, 120.4248],
        'San Juan': [17.7422, 120.4583],
        'Cabugao': [17.7915, 120.4566],
        'Sinait': [17.8657, 120.4572],
        'Santo Tomas': [17.6390, 120.4396],
      };
      seeded.forEach((name, c) {
        expect(DistrictBounds.contains(c[0], c[1]), isTrue,
            reason: '$name would be unclampable');
      });
    });

    test('the corners are inside and the surroundings are not', () {
      expect(DistrictBounds.contains(DistrictBounds.south, DistrictBounds.west), isTrue);
      expect(DistrictBounds.contains(DistrictBounds.north, DistrictBounds.east), isTrue);
      expect(DistrictBounds.contains(14.5995, 120.9842), isFalse, reason: 'Manila');
      expect(DistrictBounds.contains(17.4930, 120.4600), isFalse, reason: 'Santa');
      expect(DistrictBounds.contains(17.4949, 120.4600), isFalse,
          reason: 'just south of the line');
    });

    test('the zoom band is ordered and inside MapLibre limits', () {
      expect(DistrictBounds.minZoom, lessThan(DistrictBounds.maxZoom));
      expect(DistrictBounds.minZoom, greaterThan(0));
      expect(DistrictBounds.maxZoom, lessThanOrEqualTo(22.0),
          reason: 'MapLibre rejects zooms above 22');
    });
  });
}