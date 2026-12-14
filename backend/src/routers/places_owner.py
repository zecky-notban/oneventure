"""Self-service places for Place Owner accounts.

A Place Owner can create a restaurant, cafe, transient/lodging, or another
non-gas destination, or request to take over an existing unowned place. The
place itself stays a normal ``destinations`` row (``owner_user_id``), so the
traveler map, Explore and the planner keep using one catalogue.

Every new place goes through two reviews before travelers see it:

1. the LGU Admin of the place's municipality approves it
   (``lgu_status = 'approved'``);
2. the Admin / super admin approves it (``verification_status = 'approved'``).

A new row therefore starts with both statuses at ``pending``.

Category-specific details live in two child tables:

* ``place_menu_items`` — a restaurant/cafe menu;
* ``place_rates`` — transient/lodging options such as "Solo" or "For two".

Both are replaced wholesale by ``PUT .../menu`` and ``PUT .../rates``. A claim
is written to ``place_claim_requests`` and becomes an ownership transfer only
after the municipal LGU Admin accepts it (``lgu_status = 'approved'``) and the
super admin gives the final approval.
"""

from __future__ import annotations

import json
from datetime import datetime
from typing import Literal

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    Query,
    UploadFile,
    status,
)
from pydantic import BaseModel, Field, model_validator

from src import categories
from src.database import get_conn
from src.district import ensure_inside
from src.security import get_current_user, require_place_owner
from src.services import storage
from src.services.destination_view import (
    DESTINATION_COLS,
    destination_dict,
    fetch_destination,
)
from src.services.notifications import notify, stamp
from src.routers.media import claim_documents_for, documents_for

router = APIRouter(prefix="/places", tags=["places"])

_PLACE_CATEGORIES = set(categories.PLACE_CATEGORIES)


class PlaceBody(BaseModel):
    name: str = Field(min_length=2, max_length=160)
    category: str
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)

    @model_validator(mode="after")
    def _inside_district(self) -> "PlaceBody":
        ensure_inside(self.latitude, self.longitude)
        return self

    address: str | None = Field(default=None, max_length=240)
    town: str | None = Field(default=None, max_length=120)
    description: str | None = None
    opening_hours: str | None = Field(default=None, max_length=160)
    closed_days: str | None = Field(default=None, max_length=160)
    website: str | None = Field(default=None, max_length=500)
    phone: str | None = Field(default=None, max_length=80)
    estimated_visit_minutes: int | None = Field(default=None, ge=5, le=1440)
    entrance_fee_php: float | None = Field(default=None, ge=0)
    avg_meal_cost_php: float | None = Field(default=None, ge=0)
    lodging_cost_per_night_php: float | None = Field(default=None, ge=0)


class MenuItemBody(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    description: str | None = None
    price_php: float = Field(ge=0)
    category: str | None = Field(default=None, max_length=80)
    sort_order: int = Field(default=0, ge=0)


class MenuBody(BaseModel):
    items: list[MenuItemBody] = Field(default_factory=list)


class PlaceRateBody(BaseModel):
    label: str = Field(min_length=1, max_length=80)
    capacity: int = Field(ge=1, le=50)
    price_per_night_php: float = Field(ge=0)
    price_per_person_php: float | None = Field(default=None, ge=0)
    description: str | None = None
    sort_order: int = Field(default=0, ge=0)


class RatesBody(BaseModel):
    rates: list[PlaceRateBody] = Field(default_factory=list)


class ClaimReviewBody(BaseModel):
    status: Literal["approved", "rejected"]
    remarks: str | None = Field(default=None, max_length=1000)


_CLAIM_SELECT = """
SELECT
    r.request_id, r.destination_id, r.requester_user_id, r.status, r.message,
    r.created_at, r.reviewed_at, r.reviewed_by_user_id, r.review_remarks,
    r.lgu_status, r.lgu_reviewed_at, r.lgu_reviewed_by_user_id, r.lgu_remarks,
    d.name, d.category, d.town, d.owner_user_id,
    u.name, u.email,
    (SELECT COUNT(*) FROM place_claim_documents dc
      WHERE dc.request_id = r.request_id) AS document_count
FROM place_claim_requests r
JOIN destinations d ON d.destination_id = r.destination_id
JOIN users u ON u.user_id = r.requester_user_id
"""


def _claim_dict(row, documents: list[dict] | None = None) -> dict:
    return {
        "request_id": row[0],
        "destination_id": row[1],
        "requester_user_id": row[2],
        "status": row[3],
        "message": row[4],
        "created_at": row[5].isoformat() if row[5] else None,
        "reviewed_at": row[6].isoformat() if row[6] else None,
        "reviewed_by_user_id": row[7],
        "review_remarks": row[8],
        "lgu_status": row[9],
        "lgu_reviewed_at": row[10].isoformat() if row[10] else None,
        "lgu_reviewed_by_user_id": row[11],
        "lgu_remarks": row[12],
        "place_name": row[13],
        "category": row[14],
        "town": row[15],
        "owner_user_id": row[16],
        "requester_name": row[17],
        "requester_email": row[18],
        "document_count": int(row[19] or 0),
        "documents": documents or [],
    }


def _fetch_claim(cur, request_id: int) -> dict | None:
    cur.execute(_CLAIM_SELECT + " WHERE r.request_id = %s", (request_id,))
    row = cur.fetchone()
    if row is None:
        return None
    return _claim_dict(row, claim_documents_for(cur, request_id))


def _may_review(user: dict, town: str | None) -> bool:
    if user["role"] == "Admin":
        return True
    if user["role"] != "LGU Admin":
        return False
    municipality = (user.get("municipality") or "").strip().lower()
    return bool(municipality) and (town or "").strip().lower() == municipality


def _owned_place(cur, place_id: int, user: dict) -> dict:
    """Fetch a non-gas place and refuse it unless [user] owns it."""
    place = fetch_destination(cur, place_id)
    if place is None or place["category"] == categories.GAS_STATION:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Place not found.")
    if user["role"] != "Admin" and place["owner_user_id"] != user["user_id"]:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "You can only manage places you own.",
        )
    return place


