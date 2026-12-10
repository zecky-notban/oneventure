
from __future__ import annotations

import os
import socket
from pathlib import Path

from dotenv import load_dotenv

BACKEND_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BACKEND_DIR / ".env")


def database_url() -> str:
    url = os.environ.get("DATABASE_URL", "").strip()
    if not url:
        raise RuntimeError(
            "DATABASE_URL is not set. Add it to backend/.env (gitignored), e.g. "
            "DATABASE_URL=postgresql://user:pass@host:5432/postgres?sslmode=require"
        )
    return url


def _ipv4_hostaddr(url: str) -> str | None:
    """Resolve the database host to an IPv4 address.

    Supabase hosts are dual-stack; on networks without an IPv6 route the
    resolver may return an unreachable IPv6 address first. libpq's ``hostaddr``
    pins the TCP destination to IPv4 while ``host`` keeps the hostname for TLS.
    """
    from urllib.parse import urlsplit

    host = urlsplit(url).hostname
    if not host:
        return None
    try:
        infos = socket.getaddrinfo(host, None, family=socket.AF_INET)
    except socket.gaierror:
        return None
    return infos[0][4][0] if infos else None


def connect():
    """Open a new connection. Import psycopg lazily so non-DB tests run without it."""
    try:
        import psycopg
    except ImportError as error:  # pragma: no cover - environment guard
        raise RuntimeError(
            "psycopg is not installed. Run: pip install 'psycopg[binary]'"
        ) from error

    url = database_url()
    kwargs = {}
    hostaddr = _ipv4_hostaddr(url)
    if hostaddr:
        kwargs["hostaddr"] = hostaddr
    return psycopg.connect(url, **kwargs)
