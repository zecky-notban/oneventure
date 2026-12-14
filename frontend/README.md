# oneVenture — Flutter app (Ilocos Sur 1st District)

Light **pink**, travel-field-guide style companion for planning and costing
trips around the **First Congressional District of Ilocos Sur**. The app covers the thesis
flows end to end: discover destinations and restaurants, ask the backend for a
structured auto-itinerary, review the day-by-day route and the whole-trip
budget, track a live GPS position, maintain the reference data from a separate
Admin shell, and let business accounts publish their own data — LGU Admins
their municipal stations and per-product fuel prices, Place Owners their places
with a restaurant menu or transient room rates.

The app is **fully online and backend-authoritative**: every screen renders
what the FastAPI backend and PostgreSQL report. There is no bundled sample
data and no duplicated planning logic — ranking, routing, the Decision Tree
fuel prediction, and the budget all happen on the server. When the backend is
unreachable the screens show their error states and a retry, never stale data.

## Feature-first structure

```
lib/
├── main.dart                     # Entry point
├── core/
│   ├── app_nav.dart              # Four-tab traveler navigation controller
│   ├── map/                      # MapLibre map, curated labels, district lock
│   ├── theme/                    # Rose-pink palette, Fraunces + Inter type
│   ├── utils/trip_estimator.dart # Labelled formula fallback helpers
│   └── widgets/                  # Buttons, cards, badges, chips, placeholders
├── data/
│   ├── models.dart               # Destination, Vehicle, FuelPrice, Trip…
│   ├── api_client.dart           # Typed HTTP client for the FastAPI backend
│   ├── api_config.dart           # Base-URL overrides from the build env
│   ├── local_cache.dart          # Session cache only (token + user)
│   ├── app_store.dart            # Online-only store: server truth + mutations
│   ├── auth_service.dart         # Server-backed auth (bcrypt + JWT)
│   ├── station_service.dart      # LGU Admin station list + scoped CRUD/prices
│   ├── place_service.dart        # Place Owner places, menu/rates, claims
│   ├── planner_models.dart       # TripPreferences + BudgetBreakdown (display)
│   ├── planner_service.dart      # /itinerary calls + PlannerStore state
│   ├── itinerary_models.dart     # Transport models for backend responses
│   ├── fuel_models.dart          # FuelEstimate (backend figure or fallback)
│   ├── gps_service.dart          # Geolocator stream wrapper
│   └── oneventure_api.dart         # GET /places (map labels)
└── features/
    ├── auth/                     # Login, sign-up, profile, AuthGate
    ├── shell/shell.dart          # Home · Explore · Plan · Track
    ├── home/                     # Hero, draft/saved trips, quick actions
    ├── explore/                  # Search, filters, list/map, detail screen
    ├── planner/                  # 4-step setup, recommendations, itinerary,
    │                             # budget, fuel stops, monitoring, stays,
    │                             # dining, history
    ├── track/                    # GPS position, route line, telemetry, segments
    ├── lgu/                      # LGU Admin review screen
    ├── station/                  # LGU Admin station shell (stations + prices)
    ├── place/                    # Separate Place Owner shell (places, menus, rates, claims)
    └── admin/                    # Separate Admin shell + CRUD screens
```

## Backend connection (online-only)

The app talks to the FastAPI backend through `lib/data/api_client.dart`
(base URL from `ONEVENTURE_API_BASE`; `http://10.0.2.2:8000` on the Android
emulator). There is **no bundled seed data**: the store starts empty and is
populated from the backend on every start and sync. The device cache
(`shared_preferences`) holds the **session only** — token and user — never
reference data.

* **Start**: destinations, vehicles, fuel prices, and trips are fetched before
  the screens render. Offline, the screens explain that one connection is
  needed and offer a retry.
* **Sync** (`AppStore.syncWithServer`) makes the server win: reference data and
  trips are re-pulled, so a row the server no longer has disappears from the
  app immediately.
* **Writes** apply optimistically so taps feel instant, then push straight to
  the backend. A failed push is not queued — the next sync re-reads the
  server's truth. Saving a new trip is the one strict case: it awaits the
  server and fails loudly, because an itinerary that did not reach the backend
  does not exist.
* **Auth** is server-backed only (bcrypt + JWT); there are no hardcoded
  accounts. The persisted session token lets a restart keep the login.
* **Ratings** are pushed to the server and blended into its community average;
  opening hours, closures, cost fields, and admin data live on the server.

With the backend down, the app renders error states and retries; with it up,
logins are real, trips reach PostgreSQL, and admin edits are live. Verify with
`flutter test` (181 tests, running against `test/fake_backend.dart` — an
in-memory implementation of the API contract) and `python -m pytest`
(backend, 95).

