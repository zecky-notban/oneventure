# oneVenture backend — reference data + PostgreSQL (Supabase) + FastAPI

## API (`app.py`)

```bash
cd backend
.venv/bin/python -m uvicorn app:app --reload   # docs at http://localhost:8000/docs
.venv/bin/python -m pytest tests/ -q           # 98 tests (+3 opt-in DB checks)
```

Endpoints (thesis Table 5):

| Area | Endpoints |
| --- | --- |
| Health | `GET /health` |
| Auth | `POST /auth/signup/code` (email a signup OTP), `POST /auth/signup` (`account_type` `traveler` \| `place_owner`, plus the emailed `code`), `POST /auth/login`, `POST /auth/password/forgot` + `POST /auth/password/reset` (email OTP), `POST /auth/email/code` (code to a new email address), `GET /auth/me`, `PUT /auth/me` (a new email needs that code), `PUT /auth/password` (bcrypt hashes, JWT bearer). Four roles: **Traveler**, **LGU Admin**, **Place Owner**, **Admin** — the Admin and LGU Admin are never self-service |
| LGU accounts | `POST /admin/lgu-admins` (Admin only) — make one LGU Admin account for a municipality, email its login details, and return the temporary password once |
| Destinations | `GET /places` (map shape the Flutter app already parses), `GET /destinations[/{id}]`, admin `POST/PUT/DELETE /destinations`. Rows carry `owner_user_id`, per-product `station_prices` (`{}` for non-stations), the owner's `menu` and `rates` (empty arrays elsewhere) |
| LGU Admin | `GET /stations/mine`, `POST /stations`, `GET/PUT/DELETE /stations/{id}`, `PUT /stations/{id}/prices` — an LGU Admin manages only the stations whose `owner_user_id` is theirs; the Admin may operate every station. `GET /lgu/submissions` + `PUT /lgu/submissions/{id}` are the first review stage for places in their municipality |
| Submissions | `GET /admin/submissions` + `PUT /admin/submissions/{id}` — the final review stage. A place is visible to travelers only after its LGU Admin and then the Admin approve it |
| Place Owner | `GET /places/mine`, `POST /places`, `GET/PUT/DELETE /places/{id}`, `PUT /places/{id}/menu`, `PUT /places/{id}/rates`, `GET /places/claimable`, `POST /places/{id}/claim`, `GET /places/claims/mine`, admin `GET /places/claims` + `PUT /places/claims/{id}` — a Place Owner manages only the non-gas places whose `owner_user_id` is theirs, or asks an Admin to hand one over |
| Vehicles | `GET /vehicles`, admin `POST/PUT/DELETE /vehicles/{id}` — `rated_efficiency` (km/L) is mandatory and must be `> 0`; `make`, `model`, `model_year`, `engine_displacement_cc` and `transmission` are optional specs |
| Fuel prices | `GET /fuel-prices`, admin `PUT /fuel-prices/{fuel_type}` |
| Prediction | `POST /predict` (distance + vehicle → liters + pesos), `POST /estimate` (Optimize Route: nearest-neighbour ordering + totals). Both use the Decision Tree when a trained artifact exists and return `method`/`model_version`/`fallback_reason` so the formula fallback is never mistaken for a model prediction |
| Auto-itinerary | `GET /itinerary/defaults`, `POST /itinerary/candidates` (ranked picker rows), `POST /itinerary/recommend` — structured preferences (area, interests, notes, days, travelers, budget, vehicle) → the Decision Tree ranks stops, prices several stop-set/route options, and the best content value per peso of predicted fuel wins. The response carries `plan_method`, `plan_options_evaluated`, `plan_selected_reason` and `fuel_price` (the station that set the per-litre price). `destination_ids` switches to manual mode: the Traveler's picks are priced and never silently dropped — an over-budget result is returned with a warning |
| Trips | `POST /trips`, `GET /trips[?status=]`, `GET/PUT/DELETE /trips/{id}` — every save **snapshots** `fuel_price_id` (the district fallback row), `fuel_price_per_litre` (the price actually used: the cheapest station on the route, else the district row), `rated_efficiency`, so later admin updates never rewrite saved trips |
| Trip records | `POST /trip-records` (any account), `GET /trip-records` (Admin) — real-world labels for training and validating the Decision Tree (thesis Table 19) |
| Trip segments | `POST /trip-segments` (idempotent on `client_segment_id`), `POST /trip-segments/{id}/points`, `POST /trip-segments/{id}/finish` (idempotent), `POST /trip-segments/{id}/fuel-confirmation` (idempotent per answer), `GET /trip-segments[?trip_id=&status=]` — one row per destination actually reached, written by the app's arrival detector |
| Dataset export | `GET /trip-dataset` (Admin) — completed segments with `quality_flags`; the label is `confirmed_fuel_l` (`status` `confirmed` / `corrected`), a self-reported figure, never a measurement, or `fuel_feedback` for `rated` rows |

