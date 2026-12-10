import 'package:flutter/material.dart';

/// Account types. Travelers plan trips, LGU Admins manage the gas stations and
/// review submissions in their municipality, Place Owners manage
/// restaurants/stays, and the Admin maintains reference data.
enum UserRole {
  traveler,
  lguAdmin,
  placeOwner,
  admin;

  String get label => switch (this) {
        UserRole.traveler => 'Traveler',
        UserRole.lguAdmin => 'LGU Admin',
        UserRole.placeOwner => 'Place Owner',
        UserRole.admin => 'Admin',
      };

  /// The role string the backend stores in `users.role`.
  String get serverValue => switch (this) {
        UserRole.traveler => 'Traveler',
        UserRole.lguAdmin => 'LGU Admin',
        UserRole.placeOwner => 'Place Owner',
        UserRole.admin => 'Admin',
      };

  static UserRole fromServer(String? value) => switch (value) {
        'Admin' => UserRole.admin,
        'LGU Admin' => UserRole.lguAdmin,
        'Place Owner' => UserRole.placeOwner,
        _ => UserRole.traveler,
      };
}

/// Fuel types maintained by the Admin and used in the expense estimate.
enum FuelType {
  gasoline,
  diesel;

  String get label => this == FuelType.gasoline ? 'Gasoline' : 'Diesel';

  String get id => name;
}

/// The fuel products a gas station can price. Wider than [FuelType] on purpose:
/// a station sells premium gasoline and kerosene too, even though vehicles in
/// the catalogue only run on regular gasoline or diesel.
class StationFuelTypes {
  StationFuelTypes._();

  static const String gasoline = 'gasoline';
  static const String premiumGasoline = 'premium_gasoline';
  static const String diesel = 'diesel';
  static const String kerosene = 'kerosene';

  /// Display order used by the LGU station form and the station detail.
  static const List<String> all = [
    gasoline,
    premiumGasoline,
    diesel,
    kerosene,
  ];

  static const Map<String, String> labels = {
    gasoline: 'Gasoline (Regular)',
    premiumGasoline: 'Premium Gasoline',
    diesel: 'Diesel',
    kerosene: 'Kerosene',
  };

  static String label(String fuelType) =>
      labels[fuelType] ?? fuelType.replaceAll('_', ' ');
}

/// One dish or drink on a restaurant/cafe menu.
class MenuItem {
  final int? menuItemId;
  final String name;
  final String? description;
  final double pricePhp;
  final String? category;
  final int sortOrder;

  const MenuItem({
    this.menuItemId,
    required this.name,
    this.description,
    required this.pricePhp,
    this.category,
    this.sortOrder = 0,
  });

  factory MenuItem.fromJson(Map<String, dynamic> json) => MenuItem(
        menuItemId: (json['menu_item_id'] as num?)?.toInt(),
        name: (json['name'] ?? '') as String,
        description: json['description'] as String?,
        pricePhp: (json['price_php'] as num?)?.toDouble() ?? 0,
        category: json['category'] as String?,
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        if (menuItemId != null) 'menu_item_id': menuItemId,
        'name': name,
        'description': description,
        'price_php': pricePhp,
        'category': category,
        'sort_order': sortOrder,
      };
}

/// One transient/lodging option, e.g. "Solo" or "For two".
class PlaceRate {
  final int? placeRateId;
  final String label;
  final int capacity;
  final double pricePerNightPhp;
  final double? pricePerPersonPhp;
  final String? description;
  final int sortOrder;

  const PlaceRate({
    this.placeRateId,
    required this.label,
    required this.capacity,
    required this.pricePerNightPhp,
    this.pricePerPersonPhp,
    this.description,
    this.sortOrder = 0,
  });

  factory PlaceRate.fromJson(Map<String, dynamic> json) => PlaceRate(
        placeRateId: (json['place_rate_id'] as num?)?.toInt(),
        label: (json['label'] ?? '') as String,
        capacity: (json['capacity'] as num?)?.toInt() ?? 1,
        pricePerNightPhp:
            (json['price_per_night_php'] as num?)?.toDouble() ?? 0,
        pricePerPersonPhp:
            (json['price_per_person_php'] as num?)?.toDouble(),
        description: json['description'] as String?,
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        if (placeRateId != null) 'place_rate_id': placeRateId,
        'label': label,
        'capacity': capacity,
        'price_per_night_php': pricePerNightPhp,
        'price_per_person_php': pricePerPersonPhp,
        'description': description,
        'sort_order': sortOrder,
      };
}