def _validate_category(category: str) -> str:
    if category not in _PLACE_CATEGORIES:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            f"Unknown place category '{category}'. Choose from: "
            f"{', '.join(categories.PLACE_CATEGORIES)}.",
        )
    return category


@router.get("/mine")
def my_places(
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> list[dict]:
    """Every non-gas place owned by the signed-in Place Owner."""
    cur = conn.cursor()
    cur.execute(
        f"""
        SELECT {DESTINATION_COLS}
        FROM destinations
        WHERE owner_user_id = %s AND category <> 'Gas Station'
        ORDER BY name
        """,
        (user["user_id"],),
    )
    return [destination_dict(row) for row in cur.fetchall()]


@router.get("/claimable")
def claimable_places(
    search: str | None = Query(default=None, max_length=120),
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> list[dict]:
    """Approved, still-unowned places a Place Owner can ask to manage."""
    conditions = [
        "verification_status = 'approved'",
        "owner_user_id IS NULL",
        "category <> 'Gas Station'",
    ]
    params: list = []
    if search and search.strip():
        term = f"%{search.strip()}%"
        conditions.append("(name ILIKE %s OR town ILIKE %s OR category ILIKE %s)")
        params += [term, term, term]
    cur = conn.cursor()
    cur.execute(
        f"""
        SELECT {DESTINATION_COLS}
        FROM destinations
        WHERE {' AND '.join(conditions)}
        ORDER BY name
        LIMIT 100
        """,
        params,
    )
    return [destination_dict(row) for row in cur.fetchall()]


@router.get("/claims/mine")
def my_claims(
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> list[dict]:
    cur = conn.cursor()
    cur.execute(
        _CLAIM_SELECT + " WHERE r.requester_user_id = %s "
        "ORDER BY r.created_at DESC",
        (user["user_id"],),
    )
    return [_claim_dict(row) for row in cur.fetchall()]


@router.get("/claims")
def list_claims(
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> list[dict]:
    """Claim review queue, scoped by role and stage.

    The LGU Admin only sees claims inside their municipality, including the
    ones already accepted for the final stage. The super admin only sees
    claims the LGU has accepted, so a claim cannot skip the municipal review.
    """
    if user["role"] not in ("Admin", "LGU Admin"):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN, "Reviewer account required."
        )
    conditions: list[str] = []
    params: list = []
    if user["role"] == "LGU Admin":
        municipality = (user.get("municipality") or "").strip()
        if not municipality:
            raise HTTPException(
                status.HTTP_403_FORBIDDEN,
                "No municipality is assigned to your LGU account.",
            )
        conditions.append("lower(coalesce(d.town, '')) = lower(%s)")
        params.append(municipality)
        order = "(r.lgu_status = 'pending') DESC, r.created_at DESC"
    else:
        conditions.append("r.lgu_status = 'approved'")
        order = "(r.status = 'pending') DESC, r.created_at DESC"
    where = (" WHERE " + " AND ".join(conditions)) if conditions else ""
    cur = conn.cursor()
    cur.execute(
        _CLAIM_SELECT + where + " ORDER BY " + order,
        params,
    )
    return [_claim_dict(row) for row in cur.fetchall()]


@router.get("/claims/{request_id}")
def get_claim(
    request_id: int,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    """One claim with its supporting documents, for its claimant or reviewer."""
    cur = conn.cursor()
    claim = _fetch_claim(cur, request_id)
    if claim is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Claim not found.")
    if (
        claim["requester_user_id"] != user["user_id"]
        and not _may_review(user, claim["town"])
    ):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN, "You cannot view this claim."
        )
    return claim


@router.put("/claims/{request_id}")
def review_claim(
    request_id: int,
    body: ClaimReviewBody,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    """Review a claim at the municipal stage or the final stage.

    * The LGU Admin accepts or rejects the proof of ownership. Accepting only
      moves the claim to the super admin's queue; ownership does not change.
    * The super admin gives the final approval, which transfers ownership, or
      rejects an already accepted claim.
    """
    cur = conn.cursor()
    claim = _fetch_claim(cur, request_id)
    if claim is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Claim not found.")
    if not _may_review(user, claim["town"]):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "This claim is not in your review area.",
        )
    remarks = (body.remarks or "").strip() or None
    if body.status == "rejected" and remarks is None:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Give a reason for rejecting this claim.",
        )

    if user["role"] == "LGU Admin":
        if claim["lgu_status"] != "pending":
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                "This claim has already been reviewed by the LGU.",
            )
        if body.status == "approved":
            cur.execute(
                """
                UPDATE place_claim_requests
                SET lgu_status = 'approved', lgu_reviewed_at = now(),
                    lgu_reviewed_by_user_id = %s, lgu_remarks = %s
                WHERE request_id = %s
                """,
                (user["user_id"], remarks, request_id),
            )
            municipality = (user.get("municipality") or "").strip()
            notify(
                cur,
                recipient_id=claim["requester_user_id"],
                title="LGU accepted your claim",
                message=(
                    f'Your claim for "{claim["place_name"]}" was accepted by the '
                    f"{municipality} LGU office on {stamp(datetime.now())}. It now "
                    "waits for the final oneVenture Admin approval."
                ),
                notification_type="claim_lgu_approved",
                related_entity_id=claim["destination_id"],
            )
        else:
            # A municipal rejection is final; the owner may claim again later.
            cur.execute(
                """
                UPDATE place_claim_requests
                SET lgu_status = 'rejected', status = 'rejected',
                    lgu_reviewed_at = now(), lgu_reviewed_by_user_id = %s,
                    lgu_remarks = %s, reviewed_at = now(),
                    reviewed_by_user_id = %s, review_remarks = %s
                WHERE request_id = %s
                """,
                (user["user_id"], remarks, user["user_id"], remarks, request_id),
            )
            notify(
                cur,
                recipient_id=claim["requester_user_id"],
                title="Claim rejected",
                message=(
                    f'Your claim for "{claim["place_name"]}" was rejected by the '
                    f"LGU office. Remarks: {remarks}"
                ),
                notification_type="claim_rejected",
                related_entity_id=claim["destination_id"],
            )
        return _fetch_claim(cur, request_id)

    # Super admin: the municipal stage must already be accepted.
    if claim["lgu_status"] != "approved":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "The LGU Admin must accept this claim first.",
        )
    if claim["status"] != "pending":
        raise HTTPException(
            status.HTTP_409_CONFLICT, "This claim has already been reviewed."
        )

    if body.status == "approved":
        cur.execute(
            "UPDATE destinations SET owner_user_id = %s "
            "WHERE destination_id = %s AND owner_user_id IS NULL",
            (claim["requester_user_id"], claim["destination_id"]),
        )
        if cur.rowcount == 0:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                "That place already has an owner.",
            )

    cur.execute(
        """
        UPDATE place_claim_requests
        SET status = %s, reviewed_at = now(), reviewed_by_user_id = %s,
            review_remarks = %s
        WHERE request_id = %s
        """,
        (body.status, user["user_id"], remarks, request_id),
    )

    if body.status == "approved":
        message = (
            f'Your claim for "{claim["place_name"]}" was approved. '
            "The place is now on your account."
        )
    else:
        message = (
            f'Your claim for "{claim["place_name"]}" was rejected. '
            f"Remarks: {remarks}"
        )
    notify(
        cur,
        recipient_id=claim["requester_user_id"],
        title="Claim approved" if body.status == "approved" else "Claim rejected",
        message=message,
        notification_type=f"claim_{body.status}",
        related_entity_id=claim["destination_id"],
    )
    return _fetch_claim(cur, request_id)


