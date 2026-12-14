"""Email one-time codes for signup and password reset.

A six-digit code is generated with a cryptographically secure random source,
hashed with bcrypt, stored in ``email_otp_codes``, and sent by SMTP. The code
is never stored in plaintext and never returned by an API response.

Rules:

* one active code per email + purpose;
* a new code can be requested after a short cooldown;
* a code expires after ``OTP_TTL_MINUTES``;
* a code is consumed on the first successful check;
* five wrong guesses retire the code.
"""

from __future__ import annotations

import logging
import secrets
import smtplib
from email.message import EmailMessage

from config import settings
from src.security import hash_password, verify_password

logger = logging.getLogger(__name__)

PURPOSE_SIGNUP = "signup"
PURPOSE_RESET = "reset"
PURPOSE_EMAIL_CHANGE = "email_change"

_PURPOSES = {PURPOSE_SIGNUP, PURPOSE_RESET, PURPOSE_EMAIL_CHANGE}
_SUBJECTS = {
    PURPOSE_SIGNUP: "Your oneVenture verification code",
    PURPOSE_RESET: "Reset your oneVenture password",
    PURPOSE_EMAIL_CHANGE: "Confirm your new oneVenture email",
}
_MAX_ATTEMPTS = 5


class OtpError(Exception):
    """Base error for an OTP request the caller can explain to the user."""


class OtpCooldown(OtpError):
    pass


class OtpTooManyAttempts(OtpError):
    pass


class EmailNotConfigured(OtpError):
    pass


class EmailDeliveryFailed(OtpError):
    """The mail server was reached but could not deliver the message.

    Carries an actionable explanation (bad login, unreachable host, refused
    sender) instead of a bare SMTP error, because the person who has to fix
    it is reading the API error in the app.
    """


def _check_purpose(purpose: str) -> None:
    if purpose not in _PURPOSES:
        raise ValueError(f"unknown OTP purpose: {purpose}")


def issue_code(conn, email: str, purpose: str) -> str:
    """Create a fresh code, retiring any older one. Returns the plain code."""
    _check_purpose(purpose)
    clean = email.strip().lower()
    cur = conn.cursor()

    cur.execute(
        """
        SELECT created_at > now() - make_interval(secs => %s)
        FROM email_otp_codes
        WHERE lower(email) = %s AND purpose = %s AND consumed_at IS NULL
        ORDER BY created_at DESC
        LIMIT 1
        """,
        (settings.otp_resend_seconds, clean, purpose),
    )
    row = cur.fetchone()
    if row is not None and row[0]:
        raise OtpCooldown(
            f"A code was just sent. Wait {settings.otp_resend_seconds} "
            "seconds before asking for another."
        )

    code = f"{secrets.randbelow(1_000_000):06d}"
    cur.execute(
        """
        UPDATE email_otp_codes SET consumed_at = now()
        WHERE lower(email) = %s AND purpose = %s AND consumed_at IS NULL
        """,
        (clean, purpose),
    )
    cur.execute(
        """
        INSERT INTO email_otp_codes
            (email, purpose, code_hash, expires_at)
        VALUES (%s, %s, %s, now() + make_interval(mins => %s))
        """,
        (clean, purpose, hash_password(code), settings.otp_ttl_minutes),
    )
    return code


def discard_code(conn, email: str, purpose: str) -> None:
    """Retire the active code, e.g. when the email could not be sent."""
    cur = conn.cursor()
    cur.execute(
        """
        UPDATE email_otp_codes SET consumed_at = now()
        WHERE lower(email) = %s AND purpose = %s AND consumed_at IS NULL
        """,
        (email.strip().lower(), purpose),
    )


