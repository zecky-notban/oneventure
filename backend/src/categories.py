"""Location categories shared by the curated catalogue and the Flutter app."""

from __future__ import annotations

TOURIST_DESTINATION = "Tourist Destination"
TOURIST_ATTRACTION = "Tourist Attraction"
HISTORICAL_LANDMARK = "Historical Landmark"
RELIGIOUS_SITE = "Church / Religious Site"
RESTAURANT = "Restaurant"
CAFE = "Cafe"
HOTEL = "Hotel / Accommodation"
TRANSIENT = "Transient / Lodging"
PARK = "Park / Recreation"
GAS_STATION = "Gas Station"
OTHER = "Other"

CATEGORIES = (
    TOURIST_DESTINATION,
    TOURIST_ATTRACTION,
    HISTORICAL_LANDMARK,
    RELIGIOUS_SITE,
    RESTAURANT,
    CAFE,
    HOTEL,
    TRANSIENT,
    PARK,
    GAS_STATION,
    OTHER,
)

FOOD_CATEGORIES = (RESTAURANT, CAFE)

# Gas stations stay under the LGU station shell, not Place Owner management.
PLACE_CATEGORIES = tuple(
    category for category in CATEGORIES if category != GAS_STATION
)

LODGING_CATEGORIES = (HOTEL, TRANSIENT)