@router.post("", status_code=status.HTTP_201_CREATED)
def create_place(
    body: PlaceBody,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    """Create a place draft.

    A draft is invisible to reviewers and travelers. The owner adds the
    required supporting document (and optional images) and then calls
    ``POST /places/{id}/submit``. A submission without a supporting document is
    refused, so no incomplete paperwork reaches an LGU queue.
    """
    category = _validate_category(body.category)
    town = (body.town or "").strip()
    if not town:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Enter the town or city where the place is.",
        )
    cur = conn.cursor()
    cur.execute(
        """
        INSERT INTO destinations
            (name, category, address, latitude, longitude, description,
             town, opening_hours, closed_days, website, phone,
             estimated_visit_minutes, entrance_fee_php, avg_meal_cost_php,
             lodging_cost_per_night_php, owner_user_id,
             data_source, verification_status, lgu_status)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
                %s, %s, %s, %s, %s, 'manual', 'draft', 'draft')
        RETURNING destination_id
        """,
        (
            body.name.strip(),
            category,
            body.address,
            body.latitude,
            body.longitude,
            body.description,
            town,
            body.opening_hours,
            body.closed_days,
            body.website,
            body.phone,
            body.estimated_visit_minutes,
            body.entrance_fee_php,
            body.avg_meal_cost_php,
            body.lodging_cost_per_night_php,
            user["user_id"],
        ),
    )
    return fetch_destination(cur, cur.fetchone()[0])


