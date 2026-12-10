"""Secure local storage for listing images and supporting documents.

Two rules keep confidential paperwork out of the public web:

* public listing images live under ``public/`` and get an unguessable name;
* supporting documents live under ``private/`` and are only streamed by an
  endpoint that checks the signed-in account.

The uploaded name and declared content type are never trusted. The file is
sniffed from its first bytes, the extension is chosen by this module, and the
stored name is a random UUID. A failed write leaves no half file behind.
"""

from __future__ import annotations

import os
import uuid
from dataclasses import dataclass
from pathlib import Path

from fastapi import HTTPException, UploadFile, status

from config import settings

_IMAGE_TYPES = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
}
_DOCUMENT_TYPES = {
    **_IMAGE_TYPES,
    "application/pdf": ".pdf",
}


@dataclass(frozen=True)
class StoredFile:
    storage_path: str
    file_name: str
    mime_type: str
    size_bytes: int


def _sniff(head: bytes) -> str | None:
    if head.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if head.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if head[:4] == b"%PDF":
        return "application/pdf"
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return "image/webp"
    return None


def _safe_name(name: str | None, fallback: str) -> str:
    """Keep a readable name for the reviewer, never a path."""
    base = Path((name or "").replace("\\", "/")).name.strip()
    base = "".join(char for char in base if char.isprintable())
    return (base or fallback)[:180]


def _store(
    upload: UploadFile,
    *,
    kind: str,
    allowed: dict[str, str],
    max_bytes: int,
) -> StoredFile:
    data = upload.file.read(max_bytes + 1)
    if not data:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY, "The uploaded file is empty."
        )
    if len(data) > max_bytes:
        raise HTTPException(
            status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            f"{kind.capitalize()} must be {max_bytes // (1024 * 1024)} MB or "
            "smaller.",
        )
    mime_type = _sniff(data[:16])
    if mime_type not in allowed:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Use a JPG, PNG, or WebP image"
            + (", or a PDF" if "application/pdf" in allowed else "")
            + ".",
        )

    folder = Path(settings.upload_dir) / ("private" if kind == "document" else "public")
    folder.mkdir(parents=True, exist_ok=True)
    stored_name = f"{uuid.uuid4().hex}{allowed[mime_type]}"
    target = folder / stored_name
    temporary = target.with_suffix(target.suffix + ".part")
    try:
        temporary.write_bytes(data)
        os.replace(temporary, target)
    except OSError as error:
        temporary.unlink(missing_ok=True)
        raise HTTPException(
            status.HTTP_500_INTERNAL_SERVER_ERROR,
            "The file could not be saved. Try again.",
        ) from error

    return StoredFile(
        storage_path=str(target),
        file_name=_safe_name(upload.filename, f"{kind}{allowed[mime_type]}"),
        mime_type=mime_type,
        size_bytes=len(data),
    )


def save_image(upload: UploadFile) -> StoredFile:
    return _store(
        upload,
        kind="image",
        allowed=_IMAGE_TYPES,
        max_bytes=settings.max_image_bytes,
    )


def save_document(upload: UploadFile) -> StoredFile:
    return _store(
        upload,
        kind="document",
        allowed=_DOCUMENT_TYPES,
        max_bytes=settings.max_document_bytes,
    )


def remove(storage_path: str | None) -> None:
    """Delete a stored file. A missing file is not an error."""
    if not storage_path:
        return
    try:
        Path(storage_path).unlink(missing_ok=True)
    except OSError:
        pass


def served_file(storage_path: str) -> Path:
    path = Path(storage_path)
    if not path.is_file():
        raise HTTPException(status.HTTP_404_NOT_FOUND, "File not found.")
    return path
