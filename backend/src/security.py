"""Password hashing (bcrypt) and bearer tokens (JWT) for oneVenture accounts."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone

import bcrypt
import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from config import settings
from src.database import get_conn

_bearer = HTTPBearer(auto_error=False)


def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt(rounds=12)).decode()


def verify_password(password: str, hashed: str) -> bool:
    try:
        return bcrypt.checkpw(password.encode("utf-8"), hashed.encode("utf-8"))
    except ValueError:
        return False


def create_token(user_id: int, role: str) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": str(user_id),
        "role": role,
        "iat": now,
        "exp": now + timedelta(hours=settings.token_expire_hours),
    }
    return jwt.encode(payload, settings.token_secret, algorithm=settings.token_algorithm)


def decode_token(token: str) -> dict:
    return jwt.decode(token, settings.token_secret, algorithms=[settings.token_algorithm])


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
    conn=Depends(get_conn),
) -> dict:
    """Resolve the bearer token to the signed-in account row."""
    if credentials is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not signed in.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    try:
        payload = decode_token(credentials.credentials)
        user_id = int(payload["sub"])
    except (jwt.PyJWTError, KeyError, ValueError) as error:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Session expired or invalid. Log in again.",
            headers={"WWW-Authenticate": "Bearer"},
        ) from error

    cur = conn.cursor()
    cur.execute(
        """
        SELECT user_id, name, email, role, created_at, municipality
        FROM users WHERE user_id = %s
        """,
        (user_id,),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Account no longer exists.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return _user_dict(row)


def require_admin(user: dict = Depends(get_current_user)) -> dict:
    if user["role"] != "Admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Admin account required.",
        )
    return user


def require_station_manager(user: dict = Depends(get_current_user)) -> dict:
    """An LGU Admin managing their municipal stations, or an Admin.

    The Admin is allowed through so support work does not need a second
    endpoint; the router still scopes LGU Admin requests to rows they own.
    """
    if user["role"] not in ("LGU Admin", "Admin"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="LGU Admin account required.",
        )
    return user


def require_lgu_admin(user: dict = Depends(get_current_user)) -> dict:
    """A municipal LGU Admin, for the first review stage."""
    if user["role"] != "LGU Admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="LGU Admin account required.",
        )
    return user


def require_place_owner(user: dict = Depends(get_current_user)) -> dict:
    """A Place Owner managing their own places, or an Admin.

    Gas stations stay with LGU Admins; this guard is for restaurants,
    cafes, transient/lodging, and the other destination categories.
    """
    if user["role"] not in ("Place Owner", "Admin"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Place Owner account required.",
        )
    return user


def get_optional_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
    conn=Depends(get_conn),
) -> dict | None:
    """Resolve the bearer token if present, else None (for public endpoints)."""
    if credentials is None:
        return None
    try:
        payload = decode_token(credentials.credentials)
        user_id = int(payload["sub"])
    except (jwt.PyJWTError, KeyError, ValueError):
        return None
    cur = conn.cursor()
    cur.execute(
        "SELECT user_id, name, email, role, created_at FROM users WHERE user_id = %s",
        (user_id,),
    )
    row = cur.fetchone()
    if row is None:
        return None
    return _user_dict(row)


def _user_dict(row) -> dict:
    return {
        "user_id": row[0],
        "name": row[1],
        "email": row[2],
        "role": row[3],
        "created_at": row[4].isoformat() if row[4] else None,
        "municipality": row[5] if len(row) > 5 else None,
    }