@router.post("/{place_id}/claim", status_code=status.HTTP_201_CREATED)
def request_claim(
    place_id: int,
    files: list[UploadFile] = File(...),
    document_types: list[str] = Form(default=[]),
    document_types_json: str | None = Form(default=None),
    message: str | None = Form(default=None, max_length=600),
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    """Ask for ownership of an unowned, approved place.

    At least one supporting document is required. A claim without proof of
    ownership never reaches a reviewer.
    """
    cur = conn.cursor()
    place = fetch_destination(cur, place_id)
    if (
        place is None
        or place["category"] == categories.GAS_STATION
        or place["verification_status"] != "approved"
    ):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Place not found.")
    if place["owner_user_id"] is not None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, "That place already has an owner."
        )
    if not files:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Attach at least one supporting document.",
        )
    cur.execute(
        "SELECT 1 FROM place_claim_requests "
        "WHERE destination_id = %s AND requester_user_id = %s "
        "AND status = 'pending'",
        (place_id, user["user_id"]),
    )
    if cur.fetchone():
        raise HTTPException(
            status.HTTP_409_CONFLICT, "You already have a pending claim."
        )

    cur.execute(
        """
        INSERT INTO place_claim_requests
            (destination_id, requester_user_id, message)
        VALUES (%s, %s, %s)
        RETURNING request_id
        """,
        (place_id, user["user_id"], (message or "").strip() or None),
    )
    request_id = cur.fetchone()[0]
    if document_types_json:
        try:
            parsed = json.loads(document_types_json)
            if isinstance(parsed, list):
                document_types = [str(value) for value in parsed]
        except ValueError:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "The document categories are not valid.",
            )
    saved_paths: list[str] = []
    try:
        for index, upload in enumerate(files):
            document_type = (
                document_types[index].strip()
                if index < len(document_types)
                and document_types[index].strip()
                else "Supporting document"
            )
            saved = storage.save_document(upload)
            saved_paths.append(saved.storage_path)
            cur.execute(
                """
                INSERT INTO place_claim_documents
                    (request_id, document_type, file_name, storage_path,
                     mime_type, size_bytes)
                VALUES (%s, %s, %s, %s, %s, %s)
                """,
                (
                    request_id,
                    document_type[:120],
                    saved.file_name,
                    saved.storage_path,
                    saved.mime_type,
                    saved.size_bytes,
                ),
            )
    except Exception:
        for path in saved_paths:
            storage.remove(path)
        raise
    return _fetch_claim(cur, request_id)


@router.post("/{place_id}/submit")
def submit_place(
    place_id: int,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    """Send a completed draft to the LGU review queue.

    This is the validation gate: without at least one supporting document the
    submission is refused, and the place stays a private draft.
    """
    cur = conn.cursor()
    place = _owned_place(cur, place_id, user)
    if place["lgu_status"] not in ("draft", "rejected"):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This place has already been submitted.",
        )
    cur.execute(
        "SELECT COUNT(*) FROM destination_documents WHERE destination_id = %s",
        (place_id,),
    )
    if int(cur.fetchone()[0]) < 1:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Attach at least one supporting document before submitting.",
        )
    cur.execute(
        """
        UPDATE destinations
        SET lgu_status = 'pending', verification_status = 'pending',
            lgu_remarks = NULL, admin_remarks = NULL
        WHERE destination_id = %s
        """,
        (place_id,),
    )
    return fetch_destination(cur, place_id)


