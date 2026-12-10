"""In-app notifications for listing owners and claimants.

Every reply is scoped to the signed-in account; there is no endpoint that can
read another user's inbox.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, status

from src.database import get_conn
from src.security import get_current_user

router = APIRouter(prefix="/notifications", tags=["notifications"])


def _notification(row) -> dict:
    return {
        "notification_id": row[0],
        "title": row[1],
        "message": row[2],
        "notification_type": row[3],
        "related_entity_id": row[4],
        "is_read": row[5],
        "created_at": row[6].isoformat() if row[6] else None,
        "listing_name": row[7],
        "destination_id": row[8],
    }


_SELECT = """
SELECT n.notification_id, n.title, n.message, n.notification_type,
       n.related_entity_id, n.is_read, n.created_at,
       d.name, d.destination_id
FROM notifications n
LEFT JOIN destinations d ON d.destination_id = n.related_entity_id
"""


@router.get("")
def list_notifications(
    limit: int = Query(default=50, ge=1, le=200),
    unread_only: bool = Query(default=False),
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> list[dict]:
    conditions = ["n.recipient_id = %s"]
    params: list = [user["user_id"]]
    if unread_only:
        conditions.append("n.is_read = false")
    cur = conn.cursor()
    cur.execute(
        _SELECT
        + " WHERE "
        + " AND ".join(conditions)
        + " ORDER BY n.created_at DESC, n.notification_id DESC LIMIT %s",
        params + [limit],
    )
    return [_notification(row) for row in cur.fetchall()]


@router.get("/unread-count")
def unread_count(
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    cur.execute(
        "SELECT COUNT(*) FROM notifications "
        "WHERE recipient_id = %s AND is_read = false",
        (user["user_id"],),
    )
    return {"unread": int(cur.fetchone()[0])}


@router.put("/read-all")
def mark_all_read(
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    cur.execute(
        "UPDATE notifications SET is_read = true "
        "WHERE recipient_id = %s AND is_read = false",
        (user["user_id"],),
    )
    return {"updated": cur.rowcount}


@router.put("/{notification_id}/read")
def mark_read(
    notification_id: int,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    cur.execute(
        """
        UPDATE notifications SET is_read = true
        WHERE notification_id = %s AND recipient_id = %s
        RETURNING notification_id
        """,
        (notification_id, user["user_id"]),
    )
    if cur.fetchone() is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Notification not found.")
    return {"notification_id": notification_id, "is_read": True}
