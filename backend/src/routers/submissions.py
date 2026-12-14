"""Two-stage review for places and stations submitted by business accounts.

A submission is a normal ``destinations`` row. Two columns track the review:

* ``lgu_status`` — the municipal LGU Admin decision;
* ``verification_status`` — the final Admin / super admin decision. Travelers
  only ever see rows where this is ``approved``.

The LGU Admin only reviews rows in their own municipality
(``users.municipality``), matched case-insensitively against the row's town.
The super admin only sees rows the LGU has already approved, so a submission
cannot skip the municipal stage.

Each decision writes a notification for the owner, with the reviewer's remarks
when the submission is rejected. A unique database index makes a repeated
decision a no-op instead of a duplicate inbox entry.
"""

from __future__ import annotations

from datetime import datetime
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field

from src.database import get_conn
from src.security import require_admin, require_lgu_admin
from src.services.destination_view import (
    DESTINATION_COLS,
    destination_dict,
    fetch_destination,
)
from src.services.notifications import notify, stamp

from .media import documents_for

router = APIRouter(tags=["submissions"])


class ReviewBody(BaseModel):
    status: Literal["approved", "rejected"]
    remarks: str | None = Field(default=None, max_length=1000)


def _submission(cur, destination_id: int) -> dict:
    place = fetch_destination(cur, destination_id)
    if place is None or place["data_source"] != "manual":
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Submission not found.")
    return place


def _municipality(user: dict) -> str:
    value = (user.get("municipality") or "").strip()
    if not value:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "No municipality is assigned to your LGU account.",
        )
    return value


def _owner(cur, owner_user_id: int | None) -> dict | None:
    if owner_user_id is None:
        return None
    cur.execute(
        "SELECT user_id, name, email, role FROM users WHERE user_id = %s",
        (owner_user_id,),
    )
    row = cur.fetchone()
    if row is None:
        return None
    return {"user_id": row[0], "name": row[1], "email": row[2], "role": row[3]}


def _detail(cur, place: dict) -> dict:
    """Full reviewer view: owner details and confidential documents."""
    place["owner"] = _owner(cur, place.get("owner_user_id"))
    place["documents"] = documents_for(cur, place["destination_id"])
    place["document_count"] = len(place["documents"])
    return place


def _remarks(body: ReviewBody) -> str | None:
    remarks = (body.remarks or "").strip() or None
    if body.status == "rejected" and remarks is None:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Give a reason for rejecting this submission.",
        )
    return remarks


@router.get("/lgu/submissions")
def list_lgu_submissions(
    status_filter: str = Query(default="pending", alias="status"),
    user: dict = Depends(require_lgu_admin),
    conn=Depends(get_conn),
) -> dict:
    """Submissions in the signed-in LGU Admin's municipality."""
    municipality = _municipality(user)
    conditions = [
        "data_source = 'manual'",
        "lower(coalesce(town, '')) = lower(%s)",
    ]
    params: list = [municipality]
    if status_filter != "all":
        if status_filter not in ("pending", "approved", "rejected"):
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                f"unknown status: {status_filter}",
            )
        conditions.append("lgu_status = %s")
        params.append(status_filter)

    cur = conn.cursor()
    cur.execute(
        f"SELECT {DESTINATION_COLS} FROM destinations "
        f"WHERE {' AND '.join(conditions)} ORDER BY name",
        params,
    )
    items = [destination_dict(row) for row in cur.fetchall()]
    return {
        "items": items,
        "total": len(items),
        "municipality": municipality,
    }


@router.get("/lgu/submissions/{destination_id}")
def get_lgu_submission(
    destination_id: int,
    user: dict = Depends(require_lgu_admin),
    conn=Depends(get_conn),
) -> dict:
    """Everything the municipal reviewer needs, including the documents."""
    municipality = _municipality(user)
    cur = conn.cursor()
    place = _submission(cur, destination_id)
    if (place.get("town") or "").strip().lower() != municipality.lower():
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "This place is not in your municipality.",
        )
    return _detail(cur, place)


