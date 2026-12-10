"""Listing images, confidential documents, and protected file delivery.

Public images are attached to a listing and shown to travelers. Supporting
documents are a separate one-to-many table and are only served after an
authorisation check: the owner, an LGU Admin of that municipality, or the
super Admin. The download URL is never part of a public listing payload.
"""

from __future__ import annotations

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
from fastapi.responses import FileResponse

from src import categories
from src.database import get_conn
from src.security import get_current_user, get_optional_user, require_place_owner, require_station_manager
from src.services import storage
from src.services.destination_view import fetch_destination

router = APIRouter(tags=["media"])


# --- Shared lookups ----------------------------------------------------------


def _place(cur, place_id: int) -> dict:
    place = fetch_destination(cur, place_id)
    if place is None or place["category"] == categories.GAS_STATION:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Place not found.")
    return place


def _station(cur, station_id: int) -> dict:
    station = fetch_destination(cur, station_id)
    if station is None or station["category"] != categories.GAS_STATION:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Station not found.")
    return station


def _managed(listing: dict, user: dict, noun: str) -> None:
    if user["role"] != "Admin" and listing["owner_user_id"] != user["user_id"]:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            f"You can only manage {noun} you own.",
        )


def _lgu_in_town(user: dict, listing: dict) -> bool:
    return (
        user.get("role") == "LGU Admin"
        and (listing.get("town") or "").strip().lower()
        == (user.get("municipality") or "").strip().lower()
        and bool((user.get("municipality") or "").strip())
    )


def _may_read_documents(user: dict, listing: dict) -> bool:
    if user["role"] == "Admin":
        return True
    if listing["owner_user_id"] == user["user_id"]:
        return True
    return _lgu_in_town(user, listing)


def _image_dict(row) -> dict:
    return {
        "image_id": row[0],
        "url": f"/media/images/{row[0]}",
        "caption": row[1],
        "display_order": row[2],
        "created_at": row[3].isoformat() if row[3] else None,
    }


_IMAGE_SELECT = """
SELECT image_id, caption, display_order, created_at
FROM destination_images
"""


def images_for(cur, destination_id: int) -> list[dict]:
    cur.execute(
        _IMAGE_SELECT + " WHERE destination_id = %s "
        "ORDER BY display_order, image_id",
        (destination_id,),
    )
    return [_image_dict(row) for row in cur.fetchall()]


def documents_for(cur, destination_id: int) -> list[dict]:
    cur.execute(
        """
        SELECT document_id, document_type, file_name, mime_type, size_bytes,
               uploaded_at
        FROM destination_documents
        WHERE destination_id = %s
        ORDER BY uploaded_at, document_id
        """,
        (destination_id,),
    )
    return [_document_dict(row) for row in cur.fetchall()]


def _document_dict(row) -> dict:
    document_id = row[0]
    return {
        "document_id": document_id,
        "document_type": row[1],
        "file_name": row[2],
        "mime_type": row[3],
        "size_bytes": row[4],
        "uploaded_at": row[5].isoformat() if row[5] else None,
        "url": f"/media/documents/{document_id}",
        "download_url": f"/media/documents/{document_id}?download=1",
    }


def claim_documents_for(cur, request_id: int) -> list[dict]:
    cur.execute(
        """
        SELECT document_id, document_type, file_name, mime_type, size_bytes,
               uploaded_at
        FROM place_claim_documents
        WHERE request_id = %s
        ORDER BY uploaded_at, document_id
        """,
        (request_id,),
    )
    return [_document_dict(row) for row in cur.fetchall()]


# --- Listing images ----------------------------------------------------------


def _add_image(cur, listing_id: int, user: dict, upload, caption, order) -> dict:
    saved = storage.save_image(upload)
    try:
        cur.execute(
            """
            INSERT INTO destination_images
                (destination_id, storage_path, file_name, mime_type, size_bytes,
                 caption, display_order, uploaded_by_user_id)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
            RETURNING image_id, caption, display_order, created_at
            """,
            (
                listing_id,
                saved.storage_path,
                saved.file_name,
                saved.mime_type,
                saved.size_bytes,
                (caption or "").strip() or None,
                order,
                user["user_id"],
            ),
        )
        return _image_dict(cur.fetchone())
    except Exception:
        storage.remove(saved.storage_path)
        raise


