"""Backend configuration loaded from ``backend/.env`` (gitignored)."""

from __future__ import annotations

import os
from functools import lru_cache
from pathlib import Path

from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent
load_dotenv(BASE_DIR / ".env")


class Settings:
    def __init__(self) -> None:
        self.database_url = os.environ.get("DATABASE_URL", "").strip()
        self.token_secret = os.environ.get("TOKEN_SECRET", "").strip()
        self.token_algorithm = "HS256"
        self.token_expire_hours = int(os.environ.get("TOKEN_EXPIRE_HOURS", "336"))

        # Without SMTP_HOST, OTP endpoints answer 503 rather than pretend a code was sent.
        self.smtp_host = os.environ.get("SMTP_HOST", "").strip()
        # Public app address put in the LGU invitation email.
        self.app_login_url = os.environ.get(
            "APP_LOGIN_URL", "http://127.0.0.1:8080"
        ).strip()
        self.smtp_port = int(os.environ.get("SMTP_PORT", "587"))
        self.smtp_user = os.environ.get("SMTP_USER", "").strip()
        self.smtp_password = os.environ.get("SMTP_PASSWORD", "")
        self.smtp_from = os.environ.get("SMTP_FROM", "").strip()
        self.smtp_starttls = os.environ.get("SMTP_STARTTLS", "true").lower() in (
            "1",
            "true",
            "yes",
        )
        # UPLOAD_DIR holds public listing images and private supporting documents.
        self.upload_dir = Path(
            os.environ.get("UPLOAD_DIR", str(BASE_DIR / "data" / "uploads"))
        )
        self.max_image_bytes = int(os.environ.get("MAX_IMAGE_MB", "5")) * 1024 * 1024
        self.max_document_bytes = (
            int(os.environ.get("MAX_DOCUMENT_MB", "10")) * 1024 * 1024
        )
        self.otp_ttl_minutes = int(os.environ.get("OTP_TTL_MINUTES", "10"))
        self.otp_resend_seconds = int(os.environ.get("OTP_RESEND_SECONDS", "60"))
        # Development only: log codes instead of emailing; never enable in production.
        self.otp_dev_console = os.environ.get(
            "OTP_DEV_CONSOLE", "false"
        ).lower() in ("1", "true", "yes")

        if not self.database_url:
            raise RuntimeError(
                "DATABASE_URL is not set. Add it to backend/.env (gitignored)."
            )
        if not self.token_secret:
            raise RuntimeError(
                "TOKEN_SECRET is not set. Add a long random hex string to "
                "backend/.env, e.g. TOKEN_SECRET=<python -c secrets.token_hex(32)>"
            )


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