/// One public image attached to a listing.
class ListingImage {
  final int imageId;
  final String url;
  final String? caption;
  final int displayOrder;

  const ListingImage({
    required this.imageId,
    required this.url,
    this.caption,
    this.displayOrder = 0,
  });

  factory ListingImage.fromJson(Map<String, dynamic> json) => ListingImage(
        imageId: (json['image_id'] as num).toInt(),
        url: (json['url'] ?? '') as String,
        caption: json['caption'] as String?,
        displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'image_id': imageId,
        'url': url,
        'caption': caption,
        'display_order': displayOrder,
      };
}

/// A confidential supporting document. Only the owner and authorized
/// reviewers receive these records; they never appear in public listing data.
class SupportingDocument {
  final int documentId;
  final String documentType;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final DateTime? uploadedAt;
  final String url;
  final String downloadUrl;

  const SupportingDocument({
    required this.documentId,
    required this.documentType,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    this.uploadedAt,
    required this.url,
    required this.downloadUrl,
  });

  bool get isImage => mimeType.startsWith('image/');
  bool get isPdf => mimeType == 'application/pdf';

  factory SupportingDocument.fromJson(Map<String, dynamic> json) =>
      SupportingDocument(
        documentId: (json['document_id'] as num).toInt(),
        documentType: (json['document_type'] ?? 'Document') as String,
        fileName: (json['file_name'] ?? '') as String,
        mimeType: (json['mime_type'] ?? '') as String,
        sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
        uploadedAt: DateTime.tryParse(json['uploaded_at'] as String? ?? ''),
        url: (json['url'] ?? '') as String,
        downloadUrl: (json['download_url'] ?? json['url'] ?? '') as String,
      );
}

/// A Place Owner's request to take over an existing unowned place.
class PlaceClaim {
  final int requestId;
  final int destinationId;
  final String placeName;
  final String category;
  final String town;

  /// Final decision: `pending`, `approved`, or `rejected`.
  final String status;

  /// Municipal stage: `pending`, `approved`, or `rejected`. A claim only
  /// reaches the super admin once this is `approved`.
  final String lguStatus;
  final String? message;
  final DateTime? createdAt;
  final DateTime? reviewedAt;
  final DateTime? lguReviewedAt;
  final String? requesterName;
  final String? requesterEmail;
  final String? reviewRemarks;
  final String? lguRemarks;
  final List<SupportingDocument> documents;
  final int documentCount;

  const PlaceClaim({
    required this.requestId,
    required this.destinationId,
    required this.placeName,
    required this.category,
    required this.town,
    required this.status,
    this.lguStatus = 'pending',
    this.message,
    this.createdAt,
    this.reviewedAt,
    this.lguReviewedAt,
    this.requesterName,
    this.requesterEmail,
    this.reviewRemarks,
    this.lguRemarks,
    this.documents = const [],
    this.documentCount = 0,
  });

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';

  /// Still waiting for the municipal LGU Admin to accept the proof.
  bool get isAwaitingLgu => status == 'pending' && lguStatus != 'approved';

  /// Accepted by the LGU and now waiting for the super admin's final call.
  bool get isAwaitingAdmin => status == 'pending' && lguStatus == 'approved';

  /// The LGU stage is already complete (accepted or rejected).
  bool get lguReviewed => lguStatus != 'pending';