## Sign-in required

Signing in is mandatory. A signed-out app opens on the **login wall** — no
traveler surface exists behind it — and a persisted session token restores the
signed-in state on restart, so returning users go straight to Home. Logging
out always returns to the login wall.

| Account action | Where |
| --- | --- |
| Sign in | The login wall (app entry), or after logging out |
| Create an account | **Sign Up** link on the login wall — choose **Traveler** or **Place owner** |
| Manage profile | The avatar on Home (or the shell app bar) |
| Log out | Profile → **Log out**, or the app-bar log-out button |

Signing up as **Place owner** creates a Place Owner account; the gate routes
that role to its own shell instead of the traveler tabs. Admin accounts are
seeded, and the **Admin creates LGU admin accounts** from the Overview screen
(**Add LGU admin**). The backend emails the login details to the municipal
office, and the app shows the temporary password once. Creating an account needs the six-digit code
sent to its email. **Forgot password?** on the login wall sends the same kind
of code to the account email, then sets a new password. Changing the email on
**Profile** sends a code to the new address and saves it only after the code is
verified.

Explore is browsing only: search, filters, map, destination details, ratings,
and **Navigate here**. Trips are planned from the Plan tab, which collects the
structured inputs and lets the backend recommend, route, and price the trip.

### Navigate here

**Navigate here** on a destination (and **Navigate to first stop** on a saved
trip) opens Trip Tracking as a full-screen page focused on that destination,
with a **Back to place** button that returns to the screen it came from. The
Track tab remains available in the bottom nav for general tracking.

## Traveler tabs

| Tab | What it does |
| --- | --- |
| **Home** | Greeting hero, draft/saved trip summaries, quick actions, destination and food carousels |
| **Explore** | Search by name/town/category, filter destinations vs restaurants, list or map |
| **Plan** | Trip planner: structured inputs, backend recommendations, itinerary, budget, monitoring, stays, dining, history |
| **Track** | Live GPS, route line, speed/remaining/ETA, segment recording, simulated trip |

### Trip planner (backend-driven)

The planner collects structured inputs and lets the backend decide everything
else. There is no client-side ranking, routing, fuel, or budget math.

1. **Trip setup** — four steps: *Your trip* (travelers, days), *Budget &
   interests* (budget range slider, interest chips, optional free-text notes),
   *Vehicle & start* (Admin vehicle catalog, GPS current position or a known
   place), and *Review*.
2. **Recommendations** — `POST /itinerary/candidates` returns the backend's
   ranked picker rows (score, reason, round-trip cost per row, each priced
   with the Decision Tree and the station prices along that round trip). The
   Traveler selects stops, or taps **Auto-plan** to let
   `POST /itinerary/recommend` price several stop-set/route options with the
   Decision Tree and keep the best content value per peso of predicted fuel.
3. **Itinerary** — the backend's day-by-day route: per-day legs (including the
   drive home and the next morning's drive out), distances, visit minutes, and
   overnight towns with nightly cost. Every gas station within a short detour
   of the drive is listed below the days, in driving order, with its pump
   price — refuelling options, never trip stops.
4. **Budget** — the whole-trip cost the server computed: fuel (Decision Tree
   when its artifact is loaded, labelled formula fallback otherwise), entrance
   fees, meals, and lodging, against the Traveler's budget. The fuel line
   names the station whose pump price was used — the cheapest one on the
   planned drive, or the district-wide price when no priced station sits on
   the route — and the plan method badge says the Decision Tree generated the
   plan. The plan is saved as a backend trip via `POST /trips`.

Manual picks are **never silently trimmed**: if the selected stops exceed the
budget, the app shows the real over-budget figure and asks to continue or go
back, and the backend returns the full selection with a warning.

### Track and monitoring

**Track** estimates on its own: picking a destination calculates remaining
distance, ETA, and fuel from wherever the device is at that instant, and those
figures stay fixed while the Traveler drives — only the live position and route
line keep moving. The **Simulate** demo walks a virtual position along the
planner's itinerary legs; with no plan yet it uses the first few destinations
from the synced catalog, so tracking can always be demonstrated.

**Start trip** records the segment automatically: it opens a segment with the
backend from the current position, streams the GPS track to it, and closes it
when the arrival detector confirms the destination. Arrival needs three
consecutive fixes inside 60 m with accuracy no worse than 60 m, so one stray
reading cannot save a segment that was never driven. The arrival is saved and
the trip advances automatically, with no rating prompt in the way. Opened from a
saved trip, the session follows that trip's stops. Fuel figures on the saved
segment are the backend's estimate, never a measurement.