def _next_order(cur, table: str, column: str, listing_id: int) -> int:
    cur.execute(
        f"SELECT COALESCE(MAX(display_order), 0) + 1 FROM {table} "
        f"WHERE {column} = %s",
        (listing_id,),
    )
    return int(cur.fetchone()[0])


@router.post("/places/{place_id}/images", status_code=status.HTTP_201_CREATED)
def upload_place_image(
    place_id: int,
    file: UploadFile = File(...),
    caption: str | None = Form(default=None),
    display_order: int | None = Form(default=None, ge=0),
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    place = _place(cur, place_id)
    _managed(place, user, "places")
    order = (
        display_order
        if display_order is not None
        else _next_order(cur, "destination_images", "destination_id", place_id)
    )
    return _add_image(cur, place_id, user, file, caption, order)


@router.put("/places/{place_id}/images/{image_id}")
def replace_place_image(
    place_id: int,
    image_id: int,
    file: UploadFile = File(...),
    caption: str | None = Form(default=None),
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    place = _place(cur, place_id)
    _managed(place, user, "places")
    cur.execute(
        "SELECT storage_path FROM destination_images "
        "WHERE image_id = %s AND destination_id = %s",
        (image_id, place_id),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Image not found.")
    old_path = row[0]
    saved = storage.save_image(file)
    try:
        cur.execute(
            """
            UPDATE destination_images
            SET storage_path = %s, file_name = %s, mime_type = %s,
                size_bytes = %s, caption = COALESCE(%s, caption),
                uploaded_by_user_id = %s
            WHERE image_id = %s AND destination_id = %s
            RETURNING image_id, caption, display_order, created_at
            """,
            (
                saved.storage_path,
                saved.file_name,
                saved.mime_type,
                saved.size_bytes,
                (caption or "").strip() or None,
                user["user_id"],
                image_id,
                place_id,
            ),
        )
        result = _image_dict(cur.fetchone())
    except Exception:
        storage.remove(saved.storage_path)
        raise
    storage.remove(old_path)
    return result


@router.delete(
    "/places/{place_id}/images/{image_id}",
    status_code=status.HTTP_204_NO_CONTENT,
)
def delete_place_image(
    place_id: int,
    image_id: int,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    place = _place(cur, place_id)
    _managed(place, user, "places")
    cur.execute(
        "DELETE FROM destination_images "
        "WHERE image_id = %s AND destination_id = %s RETURNING storage_path",
        (image_id, place_id),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Image not found.")
    storage.remove(row[0])


@router.post(
    "/stations/{station_id}/images", status_code=status.HTTP_201_CREATED
)
def upload_station_image(
    station_id: int,
    file: UploadFile = File(...),
    caption: str | None = Form(default=None),
    display_order: int | None = Form(default=None, ge=0),
    user: dict = Depends(require_station_manager),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    station = _station(cur, station_id)
    _managed(station, user, "stations")
    order = (
        display_order
        if display_order is not None
        else _next_order(cur, "destination_images", "destination_id", station_id)
    )
    return _add_image(cur, station_id, user, file, caption, order)


@router.delete(
    "/stations/{station_id}/images/{image_id}",
    status_code=status.HTTP_204_NO_CONTENT,
)
def delete_station_image(
    station_id: int,
    image_id: int,
    user: dict = Depends(require_station_manager),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    station = _station(cur, station_id)
    _managed(station, user, "stations")
    cur.execute(
        "DELETE FROM destination_images "
        "WHERE image_id = %s AND destination_id = %s RETURNING storage_path",
        (image_id, station_id),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Image not found.")
    storage.remove(row[0])


# --- Supporting documents ----------------------------------------------------


@router.get("/places/{place_id}/documents")
def list_place_documents(
    place_id: int,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> list[dict]:
    cur = conn.cursor()
    place = _place(cur, place_id)
    if not _may_read_documents(user, place):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "You cannot view this place's documents.",
        )
    return documents_for(cur, place_id)


@router.post(
    "/places/{place_id}/documents", status_code=status.HTTP_201_CREATED
)
def upload_place_document(
    place_id: int,
    document_type: str = Form(..., min_length=2, max_length=120),
    file: UploadFile = File(...),
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    place = _place(cur, place_id)
    _managed(place, user, "places")
    saved = storage.save_document(file)
    try:
        cur.execute(
            """
            INSERT INTO destination_documents
                (destination_id, document_type, file_name, storage_path,
                 mime_type, size_bytes, uploaded_by_user_id)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            RETURNING document_id, document_type, file_name, mime_type,
                      size_bytes, uploaded_at
            """,
            (
                place_id,
                document_type.strip(),
                saved.file_name,
                saved.storage_path,
                saved.mime_type,
                saved.size_bytes,
                user["user_id"],
            ),
        )
        return _document_dict(cur.fetchone())
    except Exception:
        storage.remove(saved.storage_path)
        raise


@router.delete(
    "/places/{place_id}/documents/{document_id}",
    status_code=status.HTTP_204_NO_CONTENT,
)
def delete_place_document(
    place_id: int,
    document_id: int,
    user: dict = Depends(require_place_owner),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    place = _place(cur, place_id)
    _managed(place, user, "places")
    cur.execute(
        "DELETE FROM destination_documents "
        "WHERE document_id = %s AND destination_id = %s RETURNING storage_path",
        (document_id, place_id),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Document not found.")
    storage.remove(row[0])


# --- Protected file delivery -------------------------------------------------


@router.get("/media/images/{image_id}")
def read_image(
    image_id: int,
    user: dict | None = Depends(get_optional_user),
    conn=Depends(get_conn),
):
    cur = conn.cursor()
    cur.execute(
        """
        SELECT i.storage_path, i.mime_type, i.file_name,
               d.verification_status, d.owner_user_id, d.town
        FROM destination_images i
        JOIN destinations d ON d.destination_id = i.destination_id
        WHERE i.image_id = %s
        """,
        (image_id,),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Image not found.")
    approved = row[3] == "approved"
    allowed = approved
    if not allowed and user is not None:
        allowed = (
            user["role"] == "Admin"
            or row[4] == user["user_id"]
            or _lgu_in_town(user, {"town": row[5], "owner_user_id": row[4]})
        )
    if not allowed:
        # A pending image is not public; do not confirm it exists.
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Image not found.")
    return FileResponse(
        storage.served_file(row[0]),
        media_type=row[1],
        filename=row[2],
        content_disposition_type="inline",
    )


@router.get("/media/documents/{document_id}")
def read_document(
    document_id: int,
    download: bool = Query(default=False),
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
):
    cur = conn.cursor()
    cur.execute(
        """
        SELECT doc.storage_path, doc.mime_type, doc.file_name, d.owner_user_id,
               d.town
        FROM destination_documents doc
        JOIN destinations d ON d.destination_id = doc.destination_id
        WHERE doc.document_id = %s
        """,
        (document_id,),
    )
    row = cur.fetchone()
    if row is not None:
        listing = {"owner_user_id": row[3], "town": row[4]}
        if not _may_read_documents(user, listing):
            raise HTTPException(
                status.HTTP_403_FORBIDDEN,
                "You cannot view this document.",
            )
    else:
        cur.execute(
            """
            SELECT doc.storage_path, doc.mime_type, doc.file_name,
                   r.requester_user_id, d.town
            FROM place_claim_documents doc
            JOIN place_claim_requests r ON r.request_id = doc.request_id
            JOIN destinations d ON d.destination_id = r.destination_id
            WHERE doc.document_id = %s
            """,
            (document_id,),
        )
        row = cur.fetchone()
        if row is None:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Document not found.")
        allowed = (
            user["role"] == "Admin"
            or row[3] == user["user_id"]
            or _lgu_in_town(user, {"town": row[4], "owner_user_id": row[3]})
        )
        if not allowed:
            raise HTTPException(
                status.HTTP_403_FORBIDDEN,
                "You cannot view this document.",
            )

    return FileResponse(
        storage.served_file(row[0]),
        media_type=row[1],
        filename=row[2],
        content_disposition_type="attachment" if download else "inline",
    )