  factory PlaceClaim.fromJson(Map<String, dynamic> json) => PlaceClaim(
        requestId: (json['request_id'] as num).toInt(),
        destinationId: (json['destination_id'] as num).toInt(),
        placeName: (json['place_name'] ?? '') as String,
        category: (json['category'] ?? '') as String,
        town: (json['town'] ?? '') as String,
        status: (json['status'] ?? 'pending') as String,
        lguStatus: (json['lgu_status'] as String?) ??
            (json['status'] == 'approved' || json['status'] == 'rejected'
                ? json['status'] as String
                : 'pending'),
        message: json['message'] as String?,
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
        reviewedAt: DateTime.tryParse(json['reviewed_at'] as String? ?? ''),
        lguReviewedAt:
            DateTime.tryParse(json['lgu_reviewed_at'] as String? ?? ''),
        requesterName: json['requester_name'] as String?,
        requesterEmail: json['requester_email'] as String?,
        reviewRemarks: json['review_remarks'] as String?,
        lguRemarks: json['lgu_remarks'] as String?,
        documentCount: (json['document_count'] as num?)?.toInt() ??
            ((json['documents'] is List
                    ? json['documents'] as List
                    : const [])
                .length),
        documents: [
          for (final doc in (json['documents'] is List
              ? json['documents'] as List
              : const []))
            if (doc is Map)
              SupportingDocument.fromJson(Map<String, dynamic>.from(doc)),
        ],
      );
}

/// Lifecycle of a saved trip.
///
/// Planned trips appear under Saved; completed and cancelled trips move to the
/// history so the Traveler keeps a record without losing the estimate.
enum TripStatus {
  planned,
  completed,
  cancelled;

  String get label => switch (this) {
        TripStatus.planned => 'Planned',
        TripStatus.completed => 'Completed',
        TripStatus.cancelled => 'Cancelled',
      };

  bool get isHistory => this != TripStatus.planned;
}

/// A tourist destination or restaurant in the First Congressional District of
/// Ilocos Sur.
class Destination {
  final String id;
  final String name;
  final String category;
  final String town;
  final String? address;
  final String description;
  final double latitude;
  final double longitude;

  /// Average community rating out of 5, seeded from the local data set.
  final double rating;

  /// How many ratings make up [rating].
  final int ratingCount;

  /// Human-readable opening hours, e.g. `8:00 AM – 6:00 PM`.
  final String? openingHours;

  /// Optional note such as `Closed Mondays`.
  final String? closedDays;

  /// Contact details, usually populated by an OpenStreetMap import.
  final String? website;
  final String? phone;

  /// Estimated time a Traveler spends at this stop, in minutes. Null means
  /// the recommender applies the labelled category default.
  final int? estimatedVisitMinutes;

  /// One-off entrance fee per traveler, in pesos.
  final double? entranceFeePhp;

  /// Typical meal cost per traveler at a food stop, in pesos.
  final double? avgMealCostPhp;

  /// Typical nightly lodging cost, in pesos, for accommodation stops.
  final double? lodgingCostPerNightPhp;

  /// Pump price per litre at a gas station, in pesos. Null on every other
  /// category; Track compares it between stations along the route while the
  /// estimates keep using the district fuel price.
  ///
  /// This is the legacy single price. Stations managed by an LGU Admin also
  /// carry [stationPrices], one value per product.
  final double? fuelPricePhp;

  /// Per-product pump prices at a gas station, keyed by [StationFuelTypes]
  /// slugs (`gasoline`, `premium_gasoline`, `diesel`, `kerosene`). Empty for
  /// non-stations and for stations that only have the legacy price.
  final Map<String, double> stationPrices;

  /// Account that manages this station, when it is self-service. Null for
  /// Admin-curated catalog rows.
  final int? ownerUserId;

  /// Public listing images in the owner's display order.
  final List<ListingImage> images;

  /// Restaurant/cafe menu published by the owner. Empty for other categories.
  final List<MenuItem> menu;

  /// Transient/lodging rate options published by the owner. Empty for other
  /// categories.
  final List<PlaceRate> rates;

  /// `pending`, `approved`, or `rejected`. Travelers only see approved rows.
  final String? verificationStatus;

  /// First review stage: the municipal LGU Admin decision. `pending` means the
  /// place is still waiting for its LGU; `approved` means it now waits for the
  /// Admin / super admin final approval. `draft` means the owner has not
  /// submitted it yet (no supporting document, or still editing).
  final String? lguStatus;

