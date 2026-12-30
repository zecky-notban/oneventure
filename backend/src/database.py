"""Pooled database access for the API.

Endpoints never commit themselves: ``get_conn`` commits after a successful
response and rolls back on error.
"""

from __future__ import annotations

from psycopg_pool import ConnectionPool

from config import settings

_pool: ConnectionPool | None = None

# libpq has no default connect timeout; cap it so a dead endpoint cannot hang the pool.
_CONNECT_TIMEOUT_SECONDS = 10
_POOL_TIMEOUT_SECONDS = 10


def get_pool() -> ConnectionPool:
    global _pool
    if _pool is None:
        _pool = ConnectionPool(
            conninfo=settings.database_url,
            min_size=1,
            max_size=5,
            open=True,
            name="oneventure-api",
            timeout=_POOL_TIMEOUT_SECONDS,
            check=ConnectionPool.check_connection,
            kwargs={
                "connect_timeout": _CONNECT_TIMEOUT_SECONDS,
                "keepalives": 1,
                "keepalives_idle": 30,
                "keepalives_interval": 10,
                "keepalives_count": 3,
            },
        )
    return _pool


def get_conn():
    """FastAPI dependency: yield a pooled connection in one transaction."""
    with get_pool().connection() as conn:
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise


def close_pool() -> None:
    global _pool
    if _pool is not None:
        _pool.close()
        _pool = None
