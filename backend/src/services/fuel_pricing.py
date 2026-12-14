"""Location-aware fuel prices for a planned drive.

The district-wide ``fuel_prices`` table is only a fallback. Every LGU Admin
publishes a price per product on each gas station they own
(``station_fuel_prices``), and those prices genuinely differ by municipality.
This module turns that per-station data into the single price the itinerary
budget should use:

1. collect the approved stations that sell the vehicle's fuel type;
2. keep the ones that sit within a short detour of the planned route;
3. price the drive at the cheapest of those stations.

The corridor is measured against the same straight chords the recommender
already uses for distance, so the price and the route can never disagree. When
no priced station is near the route, the district price is used and labelled as
such instead of being silently presented as a station price.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

from src.services.route_planner import haversine_km

#: A station this close to the driven line is treated as "along the route".
#: Wider than Track's 800 m because the planner measures straight chords, not
#: the road geometry the routing engine returns.
DEFAULT_CORRIDOR_KM = 2.5

#: Source labels carried all the way to the API response and the UI.
ROUTE_STATION_SOURCE = "route-station"
DISTRICT_PRICE_SOURCE = "district-price"


@dataclass(frozen=True)
class FuelStation:
    """One approved station that publishes a price for the chosen product."""

    destination_id: int
    name: str
    town: str | None
    latitude: float
    longitude: float
    fuel_type: str
    price_per_liter: float


@dataclass(frozen=True)
class RoutePrice:
    """The price used for fuel plus enough provenance to explain the choice."""

    price_per_liter: float
    source: str
    district_price_php: float
    station: FuelStation | None = None
    station_detour_km: float | None = None
    stations_considered: int = 0
    corridor_min_php: float | None = None
    corridor_max_php: float | None = None
    corridor_average_php: float | None = None

    @property
    def used_station(self) -> bool:
        return self.station is not None

    def as_dict(self) -> dict:
        station = None
        if self.station is not None:
            station = {
                "destination_id": self.station.destination_id,
                "name": self.station.name,
                "town": self.station.town,
                "latitude": self.station.latitude,
                "longitude": self.station.longitude,
                "fuel_type": self.station.fuel_type,
                "price_per_liter": round(self.station.price_per_liter, 2),
                "detour_km": (
                    round(self.station_detour_km, 2)
                    if self.station_detour_km is not None
                    else None
                ),
            }
        return {
            "price_per_liter": round(self.price_per_liter, 2),
            "source": self.source,
            "used_station": self.used_station,
            "station": station,
            "district_price_php": round(self.district_price_php, 2),
            "stations_considered": self.stations_considered,
            "corridor_min_php": (
                round(self.corridor_min_php, 2)
                if self.corridor_min_php is not None
                else None
            ),
            "corridor_max_php": (
                round(self.corridor_max_php, 2)
                if self.corridor_max_php is not None
                else None
            ),
            "corridor_average_php": (
                round(self.corridor_average_php, 2)
                if self.corridor_average_php is not None
                else None
            ),
        }


def district_price(price_per_liter: float) -> RoutePrice:
    """The Admin's district-wide price, used when no station is on the route."""
    return RoutePrice(
        price_per_liter=float(price_per_liter),
        source=DISTRICT_PRICE_SOURCE,
        district_price_php=float(price_per_liter),
    )


def select_route_price(
    points: list[dict],
    stations: list[FuelStation] | None,
    *,
    fallback_price: float,
    max_detour_km: float = DEFAULT_CORRIDOR_KM,
) -> RoutePrice:
    """Pick the cheapest station priced along [points], else the district price.

    ``points`` are lat/lon dicts in driving order (including the return leg
    when a start is known). ``stations`` are the approved stations that sell
    the vehicle's fuel type.
    """
    fallback = district_price(fallback_price)
    if not stations or len(points) < 2:
        return fallback

    corridor: list[tuple[float, FuelStation]] = []
    for station in stations:
        detour = distance_to_route_km(
            points, station.latitude, station.longitude
        )
        if detour <= max_detour_km:
            corridor.append((detour, station))

    if not corridor:
        return fallback

    prices = [station.price_per_liter for _, station in corridor]
    cheapest_detour, cheapest = min(
        corridor, key=lambda item: (item[1].price_per_liter, item[0])
    )
    return RoutePrice(
        price_per_liter=float(cheapest.price_per_liter),
        source=ROUTE_STATION_SOURCE,
        district_price_php=float(fallback_price),
        station=cheapest,
        station_detour_km=cheapest_detour,
        stations_considered=len(corridor),
        corridor_min_php=min(prices),
        corridor_max_php=max(prices),
        corridor_average_php=sum(prices) / len(prices),
    )


def distance_to_route_km(
    points: list[dict], latitude: float, longitude: float
) -> float:
    """Shortest perpendicular distance from a point to a route polyline."""
    if not points:
        return math.inf
    if len(points) == 1:
        return haversine_km(
            float(points[0]["latitude"]),
            float(points[0]["longitude"]),
            latitude,
            longitude,
        )
    return min(
        _point_to_segment_km(
            float(first["latitude"]),
            float(first["longitude"]),
            float(second["latitude"]),
            float(second["longitude"]),
            latitude,
            longitude,
        )
        for first, second in zip(points, points[1:])
    )


def _point_to_segment_km(
    lat1: float,
    lon1: float,
    lat2: float,
    lon2: float,
    lat: float,
    lon: float,
) -> float:
    """Project a point onto one short segment in a local flat frame.

    At district scale (a few kilometres) an equirectangular frame is accurate
    well below the 100 m the budget needs, and it keeps the helper dependency
    free.
    """
    meters_per_deg_lat = 110_574.0
    meters_per_deg_lon = 111_320.0 * math.cos(math.radians(lat1))

    def offset(p_lat: float, p_lon: float) -> tuple[float, float]:
        return (
            (p_lon - lon1) * meters_per_deg_lon,
            (p_lat - lat1) * meters_per_deg_lat,
        )

    bx, by = offset(lat2, lon2)
    px, py = offset(lat, lon)
    length_sq = bx * bx + by * by
    if length_sq <= 0:
        # The two segment endpoints coincide; fall back to great-circle.
        return haversine_km(lat1, lon1, lat, lon)
    t = max(0.0, min(1.0, (px * bx + py * by) / length_sq))
    dx = px - t * bx
    dy = py - t * by
    return math.hypot(dx, dy) / 1000.0


def load_fuel_stations(cur, fuel_type: str) -> list[FuelStation]:
    """Approved gas stations that publish [fuel_type] to travelers."""
    cur.execute(
        """
        SELECT d.destination_id, d.name, d.town, d.latitude, d.longitude,
               p.price_per_liter
        FROM destinations d
        JOIN station_fuel_prices p
          ON p.destination_id = d.destination_id
        WHERE d.category = 'Gas Station'
          AND d.verification_status = 'approved'
          AND p.fuel_type = %s
        ORDER BY d.destination_id
        """,
        (fuel_type,),
    )
    return [
        FuelStation(
            destination_id=row[0],
            name=row[1],
            town=row[2],
            latitude=float(row[3]),
            longitude=float(row[4]),
            fuel_type=fuel_type,
            price_per_liter=float(row[5]),
        )
        for row in cur.fetchall()
    ]
