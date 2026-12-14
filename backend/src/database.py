"""Pooled database access for the API.

Endpoints receive a connection via the ``get_conn`` dependency and **never
commit themselves** — the dependency commits after a successful response and
rolls back on error. That rule is what lets the test suite swap in a
connection that only rolls back, keeping the real database untouched.
"""

from __future__ import annotations

from psycopg_pool import ConnectionPool

from config import settings

_pool: ConnectionPool | None = None


def get_pool() -> ConnectionPool:
    global _pool
    if _pool is None:
        _pool = ConnectionPool(
            conninfo=settings.database_url,
            min_size=1,
            max_size=5,
            open=True,
            name="oneventure-api",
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