@router.put("/lgu/submissions/{destination_id}")
def review_lgu_submission(
    destination_id: int,
    body: ReviewBody,
    user: dict = Depends(require_lgu_admin),
    conn=Depends(get_conn),
) -> dict:
    """Accept or reject one submission at the municipal stage."""
    municipality = _municipality(user)
    remarks = _remarks(body)
    cur = conn.cursor()
    place = _submission(cur, destination_id)
    if (place.get("town") or "").strip().lower() != municipality.lower():
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "This place is not in your municipality.",
        )
    if place["lgu_status"] != "pending":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This submission has already been reviewed by the LGU.",
        )

    if body.status == "approved":
        # Keep the final stage pending: the super admin decides visibility.
        cur.execute(
            "UPDATE destinations SET lgu_status = 'approved', lgu_remarks = %s "
            "WHERE destination_id = %s",
            (remarks, destination_id),
        )
        message = (
            f'Your listing "{place["name"]}" was accepted by the {municipality} '
            f"LGU office on {stamp(datetime.now())}. It now waits for the final "
            "oneVenture Admin approval."
        )
        notification_type = "lgu_approved"
        title = "LGU approved your listing"
    else:
        cur.execute(
            "UPDATE destinations SET lgu_status = 'rejected', "
            "verification_status = 'rejected', lgu_remarks = %s, "
            "admin_remarks = %s WHERE destination_id = %s",
            (remarks, remarks, destination_id),
        )
        message = (
            f'Your listing "{place["name"]}" was rejected by the '
            f"{municipality} LGU office on {stamp(datetime.now())}. "
            f"Remarks: {remarks}"
        )
        notification_type = "rejected"
        title = "Submission rejected"

    notify(
        cur,
        recipient_id=place.get("owner_user_id"),
        title=title,
        message=message,
        notification_type=notification_type,
        related_entity_id=destination_id,
    )
    return fetch_destination(cur, destination_id)


@router.get("/admin/submissions")
def list_pending_submissions(
    status_filter: str = Query(default="pending", alias="status"),
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    """Final review queue: places already accepted by their LGU Admin."""
    conditions = ["data_source = 'manual'", "lgu_status = 'approved'"]
    params: list = []
    if status_filter != "all":
        if status_filter not in ("pending", "approved", "rejected"):
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                f"unknown status: {status_filter}",
            )
        conditions.append("verification_status = %s")
        params.append(status_filter)

    cur = conn.cursor()
    cur.execute(
        f"SELECT {DESTINATION_COLS} FROM destinations "
        f"WHERE {' AND '.join(conditions)} ORDER BY name",
        params,
    )
    items = [destination_dict(row) for row in cur.fetchall()]
    return {"items": items, "total": len(items)}


@router.get("/admin/submissions/{destination_id}")
def get_admin_submission(
    destination_id: int,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    """Final review detail with owner details and supporting documents."""
    cur = conn.cursor()
    return _detail(cur, _submission(cur, destination_id))


@router.put("/admin/submissions/{destination_id}")
def review_submission(
    destination_id: int,
    body: ReviewBody,
    admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    """Give the final approval, or reject a submission after LGU review."""
    remarks = _remarks(body)
    cur = conn.cursor()
    place = _submission(cur, destination_id)
    if place["lgu_status"] != "approved":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "The LGU Admin must accept this place first.",
        )
    if place["verification_status"] != "pending":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This submission has already been reviewed.",
        )
    cur.execute(
        "UPDATE destinations SET verification_status = %s, admin_remarks = %s "
        "WHERE destination_id = %s",
        (body.status, remarks, destination_id),
    )
    if body.status == "approved":
        title = "Listing approved"
        message = (
            f'Your listing "{place["name"]}" was approved on '
            f"{stamp(datetime.now())} and is now visible to travelers."
        )
        notification_type = "admin_approved"
    else:
        title = "Submission rejected"
        message = (
            f'Your listing "{place["name"]}" was rejected by the oneVenture Admin '
            f"on {stamp(datetime.now())}. Remarks: {remarks}"
        )
        notification_type = "admin_rejected"
    notify(
        cur,
        recipient_id=place.get("owner_user_id"),
        title=title,
        message=message,
        notification_type=notification_type,
        related_entity_id=destination_id,
    )
    return fetch_destination(cur, destination_id)