  /// What each reviewer wrote, shown to the owner when a place is returned.
  final String? lguRemarks;
  final String? adminRemarks;

  /// Primary key in the backend `destinations` table, when this row has been
  /// synced. Local-only rows (created offline) have [serverId] == null.
  final int? serverId;

  const Destination({
    required this.id,
    required this.name,
    required this.category,
    required this.town,
    this.address,
    this.description = '',
    required this.latitude,
    required this.longitude,
    this.rating = 0,
    this.ratingCount = 0,
    this.openingHours,
    this.closedDays,
    this.website,
    this.phone,
    this.estimatedVisitMinutes,
    this.entranceFeePhp,
    this.avgMealCostPhp,
    this.lodgingCostPerNightPhp,
    this.fuelPricePhp,
    this.stationPrices = const {},
    this.ownerUserId,
    this.images = const [],
    this.menu = const [],
    this.rates = const [],
    this.verificationStatus,
    this.lguStatus,
    this.lguRemarks,
    this.adminRemarks,
    this.serverId,
  });

  /// Restaurants and cafes share the food treatment in the UI.
  bool get isRestaurant {
    final value = category.toLowerCase();
    return value == 'restaurant' || value == 'cafe';
  }

  /// Gas stations: never trip stops, but Track shows the ones near the route
  /// with their pump price so the Traveler can compare.
  bool get isGasStation => category == 'Gas Station';

  /// Transient homes and hotels publish per-room/per-person rates.
  bool get isTransient =>
      category == 'Transient / Lodging' || category == 'Hotel / Accommodation';

  /// The pump price for [fuelType] at this station.
  ///
  /// When the LGU Admin priced products individually, the matching product
  /// is used and a station that does not carry that fuel returns null (the UI
  /// says "not listed" rather than showing another product's price). When no
  /// per-product prices exist, the legacy single price is the answer.
  double? priceForFuelType(FuelType fuelType) {
    if (stationPrices.isEmpty) return fuelPricePhp;
    return stationPrices[fuelType.name];
  }

  /// The cheapest listed product, used by price sorting before a vehicle (and
  /// therefore a fuel type) is chosen.
  double? get lowestStationPrice {
    if (stationPrices.isEmpty) return fuelPricePhp;
    return stationPrices.values.reduce((a, b) => a < b ? a : b);
  }

  bool get isDraft => lguStatus == 'draft' || verificationStatus == 'draft';

  /// The first uploaded image is the listing's cover.
  ListingImage? get coverImage => images.isEmpty ? null : images.first;
  String? get coverImageUrl => coverImage?.url;

  bool get isPendingReview => verificationStatus == 'pending';

  /// Waiting for the LGU Admin of its municipality.
  bool get isAwaitingLgu => lguStatus == 'pending';

  /// Already accepted by the LGU, now waiting for the super admin.
  bool get isAwaitingAdmin =>
      lguStatus == 'approved' && verificationStatus == 'pending';

  /// Visible to travelers.
  bool get isLive => verificationStatus == 'approved';

  /// Rejected at either review stage.
  bool get isRejected =>
      lguStatus == 'rejected' || verificationStatus == 'rejected';

  bool get hasLocation => !latitude.isNaN && !longitude.isNaN;

