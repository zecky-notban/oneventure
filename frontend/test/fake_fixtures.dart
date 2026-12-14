import 'package:flutter/material.dart';

import 'package:oneventure/data/models.dart';

/// Test fixtures: the demo content the seeded backend serves.
///
/// These mirror `backend/data/seed/*.csv` (16 district destinations and
/// restaurants plus two dummy gas stations, the vehicle reference rows, and
/// gasoline/diesel prices). They live in the test folder because the app
/// itself is online-first — it has no bundled seed data and renders whatever
/// the backend (or the device cache) provides.
final List<Destination> fakeSeedDestinations = [
  Destination(
    id: 'calle-crisologo',
    name: 'Calle Crisologo',
    category: 'Tourist Destination',
    town: 'Vigan City',
    address: 'Calle Crisologo, Vigan City',
    description:
        'A well-preserved Spanish colonial street lined with cobblestones and '
        'ancestral houses. Best explored on foot, by calesa, or at night when '
        'the old lamps light up.',
    latitude: 17.5747,
    longitude: 120.3869,
    rating: 4.8,
    ratingCount: 1240,
    openingHours: 'Open 24 hours',
  ),
  Destination(
    id: 'bantay-bell-tower',
    name: 'Bantay Bell Tower',
    category: 'Tourist Destination',
    town: 'Bantay',
    address: 'Bantay Church grounds, Bantay',
    description:
        'An old stone watchtower and bell tower near Vigan, offering panoramic '
        'views of the surrounding rice fields and mountains.',
    latitude: 17.5891,
    longitude: 120.3897,
    rating: 4.6,
    ratingCount: 860,
    openingHours: '7:00 AM – 6:00 PM',
  ),
  Destination(
    id: 'magsingal-museum',
    name: 'Magsingal Branch Museum',
    category: 'Tourist Destination',
    town: 'Magsingal',
    address: 'Magsingal, Ilocos Sur',
    description:
        'A National Museum branch housed in a centuries-old convent, showing '
        'Ilocano religious art, antique artifacts, and heritage grounds.',
    latitude: 17.6280,
    longitude: 120.3980,
    rating: 4.5,
    ratingCount: 210,
    openingHours: '8:00 AM – 5:00 PM',
    closedDays: 'Closed Mondays',
  ),
  Destination(
    id: 'baluarte',
    name: 'Baluarte Safari',
    category: 'Tourist Destination',
    town: 'Vigan City',
    address: 'Baluarte, Vigan City',
    description:
        'A wildlife sanctuary and open zoo with deer, birds, and a small '
        'safari trail. A relaxed stop for families travelling with a vehicle.',
    latitude: 17.5780,
    longitude: 120.3950,
    rating: 4.4,
    ratingCount: 730,
    openingHours: '8:00 AM – 6:00 PM',
  ),
  Destination(
    id: 'pagburnayan',
    name: 'Pagburnayan Jar Factory',
    category: 'Tourist Destination',
    town: 'Vigan City',
    address: 'Barangay 7, Vigan City',
    description:
        'A working burnay pottery yard where local artisans shape clay jars by '
        'hand and fire them in traditional kilns.',
    latitude: 17.5680,
    longitude: 120.3820,
    rating: 4.5,
    ratingCount: 340,
    openingHours: '8:00 AM – 5:00 PM',
  ),
  Destination(
    id: 'plaza-salcedo',
    name: 'Plaza Salcedo',
    category: 'Tourist Destination',
    town: 'Vigan City',
    address: 'Plaza Salcedo, Vigan City',
    description:
        'The historic town square beside St. Paul Cathedral, known for its '
        'dancing fountain show in the evening.',
    latitude: 17.5740,
    longitude: 120.3865,
    rating: 4.6,
    ratingCount: 980,
    openingHours: 'Open 24 hours',
  ),
  Destination(
    id: 'mindoro-beach',
    name: 'Mindoro Beach',
    category: 'Tourist Destination',
    town: 'Vigan City',
    address: 'Mindoro, Vigan City',
    description:
        'A quiet stretch of dark sand facing the West Philippine Sea, popular '
        'for sunrise walks and local street food.',
    latitude: 17.5900,
    longitude: 120.3700,
    rating: 4.3,
    ratingCount: 260,
    openingHours: 'Open 24 hours',
  ),
  Destination(
    id: 'cabugao-baybay',
    name: 'Cabugao Baybay',
    category: 'Tourist Destination',
    town: 'Cabugao',
    address: 'Cabugao, Ilocos Sur',
    description:
        'A long coastal stop in the northern district, with open views and '
        'space to park a private vehicle.',
    latitude: 17.7915,
    longitude: 120.4566,
    rating: 4.2,
    ratingCount: 150,
    openingHours: 'Open 24 hours',
  ),
  Destination(
    id: 'sinait-church',
    name: 'Sinait Church',
    category: 'Tourist Destination',
    town: 'Sinait',
    address: 'Sinait, Ilocos Sur',
    description:
        'A heritage church at the northern end of the district, a calm stop on '
        'the way to the Ilocos Norte border.',
    latitude: 17.8657,
    longitude: 120.4572,
    rating: 4.5,
    ratingCount: 190,
    openingHours: '5:00 AM – 8:00 PM',
  ),
  Destination(
    id: 'san-juan',
    name: 'San Juan Coastal Road',
    category: 'Tourist Destination',
    town: 'San Juan',
    address: 'San Juan, Ilocos Sur',
    description:
        'A scenic coastal drive with pull-offs for photos and a short walk to '
        'the shoreline.',
    latitude: 17.7422,
    longitude: 120.4583,
    rating: 4.4,
    ratingCount: 170,
    openingHours: 'Open 24 hours',
  ),
  Destination(
    id: 'santo-domingo',
    name: 'Santo Domingo Church',
    category: 'Tourist Destination',
    town: 'Santo Domingo',
    address: 'Santo Domingo, Ilocos Sur',
    description:
        'A quiet town church and plaza that makes a practical rest stop on a '
        'northern district loop.',
    latitude: 17.6390,
    longitude: 120.4098,
    rating: 4.3,
    ratingCount: 130,
    openingHours: '6:00 AM – 7:00 PM',
  ),
  Destination(
    id: 'irenes-empanada',
    name: "Irene's Empanada",
    category: 'Restaurant',
    town: 'Vigan City',
    address: 'Plaza Burgos, Vigan City',
    description:
        'A Vigan institution for crispy Ilocano empanada stuffed with '
        'longganisa, egg, and vegetables.',
    latitude: 17.5755,
    longitude: 120.3872,
    rating: 4.7,
    ratingCount: 1520,
    openingHours: '8:00 AM – 8:00 PM',
  ),
  Destination(
    id: 'bagnet-8065',
    name: 'Bagnet 8065',
    category: 'Restaurant',
    town: 'Vigan City',
    address: 'Vigan City',
    description:
        'A sit-down restaurant serving bagnet, pinakbet, and other Ilocano '
        'classics near the heritage district.',
    latitude: 17.5742,
    longitude: 120.3865,
    rating: 4.6,
    ratingCount: 640,
    openingHours: '10:00 AM – 9:00 PM',
  ),
  Destination(
    id: 'longganisa-row',
    name: 'Longganisa Row',
    category: 'Restaurant',
    town: 'Vigan City',
    address: 'Public Market, Vigan City',
    description:
        'A cluster of market stalls selling Vigan longganisa and other local '
        'products to take home.',
    latitude: 17.5760,
    longitude: 120.3855,
    rating: 4.5,
    ratingCount: 410,
    openingHours: '6:00 AM – 6:00 PM',
  ),
  Destination(
    id: 'cafe-leona',
    name: 'Cafe Leona',
    category: 'Restaurant',
    town: 'Vigan City',
    address: 'Calle Crisologo, Vigan City',
    description:
        'A heritage-house cafe on Calle Crisologo, good for a sit-down lunch '
        'between walking stops.',
    latitude: 17.5748,
    longitude: 120.3875,
    rating: 4.4,
    ratingCount: 380,
    openingHours: '8:00 AM – 9:00 PM',
  ),
  Destination(
    id: 'pinakbet-farm',
    name: 'Pinakbet Farm',
    category: 'Restaurant',
    town: 'Caoayan',
    address: 'Caoayan, Ilocos Sur',
    description:
        'A countryside dining stop known for pinakbet and fresh local '
        'vegetables, a short drive south of Vigan.',
    latitude: 17.5468,
    longitude: 120.3827,
    rating: 4.5,
    ratingCount: 290,
    openingHours: '9:00 AM – 8:00 PM',
  ),
  // Dummy gas stations along the Vigan–Bantay highway, mirroring the backend
  // seed: Track compares them in its fuel-stop strip.
  Destination(
    id: 'shell-bantay',
    name: 'Shell Bantay',
    category: 'Gas Station',
    town: 'Bantay',
    address: 'National Highway, Bantay',
    description: 'Dummy gas station for the fuel-stop comparison.',
    latitude: 17.5848,
    longitude: 120.3918,
    rating: 4.2,
    ratingCount: 35,
    fuelPricePhp: 62.30,
  ),
  Destination(
    id: 'seaoil-magsingal',
    name: 'Seaoil Magsingal',
    category: 'Gas Station',
    town: 'Magsingal',
    address: 'National Highway, Magsingal',
    description: 'Dummy gas station for the fuel-stop comparison.',
    latitude: 17.6225,
    longitude: 120.4032,
    rating: 4.2,
    ratingCount: 35,
    fuelPricePhp: 62.10,
  ),
];

