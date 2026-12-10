"""In-app notifications written by the backend on every review decision."""

from __future__ import annotations

from datetime import datetime


def notify(
    cur,
    *,
    recipient_id: int | None,
    title: str,
    message: str,
    notification_type: str,
    related_entity_id: int | None = None,
) -> None:
    """Insert one notification for [recipient_id].

    The unique index on (recipient, type, entity) makes a repeated review
    action a no-op instead of a duplicate inbox entry.
    """
    if recipient_id is None:
        return
    cur.execute(
        """
        INSERT INTO notifications
            (recipient_id, title, message, notification_type, related_entity_id)
        VALUES (%s, %s, %s, %s, %s)
        ON CONFLICT DO NOTHING
        """,
        (recipient_id, title, message, notification_type, related_entity_id),
    )


def stamp(value: datetime) -> str:
    return value.strftime("%b %d, %Y %I:%M %p")