  Destination copyWith({
    String? id,
    String? name,
    String? category,
    String? town,
    String? address,
    String? description,
    double? latitude,
    double? longitude,
    double? rating,
    int? ratingCount,
    String? openingHours,
    String? closedDays,
    String? website,
    String? phone,
    int? estimatedVisitMinutes,
    double? entranceFeePhp,
    double? avgMealCostPhp,
    double? lodgingCostPerNightPhp,
    double? fuelPricePhp,
    Map<String, double>? stationPrices,
    int? ownerUserId,
    List<ListingImage>? images,
    List<MenuItem>? menu,
    List<PlaceRate>? rates,
    String? verificationStatus,
    String? lguStatus,
    String? lguRemarks,
    String? adminRemarks,
    int? serverId,
  }) {
    return Destination(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      town: town ?? this.town,
      address: address ?? this.address,
      description: description ?? this.description,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      rating: rating ?? this.rating,
      ratingCount: ratingCount ?? this.ratingCount,
      openingHours: openingHours ?? this.openingHours,
      closedDays: closedDays ?? this.closedDays,
      website: website ?? this.website,
      phone: phone ?? this.phone,
      estimatedVisitMinutes:
          estimatedVisitMinutes ?? this.estimatedVisitMinutes,
      entranceFeePhp: entranceFeePhp ?? this.entranceFeePhp,
      avgMealCostPhp: avgMealCostPhp ?? this.avgMealCostPhp,
      lodgingCostPerNightPhp:
          lodgingCostPerNightPhp ?? this.lodgingCostPerNightPhp,
      fuelPricePhp: fuelPricePhp ?? this.fuelPricePhp,
      stationPrices: stationPrices ?? this.stationPrices,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      images: images ?? this.images,
      menu: menu ?? this.menu,
      rates: rates ?? this.rates,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      lguStatus: lguStatus ?? this.lguStatus,
      lguRemarks: lguRemarks ?? this.lguRemarks,
      adminRemarks: adminRemarks ?? this.adminRemarks,
      serverId: serverId ?? this.serverId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'town': town,
        'address': address,
        'description': description,
        'latitude': latitude,
        'longitude': longitude,
        'rating': rating,
        'rating_count': ratingCount,
        'opening_hours': openingHours,
        'closed_days': closedDays,
        'website': website,
        'phone': phone,
        'estimated_visit_minutes': estimatedVisitMinutes,
        'entrance_fee_php': entranceFeePhp,
        'avg_meal_cost_php': avgMealCostPhp,
        'lodging_cost_per_night_php': lodgingCostPerNightPhp,
        'fuel_price_php': fuelPricePhp,
        'station_prices': stationPrices,
        'owner_user_id': ownerUserId,
        'images': [for (final image in images) image.toJson()],
        'menu': [for (final item in menu) item.toJson()],
        'rates': [for (final rate in rates) rate.toJson()],
        'verification_status': verificationStatus,
        'lgu_status': lguStatus,
        'lgu_remarks': lguRemarks,
        'admin_remarks': adminRemarks,
        'server_id': serverId,
      };

  factory Destination.fromJson(Map<String, dynamic> json) => Destination(
        id: json['id'] as String,
        name: json['name'] as String,
        category: json['category'] as String,
        town: (json['town'] ?? '') as String,
        address: json['address'] as String?,
        description: (json['description'] ?? '') as String,
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        rating: (json['rating'] as num?)?.toDouble() ?? 0,
        ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
        openingHours: json['opening_hours'] as String?,
        closedDays: json['closed_days'] as String?,
        website: json['website'] as String?,
        phone: json['phone'] as String?,
        estimatedVisitMinutes:
            (json['estimated_visit_minutes'] as num?)?.toInt(),
        entranceFeePhp: (json['entrance_fee_php'] as num?)?.toDouble(),
        avgMealCostPhp: (json['avg_meal_cost_php'] as num?)?.toDouble(),
        lodgingCostPerNightPhp:
            (json['lodging_cost_per_night_php'] as num?)?.toDouble(),
        fuelPricePhp: (json['fuel_price_php'] as num?)?.toDouble(),
        stationPrices: {
          for (final entry in (json['station_prices'] is Map
                  ? (json['station_prices'] as Map).entries
                  : const <MapEntry<Object?, Object?>>[]))
            if (entry.key is String && entry.value is num)
              entry.key as String: (entry.value as num).toDouble(),
        },
        ownerUserId: (json['owner_user_id'] as num?)?.toInt(),
        images: [
          for (final image in (json['images'] is List
              ? json['images'] as List
              : const []))
            if (image is Map)
              ListingImage.fromJson(Map<String, dynamic>.from(image)),
        ],
        menu: [
          for (final item in (json['menu'] is List ? json['menu'] as List : const []))
            if (item is Map)
              MenuItem.fromJson(Map<String, dynamic>.from(item)),
        ],
        rates: [
          for (final rate in (json['rates'] is List ? json['rates'] as List : const []))
            if (rate is Map)
              PlaceRate.fromJson(Map<String, dynamic>.from(rate)),
        ],
        verificationStatus: json['verification_status'] as String?,
        lguStatus: json['lgu_status'] as String?,
        lguRemarks: json['lgu_remarks'] as String?,
        adminRemarks: json['admin_remarks'] as String?,
        // The API's canonical id is `destination-{destination_id}`; accept the
        // raw primary key too so cached rows keep their server link.
        serverId: ((json['server_id'] ?? json['destination_id']) as num?)?.toInt(),
      );

  @override
  bool operator ==(Object other) =>
      other is Destination &&
      other.id == id &&
      other.name == name &&
      other.category == category &&
      other.town == town &&
      other.address == address &&
      other.description == description &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.rating == rating &&
      other.ratingCount == ratingCount &&
      other.openingHours == openingHours &&
      other.closedDays == closedDays &&
      other.website == website &&
      other.phone == phone &&
      other.estimatedVisitMinutes == estimatedVisitMinutes &&
      other.entranceFeePhp == entranceFeePhp &&
      other.avgMealCostPhp == avgMealCostPhp &&
      other.lodgingCostPerNightPhp == lodgingCostPerNightPhp &&
      other.verificationStatus == verificationStatus &&
      other.lguStatus == lguStatus &&
      other.images.length == images.length;

  @override
  int get hashCode => Object.hashAll([
        id,
        name,
        category,
        town,
        address,
        description,
        latitude,
        longitude,
        rating,
        ratingCount,
        openingHours,
        closedDays,
        website,
        phone,
        estimatedVisitMinutes,
        entranceFeePhp,
        avgMealCostPhp,
        lodgingCostPerNightPhp,
        verificationStatus,
        lguStatus,
        images.length,
      ]);
}

/// One in-app notification written by the backend after a review decision.
class AppNotification {
  final int notificationId;
  final String title;
  final String message;
  final String notificationType;
  final int? relatedEntityId;
  final bool isRead;
  final DateTime? createdAt;
  final String? listingName;
  final int? destinationId;

