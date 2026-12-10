"""Admin tools: overview counts and LGU Admin account creation.

The Admin is the only role that creates LGU Admin accounts. The new account
gets a random temporary password, and the API emails the login details to the
municipal office. The password is also returned once, so the Admin can pass it
on when email delivery is not set up.
"""

from __future__ import annotations

import re
import secrets
import string

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from src.database import get_conn
from src.security import hash_password, require_admin
from src.services import otp

router = APIRouter(tags=["admin"])

_EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


class LguAdminCreate(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    email: str
    municipality: str = Field(min_length=2, max_length=120)


def _temporary_password() -> str:
    """12 random characters with at least one letter and one digit."""
    alphabet = string.ascii_letters + string.digits
    while True:
        candidate = "".join(secrets.choice(alphabet) for _ in range(12))
        if any(c.isdigit() for c in candidate) and any(
            c.isalpha() for c in candidate
        ):
            return candidate


@router.post("/admin/lgu-admins", status_code=status.HTTP_201_CREATED)
def create_lgu_admin(
    body: LguAdminCreate,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    """Make one municipal LGU Admin account and email its login details."""
    email = body.email.strip().lower()
    if not _EMAIL.match(email):
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY, "Enter a valid email."
        )
    municipality = body.municipality.strip()
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM users WHERE lower(email) = %s", (email,))
    if cur.fetchone():
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "An account with that email already exists.",
        )

    password = _temporary_password()
    cur.execute(
        """
        INSERT INTO users (name, email, password_hash, role, municipality)
        VALUES (%s, %s, %s, 'LGU Admin', %s)
        RETURNING user_id, name, email, role, created_at, municipality
        """,
        (body.name.strip(), email, hash_password(password), municipality),
    )
    row = cur.fetchone()
    user = {
        "user_id": row[0],
        "name": row[1],
        "email": row[2],
        "role": row[3],
        "created_at": row[4].isoformat() if row[4] else None,
        "municipality": row[5],
    }

    email_sent = True
    try:
        otp.send_lgu_account_email(
            email=email,
            name=user["name"],
            municipality=municipality,
            temporary_password=password,
        )
    except Exception:
        # The account exists and the Admin can still hand over the password.
        email_sent = False

    return {
        "user": user,
        "temporary_password": password,
        "email_sent": email_sent,
    }


@router.get("/admin/overview")
def admin_overview(
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    """Counts the Admin landing screen reports, in one round-trip set."""
    cur = conn.cursor()
    cur.execute(
        """
        SELECT
            COUNT(*) FILTER (WHERE verification_status = 'approved'),
            COUNT(*) FILTER (WHERE verification_status = 'pending'),
            COUNT(*) FILTER (WHERE verification_status = 'rejected'),
            COUNT(*)
        FROM destinations
        """
    )
    approved, pending, rejected, total = (int(v) for v in cur.fetchone())
    cur.execute(
        """
        SELECT
            COUNT(*) FILTER (WHERE role = 'Traveler'),
            COUNT(*) FILTER (WHERE role = 'Admin'),
            COUNT(*) FILTER (WHERE role = 'LGU Admin'),
            COUNT(*) FILTER (WHERE role = 'Place Owner')
        FROM users
        """
    )
    travelers, admins, lgu_admins, place_owners = (
        int(v) for v in cur.fetchone()
    )
    cur.execute(
        "SELECT COUNT(*) FROM destinations WHERE lgu_status = 'pending'"
    )
    pending_lgu = int(cur.fetchone()[0])
    cur.execute(
        """
        SELECT COUNT(*) FROM destinations
        WHERE lgu_status = 'approved' AND verification_status = 'pending'
        """
    )
    pending_final = int(cur.fetchone()[0])
    cur.execute("SELECT COUNT(*) FROM vehicles")
    vehicles = int(cur.fetchone()[0])
    cur.execute("SELECT COUNT(*) FROM fuel_prices")
    fuel_types = int(cur.fetchone()[0])
    cur.execute(
        "SELECT COUNT(*) FROM place_claim_requests "
        "WHERE lgu_status = 'pending'"
    )
    pending_claims_lgu = int(cur.fetchone()[0])
    cur.execute(
        "SELECT COUNT(*) FROM place_claim_requests "
        "WHERE lgu_status = 'approved' AND status = 'pending'"
    )
    pending_claims = int(cur.fetchone()[0])

    return {
        "places": {
            "approved": approved,
            "pending": pending,
            "rejected": rejected,
            "total": total,
        },
        "users": {
            "travelers": travelers,
            "admins": admins,
            "lgu_admins": lgu_admins,
            "place_owners": place_owners,
            "total": travelers + admins + lgu_admins + place_owners,
        },
        "vehicles": vehicles,
        "fuel_types": fuel_types,
        "claims": {"pending": pending_claims, "pending_lgu": pending_claims_lgu},
        "reviews": {"pending_lgu": pending_lgu, "pending_final": pending_final},
    }
