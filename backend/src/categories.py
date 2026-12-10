"""Location categories shared by the curated catalogue and the Flutter app.

The first two are the original thesis categories and stay exactly as they were,
so the seeded rows and the app keep working unchanged. The rest are the
additional POI groups the hand-curated catalogue uses.
"""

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

#: Categories that should read as food in the app (badge, icon, filter).
FOOD_CATEGORIES = (RESTAURANT, CAFE)

#: Categories a Place Owner can create/manage. Gas stations stay with the
#: LGU station shell, so they are deliberately excluded here.
PLACE_CATEGORIES = tuple(
    category for category in CATEGORIES if category != GAS_STATION
)

#: Categories that publish per-room/per-person rates instead of a menu.
LODGING_CATEGORIES = (HOTEL, TRANSIENT)