  const AppNotification({
    required this.notificationId,
    required this.title,
    required this.message,
    required this.notificationType,
    this.relatedEntityId,
    this.isRead = false,
    this.createdAt,
    this.listingName,
    this.destinationId,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        notificationId: (json['notification_id'] as num).toInt(),
        title: (json['title'] ?? '') as String,
        message: (json['message'] ?? '') as String,
        notificationType: (json['notification_type'] ?? '') as String,
        relatedEntityId: (json['related_entity_id'] as num?)?.toInt(),
        isRead: (json['is_read'] as bool?) ?? false,
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
        listingName: json['listing_name'] as String?,
        destinationId: (json['destination_id'] as num?)?.toInt(),
      );
}

/// A vehicle in the Admin-maintained reference table.
class Vehicle {
  final String id;

  /// Display name: the model for catalog rows ('TOYOTA Corolla'), or the
  /// generic label for per-type rows ('Sedan / Car').
  final String type;

  /// Body-type slug: `motorcycle`, `sedan`, `suv`, `mpv`, `van`, or `pickup`.
  final String vehicleType;
  final FuelType fuelType;
  final double ratedKmPerLitre;
  final IconData icon;

  /// Optional specifications (admin form, ML dataset).
  final String? make;
  final String? model;
  final int? modelYear;
  final int? engineDisplacementCc;
  final String? transmission;

  /// Primary key in the backend `vehicles` table, when synced.
  final int? serverId;

  const Vehicle({
    required this.id,
    required this.type,
    required this.fuelType,
    required this.ratedKmPerLitre,
    this.icon = Icons.directions_car_rounded,
    this.serverId,
    this.vehicleType = '',
    this.make,
    this.model,
    this.modelYear,
    this.engineDisplacementCc,
    this.transmission,
  });

