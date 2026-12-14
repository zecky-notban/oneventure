"""Sign Up, Log In, Manage Profile, and Change Password (thesis Table 5)."""

from __future__ import annotations

import re

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from config import settings
from src.database import get_conn
from src.security import (
    create_token,
    get_current_user,
    hash_password,
    verify_password,
)
from src.services import otp

router = APIRouter(prefix="/auth", tags=["auth"])

_EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def _clean_email(email: str) -> str:
    email = email.strip().lower()
    if not _EMAIL.match(email):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Enter a valid email.")
    return email


def _auth_response(cur, user_id: int, role: str) -> dict:
    cur.execute(
        """
        SELECT user_id, name, email, role, created_at, municipality
        FROM users WHERE user_id = %s
        """,
        (user_id,),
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
    return {
        "access_token": create_token(user_id, role),
        "token_type": "bearer",
        "user": user,
    }


class SignupRequest(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    email: str
    password: str = Field(min_length=6, max_length=128)
    # `traveler` (default) or `place_owner`. LGU Admin and Admin accounts are
    # never self-service: the Admin creates an LGU Admin from the admin shell.
    account_type: str = Field(default="traveler")
    # Six-digit code sent by POST /auth/signup/code. Required unless
    # REQUIRE_SIGNUP_OTP is off (tests only).
    code: str | None = Field(default=None, max_length=6)


class EmailRequest(BaseModel):
    email: str


class LoginRequest(BaseModel):
    email: str
    password: str


class PasswordResetRequest(BaseModel):
    email: str
    code: str = Field(min_length=6, max_length=6)
    new_password: str = Field(min_length=6, max_length=128)


class ProfileUpdate(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    email: str
    # Required when the email changes: the code sent to the NEW address.
    code: str | None = Field(default=None, max_length=6)


class PasswordChange(BaseModel):
    current_password: str
    new_password: str = Field(min_length=6, max_length=128)


_SIGNUP_ROLES = {
    "traveler": "Traveler",
    "place_owner": "Place Owner",
}


def _otp_error(error: otp.OtpError) -> HTTPException:
    if isinstance(error, (otp.EmailNotConfigured, otp.EmailDeliveryFailed)):
        # The message says what the operator must change (verify a domain,
        # check the key, use SMTP); a bare "try again later" only hides it.
        return HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(error))
    if isinstance(error, (otp.OtpCooldown, otp.OtpTooManyAttempts)):
        return HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, str(error))
    return HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, str(error))


def _send_code(conn, email: str, purpose: str) -> None:
    code = otp.issue_code(conn, email, purpose)
    try:
        otp.send_otp_email(email, code, purpose)
    except Exception:
        # Do not leave a code the user never received.
        otp.discard_code(conn, email, purpose)
        raise


@router.post("/signup/code")
def request_signup_code(body: EmailRequest, conn=Depends(get_conn)) -> dict:
    """Email a six-digit code before an account is created."""
    email = _clean_email(body.email)
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM users WHERE lower(email) = %s", (email,))
    if cur.fetchone():
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "An account with that email already exists.",
        )
    try:
        _send_code(conn, email, otp.PURPOSE_SIGNUP)
    except otp.OtpError as error:
        # Every delivery failure (SMTP auth, timeout, not configured) is
        # already an OtpError; a database error must not be disguised as one.
        raise _otp_error(error) from error
    return {
        "ok": True,
        "message": "Verification code sent.",
        "expires_in_minutes": settings.otp_ttl_minutes,
        # True when OTP_DEV_CONSOLE printed the code instead of emailing it,
        # so the app can tell the user where to look.
        "dev_console": settings.otp_dev_console,
    }


@router.post("/password/forgot")
def request_password_reset(body: EmailRequest, conn=Depends(get_conn)) -> dict:
    """Email a reset code. The answer is the same for unknown emails."""
    email = _clean_email(body.email)
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM users WHERE lower(email) = %s", (email,))
    if cur.fetchone() is not None:
        try:
            _send_code(conn, email, otp.PURPOSE_RESET)
        except otp.OtpError as error:
            raise _otp_error(error) from error
    return {
        "ok": True,
        "message": "If that email has an account, a reset code was sent.",
        "dev_console": settings.otp_dev_console,
    }


@router.post("/password/reset")
def reset_password(body: PasswordResetRequest, conn=Depends(get_conn)) -> dict:
    """Check the emailed code and set a new password."""
    email = _clean_email(body.email)
    try:
        valid = otp.verify_code(
            conn, email, otp.PURPOSE_RESET, body.code.strip()
        )
    except otp.OtpError as error:
        raise _otp_error(error) from error
    if not valid:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "The code is wrong or has expired.",
        )
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM users WHERE lower(email) = %s", (email,))
    if cur.fetchone() is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Account not found.")
    cur.execute(
        "UPDATE users SET password_hash = %s WHERE lower(email) = %s",
        (hash_password(body.new_password), email),
    )
    return {"ok": True, "message": "Password changed. Log in with it now."}