### Email codes for signup and password reset

A new account needs a six-digit code sent to its email, and a forgotten
password is reset with the same kind of code. A profile email change also needs
a code, sent to the **new** address; the old address stays until the code is
verified. Migration `018_email_otp.sql`
adds `email_otp_codes`; only a bcrypt hash of the code is stored. A code
expires after `OTP_TTL_MINUTES` (10 by default), can be used once, and retires
after five wrong guesses. A new code can be requested after
`OTP_RESEND_SECONDS` (60 by default).

The API sends codes over **SMTP**. Set `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`,
`SMTP_PASSWORD`, and `SMTP_FROM` in `backend/.env` (see `.env.example`). A Gmail
account works: turn on 2-Step Verification and create an **App Password** —
the normal account password is refused. `SMTP_STARTTLS` defaults to true, which
is what port 587 expects. When the server refuses the login or cannot be
reached, the API forwards a specific explanation to the app ("The mail server
rejected the login. Check SMTP_USER and SMTP_PASSWORD…") and logs the SMTP
error, instead of a vague 503. Without `SMTP_HOST` the OTP endpoints answer 503
and never pretend a code was sent.

`OTP_DEV_CONSOLE=true` skips the mail server and prints the message (code or
LGU temporary password) in the server log — the practical way to run the flow
before mail credentials exist. It is off by default and must stay off anywhere
real users can reach. `REQUIRE_SIGNUP_OTP` defaults to true; the API test suite
turns it off for its old signup fixtures and covers the OTP path in dedicated
tests. The
same sender emails LGU Admin login details; `APP_LOGIN_URL` is the address
printed in that message. If email fails, the account is still made and the
Admin can copy the temporary password shown in the app.

### LGU Admin accounts and per-product prices

The **Admin** creates every **LGU Admin** account from the admin shell. The
sign-up screen has no LGU option, so there cannot be extra self-made municipal
accounts. `POST /admin/lgu-admins` takes the office name, email and
municipality, makes a random temporary password, and emails the login details.
The LGU Admin lands in a municipal shell where they manage the gas stations
and review place submissions in that town. Stations stay ordinary `destinations` rows
(`category = 'Gas Station'`), so the map, Track's fuel corridor and the
planner's fuel-stop list pick them up without a second catalogue; ownership is
the nullable `destinations.owner_user_id`.

Per-product pump prices live in `station_fuel_prices` (migration
`015_station_ownership.sql`), one row per `(destination_id, fuel_type)` with a
`UNIQUE` constraint and a `CHECK` on `gasoline`, `premium_gasoline`, `diesel`
and `kerosene`. `PUT /stations/{id}/prices` replaces the whole list (an empty
list clears it) and keeps the legacy `destinations.fuel_price_php` in sync with
gasoline (else the first product) for older clients. A station added by the LGU Admin has
`lgu_status = 'approved'`, but it stays `verification_status = 'pending'` and
invisible to travelers until the super admin approves it.

These station prices feed the **plan itself**. The auto-itinerary and saved
trips price fuel at the cheapest station that sits on the planned drive
(`src/services/fuel_pricing.py`, corridor ≈ 2.5 km around the route), and
report the choice as `fuel_price.source = 'route-station'` with the corridor
min/max it compared. When no priced station is on the drive, the district-level
`fuel_prices` row is used and labelled `district-price`, so an LGU Admin's
edits change an itinerary's cost exactly where their stations actually are.

### Every write stays inside the district

`src/district.py` is the single source of truth for the First District box
(`17.4950..17.8900` N, `120.3400..120.5280` E). `POST/PUT /destinations`,
`POST/PUT /stations`, and `POST/PUT /places` all validate their coordinates
through a Pydantic model validator (`ensure_inside`) and answer 422 for a pin
outside the box — the same rule the Flutter map picker enforces client-side.
Without it, a typo could store a place the map can never frame again.

### Place Owner accounts (places, menus, rates, claims)

A **Place Owner** is the second self-service business account: it manages
non-gas places — restaurants, cafes, transient/lodging, attractions — either by
creating them or by taking over an existing one with Admin approval. Ownership
reuses `destinations.owner_user_id`, so a managed place stays one catalogue row
for the traveler map, Explore, and the planner. `src/categories.py` splits the
scope: `PLACE_CATEGORIES` (everything except Gas Station) is what a Place Owner
may create, and `LODGING_CATEGORIES` (`Hotel / Accommodation`, the added
`Transient / Lodging`) publishes room rates instead of a menu.

Category-specific details live in two child tables (migration
`016_place_ownership.sql`):

* `place_menu_items` — a restaurant/cafe menu (name, price, optional group and
  description, sort order). `PUT /places/{id}/menu` **replaces** the whole menu
  (an empty list clears it) and recomputes `avg_meal_cost_php` as the item
  average, which is what the itinerary budget uses for a selected food stop.
* `place_rates` — transient/lodging options such as "Solo" or "For two" (label,
  capacity, nightly price, optional per-person price). `PUT /places/{id}/rates`
  replaces the list and sets `lodging_cost_per_night_php` to the **cheapest**
  nightly option. A non-food place gets 422 from the menu endpoint and a
  non-lodging place from the rates endpoint, and changing a place's category
  retires the details that no longer apply.

A new place goes through **two reviews**: its municipal LGU Admin accepts it
(`lgu_status = 'approved'`), then the Admin / super admin gives the final
approval (`verification_status = 'approved'`). Both start at `pending`, so the
row stays invisible to travelers until both stages pass. To take over an
**existing** place, `GET /places/claimable` lists approved places whose
`owner_user_id` is still NULL, and `POST /places/{id}/claim` writes a row to
`place_claim_requests` (one pending claim per place per requester). Nothing
moves until an Admin approves `PUT /places/claims/{id}`, which transfers
`owner_user_id` to the requester; a rejection leaves the place claimable.
`GET /admin/overview` reports `users.place_owners` and `claims.pending` for the
Admin dashboard.

Segment recording (`src/routers/segments.py`) stores what was driven, not what
was planned: `trip_segments` holds the start position, the reached destination,
duration, and the GPS distance recomputed **on the server** from
`trip_segment_points` (the client's cumulative distance is only a fallback for
tracks with no points). `vehicle_efficiency`, `engine_displacement_cc` and
`transmission` are snapshotted when the segment starts, so later admin edits do
not rewrite history. A segment stopped early is stored as `interrupted`, never
as `completed`. `estimated_fuel_l` comes from the Decision Tree when its
artifact is loaded and otherwise from the labelled formula
`distance / efficiency` — an estimate, not a measurement, and never a training
label.

The arrival itself saves automatically and the app does not ask the Traveler to
rate the estimate. `POST /trip-segments/{id}/fuel-confirmation` remains
available for a future fill-up workflow; its one-tap `feedback` is `too_low`,
`close` or `too_much`.
`close` accepts the estimate (`confirmed`, copied into `confirmed_fuel_l`),
while the other two store the direction alone (`rated`, no litres label). An
exact `corrected` figure is still accepted. The status column (`pending` /
`confirmed` / `corrected` / `rated`) travels with every row, so each case is
kept apart, and none of it is called measured. Replaying the same answer is
idempotent; a different one is refused.

The prediction seam is `src/services/fuel_estimation.py::estimate_fuel` — the
Decision Tree in `src/services/ml_prediction.py` is authoritative; until a
trained artifact exists the same function returns the labelled formula
`distance_km / rated_efficiency`. Nothing else in the API needs to change when
the model is trained.

### Training the Decision Tree

The model predicts a **fuel rate** (`L/100km`), not raw litres, so a tree never
has to extrapolate a distance trend it has not seen; the API multiplies the
rate by the route distance.

```bash
cd backend
.venv/bin/python -m ml.train_fuel_model --csv data/raw/fuel_training.csv
```

The CSV needs either `fuel_l_per_100km`, or both `distance_km` and
`fuel_used_l` (the script derives the rate). It accepts common column aliases
and writes:

* `models/fuel_decision_tree.joblib` — the fitted scikit-learn pipeline;
* `models/fuel_decision_tree.metadata.json` — feature schema, metrics, row
  count and model version.

Both files are gitignored and generated at runtime. The script refuses to
overwrite an artifact when the CSV has fewer than 20 usable rows, so a bad
export cannot take the prediction endpoint down. Override the paths with
`ONEVENTURE_FUEL_MODEL_PATH` and `ONEVENTURE_FUEL_MODEL_METADATA` (used by tests).

#### Dummy dataset (debugging only)

Until the real public dataset CSV is supplied, a synthetic dataset can be
generated from the seed destinations and vehicles so the full
Decision-Tree path can be exercised end to end:

```bash
cd backend
.venv/bin/python -m ml.make_dummy_dataset   # data/raw/fuel_training_dummy.csv
.venv/bin/python -m ml.train_fuel_model --csv data/raw/fuel_training_dummy.csv
```

`make_dummy_dataset` simulates round trips over the 16 seed destinations for
every catalog vehicle (engine displacement parsed from the model name, model
year and transmission assigned deterministically), with the rated consumption
adjusted by age, transmission and small traffic/load factors. The rows are
**synthetic debugging data, never a measurement** — replace the CSV with the
real public dataset and retrain before drawing any conclusion from the model.
`tests/test_ml_prediction.py::test_dummy_dataset_rows_are_trainable` keeps the
generator honest.

DB-backed API tests are hermetic w.r.t. the model: an autouse fixture points
`ONEVENTURE_FUEL_MODEL_PATH` at a path that never exists, so the formula
contract assertions hold whether or not an artifact is trained. The tree
itself is covered by `tests/test_ml_prediction.py` with temporary artifacts.

Rules: endpoints never commit — `src/database.py::get_conn` commits after a
successful response and rolls back on error (which is also what keeps the test
suite from dirtying the database).

## Secrets (`backend/.env`)

Everything the API needs to keep private lives in **`backend/.env`**, which is
gitignored (`.env`, `.env.*`, `*.env`; only `.env.example` is committed). Start
from the template instead of inventing keys:

```bash
cp backend/.env.example backend/.env
python -c "import secrets; print(secrets.token_hex(32))"   # paste as TOKEN_SECRET
```

| Key | Purpose |
| --- | --- |
| `DATABASE_URL` | PostgreSQL (Supabase pooler) connection string, password included |
| `TOKEN_SECRET` | HS256 signing key for bearer tokens — a fresh random value per machine |
| `TOKEN_EXPIRE_HOURS` | Login lifetime, default 336 (14 days) |

`config.py` raises on import when `DATABASE_URL` or `TOKEN_SECRET` is missing,
so the API fails at startup rather than signing tokens with an empty secret.
Never commit `.env`, and never put these values in `frontend/.env`: anything
compiled into the Flutter app is readable from the installed binary. The app
only receives the public backend URL.

## Database (Supabase PostgreSQL)

Connection lives in **`backend/.env`** (gitignored) as `DATABASE_URL`. The
project is in **`ap-southeast-2`**, and we connect through Supabase's
**pooler** (`aws-1-ap-southeast-2.pooler.supabase.com`, user
`postgres.<project-ref>`, port 5432) because the direct host
`db.<ref>.supabase.co` is **IPv6-only** and typical networks have no IPv6
route. If you ever see `password authentication failed`, the stored password
is stale — reset it in Supabase (Project Settings → Database) and update
`DATABASE_URL`. **Never commit this file.**

```bash
cd backend
.venv/bin/python -m db.manage smoke      # connectivity + table counts (read-only)
.venv/bin/python -m db.manage migrate    # apply db/migrations/*.sql (idempotent)
.venv/bin/python -m db.manage seed       # load data/seed/*.csv (never overwrites admin edits)
.venv/bin/python -m db.manage demo-accounts  # refresh demo logins and retire old roles
```

Schema = thesis Tables 7–20 (`users`, `destinations`, `vehicles`,
`fuel_prices`, `trips`, `trip_destinations`, `trip_records`) plus the app's
extra nullable columns (`vehicle_name`, `town`/`rating`/`opening_hours`/
`closed_days` on destinations, `name`/`status`/snapshots on trips). Migration
`015_station_ownership.sql` adds the nullable `destinations.owner_user_id` and
the `station_fuel_prices` table. Migration `016_place_ownership.sql` adds the
`Place Owner` role, the
`Transient / Lodging` category, and the `place_menu_items`, `place_rates` and
`place_claim_requests` tables. Migration `017_lgu_admin.sql` replaces the
`Station Owner` role with `LGU Admin` (plus `users.municipality`) and adds
`destinations.lgu_status` for the two-stage review.
`trips` snapshots `fuel_price_id`, `fuel_price_per_litre` and
`rated_efficiency` so later admin updates never rewrite saved trips.

Seeds:

| File | Table | Notes |
| --- | --- | --- |
| `data/seed/vehicles_ph_catalog.csv` | `vehicles` | **the live catalog**: the Philippine-market models actually driven in the district (motorcycle / sedan / SUV / MPV / van / pickup), each with the `basis` and `source` of its km/L figure, plus **dummy** `engine_displacement_cc` / `model_year` / `transmission` spec columns for the model's feature vector (replace with verified specs when available). `db/manage.py seed` loads them, fills NULL specs on re-seed, and retires legacy EPA rows that no saved trip references |
| `data/seed/fuel_prices_seed.csv` | `fuel_prices` | **initial placeholder** (thesis Table 14 values ₱62.50/₱58.20); the Admin updates prices in the app |
| `data/seed/destinations_seed.csv` | `destinations` | the app's 16 hand-entered places (exported from `frontend/lib/data/seed_data.dart` by `etl/export_destinations_seed.py`) with **dummy** cost columns — `estimated_visit_minutes`, `entrance_fee_php`, `avg_meal_cost_php`, `lodging_cost_per_night_php` — plus 8 **dummy gas stations** along the district highway carrying `fuel_price_php` for the Track screen's fuel-stop comparison. Gas stations are excluded from the recommender (`EXCLUDED_CATEGORIES`); the Admin edits them in the app. Seeding is additive: missing curated rows are inserted and only NULL cost fields are filled on rows that already exist — admin edits are never overwritten |
| *(in `db/manage.py`)* | `station_fuel_prices` | per-product prices for the 8 seeded dummy stations (gasoline = base, premium = base + ₱2.40, diesel = base − ₱1.60). The Vigan City LGU Admin is assigned to any station whose `owner_user_id` is still NULL, so real owners are never reassigned; `demo-accounts` also hands over stations still owned by the retired `station@…` logins |
| *(in `db/manage.py`)* | `place_menu_items` | a small **dummy** menu for each seeded restaurant/cafe (real dishes for Cafe Leona, Irene's Empanada, Bagnet 8065, Longganisa Row and Pinakbet Farm, a generic three-item menu elsewhere). Existing menus are never overwritten, so a real owner's edits survive a re-seed |
| *(in `db/manage.py`)* | `users` | demo accounts matching the Flutter login screen — `juan@smartour.ph` / `bagnet123` (Traveler), `admin@smartour.ph` / `admin123` (Admin), `lgu@smartour.ph` / `lgu123` (LGU Admin for Vigan City, manages the 8 dummy stations), `lgu2@smartour.ph` / `lgu123` (LGU Admin for Bantay, for testing municipal isolation), and `place@smartour.ph` / `place123` (Place Owner, owns nothing — sign in to add a place or request one); bcrypt-hashed at seed time, never stored in plaintext |

`trip_records` starts **empty** — real recorded trips (distance + actual fuel)
are the Decision Tree's real-world labels. Database checks are opt-in:
`ONEVENTURE_DB_TESTS=1 .venv/bin/python -m pytest tests/test_db.py -q`.

## Reference data pipeline

The backend holds the **thesis reference data**: vehicle fuel economy for the
First Congressional District of Ilocos Sur (Region I).

## Raw data (`data/raw/` — never edited)

| File | What it is | Used for |
| --- | --- | --- |
| `all_alpha_27.xlsx` | EPA MY2027 Green Vehicle Guide (1,304 rows, complete MPG) | Sedan / SUV / van consumption |
| `2H2BRTF0.csv` | PSA Table 13.5 — registrations by type & fuel per region, 2023–2024 | Kept for reference; **not used** by the converter (registrations dropped from scope) |
| `auto-specs-sample.csv` | Scraped car specs (29/100 rows missing MPG) | Validated, then excluded — EPA is better |
| `moto-specs-sample.csv` | Scraped "motorcycle" specs — **all rows are cars** (1.5–3.5 L) | Rejected; motorcycle uses a literature value |

## Converter (`etl/convert_raw.py`)

```bash
cd backend
.venv/bin/python etl/convert_raw.py            # or python etl/convert_raw.py
.venv/bin/python -m pytest tests/ -q
```

Reads `data/raw/`, writes `data/processed/` plus the DB seed in `data/seed/`:

* **`data/processed/vehicles.csv`** — the four columns the thesis needs:
  `vehicle_name, fuel_type, vehicle_type, consumption_km_per_l`
  One row per vehicle model (trims and CA/Federal certification copies are
  averaged in), plus one literature row for the motorcycle. This is the **US-EPA
  conversion kept for the thesis appendix**; it is no longer what loads into the
  database. Its ~300 US models (Porsche, Rolls-Royce, Cadillac…) are retired by
  `db/manage.py seed` in favour of the Philippine catalog below.

## Philippine vehicle catalog (`data/seed/vehicles_ph_catalog.csv`)

The live `vehicles` table, and therefore the Traveler's Select Vehicle list and
its body-type filter, holds the models actually sold and
driven in the First Congressional District — Honda, Toyota, Mitsubishi, Yamaha,
Suzuki, Nissan, Isuzu, Ford, Hyundai, Kia, Rusi and similar — with Philippine
fuel-economy figures rather than US-EPA ones.

Columns: `vehicle_name, fuel_type, vehicle_type, consumption_km_per_l, basis,
source`. `basis` is `measured` when an AAP/DOE economy run or a manufacturer
figure exists for that model, `segment band` when it does not and the published
Philippine segment range is used instead, and `segment band + literature` for
the 155cc scooters. Quoting the basis keeps the thesis defensible: the
`measured` and `band` rows are never mixed without saying so.

Scope notes:

* Six body types (migration `004_vehicle_types.sql`): motorcycle, sedan, SUV,
  **MPV**, van and **pickup**. Pickups (Hilux, Ranger, D-Max, Navara, Strada,
  Colorado, BT-50) and MPVs (Avanza, Innova, Xpander, Ertiga) were added because
  thesis Table 11's four types forced every pickup to be filed as an SUV and
  every MPV as a van — neither is honest for the district.
* Body-on-frame AUVs and true vans (Hiace, L300, Urvan, Starex, Carnival,
  TransVan, Traviz) stay under *Van*.
* EVs and hybrids stay excluded, so only gasoline and diesel rows appear.
* Re-running `db/manage.py seed` is idempotent: existing rows keep the efficiency
  the Admin may have edited, and only unreferenced legacy rows are deleted.

## Conversion rules

* **MPG → km/L:** `mpg × 1.609344 / 3.785411784` (1 US mpg = 0.425144 km/L).
* **Vehicle class:** small/midsize/large car + station wagon → *sedan*;
  small/standard SUV → *SUV*; minivan/van → *van*; pickup → excluded (the EPA
  conversion keeps the original four types; the live PH catalog adds *MPV* and
  *pickup* on top of them).
* **Fuel:** Gasoline → gasoline, Diesel → diesel; EV / hybrid-electric
  (Gasoline/Electricity) / hydrogen rows excluded.
* **Motorcycle:** no usable raw data, so the row comes from literature —
  Clean Air Asia (2022): PH 2-wheelers ≈ 2.5 L/100 km ≈ **40 km/L**; field
  references: Biona & Culaba (2007) 24.4 km/L, UTM AEJ (2023) 31.8 km/L.
* **Known gaps:** EPA MY2027 has no diesel sedans or vans, so those
  combinations simply don't appear; diesel SUVs do (Suburban/Tahoe/Yukon ≈
  9.6–9.8 km/L) and are reflected in the seed's measured `suv/diesel` row.
* Hybrid models (Prius, Corolla Hybrid…) are listed by EPA as plain
  "Gasoline" and appear with their real (higher) consumption. Delete those
  rows if the thesis wants conventional engines only.
* The seed's `suv/diesel` value is the mean of the per-model rows, which are
  stored at one decimal, so it is the mean of rounded values.