  Vehicle copyWith({
    String? id,
    String? type,
    FuelType? fuelType,
    double? ratedKmPerLitre,
    IconData? icon,
    int? serverId,
    String? vehicleType,
    String? make,
    String? model,
    int? modelYear,
    int? engineDisplacementCc,
    String? transmission,
  }) {
    return Vehicle(
      id: id ?? this.id,
      type: type ?? this.type,
      fuelType: fuelType ?? this.fuelType,
      ratedKmPerLitre: ratedKmPerLitre ?? this.ratedKmPerLitre,
      icon: icon ?? this.icon,
      serverId: serverId ?? this.serverId,
      vehicleType: vehicleType ?? this.vehicleType,
      make: make ?? this.make,
      model: model ?? this.model,
      modelYear: modelYear ?? this.modelYear,
      engineDisplacementCc: engineDisplacementCc ?? this.engineDisplacementCc,
      transmission: transmission ?? this.transmission,
    );
  }

  static IconData _iconForType(String type) => switch (type.toLowerCase()) {
        'motorcycle' => Icons.two_wheeler_rounded,
        'suv' => Icons.airport_shuttle_rounded,
        'mpv' => Icons.airport_shuttle_rounded,
        'pickup' => Icons.local_shipping_rounded,
        'van' => Icons.directions_bus_rounded,
        _ => Icons.directions_car_rounded,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'vehicle_type': vehicleType,
        'fuel_type': fuelType.name,
        'rated_km_per_litre': ratedKmPerLitre,
        'server_id': serverId,
        if (make != null) 'make': make,
        if (model != null) 'model': model,
        if (modelYear != null) 'model_year': modelYear,
        if (engineDisplacementCc != null) 'engine_displacement_cc': engineDisplacementCc,
        if (transmission != null) 'transmission': transmission,
      };

  factory Vehicle.fromJson(Map<String, dynamic> json) => Vehicle(
        id: json['id'] as String,
        type: json['type'] as String,
        vehicleType: (json['vehicle_type'] ?? '') as String,
        fuelType: FuelType.values.firstWhere(
          (f) => f.name == (json['fuel_type'] as String? ?? 'gasoline'),
          orElse: () => FuelType.gasoline,
        ),
        ratedKmPerLitre: (json['rated_km_per_litre'] as num).toDouble(),
        icon: _iconForType(json['vehicle_type'] as String? ?? ''),
        serverId: (json['server_id'] as num?)?.toInt(),
        make: json['make'] as String?,
        model: json['model'] as String?,
        modelYear: (json['model_year'] as num?)?.toInt(),
        engineDisplacementCc: (json['engine_displacement_cc'] as num?)?.toInt(),
        transmission: json['transmission'] as String?,
      );
}

/// One row of the Fuel Prices table.
class FuelPrice {
  final FuelType fuelType;
  final double pricePerLitre;
  final DateTime updatedAt;

  const FuelPrice({
    required this.fuelType,
    required this.pricePerLitre,
    required this.updatedAt,
  });

  FuelPrice copyWith({
    FuelType? fuelType,
    double? pricePerLitre,
    DateTime? updatedAt,
  }) {
    return FuelPrice(
      fuelType: fuelType ?? this.fuelType,
      pricePerLitre: pricePerLitre ?? this.pricePerLitre,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'fuel_type': fuelType.name,
        'price_per_litre': pricePerLitre,
        'updated_at': updatedAt.toIso8601String(),
      };

  factory FuelPrice.fromJson(Map<String, dynamic> json) => FuelPrice(
        fuelType: FuelType.values.firstWhere(
          (f) => f.name == (json['fuel_type'] as String? ?? 'gasoline'),
          orElse: () => FuelType.gasoline,
        ),
        pricePerLitre: (json['price_per_litre'] as num).toDouble(),
        updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ??
            DateTime.now(),
      );
}

/// A stop inside a saved trip, in optimized order.
class TripStop {
  final Destination destination;
  final int order;

  const TripStop({required this.destination, required this.order});

  Map<String, dynamic> toJson() => {
        'destination': destination.toJson(),
        'order': order,
      };

  factory TripStop.fromJson(Map<String, dynamic> json) => TripStop(
        destination: Destination.fromJson(json['destination'] as Map<String, dynamic>),
        order: (json['order'] as num).toInt(),
      );
}

/// A saved trip. Estimates are snapshots: changing fuel prices later must not
/// rewrite a trip the Traveler already saved.
class Trip {
  final String id;
  final String name;
  final List<TripStop> stops;
  final Vehicle vehicle;
  final FuelType fuelType;
  final double fuelPricePerLitre;
  final double totalDistanceKm;
  final int travelTimeMin;
  final double predictedFuelL;
  final double expense;
  final DateTime createdAt;