def verify_code(conn, email: str, purpose: str, code: str) -> bool:
    """Check a code and consume it on success."""
    _check_purpose(purpose)
    clean = email.strip().lower()
    cur = conn.cursor()
    cur.execute(
        """
        SELECT otp_id, code_hash, attempts
        FROM email_otp_codes
        WHERE lower(email) = %s AND purpose = %s
          AND consumed_at IS NULL AND expires_at > now()
        ORDER BY created_at DESC
        LIMIT 1
        """,
        (clean, purpose),
    )
    row = cur.fetchone()
    if row is None:
        return False

    otp_id, code_hash, attempts = row
    if int(attempts) >= _MAX_ATTEMPTS:
        cur.execute(
            "UPDATE email_otp_codes SET consumed_at = now() WHERE otp_id = %s",
            (otp_id,),
        )
        raise OtpTooManyAttempts("Too many wrong codes. Ask for a new one.")

    cur.execute(
        "UPDATE email_otp_codes SET attempts = attempts + 1 WHERE otp_id = %s",
        (otp_id,),
    )
    if not verify_password(code, code_hash):
        return False

    cur.execute(
        "UPDATE email_otp_codes SET consumed_at = now() WHERE otp_id = %s",
        (otp_id,),
    )
    return True


def _body(code: str) -> str:
    return (
        f"Your oneVenture verification code is {code}.\n\n"
        f"It expires in {settings.otp_ttl_minutes} minutes. If you did not ask "
        f"for this, ignore this email.\n"
    )


def _send_with_smtp(email: str, subject: str, text: str) -> None:
    message = EmailMessage()
    message["Subject"] = subject
    message["From"] = settings.smtp_from or settings.smtp_user
    message["To"] = email
    message.set_content(text)

    try:
        with smtplib.SMTP(
            settings.smtp_host,
            settings.smtp_port,
            timeout=15,
        ) as server:
            server.ehlo()
            if settings.smtp_starttls:
                server.starttls()
                server.ehlo()
            if settings.smtp_user:
                server.login(settings.smtp_user, settings.smtp_password)
            server.send_message(message)
    except smtplib.SMTPAuthenticationError as error:
        logger.error(
            "SMTP login to %s failed: %s", settings.smtp_host, error
        )
        raise EmailDeliveryFailed(
            "The mail server rejected the login. Check SMTP_USER and "
            "SMTP_PASSWORD — a Gmail account needs an App Password, not the "
            "normal password."
        ) from error
    except (smtplib.SMTPException, OSError) as error:
        logger.error(
            "SMTP delivery to %s via %s:%s failed: %s",
            email,
            settings.smtp_host,
            settings.smtp_port,
            error,
        )
        raise EmailDeliveryFailed(
            f"Could not send the email over SMTP "
            f"({settings.smtp_host}:{settings.smtp_port}): {error}"
        ) from error


def _deliver(email: str, subject: str, text: str) -> None:
    # Development escape hatch: print the message (including the code or the
    # temporary password) to the server log instead of sending it. Off by
    # default; never enable it on a server real users can reach.
    if settings.otp_dev_console:
        logger.warning(
            "[OTP-DEV] Not emailed — showing it here because "
            "OTP_DEV_CONSOLE is on. To: %s | Subject: %s\n%s",
            email,
            subject,
            text,
        )
        return

    if not settings.smtp_host:
        raise EmailNotConfigured(
            "Email delivery is not set up on the server. Ask the admin to set "
            "SMTP_HOST, SMTP_USER and SMTP_PASSWORD."
        )
    _send_with_smtp(email, subject, text)


def send_otp_email(email: str, code: str, purpose: str) -> None:
    """Send the code over SMTP."""
    _check_purpose(purpose)
    _deliver(email, _SUBJECTS[purpose], _body(code))


def send_lgu_account_email(
    email: str,
    name: str,
    municipality: str,
    temporary_password: str,
) -> None:
    """Send the login details for an LGU Admin account made by the Admin."""
    text = (
        f"Hello {name},\n\n"
        f"The oneVenture Admin made an LGU Admin account for {municipality}.\n\n"
        f"Email: {email}\n"
        f"Temporary password: {temporary_password}\n\n"
        f"Log in at {settings.app_login_url} and change this password in "
        "Profile.\n"
    )
    _deliver(email, "Your oneVenture LGU Admin account", text)