**Fuel stops along the route**: gas stations (Admin-maintained or published by
an LGU Admin, each with per-product pump prices) that sit within a corridor
of the planned route are drawn as small amber map markers and summarised in a
quiet card below the map — next station, distance ahead, ₱/L, and a one-line
price comparison with the station after it. The figure shown follows the
selected vehicle's fuel type; a station that does not list that product shows
no price rather than another product's. The legacy single price is used only
when a station has no per-product rows. It is never a popup and disappears when
no station is near, so it informs without interrupting. The **Simulate** demo
drives the actual road geometry from the routing engine (falling back to
straight chords offline), so the marker follows the same route line the map
draws.

**Monitoring** (Plan tab) replays the backend itinerary's legs with a simulated
GPS: current leg, distance and time left, stops completed, and stops ahead.

### Stays, dining, and history

**Stays** and **Dining** are explainers over the backend's cost model: the
Admin's per-destination nightly rates and average meal costs, plus the
labelled category defaults (`GET /itinerary/defaults`) used when a destination
has no Admin value. The current itinerary's overnight towns and meal budget
are highlighted. **History** lists the trips saved on the backend with the
fuel-cost snapshot they were saved with.

### Explore ratings and opening hours

Every destination carries an average rating, a rating count, and opening hours
(plus an optional closure note). The Explore detail screen shows both, and the
traveler can submit a one-to-five-star rating; the community average and count
update immediately. The Admin maintains the opening-hours text.

Owner-published details render on the same detail screen: a restaurant or cafe
shows its **Menu** card (each dish with its group badge, description, and
price), and a transient or hotel shows its **Room & rates** card (each option
with capacity, nightly price, and per-person price when published).

### No external images

Destinations use a themed placeholder (a soft pink gradient with a landmark or
restaurant icon) instead of downloaded photos, so the UI has no image
dependency and renders instantly. The Admin form does not ask for an image URL.

### Picking a location on the map

Every form that records where something sits — Place Owner places, Station
Owner stations, and the Admin destination manager — collects its coordinates
with a **map pin, not typed numbers**. The `LocationField` card shows the
pinned coordinates (or "No pin yet") and opens a full-screen
`LocationPickerScreen`: the user pans the district map and taps the exact
spot, or taps **My location** for a one-shot GPS fix. Editing starts pinned at
the recorded coordinates; a new record cannot be saved until a pin is dropped,
so nothing silently lands at a default.

The picker refuses taps outside the First District (`DistrictBounds`) — a pin
the map could never frame again is worse than no pin — and the backend
enforces the same box on every destination/station/place write, so the two
layers agree.

## LGU Admin shell

Signing in with an **LGU Admin** account routes to a separate, municipal shell
with two tabs:

- **Stations** — every station the LGU added in its municipality, with the
  prices currently published. Pull to refresh.
- **Add / edit station** — name, town, address, a **map-pin location**, phone,
  hours, and notes, plus a price field for each product the station sells:
  regular gasoline, premium gasoline, diesel, and kerosene. A blank product is
  simply not carried.
- **Remove station** — deletes the station and its prices from the map and the
  traveler fuel lists (confirmation required).

Writes go straight to `POST/PUT/DELETE /stations` and
`PUT /stations/{id}/prices`, scoped by the backend to the signed-in owner.
- **Review** — places submitted in that municipality, with **Accept** and
  **Reject**. Accepting moves the place to the super admin's final queue; only
  the super admin's approval makes it visible to travelers.

After a successful write the store re-syncs the traveler catalogue. A station
still waits for the super admin before it appears in Explore, Track, and the
planner. The LGU Admin never sees the traveler planner or the Admin screens.

## Place Owner shell

Signing in with a **Place Owner** account routes to a three-tab shell for
self-service places (everything except gas stations, which stay with Station
Owners):

- **My places** — every place the account owns, each card summarising what is
  published (menu items and average price for food, rate options and the
  cheapest nightly price for stays). Pull to refresh.
- **Add / edit place** — shared place details (name, category, town, address,
  a **map-pin location**, phone, hours, description) plus the **category-specific editor**:
  a **Menu** card for restaurants and cafes (dish, price, optional group and
  description, add/remove rows), or a **Room & rates** card for transient and
  hotel places (label such as "Solo" or "For two", guests it is good for,
  nightly price, optional per-person price, add/remove rows). The backend
  recomputes the budget's meal/lodging estimate from what is published.
- **Find a place** — search approved places that still have no owner and send a
  takeover request with a short message. A requested place shows *Request
  pending* until an Admin reviews it.
- **Requests** — the account's own claims with their review status; an approved
  request moves the place into **My places** immediately.