@router.post("/signup", status_code=status.HTTP_201_CREATED)
def signup(body: SignupRequest, conn=Depends(get_conn)) -> dict:
    email = _clean_email(body.email)
    account_type = body.account_type.strip().lower()
    if account_type == "lgu_admin":
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "LGU Admin accounts are made by the oneVenture Admin. Ask your "
            "municipal office for an account.",
        )
    role = _SIGNUP_ROLES.get(account_type)
    if role is None:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "account_type must be 'traveler' or 'place_owner'.",
        )
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM users WHERE lower(email) = %s", (email,))
    if cur.fetchone():
        raise HTTPException(status.HTTP_409_CONFLICT, "An account with that email already exists.")
    if settings.require_signup_otp:
        if not (body.code or "").strip():
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "Enter the verification code sent to your email.",
            )
        try:
            valid = otp.verify_code(
                conn, email, otp.PURPOSE_SIGNUP, body.code.strip()
            )
        except otp.OtpError as error:
            raise _otp_error(error) from error
        if not valid:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "The code is wrong or has expired.",
            )
    cur.execute(
        """
        INSERT INTO users (name, email, password_hash, role)
        VALUES (%s, %s, %s, %s)
        RETURNING user_id, role
        """,
        (
            body.name.strip(),
            email,
            hash_password(body.password),
            role,
        ),
    )
    user_id, role = cur.fetchone()
    return _auth_response(cur, user_id, role)


@router.post("/login")
def login(body: LoginRequest, conn=Depends(get_conn)) -> dict:
    email = _clean_email(body.email)
    cur = conn.cursor()
    cur.execute(
        "SELECT user_id, password_hash, role, municipality "
        "FROM users WHERE lower(email) = %s",
        (email,),
    )
    row = cur.fetchone()
    if row is None or not verify_password(body.password, row[1]):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid email or password.")
    return _auth_response(cur, row[0], row[2])


@router.get("/me")
def me(user: dict = Depends(get_current_user)) -> dict:
    return user


@router.post("/email/code")
def request_email_change_code(
    body: EmailRequest,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    """Send a code to the new address before a profile email change."""
    email = _clean_email(body.email)
    if email == (user["email"] or "").lower():
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "This is already your email address.",
        )
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM users WHERE lower(email) = %s", (email,))
    if cur.fetchone():
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "An account with that email already exists.",
        )
    try:
        _send_code(conn, email, otp.PURPOSE_EMAIL_CHANGE)
    except otp.OtpError as error:
        raise _otp_error(error) from error
    return {
        "ok": True,
        "message": "Verification code sent to the new email.",
        "expires_in_minutes": settings.otp_ttl_minutes,
        "dev_console": settings.otp_dev_console,
    }


@router.put("/me")
def update_profile(
    body: ProfileUpdate,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    email = _clean_email(body.email)
    email_changed = email != (user["email"] or "").lower()
    cur = conn.cursor()
    cur.execute(
        "SELECT user_id FROM users WHERE lower(email) = %s AND user_id <> %s",
        (email, user["user_id"]),
    )
    if cur.fetchone():
        raise HTTPException(status.HTTP_409_CONFLICT, "An account with that email already exists.")
    if email_changed:
        if not (body.code or "").strip():
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "Enter the verification code sent to your new email.",
            )
        try:
            valid = otp.verify_code(
                conn, email, otp.PURPOSE_EMAIL_CHANGE, body.code.strip()
            )
        except otp.OtpError as error:
            raise _otp_error(error) from error
        if not valid:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "The code is wrong or has expired.",
            )
    cur.execute(
        "UPDATE users SET name = %s, email = %s WHERE user_id = %s",
        (body.name.strip(), email, user["user_id"]),
    )
    return _auth_response(cur, user["user_id"], user["role"])


@router.put("/password")
def change_password(
    body: PasswordChange,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    cur.execute("SELECT password_hash FROM users WHERE user_id = %s", (user["user_id"],))
    stored = cur.fetchone()[0]
    if not verify_password(body.current_password, stored):
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Current password is incorrect.")
    cur.execute(
        "UPDATE users SET password_hash = %s WHERE user_id = %s",
        (hash_password(body.new_password), user["user_id"]),
    )
    return {"ok": True, "message": "Password changed."}