  /// Planned, completed, or cancelled.
  final TripStatus status;

  /// Optional starting location. When set, the route distance is measured
  /// from here to the first stop and onward through every stop.
  final Destination? start;

  const Trip({
    required this.id,
    required this.name,
    required this.stops,
    required this.vehicle,
    required this.fuelType,
    required this.fuelPricePerLitre,
    required this.totalDistanceKm,
    required this.travelTimeMin,
    required this.predictedFuelL,
    required this.expense,
    required this.createdAt,
    this.status = TripStatus.planned,
    this.start,
  });

  List<Destination> get destinations =>
      [for (final stop in stops) stop.destination];

  Trip copyWith({
    String? id,
    String? name,
    List<TripStop>? stops,
    Vehicle? vehicle,
    FuelType? fuelType,
    double? fuelPricePerLitre,
    double? totalDistanceKm,
    int? travelTimeMin,
    double? predictedFuelL,
    double? expense,
    DateTime? createdAt,
    TripStatus? status,
    Destination? start,
    bool clearStart = false,
  }) {
    return Trip(
      id: id ?? this.id,
      name: name ?? this.name,
      stops: stops ?? this.stops,
      vehicle: vehicle ?? this.vehicle,
      fuelType: fuelType ?? this.fuelType,
      fuelPricePerLitre: fuelPricePerLitre ?? this.fuelPricePerLitre,
      totalDistanceKm: totalDistanceKm ?? this.totalDistanceKm,
      travelTimeMin: travelTimeMin ?? this.travelTimeMin,
      predictedFuelL: predictedFuelL ?? this.predictedFuelL,
      expense: expense ?? this.expense,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
      start: clearStart ? null : (start ?? this.start),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'stops': [for (final stop in stops) stop.toJson()],
        'vehicle': vehicle.toJson(),
        'fuel_type': fuelType.name,
        'fuel_price_per_litre': fuelPricePerLitre,
        'total_distance_km': totalDistanceKm,
        'travel_time_min': travelTimeMin,
        'predicted_fuel_l': predictedFuelL,
        'expense': expense,
        'created_at': createdAt.toIso8601String(),
        'status': status.name,
        'start': start?.toJson(),
      };

  factory Trip.fromJson(Map<String, dynamic> json) => Trip(
        id: json['id'] as String,
        name: json['name'] as String,
        stops: [
          for (final stop in (json['stops'] as List<dynamic>))
            TripStop.fromJson(stop as Map<String, dynamic>)
        ],
        vehicle: Vehicle.fromJson(json['vehicle'] as Map<String, dynamic>),
        fuelType: FuelType.values.firstWhere(
          (f) => f.name == (json['fuel_type'] as String? ?? 'gasoline'),
          orElse: () => FuelType.gasoline,
        ),
        fuelPricePerLitre: (json['fuel_price_per_litre'] as num).toDouble(),
        totalDistanceKm: (json['total_distance_km'] as num).toDouble(),
        travelTimeMin: (json['travel_time_min'] as num).toInt(),
        predictedFuelL: (json['predicted_fuel_l'] as num).toDouble(),
        expense: (json['expense'] as num).toDouble(),
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
            DateTime.now(),
        status: TripStatus.values.firstWhere(
          (s) => s.name == (json['status'] as String? ?? 'planned'),
          orElse: () => TripStatus.planned,
        ),
        start: json['start'] == null
            ? null
            : Destination.fromJson(json['start'] as Map<String, dynamic>),
      );
}

/// Pure result of an estimate, before a trip is saved.
class TripEstimate {
  final List<TripStop> stops;
  final double distanceKm;
  final int travelTimeMin;
  final double litres;
  final double expense;

  const TripEstimate({
    required this.stops,
    required this.distanceKm,
    required this.travelTimeMin,
    required this.litres,
    required this.expense,
  });
}