Writes go straight to the `/places` endpoints, scoped by the backend to the
signed-in owner; after a successful write the store re-syncs the traveler
catalogue. A Place Owner never sees the traveler planner or the Admin screens.

## Admin shell

Signing in with the admin account routes to a separate shell:

- **Overview** — reference-data counts, current fuel prices, and the numbers of
  LGU Admin and Place Owner accounts plus pending claim requests
- **Destinations** — add, edit, or remove tourist sites and restaurants,
  including the cost fields the budget uses: estimated visit minutes,
  entrance fee, average meal cost, and nightly lodging rate (blank falls back
  to the labelled category default). Locations are pinned on the map, and
  Admin can also edit or delete any LGU-Admin station or Place-Owner place
- **Vehicles** — maintain private/rented motorcycle, sedan, SUV, and van data
- **Fuel** — update the district-level gasoline and diesel prices per litre
  used by the estimate (per-station products are published by the LGU Admin)
- **Claims** — review Place Owner takeover requests: approving transfers the
  place to the requester, rejecting leaves it unowned and claimable

Public utility vehicles (jeepneys, buses, tricycles) are intentionally excluded,
matching the thesis scope. The district estimate uses gasoline or diesel only —
there is no RON 91/95/97 selection in the budget. LGU Admins may still
publish premium gasoline and kerosene for display and comparison.

## Run

```bash
flutter pub get
cp .env.example .env                      # once per machine; .env is gitignored
flutter run --dart-define-from-file=.env
```

### Configuration (`.env`)

The backend address and the routing engine are read from the build environment,
not from source. `.env.example` is the committed template; `.env` is gitignored
and holds this machine's values. Both keys are read with
`String.fromEnvironment`, so the same file works for `flutter run`,
`flutter build apk`, and tests.

| Key | What it is |
| --- | --- |
| `ONEVENTURE_API_BASE` | FastAPI base URL (`http://10.0.2.2:8000` on the Android emulator, your LAN IP on a phone) |
| `ONEVENTURE_ROUTE_BASE` | OSRM base URL for road geometry |

**Only public configuration belongs here.** Anything compiled into the app can
be extracted from the binary, so API keys, passwords, and tokens live in
`backend/.env` and never leave the server. A provider that needs a key must be
called through the backend, not from the app. A checkout with no `.env` still
builds, using the public fallbacks in `lib/data/api_config.dart` and
`lib/data/route_service.dart`.

The app opens on the login wall when signed out, with the demo accounts below:

| Role | Email | Password |
| --- | --- | --- |
| Traveler | `juan@smartour.ph` | `bagnet123` |
| LGU Admin (Vigan City) | `lgu@smartour.ph` | `lgu123` |
| LGU Admin (Bantay) | `lgu2@smartour.ph` | `lgu123` |
| Place Owner (owns nothing) | `place@smartour.ph` | `place123` |
| Admin | `admin@smartour.ph` | `admin123` |

Accounts, destinations, vehicles, prices, and trips live in the backend
database (PostgreSQL/Supabase), so data survives a restart. Only the session
token is kept on the device. Removing a row in the database and re-syncing
removes it from the app.

The map uses OpenFreeMap vector tiles through MapLibre. The optional curated
labels are fetched from the sibling FastAPI service at the `ONEVENTURE_API_BASE`
address from your `.env`.

### Route lines

Route polylines follow the road network instead of cutting straight between two
points. `RouteService` asks an OSRM engine for GeoJSON geometry and the map draws
the whole path through the traveler's position and the trip's stops; Plan, trip
details, and Track all share it. The default engine is
OSRM's public demo server (`https://router.project-osrm.org`), which needs no key
but is a shared demo instance with no rate-limit guarantee — point
`ONEVENTURE_ROUTE_BASE` (in `.env`) at a self-hosted OSRM or the project's own
backend for anything beyond a demo. A provider that wants an API key has to be
proxied by the backend — a key shipped in the app is not a secret.

A waypoint that is not on a road — the traveler standing inside a house, on a
farm, on a beach — makes OSRM refuse the request (`NoRoute`). Rather than give
up, `RouteService` asks the engine's `nearest` service for the closest driveable
point and routes from there, so an off-road start still draws a line that
follows the roads. The line then begins on the road while the **You are here**
marker stays at the real position.

When no engine answers (offline, rate-limited, or in widget tests) the card falls
back to a straight line and its legend says **Direct line** instead of **Road
route**. Geometry is cached per waypoint set for the session, and a moving
position only re-routes after ~275 m so tracking does not hammer the server.

The drawn path and the estimate are different models on purpose: the line comes
from the routing engine, while the backend's itinerary legs measure the
great-circle distances the budget is priced on.

## Verify

```bash
flutter analyze
flutter test
```