final List<Vehicle> fakeSeedVehicles = [
  Vehicle(
    id: 'motorcycle',
    type: 'Motorcycle',
    fuelType: FuelType.gasoline,
    ratedKmPerLitre: 40,
    icon: Icons.two_wheeler_rounded,
  ),
  Vehicle(
    id: 'sedan',
    type: 'Sedan / Car',
    fuelType: FuelType.gasoline,
    ratedKmPerLitre: 14,
    icon: Icons.directions_car_rounded,
  ),
  Vehicle(
    id: 'suv',
    type: 'SUV',
    fuelType: FuelType.gasoline,
    ratedKmPerLitre: 10,
    icon: Icons.airport_shuttle_rounded,
  ),
  Vehicle(
    id: 'van',
    type: 'Van',
    fuelType: FuelType.diesel,
    ratedKmPerLitre: 8,
    icon: Icons.directions_bus_rounded,
  ),
];

/// Admin-maintained prices, matching `backend/data/seed/fuel_prices_seed.csv`.
final List<FuelPrice> fakeSeedFuelPrices = [
  FuelPrice(
    fuelType: FuelType.gasoline,
    pricePerLitre: 62.50,
    updatedAt: DateTime(2026, 11, 9, 8),
  ),
  FuelPrice(
    fuelType: FuelType.diesel,
    pricePerLitre: 58.20,
    updatedAt: DateTime(2026, 11, 9, 8),
  ),
];