@router.put("/{place_id}/menu")
def set_menu(
    place_id: int,
    body: MenuBody,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    """Replace a restaurant/cafe menu with ``body.items``."""
    cur = conn.cursor()
    place = _owned_place(cur, place_id, user)
    if place["category"] not in categories.FOOD_CATEGORIES:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Only restaurants and cafes publish a menu.",
        )

    cur.execute("DELETE FROM place_menu_items WHERE destination_id = %s", (place_id,))
    for item in body.items:
        cur.execute(
            """
            INSERT INTO place_menu_items
                (destination_id, name, description, price_php, category,
                 sort_order)
            VALUES (%s, %s, %s, %s, %s, %s)
            """,
            (
                place_id,
                item.name.strip(),
                item.description,
                item.price_php,
                item.category,
                item.sort_order,
            ),
        )

    # Keep the budget's meal estimate aligned with the published menu.
    if body.items:
        average = sum(item.price_php for item in body.items) / len(body.items)
        cur.execute(
            "UPDATE destinations SET avg_meal_cost_php = %s "
            "WHERE destination_id = %s",
            (round(average, 2), place_id),
        )
    return fetch_destination(cur, place_id)


@router.put("/{place_id}/rates")
def set_rates(
    place_id: int,
    body: RatesBody,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    """Replace transient/lodging rates with ``body.rates``."""
    cur = conn.cursor()
    place = _owned_place(cur, place_id, user)
    if place["category"] not in categories.LODGING_CATEGORIES:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Only transient and accommodation places publish room rates.",
        )

    cur.execute("DELETE FROM place_rates WHERE destination_id = %s", (place_id,))
    for rate in body.rates:
        cur.execute(
            """
            INSERT INTO place_rates
                (destination_id, label, capacity, price_per_night_php,
                 price_per_person_php, description, sort_order)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            """,
            (
                place_id,
                rate.label.strip(),
                rate.capacity,
                rate.price_per_night_php,
                rate.price_per_person_php,
                rate.description,
                rate.sort_order,
            ),
        )

    # The cheapest published option is the honest nightly estimate.
    if body.rates:
        cheapest = min(rate.price_per_night_php for rate in body.rates)
        cur.execute(
            "UPDATE destinations SET lodging_cost_per_night_php = %s "
            "WHERE destination_id = %s",
            (round(cheapest, 2), place_id),
        )
    return fetch_destination(cur, place_id)


@router.get("/{place_id}")
def get_place(
    place_id: int,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    return _owned_place(cur, place_id, user)


@router.put("/{place_id}")
def update_place(
    place_id: int,
    body: PlaceBody,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    _owned_place(cur, place_id, user)
    category = _validate_category(body.category)
    cur.execute(
        """
        UPDATE destinations SET
            name = %s, category = %s, address = %s, latitude = %s,
            longitude = %s, description = %s, town = %s,
            opening_hours = %s, closed_days = %s, website = %s, phone = %s,
            estimated_visit_minutes = %s, entrance_fee_php = %s,
            avg_meal_cost_php = %s, lodging_cost_per_night_php = %s
        WHERE destination_id = %s
        """,
        (
            body.name.strip(),
            category,
            body.address,
            body.latitude,
            body.longitude,
            body.description,
            body.town,
            body.opening_hours,
            body.closed_days,
            body.website,
            body.phone,
            body.estimated_visit_minutes,
            body.entrance_fee_php,
            body.avg_meal_cost_php,
            body.lodging_cost_per_night_php,
            place_id,
        ),
    )
    # Changing category retires the details that no longer apply, so a diner
    # turned into a transient does not keep a hidden menu behind it.
    if category not in categories.FOOD_CATEGORIES:
        cur.execute(
            "DELETE FROM place_menu_items WHERE destination_id = %s", (place_id,)
        )
    if category not in categories.LODGING_CATEGORIES:
        cur.execute(
            "DELETE FROM place_rates WHERE destination_id = %s", (place_id,)
        )
    return fetch_destination(cur, place_id)


@router.delete("/{place_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_place(
    place_id: int,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    _owned_place(cur, place_id, user)
    cur.execute("DELETE FROM destinations WHERE destination_id = %s", (place_id,))
